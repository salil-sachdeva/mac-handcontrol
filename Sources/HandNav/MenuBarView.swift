import HandNavCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var controller: HandNavController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection

            if !controller.permissions.allGranted {
                permissionsSection
            }

            if let error = controller.cameraError {
                Label(error, systemImage: "video.slash")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            pauseButton

            if !controller.isHotKeyRegistered {
                Label("Shortcut ⌥⌘P is in use by another app.", systemImage: "keyboard.badge.exclamationmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Divider()

            quickControlsSection

            Divider()

            devicePickersSection

            Divider()

            footerSection
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            controller.permissions.refresh()
            controller.refreshCameras()
            controller.refreshDisplays()
        }
    }

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("HandNav")
                    .font(.headline)
                HStack(spacing: 8) {
                    Circle()
                        .fill(stateColor)
                        .frame(width: 8, height: 8)
                    Text(controller.state.displayName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if controller.fps > 0 {
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(Int(controller.fps.rounded())) fps")
                        .font(.caption.monospacedDigit())
                    Text("\(Int(controller.latencyMs.rounded())) ms")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if controller.permissions.cameraStatus != .authorized {
                HStack {
                    Label("Camera access needed", systemImage: "camera")
                        .font(.caption)
                    Spacer()
                    if controller.permissions.cameraStatus == .notDetermined {
                        Button("Grant") {
                            Task { await controller.requestCameraAndStart() }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    } else {
                        Button("Settings") {
                            controller.permissions.openCameraSettings()
                        }
                        .controlSize(.small)
                    }
                }
            }

            if !controller.permissions.isAccessibilityTrusted {
                HStack {
                    Label("Accessibility needed", systemImage: "hand.point.up")
                        .font(.caption)
                    Spacer()
                    Button("Grant") {
                        controller.permissions.requestAccessibilityAccess()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    Button("Settings") {
                        controller.permissions.openAccessibilitySettings()
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var pauseButton: some View {
        Button {
            controller.togglePause()
        } label: {
            HStack {
                Image(systemName: controller.state == .paused ? "play.fill" : "pause.fill")
                Text(controller.state == .paused ? "Resume Control" : "Pause Control")
                    .fontWeight(.medium)
                Spacer()
                Text("⌥⌘P")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .tint(controller.state == .paused ? .accentColor : .orange)
        .disabled(controller.permissions.cameraStatus != .authorized)
    }

    private var quickControlsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Cursor speed")
                        .font(.caption)
                    Spacer()
                    Text(String(format: "%.2fx", controller.settings.cursorSpeed))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $controller.settings.cursorSpeed, in: 0.5...2.0)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Scroll speed")
                        .font(.caption)
                    Spacer()
                    Text(String(format: "%.2fx", controller.settings.scrollSpeed))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $controller.settings.scrollSpeed, in: 0.2...3.0)
            }

            Picker("Tracking anchor", selection: $controller.settings.trackingAnchor) {
                ForEach(TrackingAnchor.allCases, id: \.self) { anchor in
                    Text(anchor.displayName).tag(anchor)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            Toggle("Natural scrolling", isOn: $controller.settings.naturalScrolling)
                .font(.caption)
                .controlSize(.mini)
            Toggle("Pause with closed fist", isOn: $controller.settings.fistPauseEnabled)
                .font(.caption)
                .controlSize(.mini)
        }
    }

    private var devicePickersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Camera", selection: $controller.settings.selectedCameraID) {
                Text("Default Camera").tag(String?.none)
                ForEach(controller.cameras) { camera in
                    Text(camera.name).tag(String?.some(camera.id))
                }
            }
            .font(.caption)

            Picker("Display", selection: $controller.settings.selectedDisplayID) {
                Text("Primary Display").tag(UInt32?.none)
                ForEach(controller.displays) { display in
                    Text(display.name).tag(UInt32?.some(display.id))
                }
            }
            .font(.caption)
        }
    }

    private var footerSection: some View {
        HStack {
            Button("Preview & Calibration…") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "preview")
            }
            Spacer()
            Button("Quit") {
                controller.shutdown()
                NSApplication.shared.terminate(nil)
            }
        }
    }

    private var stateColor: Color {
        switch controller.state {
        case .paused: return .gray
        case .idleNoHand: return .yellow
        case .cursor: return .green
        case .pinchClick: return .blue
        case .scroll: return .purple
        }
    }
}
