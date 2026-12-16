import AppKit
import SwiftUI
import Carbon

final class GlassPanel: NSPanel {
    var acceptsKey = false
    var cancelReorder:(()->Void)?
    override func resignKey() { cancelReorder?();super.resignKey() }
    var dragEvent: ((NSEvent)->Bool)?
    var pointerEvent: ((NSEvent)->Void)?
    override var canBecomeKey: Bool { acceptsKey }
    override var canBecomeMain: Bool { false }
    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown,.leftMouseDragged,.leftMouseUp].contains(event.type),
           dragEvent?(event) == true { return }
        if [.mouseMoved,.mouseEntered,.mouseExited].contains(event.type) {pointerEvent?(event)}
        super.sendEvent(event)
    }
}

@MainActor final class PanelController: NSObject {
    let model=PanelModel()
    let workspace: WorkspaceModel
    let panel: GlassPanel
    let utilities:UtilityModel
    private(set) var machine=PanelMachine()
    private let bridge=TaskBridge()
    private var pollTimer: Timer?
    private var leaveWork: DispatchWorkItem?
    private var monitors: [Any]=[]
    private var ideaKey: EventHotKeyRef?
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private var statusItem: NSStatusItem?
    private var screenObserver: NSObjectProtocol?
    private(set) var screen: NSScreen
    var screenProvider:()->[NSScreen] = {NSScreen.screens}
    let selfTesting: Bool
    private var dwell = DisplayDwell()
    private var drag: PanelDrag?
    private(set) var pinnedID: UUID?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var wasHovering = false
    private var lastHour = -1
    private var lastDay = ""
    private var timeRefresh = Date.distantPast

    init?(selfTesting: Bool) {
        guard let first=NSScreen.screens.first(where:{$0.notchMetrics.hasPhysicalNotch}) ?? NSScreen.screens.first else{return nil}
        self.screen=first;self.selfTesting=selfTesting
        workspace=WorkspaceModel(directory:WorkspaceModel.defaultDirectory)
        let separate=selfTesting || ProcessInfo.processInfo.environment["NOTCHTODO_DATA_DIR"] != nil
        utilities=UtilityModel(directory:workspace.directory,isolated:separate,readOnly:workspace.readOnly)
        panel=GlassPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        super.init()
        if workspace.duplicateInstance{return}
        workspace.updates.start(isolated:separate || workspace.readOnly)
        pinnedID = DisplayPin(directory:workspace.directory).load()
        if let preferred = pinnedScreen(in:screenProvider()) { screen = preferred }
        workspace.commitActiveInput = { [weak panel] in
            if let editor=panel?.firstResponder as? NSTextView,editor.hasMarkedText(){editor.unmarkText()}
        }
        model.testMode=selfTesting
        model.send = { [weak self] in self?.send($0) }
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=true
        panel.level = .statusBar;panel.collectionBehavior=[.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        panel.hidesOnDeactivate=false;panel.isMovable=false;panel.acceptsMouseMovedEvents=true
        panel.appearance=NSAppearance(named:.aqua)
        panel.contentView=NSHostingView(rootView:PanelView(model:model,workspace:workspace,utilities:utilities))
        panel.cancelReorder = { [weak self] in self?.model.reorder.cancel() }
        panel.dragEvent = { [weak self] event in
            guard let self else { return false }
            if self.machine.state == .expanded,
               self.model.reorder.handle(event,panel:self.model,workspace:self.workspace,height:self.panel.frame.height) { return true }
            return self.handleDrag(event)
        }
        panel.pointerEvent={ [weak self] event in
            guard let self,self.drag == nil else{return}
            self.setHover(event.type != .mouseExited && self.interactive(self.panel.convertPoint(toScreen:event.locationInWindow)))
        }
        monitors.append(NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.keyDown]) { [weak self] event in
            guard let self,!self.workspace.choosingImage else{return event}
            if event.type == .keyDown && event.keyCode == 3 &&
                event.modifierFlags.intersection([.command,.option,.shift,.control]) == .command &&
                self.machine.state == .expanded && self.panel.isKeyWindow {
                self.workspace.beginSearch()
                if self.workspace.searching{return nil}
            }
            if event.type == .keyDown && event.keyCode == 53 && self.model.reorder.active {
                self.model.reorder.cancel()
                return nil
            }
            if event.type == .keyDown && event.keyCode == 53 && self.drag != nil {
                self.cancelDrag()
                return nil
            }
            if event.type == .keyDown && event.keyCode == 53 && self.machine.state != .compact {
                if let client=self.panel.firstResponder as? NSTextInputClient,client.hasMarkedText(){return event}
                if self.workspace.searching{self.workspace.searching=false;return nil}
                self.send(.dismiss);return nil
            }
            if event.type != .keyDown && event.window !== self.panel && self.machine.state == .expanded {self.send(.dismiss)}
            return event
        }!)
        // A click in another app must not dismiss a scripted test midway through a gesture.
        if !selfTesting || CommandLine.arguments.contains("--order-preview"),
           let global=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown],handler:{[weak self] _ in
            Task { @MainActor in if self?.machine.state == .expanded {self?.send(.dismiss)} }
        }) {monitors.append(global)}
        screenObserver=NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main){[weak self] _ in
            Task { @MainActor in self?.updateScreen() }
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            let observer = NSWorkspace.shared.notificationCenter.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in
                    self?.updateScreen()
                    if name == NSWorkspace.didWakeNotification {self?.workspace.refreshDailyWork()}
                }
            }
            workspaceObservers.append(observer)
        }
        createMenu();registerHotKey();refresh()
        if !selfTesting {workspace.refreshDailyWork();lastDay=DayKey.key(workspace.now(),timeZone:workspace.timeZone)}
        if !selfTesting {
            pollTimer=Timer.scheduledTimer(withTimeInterval:1.0/12.0,repeats:true){[weak self] _ in
                Task { @MainActor in self?.pollPointer() }
            }
            RunLoop.main.add(pollTimer!,forMode:.common)
        }
    }
    func show(){panel.orderFrontRegardless()}
    func send(_ event:PanelEvent){
        guard !workspace.choosingImage else{return}
        if event != .hoverLeft {leaveWork?.cancel();leaveWork=nil}
        let previous=machine.state
        if (event == .dismiss || event == .toggle && previous == .expanded),!workspace.flushPendingInput(){return}
        if event == .click && previous != .expanded{workspace.selectSection(.tasks);if workspace.data.edit==nil && !workspace.data.draft.open {workspace.selectRange(.today)}}
        machine.send(event)
        guard previous != machine.state else{return}
        if machine.state != .expanded {workspace.page=nil;model.reorder.cancel();workspace.searching=false}
        dwell = DisplayDwell()
        if machine.state == .compact, pinnedID != nil, let target = pinnedScreen(in:screenProvider()),
           target.stableDisplayID != screen.stableDisplayID {
            relocate(target)
        } else { refresh() }
        if machine.state == .expanded {NSApp.activate();panel.makeKeyAndOrderFront(nil)}
        else {panel.resignKey()}
    }
    func setHover(_ inside:Bool){
        // A direct mouse event can enter and leave between two timer ticks.
        wasHovering=inside
        if inside {leaveWork?.cancel();leaveWork=nil;send(.hoverEntered)}
        else if machine.state == .preview,leaveWork == nil {
            let work=DispatchWorkItem{[weak self] in self?.leaveWork=nil;self?.send(.hoverLeft)}
            leaveWork=work;DispatchQueue.main.asyncAfter(deadline:.now()+0.35,execute:work)
        }
    }
    func pollPointer(at supplied:NSPoint?=nil, now tick:TimeInterval = ProcessInfo.processInfo.systemUptime){
        if !selfTesting {bridge.poll(workspace,panel:panel);utilities.tick()}
        if Date() >= timeRefresh {
            let now=Date()
            let day=DayKey.key(now,timeZone:.autoupdatingCurrent)
            let hour=Calendar.autoupdatingCurrent.component(.hour,from:now)
            if day != lastDay || hour != lastHour {
                if !selfTesting && day != lastDay {workspace.refreshDailyWork()}
                lastDay=day
                lastHour=hour
                workspace.objectWillChange.send()
            }
            if machine.state == .preview && panel.frame != currentFrame { refresh() }
            timeRefresh=now.addingTimeInterval(2)
        }
        let point=supplied ?? NSEvent.mouseLocation
        guard drag == nil, !model.reorder.active else { return }
        follow(point, now:tick)
        let inside=interactive(point)
        panel.ignoresMouseEvents = !inside
        if inside != wasHovering {setHover(inside)}
    }
    func interactive(_ location:NSPoint)->Bool {
        guard DisplayDwell.onScreen(location,in:panel.frame) else {return false}
        let point=NSPoint(x:location.x,y:min(location.y,panel.frame.maxY-0.25))
        if screen.notchMetrics.hasPhysicalNotch && screen.notchMetrics.frameInScreen.contains(point){return false}
        let p=NSPoint(x:point.x-panel.frame.minX,y:point.y-panel.frame.minY)
        if !screen.notchMetrics.hasPhysicalNotch {
            let r: CGFloat = machine.state == .compact ? panel.frame.height / 2 : 24
            return NSBezierPath(roundedRect: CGRect(origin:.zero,size:panel.frame.size),xRadius:r,yRadius:r).contains(p)
        }
        return NSBezierPath(roundedRect:panel.contentView?.bounds ?? .zero,xRadius:20,yRadius:20).contains(p) || p.y > panel.frame.height-16
    }
    private var currentFrame: CGRect {
        PanelGeometry.frame(state:machine.state,screen:screen.frame,notch:screen.notchMetrics.frameInScreen,
                            previewCount:machine.state == .preview ? workspace.previewItems.count : 0)
    }
    func refresh(){
        model.state=machine.state;model.notchWidth=screen.notchMetrics.frameInScreen.width
        panel.acceptsKey=machine.state == .expanded
        let f=currentFrame
        panel.setFrame(f,display:true)
        panel.contentView?.layoutSubtreeIfNeeded()
    }
    // Only a compact surface can follow the mouse. Display loss is handled separately.
    private var protectedInput: Bool {
        workspace.dirty || workspace.choosingImage ||
            (panel.firstResponder as? NSTextInputClient)?.hasMarkedText() == true
    }

    private var canMove: Bool {
        machine.state != .expanded && !protectedInput && drag == nil
    }

    private func pinnedScreen(in screens: [NSScreen]) -> NSScreen? {
        guard let pin = pinnedID else { return nil }
        let matches = screens.filter { $0.displayUUID == pin }
        return matches.count == 1 ? matches.first : nil
    }

    private func relocate(_ target: NSScreen) {
        dwell = DisplayDwell()
        leaveWork?.cancel()
        leaveWork = nil
        wasHovering = false
        if machine.state == .preview { machine.send(.hoverLeft) }
        screen = target
        refresh()
        panel.ignoresMouseEvents = !interactive(NSEvent.mouseLocation)
    }

    private func follow(_ point: CGPoint, now: TimeInterval) {
        guard pinnedID == nil, canMove, machine.state == .compact,
              NSEvent.pressedMouseButtons == 0 else { dwell = DisplayDwell(); return }
        let candidate = screenProvider().first {
            $0.stableDisplayID != screen.stableDisplayID && DisplayDwell.contains(point, in:$0.frame)
        }
        if dwell.sample(candidate?.stableDisplayID, now:now) != nil, let candidate {
            relocate(candidate)
        }
    }

    func updateScreen() {
        dwell = DisplayDwell()
        drag = nil
        let screens = screenProvider()
        let current = screens.first { $0.stableDisplayID == screen.stableDisplayID }
        let preferred = canMove ? pinnedScreen(in:screens) : nil
        if let target = preferred ?? current ?? screens.first(where: { $0.notchMetrics.hasPhysicalNotch }) ?? screens.first {
            relocate(target)
        }
        createMenu()
    }

    func toggleFromKey(at point: CGPoint) {
        guard drag == nil, !workspace.choosingImage,
              (panel.firstResponder as? NSTextInputClient)?.hasMarkedText() != true else { return }
        if canMove, pinnedID == nil, let target = screenProvider().first(where: { DisplayDwell.onScreen(point,in:$0.frame) }) {
            relocate(target)
        }
        send(machine.state == .expanded ? .toggle:.click)
    }

    private func cancelDrag() {
        guard drag != nil else { return }
        drag = nil
        relocate(screen)
    }

    private func handleDrag(_ event: NSEvent) -> Bool {
        let point = panel.convertPoint(toScreen:event.locationInWindow)
        switch event.type {
        case .leftMouseDown:
            guard canMove, pinnedID == nil, interactive(point), point.y >= panel.frame.maxY-32 else { return false }
            leaveWork?.cancel()
            leaveWork = nil
            dwell = DisplayDwell()
            drag = PanelDrag(start:point)
            return true
        case .leftMouseDragged, .leftMouseUp:
            guard var gesture = drag else { return false }
            if !gesture.dragging && PanelDrag.moved(from:gesture.start,to:point) {
                gesture.dragging = true
                machine.send(.hoverLeft)
                refresh()
            }
            drag = gesture
            if event.type == .leftMouseUp {
                drag = nil
                if gesture.dragging {
                    let target = screenProvider().first { DisplayDwell.onScreen(point,in:$0.frame) }
                    relocate(target ?? screen)
                } else if interactive(point) {
                    send(.click)
                }
            } else if gesture.dragging {
                panel.setFrameOrigin(NSPoint(x:point.x-panel.frame.width/2,y:point.y-panel.frame.height/2))
            }
            return true
        default: return false
        }
    }

    @objc func toggle(){if drag == nil { send(.toggle) }}
    @objc func quit(){NSApp.terminate(nil)}

    @discardableResult private func persistPin(_ target: NSScreen?) -> Bool {
        let id = target?.displayUUID
        guard !workspace.readOnly, target == nil || (id != nil && screenProvider().filter({ $0.displayUUID == id }).count == 1) else {
            model.notice = "无法保存显示器设置，请检查本机存储和显示器连接"
            return false
        }
        do {
            try DisplayPin(directory:workspace.directory).save(id)
            pinnedID = id
            dwell = DisplayDwell()
            return true
        } catch {
            model.notice = "显示器设置保存失败，已保留原选择"
            return false
        }
    }

    @objc func togglePin() {
        guard canMove, persistPin(pinnedID == nil ? screen : nil) else { return }
        createMenu()
    }

    @objc func chooseScreen(_ sender:NSMenuItem) {
        guard canMove, let id = sender.representedObject as? UInt32,
              let target = screenProvider().first(where: { $0.stableDisplayID == id }),
              pinnedID == nil || persistPin(target) else { return }
        relocate(target)
        createMenu()
    }
    func createMenu(){
        let item=statusItem ?? NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.image=NSImage(systemSymbolName:"checklist",accessibilityDescription:"LiteIsland")
        let menu=NSMenu();let open=NSMenuItem(title:"打开 / 收起面板  ⌃⌥ Space",action:#selector(toggle),keyEquivalent:"");open.target=self;menu.addItem(open)
        for s in screenProvider(){let mi=NSMenuItem(title:"显示在："+s.localizedName,action:#selector(chooseScreen(_:)),keyEquivalent:"");mi.target=self;mi.representedObject=s.stableDisplayID;menu.addItem(mi)}
        let pin=NSMenuItem(title:"固定在当前显示器",action:#selector(togglePin),keyEquivalent:"")
        pin.target=self
        pin.state = pinnedID == nil ? .off : .on
        menu.addItem(pin)
        menu.addItem(.separator());let quit=NSMenuItem(title:"退出 LiteIsland",action:#selector(quit),keyEquivalent:"q");quit.target=self;menu.addItem(quit);item.menu=menu;statusItem=item
    }
    func screenMenuItemForTest(_ index:Int)->NSMenuItem?{let items=statusItem?.menu?.items.filter{$0.title.hasPrefix("显示在：")} ?? [];return items.indices.contains(index) ? items[index]:nil}
    func screenMenuTitlesForTest()->[String]{statusItem?.menu?.items.filter{$0.title.hasPrefix("显示在：")}.map{$0.title} ?? []}
    var hasSystemHooksForTest:Bool{statusItem != nil || hotKey != nil || hotKeyHandler != nil || pollTimer != nil || !monitors.isEmpty}
    func performMenuQuitForTest(){if let menu=statusItem?.menu{menu.performActionForItem(at:menu.numberOfItems-1)}}
    func performMenuOpenForTest(){statusItem?.menu?.performActionForItem(at:0)}
    func performMenuScreenForTest(_ index:Int){statusItem?.menu?.performActionForItem(at:index+1)}
    func openIdeas() {
        guard !protectedInput, drag == nil else {return}
        if machine.state != .expanded {toggleFromKey(at:NSEvent.mouseLocation)}
        workspace.openPage(.ideas)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }
    func registerHotKey(){
        if Bundle.main.bundleIdentifier=="local.liteisland.GrowthAcceptance" {return}
        var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let handlerStatus=InstallEventHandler(GetApplicationEventTarget(),{_,event,ref in
            guard let ref else{return OSStatus(eventNotHandledErr)}
            let owner=Unmanaged<PanelController>.fromOpaque(ref).takeUnretainedValue()
            var key = EventHotKeyID()
            if let event {
                _ = GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&key)
            }
            let idea = key.id == 8
            MainActor.assumeIsolated {
                if idea {owner.openIdeas()} else {owner.toggleFromKey(at:NSEvent.mouseLocation)}
            }
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&hotKeyHandler)
        let ideaStatus=RegisterEventHotKey(UInt32(kVK_ANSI_I),UInt32(controlKey|optionKey),EventHotKeyID(signature:0x4E543030,id:8),GetApplicationEventTarget(),0,&ideaKey)
        if ideaStatus != noErr {model.notice="⌃⌥I 已被占用，请点击灵感"}
        if Bundle.main.bundleIdentifier=="local.liteisland.P28Preview" && !selfTesting {return}
        let keyStatus=RegisterEventHotKey(UInt32(kVK_Space),UInt32(controlKey|optionKey),EventHotKeyID(signature:0x4E543030,id:7),GetApplicationEventTarget(),0,&hotKey)
        if handlerStatus != noErr || keyStatus != noErr {model.notice="快捷键注册失败（\(handlerStatus)/\(keyStatus)），可用菜单栏打开"}
    }
    func dispatchNativeHotKeyForTest()->OSStatus {
        var event: EventRef?
        let result=CreateEvent(nil,OSType(kEventClassKeyboard),UInt32(kEventHotKeyPressed),0,0,&event)
        guard result == noErr,let event else{return result}
        defer{ReleaseEvent(event)}
        return SendEventToEventTarget(event,GetApplicationEventTarget())
    }
    func close(){
        utilities.close()
        pollTimer?.invalidate();pollTimer=nil;leaveWork?.cancel();leaveWork=nil
        monitors.forEach{NSEvent.removeMonitor($0)};monitors=[]
        if let screenObserver{NotificationCenter.default.removeObserver(screenObserver)}
        screenObserver=nil
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        model.reorder.cancel();panel.cancelReorder=nil
        panel.dragEvent=nil
        if let ideaKey {UnregisterEventHotKey(ideaKey)};ideaKey=nil
        if let hotKey{UnregisterEventHotKey(hotKey)};hotKey=nil
        if let hotKeyHandler{RemoveEventHandler(hotKeyHandler)};hotKeyHandler=nil
        if let statusItem{NSStatusBar.system.removeStatusItem(statusItem)};statusItem=nil
        _ = workspace.flushPendingInput();workspace.close()
        panel.orderOut(nil)
    }
}
