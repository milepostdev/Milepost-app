import SwiftUI

/// Shown each time the app is launched. It does not come back while the app stays open in the background.
private let disclaimer = "Not an official source. Milepost is a personal project and is not affiliated with or endorsed by any government agency. Mileposts, road names, speed limits, guardrails, addresses and GPS positions can be wrong, late or missing. Posted signs and road conditions always come first. Confirm your location yourself before relying on it, especially in an emergency. Do not handle your phone while driving. Provided as is, with no warranty. Use at your own risk."

struct DriveView: View {
    @State private var agreed = false
    let drive: DriveModel
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()   // follows the phone's day and night setting
            ScrollView { VStack(alignment: .leading, spacing: 20) {
                if let f = drive.fix { road(f); next(f) } else { empty }
                place
                Spacer(minLength: 0)
                if let m = drive.message { Text(m).font(.callout).foregroundStyle(.orange) }
                bottom
                if let r = drive.fix?.rail { guardrail(r); changes(r) }
                Button(drive.running ? "End drive" : "Start drive") { drive.running ? drive.stop() : drive.start() }
                    .font(.title2.bold()).frame(maxWidth: .infinity, minHeight: 60)
                    .foregroundStyle(.white).background(drive.running ? Color(white: 0.3) : .guide, in: .rect(cornerRadius: 14))
                if !drive.mine.isEmpty {
                    DisclosureGroup(drive.mineNote) {
                        ForEach(drive.mine.prefix(30)) { g in
                            HStack { Text(g.words); Spacer(); Button("Take back") { drive.takeBack(g.id) }.buttonStyle(.bordered) }
                        }
                    }.font(.footnote)
                }
                Text(disclaimer)
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary).padding(20) }
        }
        .overlay(alignment: .bottom) {
            if let h = drive.hello {
                Text(h).font(.title.bold()).foregroundStyle(.white).multilineTextAlignment(.center)
                    .padding(22).frame(maxWidth: .infinity).background(Color(red: 0.7, green: 0.07, blue: 0.25), in: .rect(cornerRadius: 16))
                    .padding(16).allowsHitTesting(false)
            }
        }
        .fullScreenCover(isPresented: Binding(get: { !agreed }, set: { _ in })) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Before you start").font(.largeTitle.bold())
                    Text(disclaimer).font(.title3)
                    Button("I understand and agree") { agreed = true }
                        .font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 60)
                        .foregroundStyle(.white).background(Color.guide, in: .rect(cornerRadius: 14))
                }.padding(24)
            }.interactiveDismissDisabled()
        }
        .onChange(of: phase) { _, new in if new == .active { drive.refreshActivity() } }
    }

    private func road(_ f: RoadFix) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(f.title).font(.system(size: f.aka.isEmpty ? 40 : 30, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.6)
            HStack(spacing: 12) {
                if !f.heading.isEmpty { Text(f.heading).font(.system(size: 25, weight: .heavy)) }
                Text("\(f.county) County").opacity(0.8)
            }.font(.title3)
            if let mp = f.milepost {
                Text("Mile").font(.title3.bold()).padding(.top, 6)
                Text(String(format: "%.2f", (mp * 100).rounded(.down) / 100)).font(.system(size: 88, weight: .heavy))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .foregroundStyle(.white)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.guide, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.white, lineWidth: 2).padding(4))
    }

    @ViewBuilder private func next(_ f: RoadFix) -> some View {
        if let n = f.ahead.first {
            VStack(alignment: .leading, spacing: 4) {
                Text(f.direction.isEmpty ? "Nearest cross street" : "Next cross street").font(.title3).foregroundStyle(.secondary)
                Text(n.name).font(.system(size: n.name.count > 14 ? 44 : 60, weight: .heavy)).lineLimit(3).minimumScaleFactor(0.45)
                Text(RoadEngine.distance(n.miles)).font(.system(size: 40, weight: .semibold)).monospacedDigit()
                ForEach(f.ahead.dropFirst(), id: \.self) { x in
                    HStack { Text(x.name); Spacer(); Text(RoadEngine.distance(x.miles)).monospacedDigit() }
                        .font(.title2).foregroundStyle(.secondary).padding(.top, 6)
                }
            }
        } else {
            Text(f.direction.isEmpty ? "Drive a few yards to set your direction." : "No more cross streets on this road.")
                .font(.title2)
        }
    }

    @ViewBuilder private var place: some View {
        if let c = drive.coordinate {
            VStack(alignment: .leading, spacing: 4) {
                if let a = drive.address { Text(a); Text(RoadEngine.distance(Double(drive.addressFeet) / 5280) + " away").font(.callout).foregroundStyle(.secondary) }
                Text(String(format: "%.6f, %.6f", c.latitude, c.longitude)).monospacedDigit()
            }.font(.callout.bold()).textSelection(.enabled)
        }
    }

    private static let side = ["R": "right", "L": "left"]
    private static let kinds: [Character: String] = ["w": "steel", "c": "concrete", "k": "cable", "b": "bridge rail", "o": "type not listed"]

    private func guardrail(_ r: Rail) -> some View {
        let n = r.items.first
        let now = r.miles == 0 && n?.side != "?"
        let old = !now && !r.past.isEmpty
        let target = (now ? r.items : r.past).sorted { $0.side < $1.side }
        var kinds: [String] = []
        for c in r.items.flatMap({ Array($0.kinds) }) { if let k = Self.kinds[c], !kinds.contains(k) { kinds.append(k) } }
        let feet = max(10, Int(((r.items.map(\.feet).max() ?? 0) / 10).rounded()) * 10)
        let title = n == nil ? "No guardrail listed ahead" : n!.side == "?" ? "Nearest guardrail"
            : r.items.count > 1 ? "Guardrail on both sides" : "Guardrail on " + (Self.side[n!.side] ?? "")
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.bold())
                if let m = r.miles { Text(now ? "Beside you now" : RoadEngine.distance(m)).font(.system(size: 32, weight: .heavy)).monospacedDigit() }
                if n != nil { Text(kinds.joined(separator: " and ") + ", \(feet) ft long" + drive.railNote(r.items)).font(.callout).opacity(0.8) }
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                if drive.undo != nil { Button("Undo") { drive.undoLast() } }
                else if drive.canMark {
                    ForEach(target, id: \.id) { i in
                        Button(notThere(i, old: old, two: target.count > 1)) { drive.say(i, there: false) }
                    }
                }
            }.font(.body.bold()).buttonStyle(.bordered).controlSize(.large)
        }
        .foregroundStyle(now ? Color.white : .primary).tint(now ? .white : .primary)
        .padding(12).background(now ? Color(red: 0.11, green: 0.31, blue: 0.57) : Color.secondary.opacity(0.15), in: .rect(cornerRadius: 14))
    }
    /// Someone else's change to confirm, or adding a guardrail.
    @ViewBuilder private func changes(_ r: Rail) -> some View {
        let text = changeText(r)
        VStack(alignment: .leading, spacing: 10) {
            if !text.isEmpty { Text(text).font(.body.bold()) }
            if let w = drive.adding {
                if w.side.isEmpty {
                    row([("Left", { drive.adding?.side = "L" }), ("Right", { drive.adding?.side = "R" })])
                } else if w.end == nil {
                    row([("Ends here", { drive.endAdding() })])
                } else {
                    row([("Steel", { drive.finishAdding(kind: "w") }), ("Concrete", { drive.finishAdding(kind: "c") })])
                    row([("Cable", { drive.finishAdding(kind: "k") }), ("Bridge rail", { drive.finishAdding(kind: "b") }), ("Not sure", { drive.finishAdding(kind: "o") })])
                }
                row([("Cancel", { drive.adding = nil })])
            } else if drive.canMark, drive.undo == nil {
                if let q = r.ask, q.from <= 0.03 {
                    row(q.gone ? [("It is there", { drive.say(q.item, there: true) })]
                               : [("Yes, it is there", { drive.say(q.item, there: true) }), ("No", { drive.say(q.item, there: false) })])
                }
                if drive.fix?.direction.isEmpty == false { row([("Add guardrail", { drive.startAdding() })]) }
            }
        }
    }
    private func row(_ b: [(String, () -> Void)]) -> some View {
        HStack { ForEach(b.indices, id: \.self) { i in Button(b[i].0, action: b[i].1) } }
            .font(.body.bold()).buttonStyle(.bordered).controlSize(.large).tint(.primary)
    }
    private func changeText(_ r: Rail) -> String {
        if let w = drive.adding {
            if w.side.isEmpty { return "Which side is the guardrail on?" }
            if w.end == nil { return "Guardrail on \(Self.side[w.side] ?? "") starts here. Go to where it ends, then tap Ends here." }
            return "What is it made of?"
        }
        if let q = r.ask {
            let side = Self.side[q.item.side] ?? "", here = q.from <= 0.03
            if q.gone { return "A guardrail on the \(side) here was marked not there." }
            return "Not confirmed yet: guardrail on \(side)" + (here ? " here" : " in " + RoadEngine.distance(q.from))
                + (here && drive.canMark ? ". Is it there?" : ".")
        }
        return drive.changesLeft <= 0 ? "Daily limit reached: \(RailList.cap) guardrail changes in 24 hours." : ""
    }
    private func notThere(_ i: RailItem, old: Bool, two: Bool) -> String {
        let s = Self.side[i.side] ?? ""
        return old ? (two ? "Last one, \(s) not there" : "Last one not there") : two ? s.capitalized + " not there" : "Not there"
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(drive.running ? "Looking for your road" : "Milepost").font(.system(size: 40, weight: .heavy))
            Text(drive.running ? "Covers roads in Colorado."
                               : "Start the drive before you pull out. It shows on CarPlay by itself.").font(.title3)
        }
    }

    private var bottom: some View {
        HStack(alignment: .bottom) {
            VStack(spacing: 4) {
                LimitSign(limit: drive.limit, size: 100)
                if !drive.limitRoad.isEmpty { Text(drive.limitRoad).font(.callout.bold()) }
            }
            Spacer()
            let over = overColor(drive.mph, limit: drive.limit)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(drive.mph)").font(.system(size: 84, weight: .heavy)).monospacedDigit()
                Text("mph").font(.title3)
            }
            .foregroundStyle(over == nil ? Color.primary : drive.mph - (drive.limit ?? 0) >= 10 ? .white : .black)
            .padding(.horizontal, 14).padding(.vertical, 4)
            .background(over ?? .clear, in: .rect(cornerRadius: 14))
        }
    }
}
