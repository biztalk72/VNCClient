import Cocoa

@main
class AppDelegate: NSObject, NSApplicationDelegate {
    var connectWindow: ConnectWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        showConnectDialog()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    @objc func showConnectDialog() {
        if connectWindow == nil {
            connectWindow = ConnectWindowController()
        }
        connectWindow?.showWindow(nil)
        connectWindow?.window?.makeKeyAndOrderFront(nil)
    }
}
