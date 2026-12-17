import Cocoa
import ScreenCaptureKit
import CoreMedia

enum Mode { case scroll, area, screen }
struct Region {
    let screen: NSScreen, box: CGRect // global AppKit coordinates
    var displayID: CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    var source: CGRect {
        CGRect(x:box.minX-screen.frame.minX,y:screen.frame.maxY-box.maxY,width:box.width,height:box.height)
    }
}

final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
    let engine = Stitcher()
    let queue = DispatchQueue(label:"ScrollSnap.capture",qos:.userInitiated)
    var stream: SCStream?
    var update: ((Progress,Int,Int)->Void)?
    var failure: ((String)->Void)?
    private var closed = false
    private var stopped = false
    @MainActor func start(_ region:Region, scrolling:Bool, authorizedFilter:SCContentFilter?, snapshot:@escaping (CGImage)->Void) async {
        do {
            let filter: SCContentFilter
            if let authorizedFilter {
                filter = authorizedFilter
            } else {
                let list = try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
                guard !closed else { return }
                guard let display = list.displays.first(where: { $0.displayID == region.displayID }) else {
                    failure?("選んだディスプレイが見つかりません。"); return
                }
                // Area and full-screen shots normally have no visible ScrollSnap
                // windows. An empty exclusion list is valid in that case.
                let pid = ProcessInfo.processInfo.processIdentifier
                let own = list.applications.filter { $0.processID == pid }
                if !own.isEmpty {
                    filter = SCContentFilter(display:display,excludingApplications:own,exceptingWindows:[])
                } else {
                    let localIDs = Set(NSApp.windows.filter { $0.isVisible }.compactMap { CGWindowID(exactly:$0.windowNumber) })
                    let excluded = list.windows.filter { window in
                        window.owningApplication?.processID == pid || localIDs.contains(window.windowID)
                    }
                    filter = SCContentFilter(display:display,excludingWindows:excluded)
                }
            }
            let cfg = SCStreamConfiguration()
            cfg.sourceRect = region.source
            let scale = region.screen.backingScaleFactor
            cfg.width = Int(region.box.width*scale)
            cfg.height = Int(region.box.height*scale)
            cfg.showsCursor = false
            cfg.capturesAudio = false
            cfg.pixelFormat = kCVPixelFormatType_32BGRA
            cfg.colorSpaceName = CGColorSpace.sRGB
            cfg.minimumFrameInterval = CMTime(value:1,timescale:15)
            cfg.queueDepth = 4
            if !scrolling {
                let image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:cfg)
                if !closed { snapshot(image) }
                return
            }
            let input = SCStream(filter:filter,configuration:cfg,delegate:self)
            stream = input
            try input.addStreamOutput(self,type:.screen,sampleHandlerQueue:queue)
            try await input.startCapture()
            if closed { try? await input.stopCapture() }
        } catch { if !closed { failure?(error.localizedDescription) } }
    }
    func stream(_ stream:SCStream,didStopWithError error:Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed else { return }
            self.failure?(error.localizedDescription)
        }
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer sampleBuffer:CMSampleBuffer,of type:SCStreamOutputType) {
        guard !stopped, type == .screen, sampleBuffer.isValid,
              let entries = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]],
              let status = entries.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let buffer = sampleBuffer.imageBuffer, let frame = Frame(buffer:buffer) else { return }
        let change = engine.push(frame)
        let height = engine.height, count = engine.count
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed else { return }
            self.update?(change,height,count)
        }
    }
    func stop(_ done:@escaping (CGImage?)->Void) {
        guard !closed else { return }
        closed = true
        stream?.stopCapture { _ in }
        stream = nil
        queue.async {
            self.stopped = true
            let result = self.engine.result()?.image()
            DispatchQueue.main.async { done(result) }
        }
    }
}

func label(_ title:String,_ size:CGFloat,_ weight:NSFont.Weight = .regular) -> NSTextField {
    let t = NSTextField(labelWithString:title)
    t.font = .systemFont(ofSize:size,weight:weight)
    t.lineBreakMode = .byTruncatingTail
    return t
}
func button(_ title:String,_ icon:String,_ target:AnyObject,_ action:Selector) -> NSButton {
    let b = NSButton(title:title,target:target,action:action)
    b.bezelStyle = .rounded
    if !icon.isEmpty {
        b.image = NSImage(systemSymbolName:icon,accessibilityDescription:nil)
        b.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
    }
    return b
}
func place(_ parent:NSView,_ child:NSView,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) {
    child.frame = NSRect(x:x,y:y,width:w,height:h)
    parent.addSubview(child)
}
func dragRect(_ start:CGPoint,_ end:CGPoint) -> CGRect {
    CGRect(x:min(start.x,end.x),y:min(start.y,end.y),width:abs(start.x-end.x),height:abs(start.y-end.y))
}

final class PickingPanel:NSPanel {
    override var canBecomeKey:Bool { true }
}
final class Picker:NSView {
    var start:CGPoint?
    var box = CGRect.zero
    var done:((CGRect?)->Void)?
    var scrolling = false
    override var acceptsFirstResponder:Bool { true }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.crosshair) }
    override func mouseDown(with event:NSEvent) {
        start = convert(event.locationInWindow,from:nil)
        box = .zero
        needsDisplay = true
    }
    override func mouseDragged(with event:NSEvent) {
        guard let start else { return }
        box = dragRect(start,convert(event.locationInWindow,from:nil)).integral.intersection(bounds)
        needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        mouseDragged(with:event)
        guard box.width >= 32,box.height >= (scrolling ? 100 : 32) else {
            NSSound.beep(); start = nil; box = .zero; needsDisplay = true; return
        }
        done?(window?.convertToScreen(box))
    }
    override func rightMouseDown(with event:NSEvent) { done?(nil) }
    override func keyDown(with event:NSEvent) {
        if event.keyCode == 53 { done?(nil) }
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.clear.setFill()
        bounds.fill(using:.copy)
        let shade = NSBezierPath(rect:bounds)
        if !box.isEmpty { shade.append(NSBezierPath(rect:box)) }
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.39).setFill()
        shade.fill()
        if !box.isEmpty {
            NSColor.systemMint.setStroke()
            let border = NSBezierPath(rect:box); border.lineWidth = 2; border.stroke()
        }
        let mode = scrolling ? "スクロールする範囲をドラッグ" : "撮影する範囲をドラッグ"
        let message = box.isEmpty ? mode + "     ·     esc で中止" : "\(Int(box.width)) × \(Int(box.height))"
        let text = NSAttributedString(string:message,attributes:[.font:NSFont.systemFont(ofSize:14,weight:.medium),.foregroundColor:NSColor.white])
        let size = text.size()
        let x = box.isEmpty ? bounds.midX : max(size.width/2+24,min(box.midX,bounds.width-size.width/2-24))
        let y = box.isEmpty ? bounds.midY : max(25,min(bounds.height-36,box.minY-33))
        let p = CGPoint(x:x-size.width/2,y:y-size.height/2)
        NSColor.black.withAlphaComponent(0.82).setFill()
        NSBezierPath(roundedRect:CGRect(origin:p,size:size).insetBy(dx:-17,dy:-10),xRadius:15,yRadius:15).fill()
        text.draw(at:p)
    }
}

final class Strip:NSPanel {
    let line = label("撮影を準備中…",13,.semibold)
    let stats = label("表示が変わるまでお待ちください",11)
    var finish:(()->Void)?
    var cancel:(()->Void)?
    lazy var endButton = button("完了","checkmark",self,#selector(endNow))
    init(_ region:Region) {
        let area = region.screen.visibleFrame, box = region.box
        let y = box.minY-area.minY >= 78 ? box.minY-74 : (area.maxY-box.maxY >= 78 ? box.maxY+10 : area.maxY-78)
        let x = min(max(area.minX+5,box.midX-212),area.maxX-429)
        super.init(contentRect:CGRect(x:x,y:y,width:424,height:64),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isReleasedWhenClosed = false; hidesOnDeactivate = false
        isOpaque = false; backgroundColor = .clear; hasShadow = true
        level = .screenSaver; collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        isMovableByWindowBackground = true
        let v = NSVisualEffectView(frame:CGRect(x:0,y:0,width:424,height:64))
        v.material = .hudWindow; v.state = .active; v.wantsLayer = true; v.layer?.cornerRadius = 17
        v.layer?.masksToBounds = true; v.appearance = NSAppearance(named:.darkAqua)
        contentView = v
        stats.textColor = .secondaryLabelColor
        place(v,line,18,32,244,20); place(v,stats,18,11,248,17)
        place(v,button("中止","",self,#selector(abortNow)),265,15,65,34)
        endButton.isEnabled = false; endButton.bezelColor = .systemTeal
        place(v,endButton,330,15,84,34)
    }
    @objc func endNow() { finish?() }
    @objc func abortNow() { cancel?() }
    func show(_ change:Progress,_ height:Int,_ count:Int) {
        endButton.isEnabled = count > 0
        stats.stringValue = "高さ \(height) px    ·    \(count) フレーム"
        if change == .still { return }
        line.textColor = .white
        switch change {
        case .ready: line.stringValue = "上下どちらかにゆっくりスクロール"
        case let .added(rows): line.stringValue = rows < 0 ? "↑　上に追加中" : "↓　下に追加中"
        case .revisited: line.stringValue = "撮影済みの範囲を移動中"
        case .missing: line.stringValue = "重なり不足　少し戻してください"; line.textColor = .systemYellow
        case .full: line.stringValue = "画像サイズの上限に達しました"
        case .still: break
        }
    }
}


// The selected rectangle is a transparent hole. Even the outline is drawn
// outside the capture, so the underlying app keeps its original brightness.
enum CaptureShade {
    static func paint(in context:CGContext, bounds:CGRect, selection:CGRect) {
        context.saveGState()
        defer { context.restoreGState() }
        context.clear(bounds)
        context.addRect(bounds)
        context.addRect(selection)
        context.clip(using:.evenOdd)
        context.setFillColor(CGColor(gray:0,alpha:0.43))
        context.fill(bounds)
        context.setStrokeColor(CGColor(red:0.27,green:0.96,blue:0.79,alpha:1))
        context.setLineWidth(2)
        context.stroke(selection.insetBy(dx:-1,dy:-1))
    }
}

private final class ShadeView:NSView {
    var selection = CGRect.zero
    override var isOpaque:Bool { false }
    override func draw(_ dirtyRect:NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        CaptureShade.paint(in:c,bounds:bounds,selection:selection)
    }
}

final class CaptureOverlay:NSPanel {
    init(_ region:Region) {
        let frame = region.screen.frame
        super.init(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        ignoresMouseEvents = true; hidesOnDeactivate = false; isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
        level = NSWindow.Level(rawValue:NSWindow.Level.screenSaver.rawValue-1)
        let shade = ShadeView(frame:NSRect(origin:.zero,size:frame.size))
        shade.selection = region.box.offsetBy(dx:-frame.minX,dy:-frame.minY)
        contentView = shade
        setFrame(frame,display:true)
    }
}
