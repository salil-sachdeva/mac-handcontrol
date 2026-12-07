import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var controller: HandNavController?

    func applicationWillTerminate(_ notification: Notification) {
        controller?.shutdown()
    }
}

@main
struct HandNavApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var controller = HandNavController()

    var body: some Scene {
        MenuBarExtra("HandNav", systemImage: controller.menuBarSymbolName) {
            MenuBarView(controller: controller)
                .onAppear {
                    appDelegate.controller = controller
                }
        }
        .menuBarExtraStyle(.window)

        Window("HandNav Preview & Calibration", id: "preview") {
            PreviewWindowView(controller: controller)
                .onAppear {
                    appDelegate.controller = controller
                }
        }
    }
}
