import ActivityKit
import CoreLocation
import Observation
import UIKit

/// Reads GPS, asks the engine what road this is, and keeps the Live Activity current.
/// No account and no location history. The position goes to Apple now and then for the nearest address,
/// and to what3words only if a key has been added.
@MainActor @Observable
final class DriveModel: NSObject, CLLocationManagerDelegate {
    var fix: RoadFix?
    var mph = 0
    var running = false
    var coordinate: CLLocationCoordinate2D?
    var address: String?
    var addressFeet = 0
    var words: String?
    var wordsKey = UserDefaults.standard.string(forKey: "w3w") ?? "" {
        didSet { UserDefaults.standard.set(wordsKey, forKey: "w3w"); words = nil; lookedUp = nil }
    }
    var message: String?

    @ObservationIgnored private var lookedUp: CLLocation?
    @ObservationIgnored private var addressAt: CLLocation?
    @ObservationIgnored private var askedAt = Date.distantPast
    @ObservationIgnored private var askedFrom: CLLocation?
    @ObservationIgnored private var looking = false
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var engine: RoadEngine?
    @ObservationIgnored private var session: CLBackgroundActivitySession?
    @ObservationIgnored private var activity: Activity<DriveAttributes>?
    @ObservationIgnored private var sent: (state: DriveAttributes.ContentState, at: Date)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        if let url = Bundle.main.url(forResource: "roads", withExtension: "json"), let data = try? Data(contentsOf: url) {
            engine = try? RoadEngine(json: data)
        }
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
        manager.stopUpdatingLocation()
        session?.invalidate(); session = nil
        UIApplication.shared.isIdleTimerDisabled = false
        let old = activity; activity = nil; sent = nil
        Task { await old?.end(nil, dismissalPolicy: .immediate) }
        fix = nil; mph = 0; coordinate = nil; address = nil; addressAt = nil; words = nil; lookedUp = nil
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
        fix = engine?.locate(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                             course: loc.course >= 0 ? loc.course : nil, mph: speed)
        coordinate = loc.coordinate
        lookUp(loc, mph: speed)
        push()
    }

    /// Address and what3words change every few feet, so both are only looked up when nearly stopped.
    private func lookUp(_ loc: CLLocation, mph: Double) {
        if let l = lookedUp, loc.distance(from: l) > 60, mph > 5 { words = nil; lookedUp = nil }   // the address stays up
        if let p = addressAt { addressFeet = Int(p.distance(from: loc) * 3.28084) }
        // Stopped: look up once per stop. Driving: address only, every half mile and no more than once a minute.
        let stopped = mph < 5 && (lookedUp.map { loc.distance(from: $0) > 15 } ?? true)
        let rolling = mph >= 5 && Date.now.timeIntervalSince(askedAt) > 60 && (askedFrom.map { loc.distance(from: $0) > 800 } ?? true)
        guard !looking, stopped || rolling else { return }
        looking = true; askedAt = .now; askedFrom = loc
        if stopped { lookedUp = loc }
        let key = stopped ? wordsKey : ""
        Task {
            if let p = try? await CLGeocoder().reverseGeocodeLocation(loc).first, let n = p.subThoroughfare, let s = p.thoroughfare {
                address = [n + " " + s, p.locality].compactMap { $0 }.joined(separator: ", ")
                addressAt = p.location
                addressFeet = Int((p.location?.distance(from: loc) ?? 0) * 3.28084)
            }
            if !key.isEmpty { words = await Self.words(loc.coordinate, key: key) }
            try? await Task.sleep(for: .seconds(3))
            looking = false
        }
    }

    private static func words(_ c: CLLocationCoordinate2D, key: String) async -> String {
        struct Reply: Decodable { var words: String? }
        let at = String(format: "%.6f%%2C%.6f", c.latitude, c.longitude)
        guard let url = URL(string: "https://api.what3words.com/v3/convert-to-3wa?coordinates=" + at) else { return "" }
        var r = URLRequest(url: url, timeoutInterval: 10)
        r.setValue(key, forHTTPHeaderField: "X-Api-Key")
        guard let (data, _) = try? await URLSession.shared.data(for: r) else { return "what3words needs a signal" }
        if let w = (try? JSONDecoder().decode(Reply.self, from: data))?.words { return "///" + w }
        return "what3words did not accept that key or plan"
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
