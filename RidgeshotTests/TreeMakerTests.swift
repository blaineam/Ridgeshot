import XCTest
import SceneKit
import RidgeshotCore
@testable import Ridgeshot

/// Scenery trees are pooled, flattened variants — the scene must not carry
/// hundreds of nodes/materials per tree (that was the round-end freeze and
/// the slow scope-in / rematch load).
@MainActor
final class TreeMakerTests: XCTestCase {

    func testForestTreesAreFlattenedAndShareGeometry() {
        let palette = Palette.forStation(theme: .forestClearing, timeOfDay: .noon)
        var geometries = Set<ObjectIdentifier>()
        for _ in 0..<40 {
            let tree = TreeMaker.vegetation(palette: palette, theme: .forestClearing, isFar: false)
            XCTAssertTrue(tree.childNodes.isEmpty, "tree should be a single flattened node")
            let geometry = try! XCTUnwrap(tree.geometry)
            XCTAssertLessThanOrEqual(geometry.elements.count, 6, "leaf cards must share materials")
            geometries.insert(ObjectIdentifier(geometry))
        }
        XCTAssertLessThanOrEqual(geometries.count, 5, "clones should share the pooled variants' geometry")
    }

    func testBushesAndDesertPlantsArePooled() {
        let palette = Palette.forStation(theme: .desertCanyon, timeOfDay: .noon)
        for _ in 0..<12 {
            XCTAssertTrue(TreeMaker.bush(palette: palette).childNodes.isEmpty)
            XCTAssertTrue(TreeMaker.deadBush(palette: palette).childNodes.isEmpty)
            XCTAssertTrue(TreeMaker.saguaroCactus(palette: palette, isFar: true).childNodes.isEmpty)
        }
    }
}
