import Foundation
import ImageIO
import CoreGraphics

func check(_ ok:Bool,_ message:String) {
    if !ok { fatalError("Failed: " + message) }
}
let page = Demo.page()
let start = Date()
for bars in [0,95] {
    let s = Stitcher()
    var last = 0
    for y in [0,1,7,82,117,380,527,881,945,1072,1291,1617,2183,2640] {
        let piece = Demo.slice(page,y,1200,bars:bars)
        let status = s.push(piece)
        check(status == (y == 0 ? .ready : .added(y-last)), "offset \(y) • bars \(bars) • \(status)")
        last = y
        check(s.push(piece) == .still,"stationary")
    }
    check(s.result()!.bytes == page.bytes,"pixel-perfect result")
    check(s.push(Demo.slice(page,2440,1200,bars:bars)) == .revisited,"reverse")
    check(s.result()!.bytes == page.bytes,"no duplication on reversal")
}
let s = Stitcher(maxPixels: 1080*1300)
check(s.push(Demo.slice(page,0,1200)) == .ready,"first")
check(s.push(Demo.slice(page,1790,1200)) == .missing,"skip")
check(s.push(Demo.slice(page,200,1200)) == .full,"size guard")
check(s.push(Demo.slice(page,21,1200)) == .added(21),"recovery")
check(Demo.sample().bytes == page.bytes,"demo")
print("Passed • 1080 × 3840 • fixed bars, pixel equality, idle, reverse, jump, limit, recovery • \(Date().timeIntervalSince(start)) s")
if CommandLine.arguments.count > 1 {
    let url = URL(fileURLWithPath:CommandLine.arguments[1])
    let dest = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,Demo.sample().image()!,nil)
    check(CGImageDestinationFinalize(dest),"PNG")
}
var artwork = Artwork(image:page.image()!)
artwork.marks.append(Mark(tool:2,a:CGPoint(x:240,y:290),b:CGPoint(x:485,y:410)))
artwork.marks.append(Mark(tool:3,a:CGPoint(x:132,y:179),b:CGPoint(x:636,y:708)))
let cropped = artwork.render()!
check(cropped.width == 504 && cropped.height == 529,"crop geometry")
let bytes = cropped.dataProvider!.data!
let ptr = CFDataGetBytePtr(bytes)!
for y in 0..<529 {
    for x in 0..<504 {
        let i = y*cropped.bytesPerRow+x*4
        let j = ((y+179)*page.w+x+132)*4
        let masked = (240..<485).contains(x+132) && (290..<410).contains(y+179)
        for k in 0..<3 {
            let expected = masked ? UInt8(0) : page.bytes[j+k]
            check(ptr[i+k] == expected,"opaque redaction, placement and orientation")
        }
    }
}
print("Passed • crop and opaque redaction")

for bars in [0,95] {
    for track in [
        [2640,2420,2150,1877,1572,1380,1123,930,734,511,203,0],
        [1200,1050,850,970,1210,1310,991,641,510,334,0,275,613,975,1320,1590,1920,2190,2400,2640,2580],
        [1320,1321,1319,1320,1312,1306,1305,1308,1333,1324,1340]
    ] {
        let stitch = Stitcher()
        var low = track[0], high = track[0]
        for (index,y) in track.enumerated() {
            let state = stitch.push(Demo.slice(page,y,1200,bars:bars))
            let expected:Progress = index == 0 ? .ready : y < low ? .added(y-low) : y > high ? .added(y-high) : .revisited
            check(state == expected,"y=\(y), bars=\(bars), expected \(expected), got \(state)")
            low = min(low,y); high = max(high,y)
            let original = Demo.slice(page,low,high-low+1200,bars:bars)
            check(stitch.result()?.bytes == original.bytes,"pixel mismatch at \(y), bars=\(bars)")
        }
    }
}
let up = Stitcher(maxPixels:1080*1300)
check(up.push(Demo.slice(page,520,1200)) == .ready,"initial")
check(up.push(Demo.slice(page,390,1200)) == .full,"upward size limit")
check(up.push(Demo.slice(page,420,1200)) == .added(-100),"upward limit recovery")
check(up.result()?.bytes == Demo.slice(page,420,1300).bytes,"upward pixels at exact limit")
print("Passed • upward, mixed direction, revisits, partial coverage, sticky bars, size limit")

let shadeWidth = 320, shadeHeight = 240
let region = CGRect(x:50,y:31,width:232,height:149)
let bitmap = CGContext(data:nil,width:shadeWidth,height:shadeHeight,bitsPerComponent:8,bytesPerRow:shadeWidth*4,space:Frame.space,bitmapInfo:Frame.format)!
let bounds = CGRect(x:0,y:0,width:shadeWidth,height:shadeHeight)
bitmap.setFillColor(CGColor(gray:1,alpha:1)); bitmap.fill(bounds)
CaptureShade.paint(in:bitmap,bounds:bounds,selection:region)
let rgba = bitmap.data!.assumingMemoryBound(to:UInt8.self)
for y in 0..<shadeHeight {
    for x in 0..<shadeWidth {
        let pt = CGPoint(x:CGFloat(x)+0.5,y:CGFloat(y)+0.5)
        let alpha = rgba[((shadeHeight-1-y)*shadeWidth+x)*4+3]
        if region.contains(pt) {
            check(alpha == 0,"shade covers capture")
        } else if region.insetBy(dx:-2,dy:-2).contains(pt) {
            check(alpha == 255,"outline missing")
        } else {
            check((108...111).contains(alpha),"shade opacity")
        }
    }
}
print("Passed • transparent selection, exterior outline and dimmed background")
