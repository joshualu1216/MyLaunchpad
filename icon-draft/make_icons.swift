// 圖標草稿產生器（新檔案，不影響專案其他部分）
// 用法：swift make_icons.swift <輸出資料夾>
// 會產生三個版本：A-dots（漸層點陣）、B-tiles（彩色方塊）、C-glass（深色玻璃）
// 每個版本有 1024px 的 PNG 與 .iconset；.icns 由 iconutil 另外轉換。
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let cs = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [CGFloat((hex >> 16) & 255) / 255,
                                         CGFloat((hex >> 8) & 255) / 255,
                                         CGFloat(hex & 255) / 255, a])!
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: nil)!
}

func makeRep(_ px: Int) -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
}

func render(px: Int = 1024, _ draw: (CGContext) -> Void) -> NSBitmapImageRep {
    let rep = makeRep(px)
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.cgContext.setAllowsAntialiasing(true)
    ctx.cgContext.interpolationQuality = .high
    draw(ctx.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func save(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func scaled(_ big: NSBitmapImageRep, to px: Int) -> NSBitmapImageRep {
    render(px: px) { c in
        c.draw(big.cgImage!, in: CGRect(x: 0, y: 0, width: px, height: px))
    }
}

// macOS 圖標的標準做法：1024 畫布，內縮 100 的圓角方塊
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

/// 畫底板（含陰影），回傳後在底板範圍內繼續畫
func withTile(_ c: CGContext, fill: CGGradient, _ inner: () -> Void) {
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: rgb(0x000000, 0.35))
    c.addPath(tilePath); c.setFillColor(rgb(0x000000)); c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(tilePath); c.clip()
    c.drawLinearGradient(fill, start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: [])
    inner()
    c.restoreGState()
}

// 3x3 格子：格子 140、間距 50，總寬 520，置中
let cell: CGFloat = 140, gap: CGFloat = 50
let gridStart: CGFloat = 512 - (3 * cell + 2 * gap) / 2
func cellRect(_ col: Int, _ row: Int) -> CGRect {
    CGRect(x: gridStart + CGFloat(col) * (cell + gap),
           y: gridStart + CGFloat(2 - row) * (cell + gap), width: cell, height: cell)
}

// 頂部柔光
func sheen(_ c: CGContext, alpha: CGFloat) {
    let g = gradient([rgb(0xFFFFFF, alpha), rgb(0xFFFFFF, 0)])
    c.drawLinearGradient(g, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 560), options: [])
}

// ── A：漸層點陣 ──
let iconA = render { c in
    withTile(c, fill: gradient([rgb(0x6EA8FF), rgb(0x5B4BFF), rgb(0x8A3DDB)])) {
        sheen(c, alpha: 0.22)
        for row in 0..<3 { for col in 0..<3 {
            let r = cellRect(col, row)
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: -6), blur: 12, color: rgb(0x1B1060, 0.35))
            c.setFillColor(rgb(0xFFFFFF, 0.96))
            c.fillEllipse(in: r)
            c.restoreGState()
        } }
    }
}

// ── B：彩色方塊（像是一頁 App 圖示）──
let tileColors: [UInt32] = [0xFF5E57, 0xFFA630, 0xFFD23F,
                            0x3DDC84, 0x2ED1C6, 0x35A7FF,
                            0x7C6BFF, 0xC15BFF, 0xFF5FA2]
let iconB = render { c in
    withTile(c, fill: gradient([rgb(0xFAFBFE), rgb(0xD5DBE8)])) {
        for row in 0..<3 { for col in 0..<3 {
            let r = cellRect(col, row)
            let p = CGPath(roundedRect: r, cornerWidth: 34, cornerHeight: 34, transform: nil)
            let base = tileColors[row * 3 + col]
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: -5), blur: 10, color: rgb(0x000000, 0.25))
            c.addPath(p); c.setFillColor(rgb(base)); c.fillPath()
            c.restoreGState()
            c.saveGState()
            c.addPath(p); c.clip()
            c.drawLinearGradient(gradient([rgb(0xFFFFFF, 0.35), rgb(0xFFFFFF, 0)]),
                                 start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.midY), options: [])
            c.restoreGState()
        } }
    }
}

// ── C：深色玻璃 ──
let iconC = render { c in
    withTile(c, fill: gradient([rgb(0x2B3A67), rgb(0x141B34), rgb(0x0B0F20)])) {
        // 背景裡的兩團色光，讓玻璃有東西可以折射
        c.saveGState()
        c.drawRadialGradient(gradient([rgb(0x4F7CFF, 0.55), rgb(0x4F7CFF, 0)]),
                             startCenter: CGPoint(x: 300, y: 760), startRadius: 0,
                             endCenter: CGPoint(x: 300, y: 760), endRadius: 420, options: [])
        c.drawRadialGradient(gradient([rgb(0xC15BFF, 0.45), rgb(0xC15BFF, 0)]),
                             startCenter: CGPoint(x: 760, y: 280), startRadius: 0,
                             endCenter: CGPoint(x: 760, y: 280), endRadius: 380, options: [])
        c.restoreGState()
        for row in 0..<3 { for col in 0..<3 {
            let r = cellRect(col, row)
            let p = CGPath(roundedRect: r, cornerWidth: 38, cornerHeight: 38, transform: nil)
            c.saveGState()
            c.addPath(p); c.clip()
            c.drawLinearGradient(gradient([rgb(0xFFFFFF, 0.38), rgb(0xFFFFFF, 0.10)]),
                                 start: CGPoint(x: r.minX, y: r.maxY), end: CGPoint(x: r.maxX, y: r.minY), options: [])
            c.restoreGState()
            c.saveGState()
            c.addPath(p); c.setStrokeColor(rgb(0xFFFFFF, 0.55)); c.setLineWidth(3); c.strokePath()
            c.restoreGState()
        } }
        sheen(c, alpha: 0.10)
    }
}

// ── 輸出 ──
let variants: [(String, NSBitmapImageRep)] = [("A-dots", iconA), ("B-tiles", iconB), ("C-glass", iconC)]
let fm = FileManager.default
let iconsetSizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024)]

for (name, rep) in variants {
    let dir = "\(outDir)/\(name)"
    let set = "\(dir)/AppIcon.iconset"
    try? fm.createDirectory(atPath: set, withIntermediateDirectories: true)
    save(rep, "\(dir)/\(name)-1024.png")
    for (file, px) in iconsetSizes { save(px == 1024 ? rep : scaled(rep, to: px), "\(set)/\(file).png") }
}

// 對照圖：三個版本各用大、中、小三種尺寸並排，確認縮小後還看得出來
let sheet = render(px: 1) { _ in }   // 佔位，下面改用自訂寬高
_ = sheet
let W = 1500, H = 780
let sheetRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8,
                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
do {
    let ctx = NSGraphicsContext(bitmapImageRep: sheetRep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let c = ctx.cgContext
    c.interpolationQuality = .high
    c.setFillColor(rgb(0xE9EBEF)); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
    for (i, (_, rep)) in variants.enumerated() {
        let x0 = 50 + i * 480
        c.draw(rep.cgImage!, in: CGRect(x: x0, y: 330, width: 420, height: 420))
        c.draw(rep.cgImage!, in: CGRect(x: x0 + 20, y: 150, width: 128, height: 128))
        c.draw(rep.cgImage!, in: CGRect(x: x0 + 190, y: 170, width: 64, height: 64))
        c.draw(rep.cgImage!, in: CGRect(x: x0 + 300, y: 186, width: 32, height: 32))
        c.draw(rep.cgImage!, in: CGRect(x: x0 + 360, y: 194, width: 16, height: 16))
    }
    NSGraphicsContext.restoreGraphicsState()
}
save(sheetRep, "\(outDir)/preview.png")
print("done")
