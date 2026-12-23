import AppKit
import CoreGraphics

// 生成 EyeBar 应用图标：黑色圆角方块 + 白色眼睛 + 瞳孔里的时钟
let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil, width: size, height: size,
    bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { fatalError("context") }

ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// 1. 背景圆角方块
let inset: CGFloat = 72
let bgRect = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
let bgPath = CGPath(roundedRect: bgRect, cornerWidth: 200, cornerHeight: 200, transform: nil)

ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()
let colors = [
    CGColor(srgbRed: 0.20, green: 0.20, blue: 0.24, alpha: 1),
    CGColor(srgbRed: 0.075, green: 0.075, blue: 0.09, alpha: 1),
    CGColor(srgbRed: 0.02, green: 0.02, blue: 0.025, alpha: 1)
] as CFArray
let locations: [CGFloat] = [0.0, 0.45, 1.0]
if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 512, y: 950),
        end: CGPoint(x: 512, y: 110),
        options: []
    )
}
// 顶部柔和高光
if let glow = CGGradient(
    colorsSpace: colorSpace,
    colors: [CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.10), CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
    locations: [0, 1]
) {
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 860), startRadius: 0, endCenter: CGPoint(x: 512, y: 860), endRadius: 520, options: [])
}
ctx.restoreGState()

// 描边高光
ctx.addPath(bgPath)
ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.12))
ctx.setLineWidth(8)
ctx.strokePath()

// 2. 眼睛外形
let eye = CGMutablePath()
eye.move(to: CGPoint(x: 178, y: 512))
eye.addQuadCurve(to: CGPoint(x: 846, y: 512), control: CGPoint(x: 512, y: 892))
eye.addQuadCurve(to: CGPoint(x: 178, y: 512), control: CGPoint(x: 512, y: 132))
eye.closeSubpath()
ctx.addPath(eye)
ctx.setFillColor(CGColor(srgbRed: 0.965, green: 0.965, blue: 0.975, alpha: 1))
ctx.fillPath()

// 3. 瞳孔（深色圆）
let pupilCenter = CGPoint(x: 512, y: 512)
let pupilRadius: CGFloat = 162
ctx.setFillColor(CGColor(srgbRed: 0.035, green: 0.035, blue: 0.045, alpha: 1))
ctx.fillEllipse(in: CGRect(x: pupilCenter.x - pupilRadius, y: pupilCenter.y - pupilRadius, width: pupilRadius * 2, height: pupilRadius * 2))

// 瞳孔内边缘微光
ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.10))
ctx.setLineWidth(10)
ctx.strokeEllipse(in: CGRect(x: pupilCenter.x - pupilRadius + 5, y: pupilCenter.y - pupilRadius + 5, width: (pupilRadius - 5) * 2, height: (pupilRadius - 5) * 2))

// 4. 时钟指针（10:10，加橙色秒针）
func hand(angleDegreesFrom12: CGFloat, length: CGFloat, width: CGFloat, color: CGColor) {
    let rad = angleDegreesFrom12 * .pi / 180
    let end = CGPoint(x: pupilCenter.x + sin(rad) * length, y: pupilCenter.y + cos(rad) * length)
    ctx.setStrokeColor(color)
    ctx.setLineWidth(width)
    ctx.setLineCap(.round)
    ctx.move(to: pupilCenter)
    ctx.addLine(to: end)
    ctx.strokePath()
}

let white = CGColor(srgbRed: 0.985, green: 0.985, blue: 0.99, alpha: 1)
let orange = CGColor(srgbRed: 1.0, green: 0.62, blue: 0.04, alpha: 1)

hand(angleDegreesFrom12: -54, length: 84, width: 30, color: white)   // 时针
hand(angleDegreesFrom12: 58, length: 116, width: 26, color: white)   // 分针
hand(angleDegreesFrom12: 152, length: 124, width: 12, color: orange) // 秒针

// 中心点
ctx.setFillColor(white)
ctx.fillEllipse(in: CGRect(x: pupilCenter.x - 20, y: pupilCenter.y - 20, width: 40, height: 40))
ctx.setFillColor(orange)
ctx.fillEllipse(in: CGRect(x: pupilCenter.x - 9, y: pupilCenter.y - 9, width: 18, height: 18))

// 5. 写出 PNG
guard let image = ctx.makeImage() else { fatalError("image") }
let rep = NSBitmapImageRep(cgImage: image)
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("png") }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/AppIcon_1024.png"
try! png.write(to: URL(fileURLWithPath: out))
print("wrote", out)
