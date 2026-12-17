import Foundation
import CoreGraphics
import CoreVideo

// Opaque BGRA rows in top-to-bottom order.
struct Frame {
    let w: Int, h: Int, bytes: Data
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let format = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    init(w: Int, h: Int, bytes: Data) {
        self.w = w; self.h = h; self.bytes = bytes
    }
    init?(buffer: CVPixelBuffer) {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let src = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let pitch = CVPixelBufferGetBytesPerRow(buffer)
        var copy = Data(count: width*height*4)
        copy.withUnsafeMutableBytes { (p: UnsafeMutableRawBufferPointer) in
            for y in 0..<height {
                memcpy(p.baseAddress! + y*width*4, src + y*pitch, width*4)
            }
        }
        self.init(w:width,h:height,bytes:copy)
    }
    func image() -> CGImage? {
        guard let provider = CGDataProvider(data:bytes as CFData) else { return nil }
        return CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,
                       space:Self.space,bitmapInfo:CGBitmapInfo(rawValue:Self.format),provider:provider,
                       decode:nil,shouldInterpolate:true,intent:.defaultIntent)
    }
}

enum Progress: Equatable { case ready, added(Int), still, revisited, missing, full }
final class Stitcher {
    private var profile = [Int16]()
    private var data = Data()
    // Offset in rows from the top of the stitched image to the last matched frame.
    private var viewport = 0
    // Reserve rows before the first pixel to avoid moving the entire image
    // on each small upward scroll. Reserved rows never reach the output.
    private var spareRows = 0
    private(set) var width = 0, height = 0, count = 0
    private let maxPixels: Int
    init(maxPixels: Int = 64_000_000) { self.maxPixels = maxPixels }
    func result() -> Frame? {
        guard count > 0 else { return nil }
        let pixels = spareRows == 0 ? data : data.subdata(in:(spareRows*width*4)..<data.count)
        return Frame(w:width,h:height,bytes:pixels)
    }

    func push(_ f:Frame) -> Progress {
        let n = 80, h = f.h
        guard h >= 64, f.w >= 32 else { return .missing }
        guard h*f.w <= maxPixels else { return .full }
        var b = [Int16](repeating:0,count:h*n)
        var columns = [Int]()
        for x in 0..<n { columns.append((x*95+192)*f.w/8000) }
        f.bytes.withUnsafeBytes { (p:UnsafeRawBufferPointer) in
            for y in 0..<h {
                for x in 0..<n {
                    let j = (y*f.w+columns[x])*4
                    b[y*n+x] = Int16((Int(p[j])+2*Int(p[j+1])+Int(p[j+2]))/4)
                }
            }
        }
        if profile.isEmpty {
            width = f.w; height = h; count = 1; profile = b; data = f.bytes
            return .ready
        }
        let a = profile
        guard a.count == b.count && width == f.w else { return .missing }

        // Prefer changing edges. Blank margins and sticky bars do not vote.
        var anchors = [(i:Int,value:Int)]()
        for y in stride(from:1,to:h-1,by:max(1,h/220)) {
            for part in 0..<5 {
                var best = 0, column = 0
                for x in (part*16)..<(part*16+16) {
                    let i = y*n+x
                    let delta = abs(Int(b[i])-Int(a[i]))
                    guard delta >= 10 else { continue }
                    let texture = max(abs(Int(b[i])-Int(b[i-n])),abs(Int(b[i])-Int(b[i+n])))
                    let value = min(80,delta) + min(120,texture)*2
                    if value > best { best = value; column = x }
                }
                if best > 0 { anchors.append((y*n+column,best)) }
            }
        }
        if anchors.count < 7 { return .still }
        let limit = h*73/100
        var scores = [Int](repeating:0,count:limit*2+1)
        let points = anchors.sorted { $0.value > $1.value }.prefix(320)
        for point in points {
            let i = point.i, y = i/n
            let v = Int(b[i]), above = Int(b[i-n]), below = Int(b[i+n])
            for d in max(-limit,1-y)...min(limit,h-2-y) {
                let j = i+d*n
                if abs(Int(a[j])-v) > 9 { continue }
                let error = abs(Int(a[j])-v)*2 + abs(Int(a[j-n])-above) + abs(Int(a[j+n])-below)
                if error <= 32 { scores[d+limit] += 40-error }
            }
        }
        // Verify several possible shifts independently on the interior. Repeated
        // layouts can get almost as many raw votes as the true displacement.
        var candidates = [(offset:Int,score:Int)]()
        for _ in 0..<7 {
            let index = scores.indices.max { scores[$0] < scores[$1] }!
            let d = index-limit
            guard scores[index] >= max(170,points.count*4) else { break }
            let margin = (h-abs(d))/7
            let lo = max(0,-d)+margin, hi = min(h,h-d)-margin
            var hits = 0, total = 0
            for y in stride(from:lo,to:hi,by:2) {
                for x in 0..<n {
                    let i = y*n+x, j = i+d*n
                    if abs(Int(a[i])-Int(b[i])) >= 10 || abs(Int(a[j])-Int(b[j])) >= 10 {
                        total += 1
                        if abs(Int(a[j])-Int(b[i])) < 9 { hits += 1 }
                    }
                }
            }
            if d != 0 && hits >= 8 && hits*100 >= total*72 {
                candidates.append((d,hits*10000/total))
            }
            for k in max(0,index-2)...min(index+2,limit*2) { scores[k] = 0 }
        }
        candidates.sort { $0.score > $1.score }
        guard let best = candidates.first, best.score >= 9400 else { return .missing }
        if candidates.count > 1 && candidates[1].score + 100 >= best.score { return .missing }
        let d = best.offset
        let start = max(0,-d), end = min(h,h-d)
        var hits = 0, total = 0, rows = 0, covered = Set<Int>()
        var errors = [Int](repeating:0,count:h+1)
        for y in start..<end {
            var error = 0, good = 0
            for x in 0..<n {
                let i = y*n+x, j = i+d*n
                let diff = abs(Int(a[j])-Int(b[i]))
                error += min(diff,40)
                if abs(Int(a[i])-Int(b[i])) >= 10 || abs(Int(a[j])-Int(b[j])) >= 10 {
                    total += 1
                    if diff < 9 { hits += 1; good += 1; covered.insert(x) }
                }
            }
            if good > 0 { rows += 1 }
            errors[y+1] = errors[y]+error
        }
        guard rows >= 5, covered.count >= 3, hits >= 15, hits*100 >= total*46 else { return .missing }
        let target = viewport + d
        let top = max(0,-target), bottom = max(0,target+h-height)
        let newHeight = height+top+bottom
        guard newHeight*width <= maxPixels, newHeight <= 60000 else { return .full }
        profile = b
        viewport = target+top
        guard top+bottom > 0 else { return .revisited }

        // Prefer a clean central seam in the overlap, away from fixed bars.
        let middle = (start+end)/2, margin = max(3,(end-start)/5)
        var cut = middle, least = Int.max
        for y in (start+margin)..<(end-margin) {
            let cost = (errors[y+3]-errors[y-3])*10 + abs(y-middle)
            if cost < least { cut = y; least = cost }
        }
        let row = width*4
        if top > 0 {
            if spareRows < top {
                let reserve = min(maxPixels/width-height,max(top,min(height,8_000_000/width)))
                data.insert(contentsOf:Data(count:(reserve-spareRows)*row),at:0)
                spareRows = reserve
            }
            spareRows -= top
            let offset = spareRows*row
            data.replaceSubrange(offset..<(offset+cut*row),with:f.bytes.prefix(cut*row))
        } else {
            let offset = (spareRows+viewport+cut)*row
            data.replaceSubrange(offset..<data.count,with:f.bytes[(cut*row)...])
        }
        height = newHeight; count += 1
        return .added(bottom-top)
    }
}
