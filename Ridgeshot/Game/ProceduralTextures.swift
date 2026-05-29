import UIKit
import RidgeshotCore
import CoreGraphics

/// Procedurally drawn textures — kept minimal for the low-poly style.

/// ISSF-style rifle paper target: white card with a solid black aiming
/// bull surrounded by thin concentric scoring rings. NOT the colored
/// marksman face — Ridgeshot is a rifle game, this is the standardized
/// schematic used in Olympic rifle and air-rifle events.
///
/// Layout:
///   * Rings 1–6: thin black lines on white outside the bull
///   * Rings 7–10: live INSIDE the solid black aiming bull, rendered
///     as faint light-gray rings so the inner scoring boundaries are
///     still readable up-close
///   * 10-ring: a small white circle so the 10 visually pops on the
///     black bull
///   * Tiny white X dot at dead center for the tiebreaker
enum OlympicFaceMaker {
    /// Cache keyed by the requested pixel size. There's only one Olympic
    /// face shape and `TargetGeometry.olympicNode` always asks for the
    /// same size, so this collapses to a single cached entry after the
    /// first match. Accessed only from the SceneKit build path, which
    /// runs on the main thread — marked `nonisolated(unsafe)` so the
    /// nonisolated SCNScene init that calls into `TargetGeometry` can
    /// touch it without a thread hop.
    nonisolated(unsafe) private static var cache: [Int: UIImage] = [:]

    static func image(size: CGFloat) -> UIImage {
        let intKey = Int(size.rounded())
        if let cached = cache[intKey] { return cached }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let result = renderer.image { ctx in
            let cg = ctx.cgContext

            // White paper card
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: size, height: size))

            let center = CGPoint(x: size / 2, y: size / 2)
            let maxR = size * 0.46          // outermost scoring ring (ring 1)
            let blackBullR = maxR * 0.40    // black aiming disc covers rings 7–10

            // Outer scoring rings 1–6 — thin black on white.
            cg.setStrokeColor(UIColor.black.cgColor)
            cg.setLineWidth(max(1, maxR * 0.005))
            for ring in 1...6 {
                let r = maxR * CGFloat(ring) / 10.0
                cg.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            }
            // Card boundary ring — slightly heavier line.
            cg.setLineWidth(max(1.5, maxR * 0.008))
            cg.strokeEllipse(in: CGRect(x: center.x - maxR, y: center.y - maxR, width: maxR * 2, height: maxR * 2))

            // Solid black aiming bull (rings 7–10 land inside this).
            cg.setFillColor(UIColor.black.cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - blackBullR, y: center.y - blackBullR, width: blackBullR * 2, height: blackBullR * 2))

            // Faint inner rings 7–9 within the black bull — light gray so the
            // boundaries are still discernible from a few yards away.
            cg.setStrokeColor(UIColor(white: 0.78, alpha: 0.7).cgColor)
            cg.setLineWidth(max(1, maxR * 0.004))
            for ring in 7...9 {
                let r = maxR * CGFloat(ring) / 10.0
                cg.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            }

            // 10-ring — small WHITE outline so the 10 pops against the bull.
            let r10 = maxR * 0.10
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
            cg.setLineWidth(max(1, maxR * 0.006))
            cg.strokeEllipse(in: CGRect(x: center.x - r10, y: center.y - r10, width: r10 * 2, height: r10 * 2))

            // Tiny white X dot at dead-center.
            let xR = maxR * 0.018
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - xR, y: center.y - xR, width: xR * 2, height: xR * 2))
        }
        cache[intKey] = result
        return result
    }
}

enum AnimalKillZoneMaker {

    /// Cached patches keyed by the rendering parameters (size + hit
    /// diameter + heart UV). `TargetGeometry` rebuilds the face node for
    /// every station change, so without a cache the same 256-512 px
    /// image was being generated dozens of times per match. The
    /// parameter set is fully deterministic per `TargetKind`, so the
    /// cache hit-rate after the first station of each kind is 100%.
    /// See `OlympicFaceMaker.cache` for the same nonisolated(unsafe)
    /// rationale — touched only from the main-thread SCNScene build.
    nonisolated(unsafe) private static var cache: [String: UIImage] = [:]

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
        let key = String(
            format: "%.3f|%.3f|%.3f|%.3f|%.3f",
            Double(bodyLengthMeters), Double(bodyHeightMeters),
            Double(hitDiameterMeters), Double(heartUVX), Double(heartUVY)
        )
        if let cached = cache[key] { return cached }
        // Keep pixel density roughly uniform across animals (≈ 512 px / metre).
        let pxPerMetre: CGFloat = 512
        let imageW = max(64, bodyLengthMeters * pxPerMetre).rounded()
        let imageH = max(64, bodyHeightMeters * pxPerMetre).rounded()

        _ = coatColor   // no longer used — patch is transparent outside the rings

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: imageW, height: imageH))
        let img = renderer.image { ctx in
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
        cache[key] = img
        return img
    }
}

enum SkyMaker {
    /// Cache of already-rendered sky gradients keyed by their two-colour
    /// stops. The procedural sky is purely a function of `palette.skyTop`
    /// and `palette.skyHorizon`, and DeterministicRange picks a single
    /// (theme, timeOfDay) per match — so every station in a match resolves
    /// to the SAME sky image. Caching skips a 64 × 1024 UIGraphicsImage
    /// render on every station change AND on every rematch of the same
    /// theme/timeOfDay. Cache stays bounded by the small palette × time-
    /// of-day product (single-digit entries). Main-thread-only access
    /// (see `OlympicFaceMaker.cache` for the same rationale).
    nonisolated(unsafe) private static var cache: [String: UIImage] = [:]

    /// Clean two-stop sky gradient. No clouds, no sun disc — flat aesthetic.
    static func skyImage(palette: Palette) -> UIImage {
        let key = "\(rgbaKey(palette.skyTop))-\(rgbaKey(palette.skyHorizon))"
        if let cached = cache[key] { return cached }

        let width: CGFloat = 64
        let height: CGFloat = 1024
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let colors = [palette.skyTop.cgColor, palette.skyHorizon.cgColor] as CFArray
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 1]
            )!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])
        }
        cache[key] = img
        return img
    }

    /// Stable cache key for a UIColor — getRed/getGreen/getBlue/getAlpha
    /// gives a value-equal float quad we can format into a short string.
    /// Cheap (no allocations beyond the 4 floats + the format string).
    @inline(__always)
    private static func rgbaKey(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%.3f,%.3f,%.3f,%.3f", r, g, b, a)
    }
}
