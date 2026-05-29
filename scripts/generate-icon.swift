#!/usr/bin/env swift
//
// scripts/generate-icon.swift
//
// Renders the Ridgeshot app icon as a 1024×1024 PNG and writes it to
// Ridgeshot/Assets.xcassets/AppIcon.appiconset/icon-1024.png (plus every
// other size Apple expects, including iMessage 4:3 letterbox slots).
//
// Design: a Christmas-tree reticle etched in bone cream with a brass
// illuminated center dot, set against a dusk sky gradient and a dark
// charcoal-green ridgeline silhouette. Pure code so it's deterministic,
// regenerable, and tweakable.
//
// Run:  swift scripts/generate-icon.swift
//

import AppKit
import CoreGraphics
import Foundation

// MARK: - Color palette

private let teal     = NSColor(red: 0.10, green: 0.18, blue: 0.26, alpha: 1)
private let indigo   = NSColor(red: 0.18, green: 0.20, blue: 0.32, alpha: 1)
private let purple   = NSColor(red: 0.32, green: 0.22, blue: 0.42, alpha: 1)
private let rose     = NSColor(red: 0.62, green: 0.36, blue: 0.34, alpha: 1)
private let amber    = NSColor(red: 0.86, green: 0.55, blue: 0.30, alpha: 1)
private let sunHot   = NSColor(red: 0.98, green: 0.78, blue: 0.46, alpha: 0.95)
private let sunFade  = NSColor(red: 0.86, green: 0.45, blue: 0.22, alpha: 0.00)
private let ridge    = NSColor(red: 0.06, green: 0.10, blue: 0.09, alpha: 1)
private let bone     = NSColor(red: 0.94, green: 0.92, blue: 0.84, alpha: 1)
private let brass    = NSColor(red: 0.92, green: 0.70, blue: 0.32, alpha: 1)
private let brassHot = NSColor(red: 1.00, green: 0.95, blue: 0.78, alpha: 1)
private let brassGlow = NSColor(red: 0.95, green: 0.62, blue: 0.20, alpha: 0.75)
private let brassFade = NSColor(red: 0.95, green: 0.62, blue: 0.20, alpha: 0.00)

// MARK: - Render

func render(into cg: CGContext, size: CGFloat) {

    // ── Dusk sky (5-stop linear, bottom→top so amber sits low) ──
    let sky = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [amber.cgColor, rose.cgColor, purple.cgColor, indigo.cgColor, teal.cgColor] as CFArray,
        locations: [0, 0.22, 0.45, 0.70, 1]
    )!
    cg.drawLinearGradient(
        sky,
        start: CGPoint(x: size / 2, y: 0),
        end: CGPoint(x: size / 2, y: size),
        options: []
    )

    // ── Setting sun — soft amber radial low in the frame ──
    let sunCenter = CGPoint(x: size * 0.50, y: size * 0.22)
    let sunGrad = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [sunHot.cgColor, sunFade.cgColor] as CFArray,
        locations: [0, 1]
    )!
    cg.drawRadialGradient(
        sunGrad,
        startCenter: sunCenter,
        startRadius: 0,
        endCenter: sunCenter,
        endRadius: size * 0.40,
        options: []
    )

    // ── Ridgeline silhouette across the bottom ──
    cg.setFillColor(ridge.cgColor)
    let ridgePath = CGMutablePath()
    ridgePath.move(to: CGPoint(x: 0, y: 0))
    ridgePath.addLine(to: CGPoint(x: 0, y: size * 0.20))
    let peaks: [(x: CGFloat, y: CGFloat)] = [
        (0.08, 0.24), (0.18, 0.17), (0.30, 0.27),
        (0.42, 0.20), (0.55, 0.29), (0.68, 0.19),
        (0.80, 0.25), (0.92, 0.21), (1.00, 0.24)
    ]
    for p in peaks {
        ridgePath.addLine(to: CGPoint(x: size * p.x, y: size * p.y))
    }
    ridgePath.addLine(to: CGPoint(x: size, y: 0))
    ridgePath.closeSubpath()
    cg.addPath(ridgePath)
    cg.fillPath()

    // ── Christmas-tree reticle ──
    let center = CGPoint(x: size / 2, y: size / 2)

    cg.setStrokeColor(bone.cgColor)
    cg.setLineCap(.round)

    // Crosshair: horizontal + vertical with a small gap at center.
    let crossLen: CGFloat = size * 0.30
    let crossGap: CGFloat = size * 0.04
    let crossWidth: CGFloat = size * 0.012

    cg.setLineWidth(crossWidth)
    // Left
    cg.move(to: CGPoint(x: center.x - crossLen, y: center.y))
    cg.addLine(to: CGPoint(x: center.x - crossGap, y: center.y))
    cg.strokePath()
    // Right
    cg.move(to: CGPoint(x: center.x + crossGap, y: center.y))
    cg.addLine(to: CGPoint(x: center.x + crossLen, y: center.y))
    cg.strokePath()
    // Up (shorter — the tree extends DOWN as the focal feature)
    cg.move(to: CGPoint(x: center.x, y: center.y + crossGap))
    cg.addLine(to: CGPoint(x: center.x, y: center.y + crossLen * 0.55))
    cg.strokePath()
    // Down (continues into the tree)
    cg.move(to: CGPoint(x: center.x, y: center.y - crossGap))
    cg.addLine(to: CGPoint(x: center.x, y: center.y - crossLen))
    cg.strokePath()

    // ── Christmas-tree hashes BELOW center (5 rows, widening windage) ──
    cg.setLineWidth(size * 0.010)
    let rowSpacing = size * 0.055
    for i in 1...5 {
        let y = center.y - CGFloat(i) * rowSpacing
        let halfHash = size * 0.030 + CGFloat(i - 1) * (size * 0.012)

        // Main horizontal hash
        cg.move(to: CGPoint(x: center.x - halfHash, y: y))
        cg.addLine(to: CGPoint(x: center.x + halfHash, y: y))
        cg.strokePath()

        // Windage ticks fanning OUT past the hash for rows ≥ 2
        if i >= 2 {
            for t in 1...i {
                let dx = halfHash + CGFloat(t) * (size * 0.022)
                cg.move(to: CGPoint(x: center.x + dx, y: y - size * 0.010))
                cg.addLine(to: CGPoint(x: center.x + dx, y: y + size * 0.010))
                cg.strokePath()
                cg.move(to: CGPoint(x: center.x - dx, y: y - size * 0.010))
                cg.addLine(to: CGPoint(x: center.x - dx, y: y + size * 0.010))
                cg.strokePath()
            }
        }
    }

    // ── Brass illuminated center dot with glow ──
    let dotR: CGFloat = size * 0.024
    // Soft outer glow
    let glow = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [brassGlow.cgColor, brassFade.cgColor] as CFArray,
        locations: [0, 1]
    )!
    cg.drawRadialGradient(
        glow,
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: dotR * 4.5,
        options: []
    )
    // Bright dot
    cg.setFillColor(brass.cgColor)
    cg.fillEllipse(in: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))
    // Hot specular highlight (offset up-left)
    let specR = dotR * 0.42
    cg.setFillColor(brassHot.cgColor)
    cg.fillEllipse(in: CGRect(
        x: center.x - specR - dotR * 0.18,
        y: center.y - specR + dotR * 0.18,
        width: specR * 2, height: specR * 2
    ))

    // ── Outer rim — subtle highlight so the icon lifts off the canvas ──
    let rim = CGRect(x: 1, y: 1, width: size - 2, height: size - 2)
    cg.setStrokeColor(NSColor(white: 1, alpha: 0.06).cgColor)
    cg.setLineWidth(2)
    cg.addPath(CGPath(roundedRect: rim, cornerWidth: 0, cornerHeight: 0, transform: nil))
    cg.strokePath()
}

// MARK: - PNG output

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

/// Write a non-square (4:3) icon used for iMessage app icons. Renders the
/// square art centered horizontally and letterboxes with a deep-teal fill
/// so the bars match the icon's dusk top.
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

    let renderSize = CGFloat(min(width, height))
    let xOffset = (CGFloat(width) - renderSize) / 2

    let ns = NSGraphicsContext(cgContext: cg, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ns
    cg.setFillColor(teal.cgColor)
    cg.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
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

// MARK: - Driver

func generateAll() {
    let scriptPath = CommandLine.arguments[0]
    let scriptURL = URL(fileURLWithPath: scriptPath)
    let projectRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()

    // App icon set (square)
    let appIconDir = projectRoot
        .appendingPathComponent("Ridgeshot")
        .appendingPathComponent("Assets.xcassets")
        .appendingPathComponent("AppIcon.appiconset")
    try? FileManager.default.createDirectory(at: appIconDir, withIntermediateDirectories: true)

    let appSizes: [(Int, String)] = [
        (40,   "icon-20@2x.png"),
        (60,   "icon-20@3x.png"),
        (58,   "icon-29@2x.png"),
        (87,   "icon-29@3x.png"),
        (80,   "icon-40@2x.png"),
        (120,  "icon-40@3x.png"),
        (120,  "icon-60@2x.png"),
        (180,  "icon-60@3x.png"),
        (20,   "icon-20.png"),
        (29,   "icon-29.png"),
        (40,   "icon-40.png"),
        (76,   "icon-76.png"),
        (152,  "icon-152.png"),
        (167,  "icon-167.png"),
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

    // iMessage icon set (4:3 letterbox)
    let msgIconDir = projectRoot
        .appendingPathComponent("RidgeshotMessages")
        .appendingPathComponent("Assets.xcassets")
        .appendingPathComponent("iMessage App Icon.stickersiconset")
    try? FileManager.default.createDirectory(at: msgIconDir, withIntermediateDirectories: true)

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
