#!/usr/bin/env swift
//
// 析微 / Monitory 应用图标生成脚本（macOS 自带 Swift + CoreGraphics，无第三方依赖）
//
// 用法：
//   swift scripts/gen_icons.swift                       # 使用 design/icon_master.png
//   swift scripts/gen_icons.swift path/to/source.png    # 指定其它源图
//
// 产物：
//   android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml        自适应图标 (API 26+)
//   android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_round.xml  同上（圆形）
//   android/app/src/main/res/mipmap-*/ic_launcher_foreground.png      前景层 108dp（内容在 66dp 安全区内）
//   android/app/src/main/res/mipmap-*/ic_launcher_monochrome.png      单色主题图标层 (API 33+)
//   android/app/src/main/res/mipmap-*/ic_launcher.png                 旧版方形图标 (API 24-25)
//   android/app/src/main/res/mipmap-*/ic_launcher_round.png           旧版圆形图标 (API 24-25)
//   design/play_store_icon_512.png                                    Play 商店 512×512 图标
//
// 源图约定（design/icon_master.png 的构图参数，换图时按需调整下面的常量）：
//   纯色背景 #02050A；主体视觉圆心 (627, 634.5)，主体最远点半径 524.2px（源图 1254×1254）。

import Foundation
import CoreGraphics
import ImageIO

let fm = FileManager.default
let repoRoot = URL(fileURLWithPath: fm.currentDirectoryPath)
let srcURL = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : repoRoot.appendingPathComponent("design/icon_master.png")
let resRoot = repoRoot.appendingPathComponent("android/app/src/main/res")
let designRoot = repoRoot.appendingPathComponent("design")

// 背景色（与源图背景一致）
let bgColor = CGColor(srgbRed: 2.0 / 255.0, green: 5.0 / 255.0, blue: 10.0 / 255.0, alpha: 1)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

// 源图中主体的最小外接圆（像素，自上而下坐标）
let artCX: CGFloat = 627.0
let artCY: CGFloat = 634.5
let artRadius: CGFloat = 524.2

func loadPNG(_ url: URL) -> CGImage {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fatalError("无法读取图片: \(url.path)")
    }
    return img
}

func writePNG(_ image: CGImage, to url: URL) {
    try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        fatalError("无法创建输出: \(url.path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        fatalError("写入失败: \(url.path)")
    }
    print("✓ \(url.path.replacingOccurrences(of: repoRoot.path + "/", with: ""))")
}

func makeContext(width: Int, height: Int) -> CGContext {
    guard let ctx = CGContext(data: nil, width: width, height: height,
                              bitsPerComponent: 8, bytesPerRow: width * 4,
                              space: colorSpace,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fatalError("无法创建位图上下文")
    }
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    return ctx
}

/// 自上而下坐标的矩形 → CoreGraphics 坐标（原点左下）。
func cgRect(x: CGFloat, yTop: CGFloat, w: CGFloat, h: CGFloat, canvasH: CGFloat) -> CGRect {
    CGRect(x: x, y: canvasH - yTop - h, width: w, height: h)
}

/// 把源图按“源图圆心 → 画布中心”的方式缩放绘制。
/// `contentRadius` 为主体最远点到画布中心的距离（像素）。
func drawArt(ctx: CGContext, image: CGImage, centerX: CGFloat, centerY: CGFloat, contentRadius: CGFloat) {
    let s = contentRadius / artRadius
    let canvasH = CGFloat(ctx.height)
    let rx = centerX - s * artCX
    let ryTop = centerY - s * artCY
    let rect = cgRect(x: rx, yTop: ryTop,
                      w: s * CGFloat(image.width), h: s * CGFloat(image.height),
                      canvasH: canvasH)
    ctx.draw(image, in: rect)
}

/// 源图 → RGBA8 缓冲（sRGB，自上而下逐行）。
func rgbaBuffer(_ image: CGImage) -> [UInt8] {
    let w = image.width, h = image.height
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    buf.withUnsafeMutableBytes { raw in
        guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fatalError("无法解码源图")
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return buf
}

/// 生成单色层（白色 + Alpha 剪影），供 Android 13+ 主题图标使用。
/// 背景亮度约 5，主体最低亮度约 24，取 [7, 22] 做平滑过渡。
func makeMonochromeSource(_ image: CGImage) -> CGImage {
    let w = image.width, h = image.height
    let rgb = rgbaBuffer(image)
    var out = [UInt8](repeating: 0, count: w * h * 4)
    for i in 0..<(w * h) {
        let r = Double(rgb[i * 4]), g = Double(rgb[i * 4 + 1]), b = Double(rgb[i * 4 + 2])
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        var t = (lum - 7.0) / (22.0 - 7.0)
        t = min(max(t, 0.0), 1.0)
        let a = UInt8((t * t * (3.0 - 2.0 * t) * 255.0).rounded())
        out[i * 4] = a
        out[i * 4 + 1] = a
        out[i * 4 + 2] = a
        out[i * 4 + 3] = a
    }
    var result: CGImage?
    out.withUnsafeMutableBytes { raw in
        guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fatalError("无法创建单色层")
        }
        result = ctx.makeImage()
    }
    return result!
}

/// 自适应图标前景层：108dp 画布，主体完整落在 66dp 安全圆内（半径 33dp）。
func renderAdaptiveForeground(density: CGFloat, master: CGImage) -> CGImage {
    let px = Int((108 * density).rounded())
    let ctx = makeContext(width: px, height: px)
    ctx.setFillColor(bgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: px, height: px))
    drawArt(ctx: ctx, image: master,
            centerX: CGFloat(px) / 2, centerY: CGFloat(px) / 2,
            contentRadius: 33 * density)
    return ctx.makeImage()!
}

/// 自适应图标单色层：透明底 + 剪影，几何与前景层一致。
func renderAdaptiveMonochrome(density: CGFloat, mono: CGImage) -> CGImage {
    let px = Int((108 * density).rounded())
    let ctx = makeContext(width: px, height: px)
    drawArt(ctx: ctx, image: mono,
            centerX: CGFloat(px) / 2, centerY: CGFloat(px) / 2,
            contentRadius: 33 * density)
    return ctx.makeImage()!
}

/// 旧版图标（API 24-25）：方形（圆角 20%）或圆形，主体占直径 90%。
func renderLegacy(size: Int, round: Bool, master: CGImage) -> CGImage {
    let s = CGFloat(size)
    let ctx = makeContext(width: size, height: size)
    let full = CGRect(x: 0, y: 0, width: s, height: s)
    let path: CGPath = round
        ? CGPath(ellipseIn: full, transform: nil)
        : CGPath(roundedRect: full, cornerWidth: s * 0.2, cornerHeight: s * 0.2, transform: nil)
    ctx.addPath(path)
    ctx.setFillColor(bgColor)
    ctx.fillPath()
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    drawArt(ctx: ctx, image: master,
            centerX: s / 2, centerY: s / 2,
            contentRadius: s * 0.45)
    ctx.restoreGState()
    return ctx.makeImage()!
}

/// Play 商店 512×512 图标：完整方形（由商店统一裁切），主体占直径 84%。
func renderStoreIcon(size: Int, master: CGImage) -> CGImage {
    let s = CGFloat(size)
    let ctx = makeContext(width: size, height: size)
    ctx.setFillColor(bgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
    drawArt(ctx: ctx, image: master,
            centerX: s / 2, centerY: s / 2,
            contentRadius: s * 0.42)
    return ctx.makeImage()!
}

// MARK: - 生成

let master = loadPNG(srcURL)
print("源图：\(srcURL.path)（\(master.width)×\(master.height)）")

let densities: [(name: String, scale: CGFloat)] = [
    ("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4),
]
let legacySizes: [(name: String, px: Int)] = [
    ("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192),
]

let mono = makeMonochromeSource(master)

for (name, scale) in densities {
    let dir = resRoot.appendingPathComponent("mipmap-\(name)")
    writePNG(renderAdaptiveForeground(density: scale, master: master),
             to: dir.appendingPathComponent("ic_launcher_foreground.png"))
    writePNG(renderAdaptiveMonochrome(density: scale, mono: mono),
             to: dir.appendingPathComponent("ic_launcher_monochrome.png"))
}

for (name, px) in legacySizes {
    let dir = resRoot.appendingPathComponent("mipmap-\(name)")
    writePNG(renderLegacy(size: px, round: false, master: master),
             to: dir.appendingPathComponent("ic_launcher.png"))
    writePNG(renderLegacy(size: px, round: true, master: master),
             to: dir.appendingPathComponent("ic_launcher_round.png"))
}

writePNG(renderStoreIcon(size: 512, master: master),
         to: designRoot.appendingPathComponent("play_store_icon_512.png"))

print("完成。")
