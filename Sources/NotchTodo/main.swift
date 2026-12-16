import AppKit
import Foundation

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: PanelController?
    #if DIARY_PREVIEW
    var preview:DiaryPreview?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {preview != nil}
    #endif
    func applicationDidFinishLaunching(_ notification:Notification){
        let testing=CommandLine.arguments.contains("--self-test")
        #if DIARY_PREVIEW
        if !testing {
            NSApp.setActivationPolicy(.regular)
            preview=DiaryPreview()
            return
        }
        #endif
        if testing {
            let dir=WorkspaceModel.defaultDirectory.resolvingSymlinksInPath().standardizedFileURL
            let roots=[FileManager.default.temporaryDirectory,URL(fileURLWithPath:"/tmp")]
            let isolated=roots.contains { root in
                dir.path.hasPrefix(root.resolvingSymlinksInPath().standardizedFileURL.path+"/")
            }
            guard isolated,dir.pathComponents.contains(where:{$0.hasPrefix("007-native-data-") || $0.hasPrefix("test-ai-")}) else {
                fputs("Self-test requires an isolated temporary workspace\n",stderr);exit(2)
            }
        }
        guard let c=PanelController(selfTesting:testing) else {fputs("No screen available\n",stderr);NSApp.terminate(nil);return}
        if CommandLine.arguments.contains("--expect-duplicate") && !c.workspace.duplicateInstance{c.close();fputs("Duplicate process was not refused\n",stderr);exit(1)}
        if CommandLine.arguments.contains("--expect-duplicate"){print(c.hasSystemHooksForTest ? "DUPLICATE_HOOKS_PRESENT":"DUPLICATE_NO_HOOKS");fflush(stdout)}
        if c.workspace.duplicateInstance{c.close();fputs("NotchTodo is already running\n",stderr);exit(2)}
        controller=c;c.show()
        if testing { DispatchQueue.main.asyncAfter(deadline:.now()+0.6){ NativeUITests.run(c) } }
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        #if DIARY_PREVIEW
        if preview?.w.flushPendingInput()==false {return .terminateCancel}
        #endif
        if controller?.workspace.flushPendingInput() == false{controller?.send(.click);return .terminateCancel};return .terminateNow
    }
    func applicationWillTerminate(_ notification:Notification){
        controller?.close()
        #if DIARY_PREVIEW
        preview?.w.close()
        #endif
    }
}
@main struct Launcher {
    @MainActor static func main(){let app=NSApplication.shared;app.setActivationPolicy(.accessory);let delegate=AppDelegate();app.delegate=delegate;withExtendedLifetime(delegate){app.run()}}
}
