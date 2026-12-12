import AppKit
import Foundation

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: PanelController?
    func applicationDidFinishLaunching(_ notification:Notification){
        let testing=CommandLine.arguments.contains("--self-test")
        if testing && ProcessInfo.processInfo.environment["NOTCHTODO_DATA_DIR"]?.isEmpty != false{fputs("Self-test requires isolated NOTCHTODO_DATA_DIR\n",stderr);exit(2)}
        guard let c=PanelController(selfTesting:testing) else {fputs("No screen available\n",stderr);NSApp.terminate(nil);return}
        if CommandLine.arguments.contains("--expect-duplicate") && !c.workspace.duplicateInstance{c.close();fputs("Duplicate process was not refused\n",stderr);exit(1)}
        if CommandLine.arguments.contains("--expect-duplicate"){print(c.hasSystemHooksForTest ? "DUPLICATE_HOOKS_PRESENT":"DUPLICATE_NO_HOOKS");fflush(stdout)}
        if c.workspace.duplicateInstance{c.close();fputs("NotchTodo is already running\n",stderr);exit(2)}
        controller=c;c.show()
        if testing { DispatchQueue.main.asyncAfter(deadline:.now()+0.6){ NativeUITests.run(c) } }
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if controller?.workspace.flushPendingInput() == false{controller?.send(.click);return .terminateCancel};return .terminateNow
    }
    func applicationWillTerminate(_ notification:Notification){controller?.close()}
}
@main struct Launcher {
    @MainActor static func main(){let app=NSApplication.shared;app.setActivationPolicy(.accessory);let delegate=AppDelegate();app.delegate=delegate;withExtendedLifetime(delegate){app.run()}}
}
