// 净图 App 图标：炭黑底，三行「文字」，中间一行被琥珀色遮挡条盖住。
// 不画圆角(系统负责)，不透明，不含文字。和首页的 LogoMark 用同一组比例。
// 在 Mac 上运行：swift make-icon.swift out.png [dark]
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let out = args.count > 1 ? args[1] : "icon.png"
let dark = args.count > 2 && args[2] == "dark"
let size = 1024

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// 以左上为原点按 1024 设计
ctx.translateBy(x: 0, y: 1024)
ctx.scaleBy(x: 1, y: -1)

// 背景：极轻的上亮下暗，只为了不显得死板
let top = dark ? rgb(0x141416) : rgb(0x1F1F23)
let bottom = dark ? rgb(0x0A0A0B) : rgb(0x141417)
let grad = CGGradient(colorsSpace: cs, colors: [top, bottom] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 512, y: 0), end: CGPoint(x: 512, y: 1024), options: [])

func bar(_ x: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CGColor, radius: CGFloat? = nil) {
    let r = CGRect(x: x, y: cy - h / 2, width: w, height: h)
    let rad = radius ?? h / 2
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil))
    ctx.setFillColor(color)
    ctx.fillPath()
}

// 第一行、第三行是「文字」，中间是遮挡条(比文字行宽，向左多出一截，像刚刚盖上去)
bar(272, 360, 440, 62, rgb(0xE9E7E1))
// 遮挡条下面隐约还有一行字的位置(被盖住了)，只露出右端一点点
bar(262, 512, 500, 62, rgb(0x5A5955))
bar(236, 512, 556, 136, rgb(0xF5B82E), radius: 30)
bar(272, 664, 320, 62, rgb(0x8D8B86))

// 四角取景框：表示「识别」。只用低对比的暖灰，不抢遮挡条的风头
ctx.setStrokeColor(rgb(0x6B6A66))
ctx.setLineWidth(26)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
let (l, t, r, b, arm): (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) = (168, 196, 856, 828, 104)
for (x, y, dx, dy) in [(l, t, 1.0, 1.0), (r, t, -1.0, 1.0), (r, b, -1.0, -1.0), (l, b, 1.0, -1.0)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
    ctx.move(to: CGPoint(x: x, y: y + dy * arm))
    ctx.addArc(tangent1End: CGPoint(x: x, y: y), tangent2End: CGPoint(x: x + dx * arm, y: y), radius: 40)
    ctx.addLine(to: CGPoint(x: x + dx * arm, y: y))
    ctx.strokePath()
}

let img = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, img, nil)
CGImageDestinationFinalize(dest)
print("wrote \(out)")
