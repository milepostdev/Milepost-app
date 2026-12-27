import Foundation

/// Guardrails people marked not there. One list shared by everyone, the same one the web version uses.
/// The address of the list comes from shared.json on the Milepost site. Until it is set, changes stay on this phone.
@MainActor
final class RemovedRails {
    struct Entry: Codable { var x: String; var t: Double }
    struct Change: Codable { var x: String? }               // nil puts the guardrail back
    private struct Settings: Decodable { var db: String }
    private(set) var all: [String: Entry]
    private(set) var send: [String: Change]
    private(set) var shared = false
    var holding: String?                                    // still inside the undo time, so not sent yet
    var changed: () -> Void = {}
    private var db = "", busy = false
    private let site = URL(string: "https://milepostdev.github.io/Milepost-app/shared.json")!

    init() {
        all = Self.load("goneAll") ?? [:]
        send = Self.load("goneSend") ?? [:]
        for (k, v) in UserDefaults.standard.dictionary(forKey: "gone") as? [String: String] ?? [:] where send[k] == nil { send[k] = Change(x: v) }
        UserDefaults.standard.removeObject(forKey: "gone")
        Task { [weak self] in
            while let self {
                await self.sync()
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    var removed: [String: Entry] {
        var o = all
        for (k, c) in send { o[k] = c.x.map { Entry(x: $0, t: Date.now.timeIntervalSince1970 * 1000) } }
        return o
    }

    func change(_ id: String, to words: String?) {
        if (words == nil) == (all[id] == nil) { send[id] = nil } else { send[id] = Change(x: words) }
        save()
        Task { try? await Task.sleep(for: .seconds(words == nil ? 0 : 8.5)); await sync() }
    }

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
            for (id, c) in send where id != holding {
                var r = URLRequest(url: base.appending(path: "gone/\(id).json"))
                if let x = c.x {
                    r.httpMethod = "PUT"
                    r.httpBody = try JSONSerialization.data(withJSONObject: ["x": x, "t": [".sv": "timestamp"]] as [String: Any])
                } else { r.httpMethod = "DELETE" }
                let code = (try await URLSession.shared.data(for: r).1 as? HTTPURLResponse)?.statusCode ?? 0
                guard code == 200 || code == 400 || code == 401 else { return }     // try again later
                if send[id]?.x == c.x { send[id] = nil }
                if code == 200 { all[id] = c.x.map { Entry(x: $0, t: Date.now.timeIntervalSince1970 * 1000) } }
            }
            var r = URLRequest(url: base.appending(path: "gone.json")); r.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, reply) = try await URLSession.shared.data(for: r)
            guard (reply as? HTTPURLResponse)?.statusCode == 200 else { return }
            all = try JSONDecoder().decode([String: Entry]?.self, from: data) ?? [:]
        } catch {}
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: "goneAll")
        UserDefaults.standard.set(try? JSONEncoder().encode(send), forKey: "goneSend")
        changed()
    }
    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}
