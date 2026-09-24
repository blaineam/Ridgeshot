import UIKit
import RidgeshotCore

/// Renders the bubble preview image — score panel + atmospheric backdrop.
///
/// Layout note: iMessage stamps the app's icon onto the TOP-LEFT corner of
/// the bubble. The icon is ~60pt at conversation-list size, but with the
/// bubble's own padding the obscured area is roughly the top-left 96×96pt
/// of the layout image. We reserve that corner (no title text, no rings)
/// and place all content offset to the right and down so the "Pin" in
/// "Ridgeshot" isn't covered.
enum MessageImageBuilder {

    /// Top-left reserved zone where iMessage paints the app icon. Avoid
    /// drawing anything important here.
    private static let iconReserveSize: CGFloat = 96

    static func image(for match: Match) -> UIImage {
        let size = CGSize(width: 540, height: 360)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext

            // 1) Dusk sky gradient — same stops as the main menu so a
            // Ridgeshot bubble in a conversation reads as a window onto the
            // ridgeline at last light: deep teal → purple band → warm amber.
            let skyColors = [
                UIColor(red: 0.10, green: 0.18, blue: 0.26, alpha: 1).cgColor,
                UIColor(red: 0.18, green: 0.20, blue: 0.32, alpha: 1).cgColor,
                UIColor(red: 0.32, green: 0.22, blue: 0.42, alpha: 1).cgColor,
                UIColor(red: 0.62, green: 0.36, blue: 0.34, alpha: 1).cgColor,
                UIColor(red: 0.86, green: 0.55, blue: 0.30, alpha: 1).cgColor
            ] as CFArray
            let skyGradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: skyColors,
                locations: [0.0, 0.42, 0.66, 0.86, 1.0]
            )!
            cg.drawLinearGradient(skyGradient, start: .zero,
                                  end: CGPoint(x: 0, y: size.height), options: [])

            // 2) Setting sun — soft warm radial low against the horizon.
            let sunCenter = CGPoint(x: size.width * 0.32, y: size.height * 0.80)
            let sunGradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    UIColor(red: 0.98, green: 0.78, blue: 0.46, alpha: 1).cgColor,
                    UIColor(red: 0.86, green: 0.45, blue: 0.22, alpha: 0).cgColor
                ] as CFArray,
                locations: [0, 1]
            )!
            cg.drawRadialGradient(sunGradient,
                                  startCenter: sunCenter, startRadius: 4,
                                  endCenter: sunCenter, endRadius: 130, options: [])

            // 3) Charcoal-green ridgeline silhouettes — far, then near.
            drawMountainBand(in: cg, size: size, baseY: 0.78, amplitude: 0.07,
                             color: UIColor(red: 0.20, green: 0.26, blue: 0.28, alpha: 1),
                             peaks: 7, seed: 11)
            drawMountainBand(in: cg, size: size, baseY: 0.84, amplitude: 0.10,
                             color: UIColor(red: 0.11, green: 0.17, blue: 0.16, alpha: 1),
                             peaks: 6, seed: 27)

            // 4) Foreground forest ridge — anchors the bottom of the
            // composition with deep charcoal-green.
            drawForegroundHill(in: cg, size: size,
                               color: UIColor(red: 0.06, green: 0.10, blue: 0.09, alpha: 1))

            // 5) Bullseye on the right — small thematic bullseye floating
            // in the middle-right "distance".
            drawBullseye(in: cg,
                         center: CGPoint(x: size.width - 90, y: size.height * 0.40),
                         outerRadius: 44)

            // 6) Title — shifted RIGHT past the icon reserve zone, brass
            // underglow + orange gradient body. Position chosen so the "P"
            // starts at x ≈ iconReserveSize + 16 = 112pt; iMessage's
            // top-left icon paints up to ~96pt and never bleeds into this.
            let titleOriginX: CGFloat = iconReserveSize + 16
            let titleOriginY: CGFloat = 26
            drawTitle(in: ctx, originX: titleOriginX, originY: titleOriginY)

            // 7) Tagline under the title.
            let taglineAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 13, weight: .heavy),
                .foregroundColor: UIColor.white.withAlphaComponent(0.78),
                .kern: 4
            ]
            "1V1 MARKSMAN".draw(at: CGPoint(x: titleOriginX + 4, y: titleOriginY + 50),
                               withAttributes: taglineAttrs)

            // 8) Score panel — bottom of the bubble.
            drawScorePanel(in: ctx, match: match, size: size)
        }
    }

    // MARK: - Building blocks

    private static func drawTitle(in ctx: UIGraphicsImageRendererContext,
                                  originX: CGFloat, originY: CGFloat) {
        let cg = ctx.cgContext
        let title = "RIDGESHOT"

        // Soft brass underglow (a blurred copy drawn first).
        cg.saveGState()
        cg.setShadow(
            offset: .zero, blur: 18,
            color: UIColor(red: 0.78, green: 0.58, blue: 0.28, alpha: 0.85).cgColor
        )
        let glowAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 38, weight: .black),
            .foregroundColor: UIColor(red: 0.78, green: 0.58, blue: 0.28, alpha: 0.6),
            .kern: 6
        ]
        title.draw(at: CGPoint(x: originX, y: originY), withAttributes: glowAttrs)
        cg.restoreGState()

        // Body — bone-cream top layer (the "highlight" pass on the brass).
        // UIKit doesn't have native gradient text, so we approximate the
        // bone→brass→copper gradient by stacking three coloured passes.
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 38, weight: .black),
            .foregroundColor: UIColor(red: 0.94, green: 0.92, blue: 0.84, alpha: 1),
            .kern: 6
        ]
        title.draw(at: CGPoint(x: originX, y: originY), withAttributes: bodyAttrs)

        // Drop shadow under the body text — copper lower layer for the
        // gradient illusion + legibility against the sky.
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: 2), blur: 1,
                     color: UIColor.black.withAlphaComponent(0.55).cgColor)
        let topAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 38, weight: .black),
            .foregroundColor: UIColor(red: 0.62, green: 0.40, blue: 0.20, alpha: 1),
            .kern: 6
        ]
        title.draw(at: CGPoint(x: originX, y: originY + 4), withAttributes: topAttrs)
        cg.restoreGState()
    }

    private static func drawScorePanel(in ctx: UIGraphicsImageRendererContext,
                                       match: Match, size: CGSize) {
        let cg = ctx.cgContext

        // Translucent dark strip at the bottom so the score is legible
        // over the foreground hill.
        let stripRect = CGRect(x: 0, y: size.height - 130,
                               width: size.width, height: 130)
        cg.setFillColor(UIColor.black.withAlphaComponent(0.25).cgColor)
        cg.fill(stripRect)

        // Score-only readout. We deliberately DON'T draw player display
        // names ("You" / "Challenger") here — the bubble image is shared
        // across both ends of the conversation and there's no way to
        // render it per-viewer, so any name would read backwards on one
        // side. The in-drawer landing UI is where each viewer sees their
        // own perspective.
        let p1Score = match.score(for: .one)
        let p2Score = match.score(for: .two)
        let leading = p1Score >= p2Score
        // Brass highlight for the leading side, bone-cream for trailing.
        let brass = UIColor(red: 0.78, green: 0.58, blue: 0.28, alpha: 1)
        let bone = UIColor(red: 0.94, green: 0.92, blue: 0.84, alpha: 1)
        let p1Color = leading ? brass : bone
        let p2Color = (!leading || p2Score > p1Score) ? brass : bone

        let scoreFont = UIFont.systemFont(ofSize: 44, weight: .black)
        let scoreAttrs1: [NSAttributedString.Key: Any] = [
            .font: scoreFont, .foregroundColor: p1Color
        ]
        let scoreAttrs2: [NSAttributedString.Key: Any] = [
            .font: scoreFont, .foregroundColor: p2Color
        ]
        let vsAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 18, weight: .heavy),
            .foregroundColor: UIColor.white.withAlphaComponent(0.55)
        ]

        let baseY: CGFloat = size.height - 92
        let p1ScoreX: CGFloat = 28
        let vsX: CGFloat = size.width / 2 - 14
        let p2ScoreStr = "\(p2Score)"
        let p2ScoreWidth = (p2ScoreStr as NSString).size(withAttributes: scoreAttrs2).width

        "\(p1Score)".draw(at: CGPoint(x: p1ScoreX, y: baseY),
                          withAttributes: scoreAttrs1)
        "vs".draw(at: CGPoint(x: vsX, y: baseY + 18), withAttributes: vsAttrs)
        p2ScoreStr.draw(at: CGPoint(x: size.width - 28 - p2ScoreWidth, y: baseY),
                        withAttributes: scoreAttrs2)

        // End info + prompt — small caption beneath the scores.
        let captionAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: UIColor.white.withAlphaComponent(0.6)
        ]
        let promptAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 13, weight: .heavy),
            .foregroundColor: UIColor(red: 0.78, green: 0.58, blue: 0.28, alpha: 1)
        ]
        let endLine = String(localized: "End \(match.endIndex + 1)/\(match.format.endsCount) · \(match.format.displayName)")
        let endSize = (endLine as NSString).size(withAttributes: captionAttrs)
        endLine.draw(at: CGPoint(x: (size.width - endSize.width) / 2,
                                 y: size.height - 38),
                     withAttributes: captionAttrs)
        let prompt = String(localized: "TAP TO TAKE YOUR TURN")
        let promptSize = (prompt as NSString).size(withAttributes: promptAttrs)
        prompt.draw(at: CGPoint(x: (size.width - promptSize.width) / 2,
                                y: size.height - 20),
                    withAttributes: promptAttrs)
    }

    private static func drawBullseye(in cg: CGContext, center: CGPoint,
                                     outerRadius: CGFloat) {
        // Christmas-tree rifle reticle — bone-cream etched crosshair with
        // yardage hashes below center, brass illuminated dot. Matches the
        // MenuReticle on the main menu so the bubble preview and the app
        // home screen share the same visual identity.
        let etch = UIColor(red: 0.94, green: 0.92, blue: 0.84, alpha: 0.92)
        let brass = UIColor(red: 0.92, green: 0.70, blue: 0.32, alpha: 1)
        let brassGlow = UIColor(red: 0.95, green: 0.62, blue: 0.20, alpha: 0.55)

        // Drop a soft brass underglow first so the reticle pops off the
        // dusk background like an illuminated scope picture.
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: 3), blur: 10,
                     color: brassGlow.cgColor)
        cg.setFillColor(brassGlow.cgColor)
        cg.fillEllipse(in: CGRect(x: center.x - outerRadius * 0.55,
                                  y: center.y - outerRadius * 0.55,
                                  width: outerRadius * 1.10,
                                  height: outerRadius * 1.10))
        cg.restoreGState()

        // Etched crosshair with a gap at center.
        cg.setStrokeColor(etch.cgColor)
        cg.setLineCap(.round)
        let crossLen = outerRadius * 0.78
        let crossGap = outerRadius * 0.12
        cg.setLineWidth(max(1.5, outerRadius * 0.045))
        // Horizontal hair, gap at center.
        cg.move(to: CGPoint(x: center.x - crossLen, y: center.y))
        cg.addLine(to: CGPoint(x: center.x - crossGap, y: center.y))
        cg.strokePath()
        cg.move(to: CGPoint(x: center.x + crossGap, y: center.y))
        cg.addLine(to: CGPoint(x: center.x + crossLen, y: center.y))
        cg.strokePath()
        // Vertical hair — short above, longer below to make room for the tree.
        cg.move(to: CGPoint(x: center.x, y: center.y - crossLen * 0.55))
        cg.addLine(to: CGPoint(x: center.x, y: center.y - crossGap))
        cg.strokePath()
        cg.move(to: CGPoint(x: center.x, y: center.y + crossGap))
        cg.addLine(to: CGPoint(x: center.x, y: center.y + crossLen))
        cg.strokePath()

        // Christmas-tree hashes BELOW center, widening with windage ticks.
        cg.setLineWidth(max(1, outerRadius * 0.035))
        let rowSpacing = outerRadius * 0.18
        for i in 1...4 {
            let y = center.y + CGFloat(i) * rowSpacing
            let halfHash = outerRadius * 0.12 + CGFloat(i - 1) * outerRadius * 0.05
            cg.move(to: CGPoint(x: center.x - halfHash, y: y))
            cg.addLine(to: CGPoint(x: center.x + halfHash, y: y))
            cg.strokePath()
            if i >= 2 {
                for t in 1...i {
                    let dx = halfHash + CGFloat(t) * outerRadius * 0.07
                    cg.setLineWidth(max(0.8, outerRadius * 0.025))
                    cg.move(to: CGPoint(x: center.x + dx, y: y - outerRadius * 0.025))
                    cg.addLine(to: CGPoint(x: center.x + dx, y: y + outerRadius * 0.025))
                    cg.strokePath()
                    cg.move(to: CGPoint(x: center.x - dx, y: y - outerRadius * 0.025))
                    cg.addLine(to: CGPoint(x: center.x - dx, y: y + outerRadius * 0.025))
                    cg.strokePath()
                    cg.setLineWidth(max(1, outerRadius * 0.035))
                }
            }
        }

        // Brass illuminated center dot.
        let dotR = outerRadius * 0.10
        cg.setFillColor(brass.cgColor)
        cg.fillEllipse(in: CGRect(x: center.x - dotR, y: center.y - dotR,
                                  width: dotR * 2, height: dotR * 2))
    }

    private static func drawMountainBand(in cg: CGContext, size: CGSize,
                                         baseY: CGFloat, amplitude: CGFloat,
                                         color: UIColor, peaks: Int, seed: UInt64) {
        var rng = SeededRNG(seed: seed)
        let baseLine = size.height * baseY
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -2, y: size.height + 4))
        path.addLine(to: CGPoint(x: -2, y: baseLine))
        let segments = peaks * 2
        for i in 0...segments {
            let x = size.width * CGFloat(i) / CGFloat(segments)
            let isPeak = !i.isMultiple(of: 2)
            let jitter = CGFloat(Double.random(in: 0.5...1.0, using: &rng))
            let y = isPeak
                ? baseLine - amplitude * size.height * jitter
                : baseLine + CGFloat.random(in: -3...3)
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: size.width + 2, y: baseLine))
        path.addLine(to: CGPoint(x: size.width + 2, y: size.height + 4))
        path.closeSubpath()
        cg.setFillColor(color.cgColor)
        cg.addPath(path)
        cg.fillPath()
    }

    private static func drawForegroundHill(in cg: CGContext, size: CGSize,
                                           color: UIColor) {
        let h = size.height
        let w = size.width
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: h))
        path.addLine(to: CGPoint(x: 0, y: h * 0.88))
        path.addCurve(
            to: CGPoint(x: w, y: h * 0.87),
            control1: CGPoint(x: w * 0.35, y: h * 0.80),
            control2: CGPoint(x: w * 0.65, y: h * 0.94)
        )
        path.addLine(to: CGPoint(x: w, y: h))
        path.closeSubpath()
        cg.setFillColor(color.cgColor)
        cg.addPath(path)
        cg.fillPath()
    }
}
