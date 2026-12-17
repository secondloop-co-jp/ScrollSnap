import Cocoa
import Carbon.HIToolbox
import SwiftUI
import ScreenCaptureKit

struct LaunchView:View {
    let app:AppDelegate
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack(spacing:12) {
                Image(nsImage:NSApplication.shared.applicationIconImage).resizable().frame(width:58,height:58)
                VStack(alignment:.leading,spacing:3) {
                    Text("ScrollSnap").font(.system(size:24,weight:.bold,design:.rounded))
                    Text("画面を撮影して、この Mac で編集").foregroundStyle(.secondary).font(.system(size:12))
                }
                Spacer()
                Button("終了") { NSApp.terminate(nil) }.buttonStyle(.link).foregroundStyle(.secondary)
            }
            Button { app.scroll() } label: {
                HStack(spacing:13) {
                    Image(systemName:"arrow.up.and.down.text.horizontal").font(.system(size:27))
                    VStack(alignment:.leading,spacing:6) {
                        Text("スクロール撮影").font(.system(size:17,weight:.bold))
                        Text("範囲を選び、上下にゆっくりスクロール").font(.system(size:12))
                    }
                    Spacer()
                    if app.hotKey != nil { Text("⌃⌥⌘S").font(.system(size:13,weight:.medium)).opacity(0.85) }
                }.padding(18).foregroundStyle(.white)
                    .background(LinearGradient(colors:[Color(red:0.02,green:0.40,blue:0.40),Color(red:0.04,green:0.29,blue:0.39)],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:15))
            }.buttonStyle(.plain)
            HStack(spacing:12) {
                Button { app.area() } label:{ Label("範囲撮影",systemImage:"viewfinder").frame(maxWidth:.infinity) }
                Button { app.screen() } label:{ Label("画面全体",systemImage:"display").frame(maxWidth:.infinity) }
            }.controlSize(.large)
            Divider()
            HStack {
                Button("サンプルで編集を試す") { app.sample() }.buttonStyle(.link)
                Spacer()
                Button("画面収録の設定") { app.access() }.buttonStyle(.link)
            }.font(.system(size:12))
            Text(CGPreflightScreenCaptureAccess() ? "ウインドウを閉じてもメニューバーから撮影できます。" : "撮影時に macOS の画面選択で今回だけ共有できます。")
                .font(.system(size:12)).foregroundStyle(.secondary)
        }.padding(25).frame(width:430)
    }
}

final class AppDelegate:NSObject,NSApplicationDelegate {
    var item:NSStatusItem!
    var hotKey:EventHotKeyRef?
    var home:NSWindow?
    var pickers = [NSPanel]()
    var strip:Strip?
    var overlay:CaptureOverlay?
    var recorder:Recorder?
    var editors = [Editor]()
    var previous:NSRunningApplication?
    var consent:DisplayConsent?
    var sessionFilter:SCContentFilter?
    let finishEntry = NSMenuItem(title:"撮影を完了",action:#selector(completeScroll),keyEquivalent:"")
    let cancelEntry = NSMenuItem(title:"撮影を中止",action:#selector(cancelScroll),keyEquivalent:"")
    var busy = false
    var starting = false
    var hasImage = false
    var wasHome = false

    func applicationDidFinishLaunching(_ notification:Notification) {
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName:"rectangle.dashed.badge.record",accessibilityDescription:"ScrollSnap")
            ?? NSImage(systemSymbolName:"viewfinder",accessibilityDescription:"ScrollSnap")
        item.button?.toolTip = "ScrollSnap"
        let menu = NSMenu()
        for (name,action) in [("スクロール撮影",#selector(scroll)),("範囲撮影",#selector(area)),("画面全体",#selector(screen)),
                              ("",#selector(scroll)),("ScrollSnap を開く",#selector(showHome)),("終了",#selector(quit))] {
            if name.isEmpty { menu.addItem(.separator()); continue }
            let entry = NSMenuItem(title:name,action:action,keyEquivalent:"")
            entry.target = self; menu.addItem(entry)
        }
        for entry in [cancelEntry,finishEntry] {
            entry.target = self; entry.isHidden = true
            menu.insertItem(entry,at:0)
        }
        item.menu = menu
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{ _,_,_ in
            DispatchQueue.main.async { (NSApp.delegate as? AppDelegate)?.shortcut() }
            return noErr
        },1,&spec,nil,nil)
        let result = RegisterEventHotKey(UInt32(kVK_ANSI_S),UInt32(controlKey|optionKey|cmdKey),
                            EventHotKeyID(signature:0x53534E50,id:1),GetApplicationEventTarget(),0,&hotKey)
        if result == noErr { menu.items[0].title += "    ⌃⌥⌘S" }
        else { hotKey = nil }
        rememberApp()
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(switched(_:)),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        showHome()
    }
    func rememberApp() {
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previous = front
        }
    }
    @objc func switched(_ note:Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        previous = app
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool) -> Bool {
        if !busy { showHome() }; return true
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func showHome() {
        guard !busy else { return }
        if home == nil {
            let content = NSHostingView(rootView:LaunchView(app:self))
            let w = NSWindow(contentRect:NSRect(origin:.zero,size:content.fittingSize),
                             styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
            w.isReleasedWhenClosed = false; let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
            w.title = "ScrollSnap  " + version
            w.contentView = content; w.center()
            home = w
        }
        NSApp.activate(ignoringOtherApps:true)
        home?.makeKeyAndOrderFront(nil)
    }
    @objc func scroll() { begin(.scroll) }
    @objc func area() { begin(.area) }
    @objc func screen() { begin(.screen) }
    @objc func completeScroll() { if hasImage { finish(false) } }
    @objc func cancelScroll() { if strip != nil { finish(true) } }
    func shortcut() {
        if strip != nil && hasImage { finish(false) }
        else if !pickers.isEmpty { clearPicker(); reset() }
        else if !busy { scroll() }
    }
    @objc func sample() {
        guard !busy else { return }
        home?.orderOut(nil)
        if let image = Demo.sample().image() { preview(image) }
    }
    @objc func access() {
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
    func message(_ title:String,_ detail:String,settings:Bool = false) {
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = detail
        alert.addButton(withTitle:settings ? "設定を開く" : "OK")
        if settings { alert.addButton(withTitle:"閉じる") }
        if alert.runModal() == .alertFirstButtonReturn && settings { access() }
    }
    func begin(_ mode:Mode) {
        guard !busy else { return }
        rememberApp()
        busy = true; wasHome = home?.isVisible == true
        home?.orderOut(nil)
        if CGPreflightScreenCaptureAccess() {
            selectRegion(mode,screens:NSScreen.screens)
            return
        }
        let session = DisplayConsent()
        consent = session
        NSApp.activate(ignoringOtherApps:true)
        session.present { [weak self, weak session] outcome in
            guard let self, let session, self.consent === session else { return }
            switch outcome {
            case .cancelled: self.reset()
            case let .failed(reason):
                self.reset()
                self.message("画面を選択できませんでした",reason,settings:true)
            case let .selected(filter):
                guard let display = DisplayConsent.screen(for:filter) else {
                    self.reset()
                    self.message("ディスプレイを確認できませんでした","もう一度、撮影する画面を選択してください。")
                    return
                }
                self.sessionFilter = filter
                self.selectRegion(mode,screens:[display])
            }
        }
    }
    func selectRegion(_ mode:Mode,screens:[NSScreen]) {
        let screen = screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? screens.first
        if mode == .screen,let screen {
            capture(Region(screen:screen,box:screen.frame),scrolling:false)
            return
        }
        NSApp.activate(ignoringOtherApps:true)
        for display in screens {
            let w = PickingPanel(contentRect:display.frame,styleMask:[.borderless],backing:.buffered,defer:false)
            w.isReleasedWhenClosed = false; w.backgroundColor = .clear; w.isOpaque = false
            w.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]; w.level = .screenSaver
            w.hidesOnDeactivate = false; w.hasShadow = false
            let picker = Picker(frame:NSRect(origin:.zero,size:display.frame.size))
            picker.scrolling = mode == .scroll
            picker.done = { [weak self] box in
                guard let self else { return }
                self.clearPicker()
                guard let box else { self.reset(); return }
                self.capture(Region(screen:display,box:box),scrolling:mode == .scroll)
            }
            w.contentView = picker; w.setFrame(display.frame,display:true)
            pickers.append(w); w.orderFrontRegardless(); w.makeFirstResponder(picker)
            if display == screen { w.makeKey() }
        }
        if pickers.isEmpty { reset(); message("画面が見つかりません","ディスプレイの接続を確認してください。") }
    }
    func clearPicker() {
        for w in pickers { w.orderOut(nil); w.close() }
        pickers.removeAll()
    }
    func dismissControls() {
        finishEntry.isHidden = true; cancelEntry.isHidden = true
        item.button?.title = ""; item.length = NSStatusItem.squareLength
        strip?.orderOut(nil); strip = nil
        overlay?.orderOut(nil); overlay = nil
    }
    func reset() {
        consent?.end(); consent = nil; sessionFilter = nil
        busy = false; starting = false; hasImage = false
        dismissControls(); recorder = nil
        if wasHome { showHome() }
    }
    func capture(_ region:Region,scrolling:Bool) {
        if NSApp.isActive { previous?.activate(options:[]) }
        let r = Recorder(); recorder = r
        starting = true
        if scrolling {
            let shade = CaptureOverlay(region)
            overlay = shade
            shade.orderFrontRegardless()
            let hud = Strip(region); strip = hud
            hud.finish = { [weak self] in self?.finish(false) }
            hud.cancel = { [weak self] in self?.finish(true) }
            // The picker filter belongs to the OS. Do not modify it to hide
            // controls. Keep controls outside the selection or in the menu.
            cancelEntry.isHidden = false
            if sessionFilter != nil && hud.frame.insetBy(dx:-12,dy:-12).intersects(region.box) {
                item.length = NSStatusItem.variableLength
                item.button?.title = " 準備中"
            } else {
                if sessionFilter != nil { hud.isMovableByWindowBackground = false; hud.hasShadow = false }
                hud.orderFrontRegardless()
            }
        }
        r.update = { [weak self] progress,height,count in
            guard let self else { return }
            self.starting = false; self.hasImage = count > 0
            self.strip?.show(progress,height,count)
            self.finishEntry.isHidden = !self.hasImage
            if self.strip?.isVisible == false {
                self.item.button?.title = progress == .missing ? " 少し戻す" : " \(height) px"
            }
            if progress == .full {
                self.finish(false,reason:"画像サイズの上限に達したため、ここまでの撮影を終了しました。")
            }
        }
        r.failure = { [weak self] error in self?.finish(false,reason:error) }
        Task { @MainActor [weak self,weak r] in
            try? await Task.sleep(nanoseconds:220_000_000)
            guard let self, let r, self.recorder === r else { return }
            await r.start(region,scrolling:scrolling,authorizedFilter:self.sessionFilter) { [weak self] image in
                self?.wasHome = false; self?.reset(); self?.preview(image)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+12) { [weak self,weak r] in
            guard let self,let r,self.recorder === r,self.starting else { return }
            self.finish(false,reason:"映像を受け取れません。画面収録の許可を確認し、アプリを再起動してください。")
        }
    }
    func finish(_ cancel:Bool,reason:String? = nil) {
        guard let r = recorder else { return }
        dismissControls(); recorder = nil
        r.stop { [weak self] img in
            guard let self else { return }
            if !cancel, img != nil { self.wasHome = false }
            self.reset()
            if !cancel,let img { self.preview(img) }
            if let reason { self.message(img == nil ? "撮影できませんでした" : "撮影を終了しました",reason) }
        }
    }
    func preview(_ image:CGImage) {
        let editor = Editor(image:image)
        editor.onClose = { [weak self,weak editor] in self?.editors.removeAll { $0 === editor } }
        editors.append(editor); NSApp.activate(ignoringOtherApps:true)
        editor.showWindow(nil); editor.window?.makeKeyAndOrderFront(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()

