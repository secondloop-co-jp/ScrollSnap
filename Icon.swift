import Foundation
import CoreGraphics
import ImageIO
let base = URL(fileURLWithPath:CommandLine.arguments[1])
let space = CGColorSpace(name:CGColorSpace.sRGB)!
for dim in [16,32,128,256,512] {
    for factor in [1,2] {
        let s = dim*factor
        let c = CGContext(data:nil,width:s,height:s,bitsPerComponent:8,bytesPerRow:s*4,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        let scale = CGFloat(s)/1024
        c.scaleBy(x:scale,y:scale)
        let box = CGPath(roundedRect:CGRect(x:96,y:96,width:832,height:832),cornerWidth:196,cornerHeight:196,transform:nil)
        c.saveGState()
        c.setShadow(offset:CGSize(width:0,height:-14),blur:25,color:CGColor(gray:0,alpha:0.26))
        c.setFillColor(CGColor(gray:0.4,alpha:1)); c.addPath(box); c.fillPath()
        c.restoreGState()
        c.addPath(box); c.clip()
        let a = CGColor(red:0.04,green:0.70,blue:0.61,alpha:1)
        let b = CGColor(red:0.01,green:0.18,blue:0.31,alpha:1)
        let grad = CGGradient(colorsSpace:space,colors:[a,b] as CFArray,locations:[0,1])!
        c.drawLinearGradient(grad,start:CGPoint(x:205,y:916),end:CGPoint(x:796,y:76),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        c.setStrokeColor(CGColor(gray:1,alpha:1)); c.setLineCap(.round); c.setLineJoin(.round)
        c.setLineWidth(52)
        for x:CGFloat in [-1,1] {
            for y:CGFloat in [-1,1] {
                c.move(to:CGPoint(x:512+125*x,y:512+258*y))
                c.addLine(to:CGPoint(x:512+174*x,y:512+258*y))
                c.addQuadCurve(to:CGPoint(x:512+232*x,y:512+200*y),control:CGPoint(x:512+232*x,y:512+258*y))
                c.addLine(to:CGPoint(x:512+232*x,y:512+130*y)); c.strokePath()
            }
        }
        c.setStrokeColor(CGColor(red:0.58,green:1,blue:0.85,alpha:1))
        c.move(to:CGPoint(x:512,y:675)); c.addLine(to:CGPoint(x:512,y:366))
        c.move(to:CGPoint(x:401,y:463)); c.addLine(to:CGPoint(x:512,y:352)); c.addLine(to:CGPoint(x:623,y:463))
        c.strokePath()
        let name = "icon_\(dim)x\(dim)" + (factor == 2 ? "@2x" : "") + ".png"
        let out = CGImageDestinationCreateWithURL(base.appendingPathComponent(name) as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(out,c.makeImage()!,nil)
        precondition(CGImageDestinationFinalize(out))
    }
}
func pack(_ type:String,_ data:Data) -> Data {
    var size = UInt32(data.count + 8).bigEndian
    var output = Data(type.utf8)
    withUnsafeBytes(of:&size) { output.append(contentsOf:$0) }
    output.append(data)
    return output
}
var entries = Data()
for (key,name) in [("icp4","16x16"),("icp5","32x32"),("icp6","32x32@2x"),("ic07","128x128"),("ic08","256x256"),("ic09","512x512"),("ic10","512x512@2x"),("ic11","16x16@2x"),("ic12","32x32@2x"),("ic13","128x128@2x"),("ic14","256x256@2x")] {
    let input = try Data(contentsOf:base.appendingPathComponent("icon_"+name+".png"))
    entries.append(pack(key,input))
}
try pack("icns",entries).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
