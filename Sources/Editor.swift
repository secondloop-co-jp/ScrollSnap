import Cocoa
import UniformTypeIdentifiers
import ImageIO

struct Mark {
    let tool:Int, a:CGPoint, b:CGPoint
    var box:CGRect { dragRect(a,b).integral }
    func draw(_ c:CGContext) {
        c.saveGState()
        defer { c.restoreGState() }
        let red = CGColor(red:0.98,green:0.15,blue:0.20,alpha:1)
        c.setLineWidth(6)
        c.setLineJoin(.round)
        c.setLineCap(.round)
        c.setStrokeColor(red)
        switch tool {
        case 0: c.stroke(box)
        case 1:
            let angle = atan2(b.y-a.y,b.x-a.x)
            let length = min(30,hypot(b.x-a.x,b.y-a.y)*0.38)
            c.move(to:a); c.addLine(to:b)
            for delta:CGFloat in [-0.51,0.51] {
                c.move(to:b)
                c.addLine(to:CGPoint(x:b.x-length*cos(angle+delta),y:b.y-length*sin(angle+delta)))
            }
            c.strokePath()
        case 2:
            c.setShouldAntialias(false)
            c.setFillColor(CGColor(gray:0,alpha:1)); c.fill(box)
        default:
            c.setStrokeColor(CGColor(red:0.07,green:0.72,blue:0.76,alpha:1))
            c.setLineDash(phase:0,lengths:[12,6]); c.stroke(box)
        }
    }
}
struct Artwork {
    let image:CGImage
    var marks:[Mark] = []
    var crop:CGRect {
        marks.last(where:{$0.tool == 3})?.box ?? CGRect(x:0,y:0,width:image.width,height:image.height)
    }
    func render() -> CGImage? {
        if marks.isEmpty { return image }
        let s = crop
        guard let c = CGContext(data:nil,width:Int(s.width),height:Int(s.height),bitsPerComponent:8,bytesPerRow:0,
                                space:Frame.space,bitmapInfo:Frame.format) else { return nil }
        c.interpolationQuality = .none
        c.translateBy(x:0,y:s.height); c.scaleBy(x:1,y:-1)
        c.translateBy(x:-s.minX,y:-s.minY)
        c.saveGState()
        c.translateBy(x:0,y:CGFloat(image.height)); c.scaleBy(x:1,y:-1)
        c.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
        c.restoreGState()
        for m in marks where m.tool != 3 { m.draw(c) }
        return c.makeImage()
    }
}

final class Canvas:NSView {
    var art:Artwork
    let source:NSImage
    var zoom:CGFloat = 1
    var active:Int = 0
    var drag:Mark?
    var changed:(()->Void)?
    override var isFlipped:Bool { true }
    init(_ img:CGImage) {
        art = Artwork(image:img)
        source = NSImage(cgImage:img,size:NSSize(width:img.width,height:img.height))
        super.init(frame:.zero)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.crosshair) }
    func pixel(_ event:NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow,from:nil), s = art.crop
        return CGPoint(x:min(s.maxX,max(s.minX,s.minX+p.x/zoom)),y:min(s.maxY,max(s.minY,s.minY+p.y/zoom)))
    }
    override func mouseDown(with event:NSEvent) {
        let p = pixel(event)
        drag = Mark(tool:active,a:p,b:p)
    }
    override func mouseDragged(with event:NSEvent) {
        guard let m = drag else { return }
        autoscroll(with:event)
        drag = Mark(tool:m.tool,a:m.a,b:pixel(event)); needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        guard let m = drag else { return }
        drag = nil
        let mark = Mark(tool:m.tool,a:m.a,b:pixel(event))
        if (mark.tool == 1 && hypot(mark.a.x-mark.b.x,mark.a.y-mark.b.y)>5) ||
            (mark.box.width >= 3 && mark.box.height >= 3) {
            art.marks.append(mark); changed?()
        }
        needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState(); defer { c.restoreGState() }
        c.scaleBy(x:zoom,y:zoom); c.translateBy(x:-art.crop.minX,y:-art.crop.minY)
        source.draw(in:CGRect(origin:.zero,size:source.size),from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
        for m in art.marks where m.tool != 3 { m.draw(c) }
        drag?.draw(c)
    }
}

final class Editor:NSWindowController,NSWindowDelegate {
    let canvas:Canvas
    let viewport = NSScrollView()
    let status = label("",12)
    let tools = NSSegmentedControl(labels:["赤枠","矢印","黒塗り","切り抜き"],trackingMode:.selectOne,target:nil,action:nil)
    var onClose:(()->Void)?
    var zoomFactor:CGFloat = 1
    var keyMonitor:Any?
    lazy var undoButton = button("","arrow.uturn.backward",self,#selector(revert))
    init(image:CGImage) {
        canvas = Canvas(image)
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:842,height:660),
                               styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        super.init(window:window)
        window.title = "ScrollSnap"; window.isReleasedWhenClosed = false
        window.delegate = self; window.contentMinSize = NSSize(width:790,height:350)
        window.center()
        let v = window.contentView!
        tools.target = self; tools.action = #selector(toolChanged); tools.selectedSegment = 0
        place(v,tools,12,613,267,34)
        undoButton.toolTip = "元に戻す  ⌘Z"
        place(v,undoButton,282,613,42,34)
        place(v,button("","minus.magnifyingglass",self,#selector(smaller)),337,613,42,34)
        place(v,button("幅に合わせる","",self,#selector(fit)),378,613,111,34)
        place(v,button("","plus.magnifyingglass",self,#selector(bigger)),490,613,42,34)
        let copy = button("コピー","doc.on.doc",self,#selector(copyImage))
        copy.toolTip = "⌘C"
        let save = button("PNG 保存","square.and.arrow.down",self,#selector(saveImage))
        save.bezelColor = .systemTeal; save.toolTip = "⌘S"
        place(v,copy,587,613,110,34); place(v,save,701,613,129,34)
        for child in v.subviews { child.autoresizingMask = child === copy || child === save ? [.minXMargin,.minYMargin] : [.minYMargin] }
        status.textColor = .secondaryLabelColor
        place(v,status,17,7,805,19); status.autoresizingMask = [.width]
        viewport.hasVerticalScroller = true; viewport.hasHorizontalScroller = true
        viewport.autohidesScrollers = true; viewport.scrollerStyle = .overlay
        viewport.backgroundColor = .underPageBackgroundColor
        place(v,viewport,0,33,842,570)
        viewport.autoresizingMask = [.width,.height]
        viewport.documentView = canvas
        canvas.changed = { [weak self] in self?.layoutImage() }
        layoutImage()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] e in
            guard let self, self.window?.isKeyWindow == true, self.window?.attachedSheet == nil,
                  e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return e }
            switch e.charactersIgnoringModifiers {
            case "c": self.copyImage()
            case "s": self.saveImage()
            case "z": self.revert()
            case "w": self.close()
            default: return e
            }
            return nil
        }
    }
    required init?(coder:NSCoder) { fatalError() }
    func windowWillClose(_ notification:Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        onClose?()
    }
    func windowDidResize(_ notification:Notification) { layoutImage() }
    func layoutImage() {
        let s = canvas.art.crop
        let zoom = min(4,max(0.02,(viewport.contentSize.width-2)/s.width*zoomFactor))
        canvas.zoom = zoom
        canvas.setFrameSize(NSSize(width:s.width*zoom,height:s.height*zoom))
        canvas.needsDisplay = true
        undoButton.isEnabled = !canvas.art.marks.isEmpty
        status.stringValue = "\(Int(s.width)) × \(Int(s.height)) px     ·     ドラッグで編集    ⌘Z で元に戻す    ⌘C でコピー    ⌘S で保存"
    }
    @objc func smaller() { zoomFactor = max(0.125,zoomFactor/1.35); layoutImage() }
    @objc func bigger() { zoomFactor = min(12,zoomFactor*1.35); layoutImage() }
    @objc func fit() { zoomFactor = 1; layoutImage() }
    @objc func toolChanged() { canvas.active = tools.selectedSegment }
    @objc func revert() { _ = canvas.art.marks.popLast(); layoutImage() }
    @objc func copyImage() {
        guard let img = canvas.art.render() else { status.stringValue = "画像の生成に失敗しました"; return }
        let board = NSPasteboard.general
        let object = NSImage(cgImage:img,size:NSSize(width:img.width,height:img.height))
        board.clearContents()
        status.stringValue = board.writeObjects([object]) ? "コピーしました。⌘V で貼り付けられます。" : "コピーできませんでした"
    }
    @objc func saveImage() {
        guard let window else { return }
        let panel = NSSavePanel()
        let date = DateFormatter(); date.dateFormat = "yyyy-MM-dd HH.mm.ss"
        panel.nameFieldStringValue = "ScrollSnap \(date.string(from:Date())).png"
        panel.allowedContentTypes = [.png]
        panel.beginSheetModal(for:window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            self.status.stringValue = "保存中…"
            let art = self.canvas.art
            DispatchQueue.global(qos:.userInitiated).async {
                let data = NSMutableData()
                var success = false
                if let img = art.render(),
                   let dest = CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil) {
                    CGImageDestinationAddImage(dest,img,nil)
                    if CGImageDestinationFinalize(dest) { success = data.write(to:url,atomically:true) }
                }
                let title = success ? "保存しました　\(url.lastPathComponent)" : "保存できませんでした。保存先と空き容量を確認してください。"
                DispatchQueue.main.async { self.status.stringValue = title }
            }
        }
    }
}

