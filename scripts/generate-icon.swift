#!/usr/bin/env swift
//
// scripts/generate-icon.swift
//
// Renders the Ridgeshot app icon as a 1024×1024 PNG and writes it to
// Ridgeshot/Assets.xcassets/AppIcon.appiconset/icon-1024.png.
//
// Design: arrow piercing a stylized 5-ring bullseye against a deep navy field.
// Pure code so it's deterministic, regenerable, and tweakable.
//
// Run:  swift scripts/generate-icon.swift
//

import AppKit
import CoreGraphics
import Foundation

func render(into cg: CGContext, size: CGFloat) {

    // — Background: dark navy radial-vignette gradient ——————————————
    let bgGradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor(red: 0.10, green: 0.16, blue: 0.24, alpha: 1).cgColor,
            NSColor(red: 0.04, green: 0.07, blue: 0.12, alpha: 1).cgColor
        ] as CFArray,
        locations: [0, 1]
    )!
    cg.drawRadialGradient(
        bgGradient,
        startCenter: CGPoint(x: size / 2, y: size / 2),
        startRadius: 0,
        endCenter: CGPoint(x: size / 2, y: size / 2),
        endRadius: size * 0.72,
        options: []
    )

    // — Bullseye rings ————————————————————————————————————————————
    let center = CGPoint(x: size / 2, y: size / 2)
    let maxRadius: CGFloat = size * 0.38

    struct Ring { let frac: CGFloat; let color: NSColor }
    let rings: [Ring] = [
        Ring(frac: 1.00, color: NSColor(white: 1.00, alpha: 1)),                        // outer white
        Ring(frac: 0.82, color: NSColor(white: 0.10, alpha: 1)),                        // black
        Ring(frac: 0.64, color: NSColor(red: 0.10, green: 0.39, blue: 0.84, alpha: 1)), // blue
        Ring(frac: 0.46, color: NSColor(red: 0.86, green: 0.18, blue: 0.18, alpha: 1)), // red
        Ring(frac: 0.28, color: NSColor(red: 1.00, green: 0.78, blue: 0.18, alpha: 1))  // gold center
    ]
    for ring in rings {
        let r = maxRadius * ring.frac
        cg.setFillColor(ring.color.cgColor)
        cg.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        // hairline ring border
        cg.setStrokeColor(NSColor(white: 0, alpha: 0.18).cgColor)
        cg.setLineWidth(2.5)
        cg.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    }

    // Center X mark
    let xR: CGFloat = maxRadius * 0.07
    cg.setStrokeColor(NSColor(white: 0, alpha: 0.45).cgColor)
    cg.setLineWidth(4)
    cg.move(to: CGPoint(x: center.x - xR, y: center.y))
    cg.addLine(to: CGPoint(x: center.x + xR, y: center.y))
    cg.move(to: CGPoint(x: center.x, y: center.y - xR))
    cg.addLine(to: CGPoint(x: center.x, y: center.y + xR))
    cg.strokePath()

    // — Arrow piercing the gold ring at a 35° angle —————————————————————
    let arrowAngle: CGFloat = -.pi / 5.2                       // tilt
    let arrowLength: CGFloat = size * 0.78
    let arrowShaftRadius: CGFloat = size * 0.014

    cg.saveGState()
    cg.translateBy(x: center.x, y: center.y)
    cg.rotate(by: arrowAngle)

    // Arrow shaft (light gray to white gradient along the shaft for "metal" feel)
    let halfL = arrowLength / 2
    let shaftRect = CGRect(
        x: -halfL,
        y: -arrowShaftRadius,
        width: arrowLength,
        height: arrowShaftRadius * 2
    )
    let shaftGradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor(white: 0.92, alpha: 1).cgColor,
            NSColor(white: 0.78, alpha: 1).cgColor,
            NSColor(white: 0.95, alpha: 1).cgColor
        ] as CFArray,
        locations: [0, 0.5, 1]
    )!
    cg.saveGState()
    cg.addRect(shaftRect)
    cg.clip()
    cg.drawLinearGradient(
        shaftGradient,
        start: CGPoint(x: 0, y: -arrowShaftRadius),
        end: CGPoint(x: 0, y: arrowShaftRadius),
        options: []
    )
    cg.restoreGState()
    // shaft outline
    cg.setStrokeColor(NSColor(white: 0, alpha: 0.4).cgColor)
    cg.setLineWidth(1.5)
    cg.stroke(shaftRect)

    // — Arrowhead (broadhead) ——————————————————————————————————————
    let headLen: CGFloat = size * 0.10
    let headHalfW: CGFloat = size * 0.045
    let headTipX: CGFloat = halfL + headLen
    let headBackX: CGFloat = halfL - size * 0.005

    let headPath = CGMutablePath()
    headPath.move(to: CGPoint(x: headTipX, y: 0))
    headPath.addLine(to: CGPoint(x: headBackX, y: headHalfW))
    headPath.addLine(to: CGPoint(x: headBackX + size * 0.020, y: 0))
    headPath.addLine(to: CGPoint(x: headBackX, y: -headHalfW))
    headPath.closeSubpath()

    cg.setFillColor(NSColor(white: 0.18, alpha: 1).cgColor)
    cg.addPath(headPath)
    cg.fillPath()
    // head specular line
    cg.setStrokeColor(NSColor(white: 0.55, alpha: 0.7).cgColor)
    cg.setLineWidth(2)
    cg.move(to: CGPoint(x: headTipX, y: 0))
    cg.addLine(to: CGPoint(x: headBackX + size * 0.02, y: 0))
    cg.strokePath()

    // — Fletching (orange feathers at the nock end) ———————————————————
    let flStart = -halfL                                       // back of shaft
    let flLen: CGFloat = size * 0.13
    let flHalfH: CGFloat = size * 0.058

    func drawFletch(yMul: CGFloat, color: NSColor) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: flStart - flLen, y: 0))
        path.addLine(to: CGPoint(x: flStart - flLen * 0.55, y: flHalfH * yMul * 1.05))
        path.addLine(to: CGPoint(x: flStart + flLen * 0.18, y: flHalfH * yMul * 0.55))
        path.addLine(to: CGPoint(x: flStart + flLen * 0.10, y: 0))
        path.closeSubpath()
        cg.setFillColor(color.cgColor)
        cg.addPath(path)
        cg.fillPath()
    }
    // top vane (slightly muted), bottom vane (bright orange)
    drawFletch(yMul:  1.0, color: NSColor(red: 0.95, green: 0.55, blue: 0.10, alpha: 1))
    drawFletch(yMul: -1.0, color: NSColor(red: 1.00, green: 0.72, blue: 0.18, alpha: 1))
    // Nock notch
    cg.setStrokeColor(NSColor(white: 0.95, alpha: 1).cgColor)
    cg.setLineWidth(3)
    cg.move(to: CGPoint(x: flStart - flLen - size * 0.005, y: 0))
    cg.addLine(to: CGPoint(x: flStart - flLen * 0.55, y: 0))
    cg.strokePath()

    cg.restoreGState()

    // — Subtle bottom-left "shadow" of arrow on target for depth ————————
    // (skipped to keep the icon clean at small sizes)

    // — Outer rim highlight to lift the icon off the canvas ——————————————
    let rim = CGRect(x: 1, y: 1, width: size - 2, height: size - 2)
    cg.setStrokeColor(NSColor(white: 1, alpha: 0.06).cgColor)
    cg.setLineWidth(2)
    cg.addPath(CGPath(roundedRect: rim, cornerWidth: 0, cornerHeight: 0, transform: nil))
    cg.strokePath()

}

func writePNG(size: Int, filename: String, dir: URL) {
    let s = CGFloat(size)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let cg = CGContext(
        data: nil,
        width: size, height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { print("Context fail"); exit(1) }

    let ns = NSGraphicsContext(cgContext: cg, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ns
    render(into: cg, size: s)
    NSGraphicsContext.restoreGraphicsState()

    guard let cgImage = cg.makeImage() else { print("Image fail"); exit(1) }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        print("PNG encode failed"); exit(1)
    }
    let outURL = dir.appendingPathComponent(filename)
    do { try png.write(to: outURL); print("Wrote: \(outURL.lastPathComponent) (\(size)×\(size))") }
    catch { print("Write fail: \(error)"); exit(1) }
}

/// Write a non-square (4:3) icon — used for iMessage app icons.
/// We render the square icon into the larger dimension and centre-letterbox horizontally.
func writeWidePNG(width: Int, height: Int, filename: String, dir: URL) {
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let cg = CGContext(
        data: nil,
        width: width, height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { print("Context fail"); exit(1) }

    // Render the icon into the smaller dimension, centred horizontally.
    let renderSize = CGFloat(min(width, height))
    let xOffset = (CGFloat(width) - renderSize) / 2

    let ns = NSGraphicsContext(cgContext: cg, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ns
    // Fill the background dark navy first so the letterboxed edges aren't transparent.
    cg.setFillColor(NSColor(red: 0.05, green: 0.08, blue: 0.13, alpha: 1).cgColor)
    cg.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
    // Translate so render() draws into the centred square.
    cg.saveGState()
    cg.translateBy(x: xOffset, y: 0)
    render(into: cg, size: renderSize)
    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    guard let cgImage = cg.makeImage() else { print("Image fail"); exit(1) }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        print("PNG encode failed"); exit(1)
    }
    let outURL = dir.appendingPathComponent(filename)
    do {
        try png.write(to: outURL)
        print("Wrote: \(outURL.lastPathComponent) (\(width)×\(height))")
    } catch { print("Write fail: \(error)"); exit(1) }
}

func generateAll() {
    let scriptPath = CommandLine.arguments[0]
    let scriptURL = URL(fileURLWithPath: scriptPath)
    let projectRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()

    // — App icon set (square) ————————————————————————————————
    let appIconDir = projectRoot
        .appendingPathComponent("Ridgeshot")
        .appendingPathComponent("Assets.xcassets")
        .appendingPathComponent("AppIcon.appiconset")
    try? FileManager.default.createDirectory(at: appIconDir, withIntermediateDirectories: true)

    // (pixelSize, filename). Same square art rendered at every slot Apple
    // expects for a Universal app — iPhone @2x/@3x + iPad @1x/@2x. The 152
    // and 167 entries are the ones App Store Connect outright requires for
    // an iPad build; the rest (Settings/Notifications/Spotlight on iPad)
    // are optional but polish-worth.
    let appSizes: [(Int, String)] = [
        // iPhone
        (40,   "icon-20@2x.png"),
        (60,   "icon-20@3x.png"),
        (58,   "icon-29@2x.png"),
        (87,   "icon-29@3x.png"),
        (80,   "icon-40@2x.png"),
        (120,  "icon-40@3x.png"),
        (120,  "icon-60@2x.png"),
        (180,  "icon-60@3x.png"),
        // iPad
        (20,   "icon-20.png"),       // 20@1x
        (29,   "icon-29.png"),       // 29@1x
        (40,   "icon-40.png"),       // 40@1x
        (76,   "icon-76.png"),       // 76@1x
        (152,  "icon-152.png"),      // 76@2x  ← App Store requires this
        (167,  "icon-167.png"),      // 83.5@2x ← App Store requires this (iPad Pro)
        // App Store marketing
        (1024, "icon-1024.png")
    ]
    var written = Set<String>()
    for (sz, name) in appSizes {
        let key = "\(sz)x\(sz)"
        if written.contains(key) {
            let existing = appSizes.first(where: { $0.0 == sz })!.1
            let src = appIconDir.appendingPathComponent(existing)
            let dst = appIconDir.appendingPathComponent(name)
            _ = try? FileManager.default.removeItem(at: dst)
            try? FileManager.default.copyItem(at: src, to: dst)
            print("Copied: \(name) ← \(existing)")
            continue
        }
        writePNG(size: sz, filename: name, dir: appIconDir)
        written.insert(key)
    }

    // — iMessage icon set (4:3 letterbox) ————————————————————————
    let msgIconDir = projectRoot
        .appendingPathComponent("RidgeshotMessages")
        .appendingPathComponent("Assets.xcassets")
        .appendingPathComponent("iMessage App Icon.stickersiconset")
    try? FileManager.default.createDirectory(at: msgIconDir, withIntermediateDirectories: true)

    // (w, h, filename) — pixel sizes from Apple's iMessage app icon specs.
    // 29x22 is sticker-pack only; iMessage apps need the slots below.
    // 60x45 needs BOTH @2x (120x90) and @3x (180x135) — iPhone Pro models
    // rasterise the app drawer thumbnail at 3x.
    let msgSizes: [(Int, Int, String)] = [
        (54,   40,   "icon-27x20@2x.png"),
        (81,   60,   "icon-27x20@3x.png"),
        (64,   48,   "icon-32x24@2x.png"),
        (96,   72,   "icon-32x24@3x.png"),
        (120,  90,   "icon-60x45@2x.png"),
        (180,  135,  "icon-60x45@3x.png"),
        (134,  100,  "icon-67x50@2x.png"),
        (148,  110,  "icon-74x55@2x.png"),
        (1024, 768,  "icon-1024x768.png")
    ]
    for (w, h, name) in msgSizes {
        writeWidePNG(width: w, height: h, filename: name, dir: msgIconDir)
    }
}

generateAll()
