import Foundation

/// Finds the road, milepost, posted limit and next cross streets for a GPS position.
/// Pure Foundation so it can be tested on any machine. All distances are miles.
public struct Crossing: Codable, Hashable, Sendable {
    public var name: String
    public var miles: Double
    public init(name: String, miles: Double) { self.name = name; self.miles = miles }
}

public struct PostedLimit: Hashable, Sendable {
    public var mph: Int
    public var road: String
}

/// Guardrail beside you or next ahead. side is "R" or "L" of travel, or "?" before the direction is known.
public struct RailItem: Codable, Hashable, Sendable {
    public var side: String, kinds: String, id: String, feet: Double
}
public struct RailAsk: Codable, Hashable, Sendable {
    public var item: RailItem, from: Double, gone: Bool
}
public struct Rail: Codable, Hashable, Sendable {
    public var miles: Double?         // to the start, 0 when beside you
    public var items: [RailItem]      // one, or one for each side
    public var past: [RailItem]       // just passed, within a fifth of a mile
    public var ask: RailAsk?          // someone's change close enough to look at
}

public struct RoadFix: Codable, Hashable, Sendable {
    public var road: String
    public var aka: String            // routes that share the road, then its street name: "CO 71 / Elm Ave"
    public var isHighway: Bool
    public var direction: String      // "Eastbound", or "" until moving
    public var milepost: Double?
    public var limit: Int?
    public var heading = ""           // direction to show: the last one stays up when stopped
    public var limitRoad = ""         // set when the limit belongs to a nearby road instead
    public var rail: Rail?
    public var county: String
    public var ahead: [Crossing]      // nearest first, at most three
    public init(road: String, aka: String = "", isHighway: Bool, direction: String, milepost: Double?, limit: Int?, county: String, ahead: [Crossing]) {
        self.road = road; self.aka = aka; self.isHighway = isHighway; self.direction = direction
        self.milepost = milepost; self.limit = limit; self.county = county; self.ahead = ahead
    }
}

public final class RoadEngine {
    struct Line {
        let name: String, highway: Bool, county: String
        var aka: [(Double, Double, String)] = []
        var signed: [String] = []                 // direction words for rising and falling mileposts
        let pts: [[Double]]                       // lon, lat, measure
        let cross: [(m: Double, name: String)]
        let limits: [[Double]]                    // from, to, mph
        let counties: [(Double, Double, String)]
    }
    struct Seg { let line: Int, i: Int }
    static let kc = 53.76, ky = 68.99, cell = 0.25      // kc only sorts roads into search cells
    static func kx(_ lat: Double) -> Double { cos(lat * .pi / 180) * 69.172 }
    private(set) var lines: [Line] = []
    private var ids = Set<Int>()
    var grid: [Int: [Seg]] = [:]
    private var lastLine = -1, sign = 0.0, held: RoadFix?, heldAt = (0.0, 0.0)
    private var lastLimit: (hit: PostedLimit, lat: Double, lon: Double)?
    private var head: Double?                          // compass course when last moving
    /// The last direction of travel, kept while stopped.
    public private(set) var word = ""
    /// One list per highway line: from, to, side going up the miles, side going down, types, id.
    public struct RailRun: Decodable {
        var from: Double, to: Double, up: String, down: String, kinds: String, id: String
        init(from: Double, to: Double, up: String, down: String, kinds: String, id: String) {
            self.from = from; self.to = to; self.up = up; self.down = down; self.kinds = kinds; self.id = id
        }
        public init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            from = try c.decode(Double.self); to = try c.decode(Double.self); up = try c.decode(String.self)
            down = try c.decode(String.self); kinds = try c.decode(String.self); id = try c.decode(String.self)
        }
    }
    private var rails: [[RailRun]] = []
    private var divided: [[[Double]]] = []
    public private(set) var mile = 0.0
    public var gone = Set<String>()                   // runs marked not there
    public var maybe = Set<String>()                  // added by one phone, not confirmed yet
    private var extra: [Int: [RailRun]] = [:]         // added runs by highway line
    /// Highway line and direction, to notice a turn while adding a guardrail.
    public var spot: (line: Int, sign: Double) { (lastLine, sign) }
    private var nearAt: (lat: Double, lon: Double, hit: PostedLimit?)?

    public init(json: Data) throws {
        guard let root = try JSONSerialization.jsonObject(with: json) as? [String: Any],
              let raw = root["lines"] as? [[String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
        func d(_ v: Any) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
        for l in raw {
            add(Line(name: l["n"] as? String ?? "", highway: l["k"] as? String == "h", county: l["c"] as? String ?? "",
                 aka: (l["a"] as? [[Any]] ?? []).map { (d($0[0]), d($0[1]), $0[2] as? String ?? "") },
                 signed: l["d"] as? [String] ?? [],
                 pts: (l["p"] as? [[Any]] ?? []).map { $0.map(d) },
                 cross: (l["x"] as? [[Any]] ?? []).map { (d($0[0]), $0[1] as? String ?? "") },
                 limits: (l["s"] as? [[Any]] ?? []).map { $0.map(d) },
                 counties: (l["cr"] as? [[Any]] ?? []).map { (d($0[0]), d($0[1]), $0[2] as? String ?? "") }))
        }
    }
    private func add(_ l: Line) {
        let li = lines.count
        lines.append(l)
        for i in 0..<max(0, l.pts.count - 1) {
            let a = Self.cellOf(l.pts[i]), b = Self.cellOf(l.pts[i + 1])
            for x in min(a.0, b.0)...max(a.0, b.0) {
                for y in min(a.1, b.1)...max(a.1, b.1) { grid[Self.key(x, y), default: []].append(Seg(line: li, i: i)) }
            }
        }
    }

    /// One area of local roads: [id, name, county, [x, y, dx, dy...] in 1e-5 degrees, [mile * 1000, name...],
    /// [from * 1000, to * 1000, limit...]].
    public func addArea(json: Data) throws {
        struct Area: Decodable {
            var names: [String], lines: [Road]
            struct Road: Decodable {
                var id: Int, name: Int, county: Int, shape: [Int], cross: [Int], limits: [Int]
                init(from decoder: Decoder) throws {
                    var c = try decoder.unkeyedContainer()
                    id = try c.decode(Int.self); name = try c.decode(Int.self); county = try c.decode(Int.self)
                    shape = try c.decode([Int].self); cross = try c.decode([Int].self)
                    limits = c.isAtEnd ? [] : try c.decode([Int].self)
                }
            }
        }
        let area = try JSONDecoder().decode(Area.self, from: json)
        for r in area.lines where ids.insert(r.id).inserted {
            var x = r.shape[0], y = r.shape[1], m = 0.0
            let k = Self.kx(Double(y) / 1e5)
            var pts = [[Double(x) / 1e5, Double(y) / 1e5, 0]]
            for i in stride(from: 2, to: r.shape.count - 1, by: 2) {
                x += r.shape[i]; y += r.shape[i + 1]
                let a = Double(r.shape[i]) / 1e5 * k, b = Double(r.shape[i + 1]) / 1e5 * Self.ky
                m += (a * a + b * b).squareRoot()
                pts.append([Double(x) / 1e5, Double(y) / 1e5, m])
            }
            var cross: [(m: Double, name: String)] = []
            for i in stride(from: 0, to: r.cross.count - 1, by: 2) { cross.append((Double(r.cross[i]) / 1000, area.names[r.cross[i + 1]])) }
            var limits: [[Double]] = []
            for i in stride(from: 0, to: r.limits.count - 2, by: 3) { limits.append([Double(r.limits[i]) / 1000, Double(r.limits[i + 1]) / 1000, Double(r.limits[i + 2])]) }
            add(Line(name: area.names[r.name], highway: false, county: area.names[r.county], pts: pts, cross: cross, limits: limits, counties: []))
            nearAt = nil
        }
    }
    static func cellOf(_ p: [Double]) -> (Int, Int) {
        (Int((p[0] * kc / cell).rounded(.down)), Int((p[1] * ky / cell).rounded(.down)))
    }
    static func key(_ x: Int, _ y: Int) -> Int { x * 1_000_003 + y }

    /// course: degrees clockwise from north, nil when unknown. mph: current speed.
    public func locate(lat: Double, lon: Double, course: Double?, mph: Double) -> RoadFix? {
        let found = find(lat: lat, lon: lon, course: course, mph: mph)
        // The direction of travel stays up when stopped, even if the road changes or is lost.
        if let c = course, mph > 4 {
            let d = found?.direction ?? ""
            word = d.isEmpty ? Self.compass(c) : d
        }
        guard var f = found else { return nil }
        f.heading = f.direction.isEmpty ? word : f.direction
        f.rail = railAt()
        if f.limit == nil, let n = nearLimit(lat: lat, lon: lon, mph: mph) { f.limit = n.mph; f.limitRoad = n.road }
        return f
    }
    private func find(lat: Double, lon: Double, course: Double?, mph: Double) -> RoadFix? {
        let kx = Self.kx(lat), px = lon * kx, py = lat * Self.ky
        let c = Self.cellOf([lon, lat])
        let moving = course != nil && mph > 4
        if moving { head = course }
        let way = head, rad = (way ?? 0) * .pi / 180, hx = sin(rad), hy = cos(rad)
        // Stopped: stay on the road you were driving, so GPS drift cannot switch roads or lose your direction.
        let still = mph <= 4 && held != nil
        if still, hypot((lon - heldAt.0) * kx, (lat - heldAt.1) * Self.ky) < 0.03 { return held }
        var best = (score: Double.infinity, line: -1, m: 0.0, along: 0.0)
        for x in c.0 - 1...c.0 + 1 {
            for y in c.1 - 1...c.1 + 1 {
                for s in grid[Self.key(x, y)] ?? [] {
                    if still && s.line != lastLine { continue }
                    let l = lines[s.line], a = l.pts[s.i], b = l.pts[s.i + 1]
                    let ax = a[0] * kx, ay = a[1] * Self.ky
                    let dx = b[0] * kx - ax, dy = b[1] * Self.ky - ay
                    let len = (dx * dx + dy * dy).squareRoot()
                    if len == 0 { continue }
                    let t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (len * len)))
                    let ex = ax + t * dx - px, ey = ay + t * dy - py
                    let off = (ex * ex + ey * ey).squareRoot()
                    if off > 0.06 { continue }
                    let along = way != nil ? (dx * hx + dy * hy) / len : 0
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
        let fresh = best.line != lastLine
        if fresh { sign = 0; lastLine = best.line }
        if (moving || fresh) && abs(best.along) > 0.3 { sign = best.along > 0 ? 1 : -1 }
        let l = lines[best.line], m = best.m
        mile = m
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
        let own = l.limits.first { m >= $0[0] && m <= $0[1] }.map { Int($0[2]) }
        if let own { lastLimit = (PostedLimit(mph: own, road: l.name), lat, lon) }
        let county = l.counties.first { m >= $0.0 && m <= $0.1 }?.2 ?? l.county
        let fix = RoadFix(road: l.name, aka: l.aka.first { m >= $0.0 && m <= $0.1 }?.2 ?? "", isHighway: l.highway, direction: direction(l, course: way),
                       milepost: l.highway ? m : nil, limit: own, county: county, ahead: ahead)
        if moving { held = fix; heldAt = (lon, lat) }
        return fix
    }

    public func addRails(json: Data) throws {
        struct File: Decodable { var rails: [[RailRun]], divided: [[[Double]]] }
        let f = try JSONDecoder().decode(File.self, from: json)
        rails = f.rails; divided = f.divided
    }
    public func setAdded(_ added: [(id: String, rail: AddedRail)]) {
        extra = [:]
        for (id, a) in added {
            let j = lineFor(a.n, mile: (a.a + a.b) / 2, lat: a.la, lon: a.lo)
            if j >= 0 { extra[j, default: []].append(RailRun(from: a.a, to: a.b, up: a.u ?? "", down: a.d ?? "", kinds: a.k, id: id)) }
        }
    }
    /// Sides going up and down the miles, from the side seen now. Across a median the other direction gets none.
    public func sides(_ side: String, mile m: Double) -> (up: String, down: String) {
        let split = divided.indices.contains(lastLine) && divided[lastLine].contains { m >= $0[0] && m <= $0[1] }
        let other = split ? "" : side == "L" ? "R" : "L"
        return sign > 0 ? (side, other) : (other, side)
    }
    /// The highway line an added guardrail belongs to: same name, covers that mile, and closest to where it was marked.
    private func lineFor(_ name: String, mile m: Double, lat: Double, lon: Double) -> Int {
        var best = 0.15, at = -1
        for j in rails.indices {
            let l = lines[j]
            guard l.name == name, l.pts.count > 1, m >= l.pts[0][2] - 0.02, m <= l.pts[l.pts.count - 1][2] + 0.02 else { continue }
            let i = max(1, l.pts.firstIndex { $0[2] > m } ?? l.pts.count - 1)
            let a = l.pts[i - 1], b = l.pts[i], span = b[2] - a[2]
            let t = max(0, min(1, (m - a[2]) / (span == 0 ? 1 : span)))
            let d = hypot((a[0] + t * (b[0] - a[0]) - lon) * Self.kx(lat), (a[1] + t * (b[1] - a[1]) - lat) * Self.ky)
            if d < best { best = d; at = j }
        }
        return at
    }
    /// Same rules as railAt in web/engine.js.
    public func railAt() -> Rail? {
        guard rails.indices.contains(lastLine) else { return nil }
        let m = mile, s = sign
        var list: [(from: Double, to: Double, item: RailItem)] = []
        var past: (b: Double, items: [RailItem])?
        var near: [RailAsk] = []
        for r in rails[lastLine] + (extra[lastLine] ?? []) {
            let side = s == 0 ? "?" : s > 0 ? r.up : r.down
            if side.isEmpty { continue }
            let a = s < 0 ? m - r.to : r.from - m, b = s < 0 ? m - r.from : r.to - m
            let item = RailItem(side: side, kinds: r.kinds, id: r.id, feet: (r.to - r.from) * 5280)
            let no = gone.contains(r.id)
            if no || maybe.contains(r.id) {
                if s != 0, b >= -0.2, a <= (no ? 0.03 : 0.5) { near.append(RailAsk(item: item, from: max(0, a), gone: no)) }
                continue
            }
            if s == 0 {
                let d = max(0, a, -b)
                if d <= 25 { list.append((d, d, item)) }
                continue
            }
            if b < 0 {
                if b > -0.2 && (past == nil || b > past!.b + 0.012) { past = (b, [item]) }
                else if let p = past, abs(b - p.b) <= 0.012 { past!.items.append(item) }
                continue
            }
            if a <= 25 { list.append((max(0, a), b, item)) }
        }
        list.sort { $0.from != $1.from ? $0.from < $1.from : $0.item.id < $1.item.id }
        near.sort { $0.from != $1.from ? $0.from < $1.from : $0.item.id < $1.item.id }
        guard let n = list.first else { return Rail(miles: nil, items: [], past: past?.items ?? [], ask: near.first) }
        var items = [n.item]
        if s != 0, let o = list.dropFirst().first(where: { $0.item.side != n.item.side && (n.from == 0 ? $0.from == 0 : $0.from < n.to + 0.01) }) { items.append(o.item) }
        return Rail(miles: n.from, items: items, past: past?.items ?? [], ask: near.first)
    }
    /// Words for a list of guardrails marked not there.
    public func describe(_ item: RailItem, road: String, heading: String) -> String? {
        guard rails.indices.contains(lastLine), let r = (rails[lastLine] + (extra[lastLine] ?? [])).first(where: { $0.id == item.id }) else { return nil }
        let side = ["R": ", right side", "L": ", left side"][item.side].map { heading.isEmpty ? $0 : $0 + " going " + heading.lowercased() } ?? ""
        return road + String(format: ", mile %.2f to %.2f", r.from, r.to) + side
    }

    /// Clears what is remembered from the last drive.
    public func forget() { lastLine = -1; sign = 0; held = nil; lastLimit = nil; nearAt = nil; head = nil; word = "" }

    /// At 10 mph or less on a road with no listed limit: the road just driven if it is within a quarter mile,
    /// otherwise the closest road with a listed limit within two miles. Always says which road the limit belongs to.
    public func nearLimit(lat: Double, lon: Double, mph: Double) -> PostedLimit? {
        guard mph <= 10 else { return nil }
        let kx = Self.kx(lat), ky = Self.ky
        if let k = lastLimit, hypot((lon - k.lon) * kx, (lat - k.lat) * ky) < 0.25 { return k.hit }
        if let c = nearAt, hypot((lon - c.lon) * kx, (lat - c.lat) * ky) < 0.02 { return c.hit }
        var best = 2.0, hit: PostedLimit?
        for l in lines where !l.limits.isEmpty {
            for i in 0..<max(0, l.pts.count - 1) {
                let a = l.pts[i], b = l.pts[i + 1]
                if min(a[1], b[1]) - lat > 0.03 || lat - max(a[1], b[1]) > 0.03 { continue }
                if min(a[0], b[0]) - lon > 0.04 || lon - max(a[0], b[0]) > 0.04 { continue }
                let ax = (a[0] - lon) * kx, ay = (a[1] - lat) * ky
                let dx = (b[0] - a[0]) * kx, dy = (b[1] - a[1]) * ky, q = dx * dx + dy * dy
                let t = q > 0 ? max(0, min(1, -(ax * dx + ay * dy) / q)) : 0
                let ex = ax + t * dx, ey = ay + t * dy, d = (ex * ex + ey * ey).squareRoot()
                if d < best {
                    let m = a[2] + t * (b[2] - a[2])
                    if let z = l.limits.first(where: { m >= $0[0] && m <= $0[1] }) { best = d; hit = PostedLimit(mph: Int(z[2]), road: l.name) }
                }
            }
        }
        nearAt = (lat, lon, hit)
        return hit
    }

    /// Highways use the route's signed direction. Others use the compass.
    private func direction(_ l: Line, course: Double?) -> String {
        guard sign != 0 else { return "" }
        if l.highway, l.signed.count == 2 { return l.signed[sign > 0 ? 0 : 1] }
        return course.map(Self.compass) ?? ""
    }
    static func compass(_ c: Double) -> String {
        ["Northbound", "Eastbound", "Southbound", "Westbound"][Int(((c + 45) / 90).rounded(.down)) % 4]
    }

    /// "350 ft" close in, "1.4 mi" farther out.
    public static func distance(_ mi: Double) -> String {
        if mi < 0.19 { return "\(max(50, Int((mi * 5280 / 50).rounded()) * 50)) ft" }
        return String(format: mi < 9.95 ? "%.1f mi" : "%.0f mi", mi)
    }
}
