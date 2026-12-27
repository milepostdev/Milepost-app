import Foundation

/// A guardrail someone added. Short names match the shared list.
public struct AddedRail: Codable, Hashable, Sendable {
    public var n: String, a: Double, b: Double        // road, from mile, to mile
    public var u: String?, d: String?                 // side going up the miles, side going down
    public var k: String, la: Double, lo: Double, t: Double
    public init(n: String, a: Double, b: Double, u: String, d: String, k: String, la: Double, lo: Double, t: Double) {
        self.n = n; self.a = a; self.b = b; self.u = u; self.d = d; self.k = k; self.la = la; self.lo = lo; self.t = t
    }
}
/// One phone's word on one guardrail: g is not there, h is there.
public struct RailMark: Codable, Hashable, Sendable {
    public var k: String, t: Double, x: String
    public init(k: String, t: Double, x: String) { self.k = k; self.t = t; self.x = x }
}

/// Two different phones have to agree before anyone else sees a change. Same rules as verdict in web/index.html.
public struct RailVerdict: Equatable, Sendable {
    public var no = 0, yes = 0, gone = false, drop = false, maybe = false
    public init(marks: [String: RailMark], me: String, added: Bool) {
        let lastHere = marks.values.filter { $0.k == "h" }.map(\.t).max() ?? 0
        let nos = marks.filter { $0.value.k == "g" && $0.value.t > lastHere }.keys
        let yeses = marks.filter { $0.value.k == "h" }.keys
        no = nos.count; yes = yeses.count
        gone = no > 1 || nos.contains(me)
        drop = added && yes < 2 && no > 0
        maybe = added && yes < 2 && !yeses.contains(me)
    }
}
