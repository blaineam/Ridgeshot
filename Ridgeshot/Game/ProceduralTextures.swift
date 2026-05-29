import UIKit
import RidgeshotCore
import CoreGraphics

/// Procedurally drawn textures — kept minimal for the low-poly style.

enum OlympicFaceMaker {
    static func image(size: CGFloat) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: size, height: size))

            // From outside in: white, white, black, black, blue, blue, red, red, gold, gold
            let palette: [UIColor] = [
                .white, .white,
                .black, .black,
                UIColor(r: 28,  g: 96,  b: 200),
                UIColor(r: 28,  g: 96,  b: 200),
                UIColor(r: 220, g: 40,  b: 40),
                UIColor(r: 220, g: 40,  b: 40),
                UIColor(r: 252, g: 208, b: 48),
                UIColor(r: 252, g: 208, b: 48)
            ]
            let center = CGPoint(x: size / 2, y: size / 2)
            let maxR = size / 2
            for ring in 0..<10 {
                let r = maxR * CGFloat(10 - ring) / 10
                cg.setFillColor(palette[ring].cgColor)
                cg.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
                cg.setStrokeColor(UIColor.black.withAlphaComponent(0.35).cgColor)
                cg.setLineWidth(1.5)
                cg.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            }
            // Center X spot
            let xR = maxR * 0.06
            cg.setStrokeColor(UIColor.black.withAlphaComponent(0.6).cgColor)
            cg.setLineWidth(2)
            cg.move(to: CGPoint(x: center.x - xR, y: center.y))
            cg.addLine(to: CGPoint(x: center.x + xR, y: center.y))
            cg.move(to: CGPoint(x: center.x, y: center.y - xR))
            cg.addLine(to: CGPoint(x: center.x, y: center.y + xR))
            cg.strokePath()
        }
    }
}

enum AnimalKillZoneMaker {

    /// Renders the animal's broadside patch: an OPAQUE coat-colored rectangle
    /// (so the patch reads as part of the body, not a floating disc) with
    /// scoring rings painted at the heart's UV position. The patch is sized
    /// to match the body's broadside face (bodyL × bodyH) and is laid over
    /// the +Z face of the body box, so anything that "overflows" the body
    /// silhouette is naturally clipped by the box face boundary.
    ///
    /// Ring radii follow the same fractions as the scoring logic in
    /// RidgeshotCore.Scoring.animalScore so what the player aims at matches
    /// what they score: outer = 5-ring (kill-zone radius), 0.55×R = 8-ring,
    /// 0.22×R = 10-ring, 0.10×R = 11/X spot.
    static func paintedFaceImage(
        coatColor: UIColor,
        bodyLengthMeters: CGFloat,
        bodyHeightMeters: CGFloat,
        hitDiameterMeters: CGFloat,
        heartUVX: CGFloat,
        heartUVY: CGFloat
    ) -> UIImage {
        // Keep pixel density roughly uniform across animals (≈ 512 px / metre).
        let pxPerMetre: CGFloat = 512
        let imageW = max(64, bodyLengthMeters * pxPerMetre).rounded()
        let imageH = max(64, bodyHeightMeters * pxPerMetre).rounded()

        _ = coatColor   // no longer used — patch is transparent outside the rings

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: imageW, height: imageH))
        return renderer.image { ctx in
            let cg = ctx.cgContext

            // TRANSPARENT background: only the scoring rings are visible.
            // Everywhere else the patch is empty alpha, so the rounded
            // body composite (chest+rump+belly spheres) shows through.
            // Earlier this filled coat color across the whole patch and
            // overhung the body silhouette, producing the "giant square
            // covering the body" look the user reported.
            cg.clear(CGRect(x: 0, y: 0, width: imageW, height: imageH))

            // Scoring rings, centred at the heart UV position. Rings sized
            // proportional to hitDiameterMeters so the visible scoring
            // pattern matches the actual scoring math in
            // RidgeshotCore.Scoring.animalScore.
            let heartX = imageW * heartUVX
            let heartY = imageH * heartUVY
            let outerR = hitDiameterMeters * pxPerMetre / 2

            let rings: [(CGFloat, UIColor)] = [
                (outerR * 1.00, UIColor(r: 220, g: 160, b: 92)),  // 5-ring (tan)
                (outerR * 0.55, UIColor(r: 200, g: 120, b: 60)),  // 8-ring (russet)
                (outerR * 0.22, UIColor(r: 224, g: 48,  b: 32)),  // 10-ring (red)
                (outerR * 0.10, UIColor(r: 252, g: 220, b: 56))   // 11/X (gold)
            ]

            for (r, color) in rings {
                cg.setFillColor(color.cgColor)
                cg.fillEllipse(in: CGRect(x: heartX - r, y: heartY - r, width: r * 2, height: r * 2))
                // Thin dark outline around each ring so they read at distance.
                cg.setStrokeColor(UIColor.black.withAlphaComponent(0.55).cgColor)
                cg.setLineWidth(2)
                cg.strokeEllipse(in: CGRect(x: heartX - r, y: heartY - r, width: r * 2, height: r * 2))
            }
        }
    }
}

enum SkyMaker {
    /// Clean two-stop sky gradient. No clouds, no sun disc — flat aesthetic.
    static func skyImage(palette: Palette) -> UIImage {
        let width: CGFloat = 64
        let height: CGFloat = 1024
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let colors = [palette.skyTop.cgColor, palette.skyHorizon.cgColor] as CFArray
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 1]
            )!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])
        }
    }
}
