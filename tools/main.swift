import Foundation
let e = try RoadEngine(json: Data(contentsOf: URL(fileURLWithPath: "data/highways.json")))
for f in try FileManager.default.contentsOfDirectory(atPath: "data/t").sorted() { try e.addArea(json: Data(contentsOf: URL(fileURLWithPath: "data/t/" + f))) }
try e.addRails(json: Data(contentsOf: URL(fileURLWithPath: "data/rail.json")))
var out: [String] = []; var n = 0, ok = 0
let t = Date()
for r in try String(contentsOfFile: "drives.txt", encoding: .utf8).split(separator: "\n") {
    if r == "RESET" { _ = e.locate(lat: 0, lon: 0, course: 0, mph: 50); e.forget(); continue }
    let p = r.split(separator: "|").map(String.init)
    let f = e.locate(lat: Double(p[2])!, lon: Double(p[3])!, course: Double(p[4])!, mph: Double(p[5])!)
    n += 1; if f?.road == p[0] { ok += 1 }
    let d = { (x: Double) in String(format: "%.3f", x) }
    guard let g = f else { out.append("none"); continue }
    var c: [String] = [g.road, g.aka, g.direction, g.heading]
    if let r = g.rail {
        var w: [String] = [r.miles.map(d) ?? ""]
        for i in r.items { w.append(i.side + i.id + String(Int(i.feet.rounded()))) }
        w.append("p")
        for i in r.past { w.append(i.side + i.id) }
        c.append(w.joined(separator: ","))
    } else { c.append("none") }
    c.append(g.milepost.map(d) ?? "-"); c.append(g.limit.map { String($0) } ?? "-"); c.append(g.limitRoad); c.append(g.county)
    for a in g.ahead { c.append(a.name + "@" + d(a.miles)) }
    out.append(c.joined(separator: "|"))
}
try out.joined(separator: "\n").write(toFile: "out_swift.txt", atomically: true, encoding: .utf8)
print("swift: \(ok) of \(n) on the right road,", Int(Date().timeIntervalSince(t) / Double(n) * 1e6), "microseconds each")
