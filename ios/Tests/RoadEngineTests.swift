import XCTest
@testable import Milepost

final class RoadEngineTests: XCTestCase {
    func testRockyFordEastbound() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "highways", withExtension: "json", subdirectory: "data"))
        let e = try RoadEngine(json: Data(contentsOf: url))
        let l = try XCTUnwrap(e.lines.first { $0.name == "US 50" && $0.pts[0][2] < 372 && $0.pts.last![2] > 373 })
        let i = try XCTUnwrap(l.pts.firstIndex { $0[2] > 372.7 })
        let a = l.pts[i - 1], b = l.pts[i]
        let course = atan2((b[0] - a[0]) * RoadEngine.kx(a[1]), (b[1] - a[1]) * RoadEngine.ky) * 180 / .pi
        let f = try XCTUnwrap(e.locate(lat: b[1], lon: b[0], course: course, mph: 60))
        XCTAssertEqual(f.road, "US 50"); XCTAssertEqual(f.direction, "Eastbound")
        XCTAssertEqual(f.county, "Otero"); XCTAssertEqual(f.aka, ""); XCTAssertNotNil(f.limit); XCTAssertFalse(f.ahead.isEmpty)
    }

    func testLocalRoadsLoad() throws {
        let e = try RoadEngine(json: Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: "highways", withExtension: "json", subdirectory: "data"))))
        let before = e.lines.count
        try e.addArea(json: Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: "-1038_380", withExtension: "json", subdirectory: "data/t"))))
        XCTAssertGreaterThan(e.lines.count, before + 50)
    }
}
