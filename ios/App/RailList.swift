import Foundation

/// Guardrail corrections shared by everyone, the same list the web version uses.
/// The address of the list comes from shared.json on the Milepost site. Until it is set, changes stay on this phone.
@MainActor
final class RailList {
    struct Change: Codable, Equatable { var mark: RailMark? }        // nil takes this phone's mark back
    private struct Saved: Codable {
        var marks: [String: [String: RailMark]] = [:], added: [String: AddedRail] = [:]
        var sendMarks: [String: Change] = [:], sendAdded: [String: AddedRail] = [:], used: [Double] = []
    }
    private struct Settings: Decodable { var db: String }
    private var s: Saved
    let me: String
    private(set) var shared = false
    var holding: String?                                             // still inside the undo time, so not sent yet
    var changed: () -> Void = {}
    private var db = "", busy = false
    private let site = URL(string: "https://milepostdev.github.io/Milepost-app/shared.json")!
    static let cap = 10
    static var now: Double { (Date.now.timeIntervalSince1970 * 1000).rounded() }

    init() {
        let d = UserDefaults.standard
        me = d.string(forKey: "phone") ?? String((0..<12).map { _ in "abcdefghijkmnpqrstuvwxyz23456789".randomElement()! })
        d.set(me, forKey: "phone")
        s = d.data(forKey: "railList").flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        Task { [weak self] in
            while let self {
                await self.sync()
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    var added: [String: AddedRail] { s.added.merging(s.sendAdded) { $1 } }
    var ids: Set<String> { Set(s.marks.keys).union(s.sendMarks.keys).union(added.keys) }
    var waiting: Int { s.sendMarks.count + s.sendAdded.count }
    var left: Int { Self.cap - s.used.filter { Self.now - $0 < 86_400_000 }.count }
    func marks(_ id: String) -> [String: RailMark] {
        var v = s.marks[id] ?? [:]
        if let c = s.sendMarks[id] { v[me] = c.mark }
        return v
    }
    func verdict(_ id: String) -> RailVerdict { RailVerdict(marks: marks(id), me: me, added: added[id] != nil) }

    func mark(_ id: String, _ kind: String, _ words: String) {
        s.sendMarks[id] = Change(mark: RailMark(k: kind, t: Self.now, x: words))
        s.used = s.used.filter { Self.now - $0 < 86_400_000 } + [Self.now]
        save(); later(8.5)
    }
    func add(_ id: String, _ rail: AddedRail) { s.sendAdded[id] = rail }
    func takeBack(_ id: String, refund: Bool = false) {
        s.sendMarks[id] = s.marks[id]?[me] == nil ? nil : Change(mark: nil)
        s.sendAdded[id] = nil
        if refund, !s.used.isEmpty { s.used.removeLast() }
        save(); later(0)
    }
    private func later(_ seconds: Double) { Task { try? await Task.sleep(for: .seconds(seconds)); await sync() } }

    func sync() async {
        guard !busy else { return }
        busy = true
        defer { busy = false; save() }
        do {
            if db.isEmpty {
                var r = URLRequest(url: site); r.cachePolicy = .reloadIgnoringLocalCacheData
                db = try JSONDecoder().decode(Settings.self, from: await URLSession.shared.data(for: r).0).db
                shared = !db.isEmpty
            }
            guard let base = URL(string: db), !db.isEmpty else { return }
            let stamp: [String: Any] = [".sv": "timestamp"]
            for (id, a) in s.sendAdded where id != holding {
                let body: [String: Any] = ["n": a.n, "a": a.a, "b": a.b, "u": a.u ?? "", "d": a.d ?? "", "k": a.k, "la": a.la, "lo": a.lo, "t": stamp]
                if try await put(base.appending(path: "added/\(id).json"), body) { s.added[id] = a }
                s.sendAdded[id] = nil
            }
            for (id, c) in s.sendMarks where id != holding {
                let body: [String: Any]? = c.mark.map { ["k": $0.k, "x": $0.x, "t": stamp] }
                let ok = try await put(base.appending(path: "marks/\(id)/\(me).json"), body)
                guard s.sendMarks[id] == c else { continue }
                s.sendMarks[id] = nil
                if ok { s.marks[id, default: [:]][me] = c.mark }
            }
            let m: [String: [String: RailMark]]? = try await get(base.appending(path: "marks.json"))
            let a: [String: AddedRail]? = try await get(base.appending(path: "added.json"))
            s.marks = m ?? [:]; s.added = a ?? [:]
        } catch {}
    }
    /// True when stored, false when the list refused it. Throws when it should be tried again later.
    private func put(_ url: URL, _ body: [String: Any]?) async throws -> Bool {
        var r = URLRequest(url: url)
        r.httpMethod = body == nil ? "DELETE" : "PUT"
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let code = (try await URLSession.shared.data(for: r).1 as? HTTPURLResponse)?.statusCode ?? 0
        guard [200, 204, 400, 401].contains(code) else { throw URLError(.badServerResponse) }
        return code < 300
    }
    private func get<T: Decodable>(_ url: URL) async throws -> T? {
        var r = URLRequest(url: url); r.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, reply) = try await URLSession.shared.data(for: r)
        guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T?.self, from: data)
    }
    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: "railList")
        changed()
    }
}
