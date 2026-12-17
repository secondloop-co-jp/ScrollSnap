import CoreGraphics
import CoreText
import Foundation

enum Demo {
    static func page(width w: Int = 1080, height h: Int = 3840) -> Frame {
        var data = Data(count: w*h*4)
        data.withUnsafeMutableBytes { p in
            let c = CGContext(data:p.baseAddress, width:w, height:h, bitsPerComponent:8, bytesPerRow:w*4,
                              space:Frame.space, bitmapInfo:Frame.format)!
            func color(_ rgb: Int) -> CGColor {
                CGColor(red: CGFloat((rgb>>16)&255)/255, green: CGFloat((rgb>>8)&255)/255, blue: CGFloat(rgb&255)/255, alpha: 1)
            }
            func rect(_ x:Int,_ top:Int,_ width:Int,_ height:Int,_ rgb:Int,_ r:Int = 0) {
                c.setFillColor(color(rgb))
                let box = CGRect(x:x,y:h-top-height,width:width,height:height)
                c.addPath(CGPath(roundedRect:box, cornerWidth:CGFloat(r), cornerHeight:CGFloat(r),transform:nil))
                c.fillPath()
            }
            func label(_ s:String, _ x:Int,_ y:Int, _ size:Int,_ rgb:Int, bold:Bool = false) {
                let font = CTFontCreateWithName((bold ? "HiraginoSans-W6" : "HiraginoSans-W3") as CFString,CGFloat(size),nil)
                let attr = NSAttributedString(string:s,attributes:[
                    NSAttributedString.Key(kCTFontAttributeName as String):font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String):color(rgb)])
                c.textPosition = CGPoint(x:x,y:h-y)
                CTLineDraw(CTLineCreateWithAttributedString(attr),c)
            }
            let ink = 0x16273b, mint = 0x107d72
            rect(0,0,w,h,0xf7f6f2)
            rect(0,0,w,300,ink)
            label("SCROLLSNAP     /     FIELD NOTES",62,85,25,0x71e7cc,bold:true)
            label("長いページを、1枚に。",58,186,65,0xffffff,bold:true)
            label("サンプル画像を使って編集ツールを試せます。",64,253,28,0xd1e0ec)
            let items = [
              ("範囲を選択","メニューバーで「スクロール撮影」を選びます。","撮りたい部分を対角線にドラッグしてください。"),
              ("上下にスクロール","表示が変わったら、上下どちらにも進めます。","重なったところは自動でつながります。"),
              ("つなぎ目を確認","表示される画像の高さが増えていれば順調です。","つながらないときは少し戻してください。"),
              ("好きな位置で完了","残したいところまで来たら、スクロールを止めます。","「完了」を押すとプレビューが開きます。"),
              ("赤い枠で強調","見てもらいたい部分をドラッグして囲みましょう。","小さな箇所には矢印も便利です。"),
              ("情報を隠す","黒塗りで名前などを覆ってから書き出せます。","こちらで練習できます  →  example@sample.invalid"),
              ("必要な部分だけ","切り抜きツールで残したい範囲を選びます。","元に戻すには ⌘ Z を押します。"),
              ("そのままコピー","⌘ C で画像をクリップボードにコピーできます。","ほかのアプリで ⌘ V を押して貼り付けます。"),
              ("PNG で保存","⌘ S でファイルの保存先を選べます。","撮影・結合・編集はすべてこの Mac で行います。")]
            for (i,item) in items.enumerated() {
                let t = 350+i*376
                rect(48,t,w-96,344,0xffffff,24)
                label(String(format:"%02d",i+1),85,t+83,42,mint,bold:true)
                label(item.0,193,t+83,45,ink,bold:true)
                label(item.1,90,t+163,29,ink)
                label(item.2,90,t+214,29,ink)
                rect(91,t+274,w-182,10,0xe4eeef,5)
                rect(91,t+274,(w-182)*(i+1)/9,10,mint,5)
            }
            label("SCROLLSNAP     /     END",62,3796,24,mint,bold:true)
        }
        return Frame(w:w,h:h,bytes:data)
    }

    static func slice(_ page:Frame, _ y:Int, _ h:Int, bars:Int = 0) -> Frame {
        let stride = page.w*4
        var data = page.bytes.subdata(in:y*stride..<(y+h)*stride)
        if bars > 0 {
            let length = bars*stride
            data.replaceSubrange(0..<length,with:page.bytes.prefix(length))
            data.replaceSubrange((data.count-length)..<data.count,with:page.bytes.suffix(length))
        }
        return Frame(w:page.w,h:h,bytes:data)
    }
    static func sample() -> Frame {
        let page = page()
        let engine = Stitcher()
        for y in stride(from:0,through:2640,by:240) { _ = engine.push(slice(page,y,1200)) }
        return engine.result()!
    }
}
