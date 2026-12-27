import Foundation

/// Finds the road, milepost, posted limit and next cross streets for a GPS position.
/// Pure Foundation so it can be tested on any machine. All distances are miles.
public struct Crossing: Codable, Hashable, Sendable {
    public var name: String
    public var miles: Double
    public init(name: String, miles: Double) { self.name = name; self.miles = miles }
}

public struct RoadFix: Codable, Hashable, Sendable {
    public var road: String
    public var isHighway: Bool
    public var direction: String      // "Eastbound", or "" until moving
    public var milepost: Double?
    public var limit: Int?
    public var county: String
    public var ahead: [Crossing]      // nearest first, at most three
    public init(road: String, isHighway: Bool, direction: String, milepost: Double?, limit: Int?, county: String, ahead: [Crossing]) {
        self.road = road; self.isHighway = isHighway; self.direction = direction
        self.milepost = milepost; self.limit = limit; self.county = county; self.ahead = ahead
    }
}

public final class RoadEngine {
    struct Line {
        let name: String, highway: Bool, county: String
        let pts: [[Double]]                       // lon, lat, measure
        let cross: [(m: Double, name: String)]
        let limits: [[Double]]                    // from, to, mph
        let counties: [(Double, Double, String)]
    }
    struct Seg { let line: Int, i: Int }
    static let kx = cos(38.05 * .pi / 180) * 69.172, ky = 68.99, cell = 0.25
    let lines: [Line]
    var grid: [Int: [Seg]] = [:]
    private var lastLine = -1, sign = 0.0, held: RoadFix?, heldAt = (0.0, 0.0)

    public init(json: Data) throws {
        guard let root = try JSONSerialization.jsonObject(with: json) as? [String: Any],
              let raw = root["lines"] as? [[String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
        func d(_ v: Any) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
        lines = raw.map { l in
            Line(name: l["n"] as? String ?? "", highway: l["k"] as? String == "h", county: l["c"] as? String ?? "",
                 pts: (l["p"] as? [[Any]] ?? []).map { $0.map(d) },
                 cross: (l["x"] as? [[Any]] ?? []).map { (d($0[0]), $0[1] as? String ?? "") },
                 limits: (l["s"] as? [[Any]] ?? []).map { $0.map(d) },
                 counties: (l["cr"] as? [[Any]] ?? []).map { (d($0[0]), d($0[1]), $0[2] as? String ?? "") })
        }
        for (li, l) in lines.enumerated() {
            for i in 0..<max(0, l.pts.count - 1) {
                let a = Self.cellOf(l.pts[i]), b = Self.cellOf(l.pts[i + 1])
                for x in min(a.0, b.0)...max(a.0, b.0) {
                    for y in min(a.1, b.1)...max(a.1, b.1) { grid[Self.key(x, y), default: []].append(Seg(line: li, i: i)) }
                }
            }
        }
    }
    static func cellOf(_ p: [Double]) -> (Int, Int) {
        (Int((p[0] * kx / cell).rounded(.down)), Int((p[1] * ky / cell).rounded(.down)))
    }
    static func key(_ x: Int, _ y: Int) -> Int { x * 1_000_003 + y }

    /// course: degrees clockwise from north, nil when unknown. mph: current speed.
    public func locate(lat: Double, lon: Double, course: Double?, mph: Double) -> RoadFix? {
        let px = lon * Self.kx, py = lat * Self.ky
        let c = Self.cellOf([lon, lat])
        let moving = course != nil && mph > 4
        let rad = (course ?? 0) * .pi / 180, hx = sin(rad), hy = cos(rad)
        // Stopped: stay on the road you were driving, so GPS drift cannot switch roads or lose your direction.
        let still = mph <= 4 && held != nil
        if still, ((px - heldAt.0) * (px - heldAt.0) + (py - heldAt.1) * (py - heldAt.1)).squareRoot() < 0.03 { return held }
        var best = (score: Double.infinity, line: -1, m: 0.0, along: 0.0)
        for x in c.0 - 1...c.0 + 1 {
            for y in c.1 - 1...c.1 + 1 {
                for s in grid[Self.key(x, y)] ?? [] {
                    if still && s.line != lastLine { continue }
                    let l = lines[s.line], a = l.pts[s.i], b = l.pts[s.i + 1]
                    let ax = a[0] * Self.kx, ay = a[1] * Self.ky
                    let dx = b[0] * Self.kx - ax, dy = b[1] * Self.ky - ay
                    let len = (dx * dx + dy * dy).squareRoot()
                    if len == 0 { continue }
                    let t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (len * len)))
                    let ex = ax + t * dx - px, ey = ay + t * dy - py
                    let off = (ex * ex + ey * ey).squareRoot()
                    if off > 0.06 { continue }
                    let along = moving ? (dx * hx + dy * hy) / len : 0
                    var score = off
                    if moving { score += 0.05 * (1 - abs(along)) }
                    if s.line == lastLine { score -= 0.012 }     // stay on the road you are on
                    if l.highway { score -= 0.004 }
                    if score < best.score { best = (score, s.line, a[2] + t * (b[2] - a[2]), along) }
                }
            }
        }
        guard best.line >= 0 else {
            if still { return held }
            held = nil; lastLine = -1; sign = 0; return nil
        }
        if best.line != lastLine { sign = 0; lastLine = best.line }
        if moving && abs(best.along) > 0.3 { sign = best.along > 0 ? 1 : -1 }
        let l = lines[best.line], m = best.m
        var ahead: [Crossing] = []
        if sign != 0 {
            for x in sign > 0 ? l.cross : l.cross.reversed() {
                let gap = (x.m - m) * sign
                if gap > 0.008 { ahead.append(Crossing(name: x.name, miles: gap)) }
                if ahead.count == 3 { break }
            }
        } else if let n = l.cross.min(by: { abs($0.m - m) < abs($1.m - m) }) {
            ahead.append(Crossing(name: n.name, miles: abs(n.m - m)))      // no direction yet: closest either way
        }
        let limit = l.limits.first { m >= $0[0] && m <= $0[1] }.map { Int($0[2]) }
        let county = l.counties.first { m >= $0.0 && m <= $0.1 }?.2 ?? l.county
        let fix = RoadFix(road: l.name, isHighway: l.highway, direction: direction(l, course: course),
                       milepost: l.highway ? m : nil, limit: limit, county: county, ahead: ahead)
        if moving { held = fix; heldAt = (px, py) }
        return fix
    }

    /// Highways use the signed direction (odd north and south, even east and west). Others use the compass.
    private func direction(_ l: Line, course: Double?) -> String {
        guard sign != 0 else { return "" }
        if l.highway, let n = Int(l.name.drop { !$0.isNumber }.prefix { $0.isNumber }), let a = l.pts.first, let b = l.pts.last {
            let up = (n % 2 == 1 ? b[1] - a[1] : b[0] - a[0]) * sign > 0
            return n % 2 == 1 ? (up ? "Northbound" : "Southbound") : (up ? "Eastbound" : "Westbound")
        }
        guard let c = course else { return "" }
        return ["Northbound", "Eastbound", "Southbound", "Westbound"][Int(((c + 45) / 90).rounded(.down)) % 4]
    }

    /// "350 ft" close in, "1.4 mi" farther out.
    public static func distance(_ mi: Double) -> String {
        if mi < 0.19 { return "\(max(50, Int((mi * 5280 / 50).rounded()) * 50)) ft" }
        return String(format: mi < 9.95 ? "%.1f mi" : "%.0f mi", mi)
    }
}
