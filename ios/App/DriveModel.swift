import ActivityKit
import CoreLocation
import Observation
import UIKit

/// Reads GPS, asks the engine what road this is, and keeps the Live Activity current.
/// No account and no location history. The position goes to Apple when stopped, for the nearest address.
@MainActor @Observable
final class DriveModel: NSObject, CLLocationManagerDelegate {
    var fix: RoadFix?
    var mph = 0
    var limit: Int?
    var limitRoad = ""
    var running = false
    var coordinate: CLLocationCoordinate2D?
    var address: String?
    var addressFeet = 0
    var message: String?
    var hello: String?
    struct Gone: Identifiable { var id: String, words: String }
    var gone: [Gone] = []                              // guardrails marked not there, newest first
    var goneNote = ""
    struct Armed: Equatable { var id: String, words: String }
    var armed: Armed?                                  // first of the two taps
    @ObservationIgnored private let list = RemovedRails()
    var undo: String?
    @ObservationIgnored private var lookedUp: CLLocation?
    @ObservationIgnored private var addressAt: CLLocation?
    @ObservationIgnored private var looking = false
    /// Messages that show for a few seconds when someone drives past a spot, once per pass.
    @ObservationIgnored private let spots = [(at: CLLocation(latitude: 38.40195, longitude: -104.61665), miles: 0.35, say: "I love you, Brent")]
    @ObservationIgnored private var passed = Set<Int>()
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var engine: RoadEngine?
    @ObservationIgnored private var areas = Set<String>()
    @ObservationIgnored private var session: CLBackgroundActivitySession?
    @ObservationIgnored private var activity: Activity<DriveAttributes>?
    @ObservationIgnored private var sent: (state: DriveAttributes.ContentState, at: Date)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        if let url = Bundle.main.url(forResource: "highways", withExtension: "json", subdirectory: "data"), let data = try? Data(contentsOf: url) {
            engine = try? RoadEngine(json: data)
            if let u = Bundle.main.url(forResource: "rail", withExtension: "json", subdirectory: "data"), let d = try? Data(contentsOf: u) { try? engine?.addRails(json: d) }
        }
        list.changed = { [weak self] in self?.readList() }
        readList()
        if engine == nil { message = "Road data is missing from this build." }
        // End anything left over from a previous run.
        Task { for a in Activity<DriveAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            running = true
            manager.requestWhenInUseAuthorization()   // begins in locationManagerDidChangeAuthorization
        case .denied, .restricted:
            running = false
            message = "Location is off for Milepost. Turn it on in Settings, Privacy, Location Services."
        default:
            running = true
            begin()
        }
    }

    /// First tap. The second stays tied to the same guardrail even if you have driven on.
    func notThere(_ i: RailItem) {
        guard let f = fix, let words = engine?.describe(i, road: f.road, heading: f.heading) else { return }
        let a = Armed(id: i.id, words: words)
        armed = a
        Task { try? await Task.sleep(for: .seconds(6)); if armed == a { armed = nil } }
    }
    func confirmRemove() {
        guard let a = armed else { return }
        armed = nil; undo = a.id; list.holding = a.id
        list.change(a.id, to: a.words)
        Task { try? await Task.sleep(for: .seconds(8)); if undo == a.id { undo = nil; list.holding = nil } }
    }
    func undoRemove() { if let u = undo { undo = nil; list.holding = nil; list.change(u, to: nil) } }
    func putBack(_ id: String) { list.change(id, to: nil) }
    private func readList() {
        let r = list.removed
        engine?.gone = Set(r.keys)
        gone = r.sorted { $0.value.t > $1.value.t }.map { Gone(id: $0.key, words: $0.value.x.components(separatedBy: ", ").dropLast().joined(separator: ", ")) }
        goneNote = "Guardrails removed: \(gone.count). " + (list.shared ? "Shared with everyone who uses Milepost." + (list.send.isEmpty ? "" : " \(list.send.count) waiting for signal.") : "On this phone only for now.")
        fix?.rail = engine?.railAt()
    }

    private func begin() {
        guard session == nil else { return }
        message = nil
        session = CLBackgroundActivitySession()
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        UIApplication.shared.isIdleTimerDisabled = true
        startActivity()
    }

    private func startActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            message = "Live Activities are off, so CarPlay will stay blank. Turn them on in Settings, Milepost."
            return
        }
        let state = DriveAttributes.ContentState(fix: fix, mph: mph)
        do {
            activity = try Activity.request(attributes: DriveAttributes(started: .now),
                                            content: .init(state: state, staleDate: .now + 15))
        } catch {
            message = "CarPlay display did not start: \(error.localizedDescription)"
        }
    }

    func stop() {
        running = false
        engine?.forget()
        manager.stopUpdatingLocation()
        session?.invalidate(); session = nil
        UIApplication.shared.isIdleTimerDisabled = false
        let old = activity; activity = nil; sent = nil
        Task { await old?.end(nil, dismissalPolicy: .immediate) }
        fix = nil; mph = 0; limit = nil; limitRoad = ""; coordinate = nil; address = nil; addressAt = nil; lookedUp = nil
    }

    /// Apple ends a Live Activity after eight hours. Call when the app comes to the front.
    func refreshActivity() {
        guard running, session != nil else { return }
        if let a = activity, a.activityState == .active || a.activityState == .stale,
           Date.now.timeIntervalSince(a.attributes.started) < 7 * 3600 { return }
        let old = activity; activity = nil; sent = nil
        Task { await old?.end(nil, dismissalPolicy: .immediate) }
        startActivity()
    }

    private func update(_ loc: CLLocation) {
        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy < 60, loc.timestamp.timeIntervalSinceNow > -10 else { return }
        let speed = loc.speed >= 0 ? loc.speed * 2.23694 : 0
        mph = Int(speed.rounded())
        loadAreas(loc.coordinate)
        fix = engine?.locate(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                             course: loc.course >= 0 ? loc.course : nil, mph: speed)
        let near = fix == nil ? engine?.nearLimit(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, mph: speed) : nil
        limit = fix?.limit ?? near?.mph
        limitRoad = fix?.limitRoad ?? near?.road ?? ""
        coordinate = loc.coordinate
        for (i, s) in spots.enumerated() {
            let d = s.at.distance(from: loc) / 1609.344
            if d > 1.5 { passed.remove(i) } else if d < s.miles, passed.insert(i).inserted {
                hello = s.say
                Task { try? await Task.sleep(for: .seconds(12)); hello = nil }
            }
        }
        lookUp(loc, mph: speed)
        push()
    }

    /// Addresses change every few feet, so they are only looked up when nearly stopped.
    private func lookUp(_ loc: CLLocation, mph: Double) {
        if let l = lookedUp, loc.distance(from: l) > 60, mph > 5 { lookedUp = nil }   // the address stays up
        if let p = addressAt { addressFeet = Int(p.distance(from: loc) * 3.28084) }
        // Only at 5 mph or below, and again only after moving a bit.
        guard mph.rounded() <= 5, !looking, lookedUp.map({ loc.distance(from: $0) > 15 }) ?? true else { return }
        looking = true; lookedUp = loc
        Task {
            if let p = try? await CLGeocoder().reverseGeocodeLocation(loc).first, let n = p.subThoroughfare, let s = p.thoroughfare {
                address = [n + " " + s, p.locality].compactMap { $0 }.joined(separator: ", ")
                addressAt = p.location
                addressFeet = Int((p.location?.distance(from: loc) ?? 0) * 3.28084)
            }
            try? await Task.sleep(for: .seconds(3))
            looking = false
        }
    }

    /// The whole state ships inside the app. Local roads are read in as you get near them, nearest first, a few at a time.
    private func loadAreas(_ c: CLLocationCoordinate2D) {
        let x = Int((c.longitude * 10).rounded(.down)), y = Int((c.latitude * 10).rounded(.down))
        var want: [(Double, String)] = []
        for i in -2...2 { for j in -2...2 {
            let key = "\(x + i)_\(y + j)"
            if !areas.contains(key) { want.append((hypot(Double(x + i) + 0.5 - c.longitude * 10, Double(y + j) + 0.5 - c.latitude * 10), key)) }
        } }
        for (_, key) in want.sorted(by: { $0.0 < $1.0 }).prefix(3) {
            areas.insert(key)
            if let url = Bundle.main.url(forResource: key, withExtension: "json", subdirectory: "data/t"), let data = try? Data(contentsOf: url) {
                try? engine?.addArea(json: data)
            }
        }
    }

    /// Sends when what is on screen would change, at most once a second.
    private func push() {
        guard let activity else { return }
        let state = DriveAttributes.ContentState(fix: fix.map(Self.rounded), mph: mph), now = Date.now
        if let s = sent, now.timeIntervalSince(s.at) < 1 || (s.state == state && now.timeIntervalSince(s.at) < 8) { return }
        sent = (state, now)
        Task { await activity.update(.init(state: state, staleDate: now + 15)) }
    }
    private static func rounded(_ f: RoadFix) -> RoadFix {
        var f = f
        f.rail = nil                       // not shown on the CarPlay card, so do not spend updates on it
        f.milepost = f.milepost.map { ($0 * 100).rounded(.down) / 100 + 0.0001 }
        f.ahead = f.ahead.prefix(2).map { Crossing(name: $0.name, miles: ($0.miles * 100).rounded() / 100) }
        return f
    }

    // Core Location calls these on the thread that created the manager, which is the main thread.
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let last = locs.last else { return }
        MainActor.assumeIsolated { update(last) }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        MainActor.assumeIsolated { if running && session == nil { start() } }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        MainActor.assumeIsolated { message = denied ? "Location is off for Milepost." : "Waiting for GPS." }
    }
}
