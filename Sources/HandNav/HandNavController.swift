import AppKit
import AVFoundation
import CoreGraphics
import Foundation
import HandNavCore
import Observation
import os

struct DisplayInfo: Identifiable, Hashable, Sendable {
    let id: UInt32
    let name: String
    let cgRect: CGRect
}

private struct PipelineState: Sendable {
    var engine = GestureEngine(startPaused: true)
    var settings: HandNavSettings
    var displayRect: CGRect
    var previewVisible = false
    var lastFrameTimestamp: CFAbsoluteTime = 0
    var lastUITimestamp: CFAbsoluteTime = 0
}

private struct FrameOutput: Sendable {
    let actions: [GestureAction]
    let telemetry: GestureTelemetry
    let shouldPublishUI: Bool
    let sampleForPreview: HandPoseSample?
    let fps: Double
    let emittedClick: Bool
}

@MainActor
@Observable
final class HandNavController {
    private static let settingsDefaultsKey = "HandNavSettings.v2"

    var settings: HandNavSettings {
        didSet {
            let validated = settings.validated()
            if validated != settings {
                settings = validated
                return
            }
            saveSettings(validated)
            pipelineLock.withLock { state in
                state.settings = validated
            }
            if oldValue.selectedCameraID != validated.selectedCameraID {
                tracker.switchCamera(to: validated.selectedCameraID)
            }
            if oldValue.selectedDisplayID != validated.selectedDisplayID {
                updateSelectedDisplayRect()
            }
        }
    }

    @ObservationIgnored let permissions = PermissionsManager()
    @ObservationIgnored let tracker = CameraHandTracker()

    private(set) var state: GestureState = .paused
    private(set) var pinchRatio: Double?
    private(set) var fps: Double = 0
    private(set) var latencyMs: Double = 0
    private(set) var clickCount: Int = 0
    private(set) var latestSample: HandPoseSample?
    private(set) var cameras: [CameraDeviceInfo] = []
    private(set) var displays: [DisplayInfo] = []
    private(set) var cameraError: String?

    var isHotKeyRegistered: Bool {
        hotKey?.isRegistered ?? false
    }

    @ObservationIgnored private let pipelineLock: OSAllocatedUnfairLock<PipelineState>
    @ObservationIgnored private let injector = SystemInputInjector()
    @ObservationIgnored private var hotKey: GlobalHotKey?
    @ObservationIgnored private var screenObserver: NSObjectProtocol?

    init() {
        let loadedSettings = Self.loadSettings()
        self.settings = loadedSettings
        let initialDisplays = Self.queryDisplays()
        self.displays = initialDisplays
        let initialRect = Self.resolveDisplayRect(
            selectedID: loadedSettings.selectedDisplayID,
            displays: initialDisplays
        )
        let lock = OSAllocatedUnfairLock(
            initialState: PipelineState(settings: loadedSettings, displayRect: initialRect)
        )
        self.pipelineLock = lock
        self.cameras = CameraHandTracker.availableCameras()

        let injector = self.injector

        tracker.onFrame = { [weak self] sample, latency in
            let output: FrameOutput = lock.withLock { box in
                let now = CFAbsoluteTimeGetCurrent()
                let dt = box.lastFrameTimestamp > 0 ? (now - box.lastFrameTimestamp) : (1.0 / 30.0)
                box.lastFrameTimestamp = now
                let fps = dt > 0.001 ? min(60.0, 1.0 / dt) : 30.0

                let (actions, telemetry) = box.engine.process(
                    sample: sample,
                    displayRect: box.displayRect,
                    settings: box.settings
                )

                let uiInterval = box.previewVisible ? 0.033 : 0.15
                let shouldPublishUI = (now - box.lastUITimestamp) >= uiInterval
                if shouldPublishUI {
                    box.lastUITimestamp = now
                }

                let emittedClick = actions.contains {
                    if case .mouseDown = $0 { return true }
                    return false
                }

                return FrameOutput(
                    actions: actions,
                    telemetry: telemetry,
                    shouldPublishUI: shouldPublishUI || emittedClick,
                    sampleForPreview: box.previewVisible ? sample : nil,
                    fps: fps,
                    emittedClick: emittedClick
                )
            }

            injector.perform(output.actions)
            guard output.shouldPublishUI else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.state = output.telemetry.state
                self.pinchRatio = output.telemetry.pinchRatio
                if output.emittedClick {
                    self.clickCount += 1
                }
                self.fps = self.fps == 0 ? output.fps : (self.fps * 0.8 + output.fps * 0.2)
                self.latencyMs = self.latencyMs == 0 ? latency : (self.latencyMs * 0.8 + latency * 0.2)
                self.latestSample = output.sampleForPreview
            }
        }

        tracker.onError = { [weak self] message in
            Task { @MainActor [weak self] in
                self?.cameraError = message
            }
        }

        hotKey = GlobalHotKey { [weak self] in
            self?.togglePause()
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshDisplays()
            }
        }

        startIfAuthorized()
    }

    var menuBarSymbolName: String {
        if !permissions.allGranted {
            return "exclamationmark.triangle.fill"
        }
        switch state {
        case .paused: return "pause.circle.fill"
        case .idleNoHand: return "hand.wave"
        case .cursor: return "hand.point.up.left.fill"
        case .pinchClick: return "hand.pinch.fill"
        case .scroll: return "hand.raised.fill"
        }
    }

    func startIfAuthorized() {
        permissions.refresh()
        cameras = CameraHandTracker.availableCameras()
        if permissions.cameraStatus == .authorized {
            cameraError = nil
            tracker.start(cameraID: settings.selectedCameraID)
        }
    }

    func requestCameraAndStart() async {
        await permissions.requestCameraAccess()
        startIfAuthorized()
    }

    func togglePause() {
        setPaused(state != .paused)
    }

    func setPaused(_ paused: Bool) {
        let result: ([GestureAction], GestureState) = pipelineLock.withLock { box in
            let actions = box.engine.setPaused(paused)
            return (actions, box.engine.state)
        }
        injector.perform(result.0)
        state = result.1
    }

    func setPreviewVisible(_ visible: Bool) {
        pipelineLock.withLock { box in
            box.previewVisible = visible
        }
        if !visible {
            latestSample = nil
        }
    }

    func refreshDisplays() {
        displays = Self.queryDisplays()
        updateSelectedDisplayRect()
    }

    func refreshCameras() {
        cameras = CameraHandTracker.availableCameras()
    }

    func resetSettings() {
        let cameraID = settings.selectedCameraID
        let displayID = settings.selectedDisplayID
        var defaults = HandNavSettings()
        defaults.selectedCameraID = cameraID
        defaults.selectedDisplayID = displayID
        settings = defaults
    }

    func shutdown() {
        let actions: [GestureAction] = pipelineLock.withLock { box in
            box.engine.setPaused(true)
        }
        injector.perform(actions)
        tracker.stop()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    private func updateSelectedDisplayRect() {
        let rect = Self.resolveDisplayRect(selectedID: settings.selectedDisplayID, displays: displays)
        pipelineLock.withLock { box in
            box.displayRect = rect
        }
    }

    private static func queryDisplays() -> [DisplayInfo] {
        let screens = NSScreen.screens
        guard let primaryHeight = screens.first?.frame.height else {
            return [DisplayInfo(id: 0, name: "Main Display", cgRect: CGRect(x: 0, y: 0, width: 1440, height: 900))]
        }
        return screens.compactMap { screen in
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let cgRect = CoordinateMapper.cgDisplayRect(
                fromAppKitFrame: screen.frame,
                primaryScreenHeight: primaryHeight
            )
            return DisplayInfo(id: num.uint32Value, name: screen.localizedName, cgRect: cgRect)
        }
    }

    private static func resolveDisplayRect(selectedID: UInt32?, displays: [DisplayInfo]) -> CGRect {
        if let selectedID, let matched = displays.first(where: { $0.id == selectedID }) {
            return matched.cgRect
        }
        return displays.first?.cgRect ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private static func loadSettings() -> HandNavSettings {
        guard let data = UserDefaults.standard.data(forKey: settingsDefaultsKey),
              let decoded = try? JSONDecoder().decode(HandNavSettings.self, from: data) else {
            return HandNavSettings()
        }
        return decoded.validated()
    }

    private func saveSettings(_ value: HandNavSettings) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: Self.settingsDefaultsKey)
        }
    }
}
