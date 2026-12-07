import AppKit
import ApplicationServices
import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class PermissionsManager {
    private(set) var cameraStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    private(set) var isAccessibilityTrusted: Bool = AXIsProcessTrusted()

    @ObservationIgnored private var pollTask: Task<Void, Never>?

    var allGranted: Bool {
        cameraStatus == .authorized && isAccessibilityTrusted
    }

    init() {
        startPollingIfNeeded()
    }

    func refresh() {
        cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
        isAccessibilityTrusted = AXIsProcessTrusted()
        startPollingIfNeeded()
    }

    func requestCameraAccess() async {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        cameraStatus = granted ? .authorized : AVCaptureDevice.authorizationStatus(for: .video)
    }

    func requestAccessibilityAccess() {
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: true] as CFDictionary
        isAccessibilityTrusted = AXIsProcessTrustedWithOptions(options)
        startPollingIfNeeded()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        startPollingIfNeeded()
    }

    func openCameraSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    private func startPollingIfNeeded() {
        guard !isAccessibilityTrusted else {
            pollTask?.cancel()
            pollTask = nil
            return
        }
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard let self else { return }
                let trusted = AXIsProcessTrusted()
                if trusted != self.isAccessibilityTrusted {
                    self.isAccessibilityTrusted = trusted
                }
                if trusted {
                    self.pollTask = nil
                    return
                }
            }
        }
    }
}
