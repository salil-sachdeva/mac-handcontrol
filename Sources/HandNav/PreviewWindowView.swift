import AVFoundation
import HandNavCore
import SwiftUI

struct CameraPreviewLayerView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewNSView {
        let view = PreviewNSView()
        view.previewLayer.session = session
        return view
    }

    func updateNSView(_ nsView: PreviewNSView, context: Context) {
        if nsView.previewLayer.session !== session {
            nsView.previewLayer.session = session
        }
        nsView.configureMirroringIfNeeded()
    }

    final class PreviewNSView: NSView {
        let previewLayer = AVCaptureVideoPreviewLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            previewLayer.videoGravity = .resizeAspect
            layer = previewLayer
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            previewLayer.frame = bounds
            configureMirroringIfNeeded()
        }

        func configureMirroringIfNeeded() {
            if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
        }
    }
}

struct PreviewWindowView: View {
    @Bindable var controller: HandNavController

    var body: some View {
        HStack(spacing: 0) {
            cameraPane
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)

            Divider()

            calibrationSidebar
                .frame(width: 312)
        }
        .frame(minWidth: 840, minHeight: 540)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Camera", selection: $controller.settings.selectedCameraID) {
                    Text("Default Camera").tag(String?.none)
                    ForEach(controller.cameras) { camera in
                        Text(camera.name).tag(String?.some(camera.id))
                    }
                }
                .help("Select camera input")

                Picker("Display", selection: $controller.settings.selectedDisplayID) {
                    Text("Primary Display").tag(UInt32?.none)
                    ForEach(controller.displays) { display in
                        Text(display.name).tag(UInt32?.some(display.id))
                    }
                }
                .help("Select target display")

                Button {
                    controller.togglePause()
                } label: {
                    Label(
                        controller.state == .paused ? "Resume" : "Pause",
                        systemImage: controller.state == .paused ? "play.fill" : "pause.fill"
                    )
                }
                .help("Toggle hand control (⌥⌘P)")
                .disabled(controller.permissions.cameraStatus != .authorized)

                Button {
                    controller.resetSettings()
                } label: {
                    Label("Reset Defaults", systemImage: "arrow.counterclockwise")
                }
                .help("Reset calibration settings to defaults")
            }
        }
        .onAppear {
            controller.setPreviewVisible(true)
            controller.startIfAuthorized()
        }
        .onDisappear {
            controller.setPreviewVisible(false)
        }
    }

    private var cameraPane: some View {
        ZStack {
            if controller.permissions.cameraStatus == .authorized {
                ZStack {
                    CameraPreviewLayerView(session: controller.tracker.session)
                    skeletonOverlay
                }
                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                .clipped()
            } else {
                ContentUnavailableView {
                    Label("Camera Access Required", systemImage: "camera.fill")
                } description: {
                    Text("HandNav processes video locally in memory to track your hand.")
                } actions: {
                    Button("Grant Camera Access") {
                        Task { await controller.requestCameraAndStart() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            hudOverlay
                .padding(12)
        }
        .overlay(alignment: .bottomLeading) {
            pinchMeterOverlay
                .padding(12)
        }
    }

    private var skeletonOverlay: some View {
        Canvas { context, size in
            let s = controller.settings

            let zoneRect = CGRect(
                x: s.activeMinX * size.width,
                y: s.activeMinY * size.height,
                width: (s.activeMaxX - s.activeMinX) * size.width,
                height: (s.activeMaxY - s.activeMinY) * size.height
            )
            context.stroke(
                Path(zoneRect),
                with: .color(.cyan.opacity(0.85)),
                style: StrokeStyle(lineWidth: 2, dash: [6, 4])
            )

            guard let sample = controller.latestSample else { return }

            func toCanvasPoint(_ joint: HandJoint) -> CGPoint? {
                guard let pt = sample.point(joint) else { return nil }
                return CGPoint(
                    x: (1.0 - pt.x) * size.width,
                    y: (1.0 - pt.y) * size.height
                )
            }

            for (a, b) in HandJoint.skeletonEdges {
                guard let pA = toCanvasPoint(a), let pB = toCanvasPoint(b) else { continue }
                var path = Path()
                path.move(to: pA)
                path.addLine(to: pB)
                context.stroke(path, with: .color(.white.opacity(0.75)), lineWidth: 2)
            }

            if let thumb = toCanvasPoint(.thumbTip), let index = toCanvasPoint(.indexTip) {
                var pinchPath = Path()
                pinchPath.move(to: thumb)
                pinchPath.addLine(to: index)
                let pinchColor: Color = controller.state == .pinchClick ? .green : .yellow
                context.stroke(pinchPath, with: .color(pinchColor), lineWidth: 3)
            }

            for joint in HandJoint.allCases {
                guard let pt = toCanvasPoint(joint) else { continue }
                let isTip = joint == .thumbTip || joint == .indexTip
                let r: CGFloat = isTip ? 5.5 : 3.5
                let dotRect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: dotRect), with: .color(isTip ? .green : .orange))
            }
        }
        .allowsHitTesting(false)
    }

    private var hudOverlay: some View {
        HStack(spacing: 8) {
            Text(controller.state.displayName)
                .font(.caption.bold())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.black.opacity(0.65), in: Capsule())
                .foregroundStyle(.white)

            Text("\(Int(controller.fps.rounded())) fps • \(Int(controller.latencyMs.rounded())) ms")
                .font(.caption.monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.black.opacity(0.65), in: Capsule())
                .foregroundStyle(.white)

            Text("Clicks: \(controller.clickCount)")
                .font(.caption.monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.black.opacity(0.65), in: Capsule())
                .foregroundStyle(.white)

            if !controller.permissions.isAccessibilityTrusted {
                Button {
                    controller.permissions.openAccessibilitySettings()
                } label: {
                    Label("Accessibility Off", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
                .help("Clicks require Accessibility permission in System Settings")
            }
        }
    }

    private var pinchMeterOverlay: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Pinch Ratio")
                    .font(.caption2.bold())
                Spacer()
                Text(controller.pinchRatio.map { String(format: "%.2f", $0) } ?? "—")
                    .font(.caption2.monospacedDigit())
            }
            GeometryReader { geo in
                let maxScale: Double = 1.0
                let w = geo.size.width
                let engageX = min(max(controller.settings.pinchEngageThreshold / maxScale, 0), 1) * w
                let releaseX = min(max(controller.settings.pinchReleaseThreshold / maxScale, 0), 1) * w
                let ratioX = min(max((controller.pinchRatio ?? 1.0) / maxScale, 0), 1) * w

                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule()
                        .fill(controller.state == .pinchClick ? .green : .orange)
                        .frame(width: ratioX)
                    Rectangle().fill(.green).frame(width: 2).offset(x: engageX)
                    Rectangle().fill(.red).frame(width: 2).offset(x: releaseX)
                }
            }
            .frame(height: 8)
        }
        .foregroundStyle(.white)
        .padding(8)
        .frame(width: 220)
        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
    }

    private var calibrationSidebar: some View {
        Form {
            Section("Active Zone") {
                sliderRow("Left margin", value: $controller.settings.activeMinX, range: 0.0...0.45)
                sliderRow("Right margin", value: $controller.settings.activeMaxX, range: 0.55...1.0)
                sliderRow("Top margin", value: $controller.settings.activeMinY, range: 0.0...0.45)
                sliderRow("Bottom margin", value: $controller.settings.activeMaxY, range: 0.55...1.0)
            }

            Section("Cursor") {
                Picker("Tracking anchor", selection: $controller.settings.trackingAnchor) {
                    ForEach(TrackingAnchor.allCases, id: \.self) { anchor in
                        Text(anchor.displayName).tag(anchor)
                    }
                }
                sliderRow("Smoothing", value: $controller.settings.smoothing, range: 0.05...0.90)
                sliderRow("Deadzone (pt)", value: $controller.settings.deadzonePoints, range: 0.0...12.0)
                sliderRow("Cursor speed", value: $controller.settings.cursorSpeed, range: 0.5...2.0)
            }

            Section("Pinch Click") {
                sliderRow("Engage threshold", value: $controller.settings.pinchEngageThreshold, range: 0.15...0.65)
                sliderRow("Release threshold", value: $controller.settings.pinchReleaseThreshold, range: 0.25...0.85)
                Stepper(
                    "Debounce: \(controller.settings.pinchDebounceFrames) frames",
                    value: $controller.settings.pinchDebounceFrames,
                    in: 1...6
                )
                Toggle("Hold pinch to drag", isOn: $controller.settings.dragEnabled)
                    .controlSize(.mini)
            }

            Section("Palm Scroll & Clutch") {
                sliderRow("Scroll speed", value: $controller.settings.scrollSpeed, range: 0.2...3.0)
                Toggle("Natural scrolling", isOn: $controller.settings.naturalScrolling)
                    .controlSize(.mini)
                Toggle("Horizontal scrolling", isOn: $controller.settings.horizontalScrollEnabled)
                    .controlSize(.mini)
                Toggle("Pause with closed fist", isOn: $controller.settings.fistPauseEnabled)
                    .controlSize(.mini)
            }
        }
        .formStyle(.grouped)
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: value, in: range)
        }
    }
}
