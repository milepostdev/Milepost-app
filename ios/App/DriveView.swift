import SwiftUI

struct DriveView: View {
    let drive: DriveModel
    @Environment(\.scenePhase) private var phase
    @State private var askKey = false
    @State private var keyText = ""

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ScrollView { VStack(alignment: .leading, spacing: 20) {
                if let f = drive.fix { road(f); next(f) } else { empty }
                place
                Spacer(minLength: 0)
                if let m = drive.message { Text(m).font(.callout).foregroundStyle(.yellow) }
                bottom
                Button(drive.running ? "End drive" : "Start drive") { drive.running ? drive.stop() : drive.start() }
                    .font(.title2.bold()).frame(maxWidth: .infinity, minHeight: 60)
                    .background(drive.running ? Color(white: 0.2) : .guide, in: .rect(cornerRadius: 14))
            }
            .foregroundStyle(.white).padding(20) }
        }
        .preferredColorScheme(.dark)
        .alert("what3words key", isPresented: $askKey) {
            TextField("Key", text: $keyText).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Save") { drive.wordsKey = keyText.trimmingCharacters(in: .whitespaces); keyText = "" }
            Button("Cancel", role: .cancel) { keyText = "" }
        } message: { Text("Leave it blank to turn what3words off.") }
        .onChange(of: phase) { _, new in if new == .active { drive.refreshActivity() } }
    }

    private func road(_ f: RoadFix) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(f.road).font(.system(size: 40, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
            HStack(spacing: 12) {
                if !f.direction.isEmpty { Text(f.direction) }
                Text("\(f.county) County").foregroundStyle(.white.opacity(0.8))
            }.font(.title3)
            if let mp = f.milepost {
                Text("Mile").font(.title3.bold()).padding(.top, 6)
                Text(String(format: "%.2f", (mp * 100).rounded(.down) / 100)).font(.system(size: 88, weight: .heavy))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.guide, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.white, lineWidth: 2).padding(4))
    }

    @ViewBuilder private func next(_ f: RoadFix) -> some View {
        if let n = f.ahead.first {
            VStack(alignment: .leading, spacing: 4) {
                Text("Next cross street").font(.title3).foregroundStyle(.white.opacity(0.75))
                Text(n.name).font(.system(size: 60, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.45)
                Text(RoadEngine.distance(n.miles)).font(.system(size: 40, weight: .semibold)).monospacedDigit()
                ForEach(f.ahead.dropFirst(), id: \.self) { x in
                    HStack { Text(x.name); Spacer(); Text(RoadEngine.distance(x.miles)).monospacedDigit() }
                        .font(.title2).foregroundStyle(.white.opacity(0.75)).padding(.top, 6)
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
                if let a = drive.address { Text(a); Text("About \(drive.addressFeet) ft away").font(.callout).foregroundStyle(.white.opacity(0.75)) }
                if let w = drive.words { Text(w).foregroundStyle(Color(red: 1, green: 0.56, blue: 0.53)) }
                Text(String(format: "%.6f, %.6f", c.latitude, c.longitude)).monospacedDigit()
            }.font(.title3.bold()).textSelection(.enabled)
        } else if !drive.running {
            Button(drive.wordsKey.isEmpty ? "Add what3words" : "Change what3words key") { askKey = true }
                .font(.title3).frame(minHeight: 44)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(drive.running ? "Looking for your road" : "Milepost").font(.system(size: 40, weight: .heavy))
            Text(drive.running ? "Covers eight eastern Colorado counties."
                               : "Start the drive before you pull out. It shows on CarPlay by itself.").font(.title3)
        }
    }

    private var bottom: some View {
        HStack(alignment: .bottom) {
            LimitSign(limit: drive.fix?.limit, size: 100)
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(drive.mph)").font(.system(size: 84, weight: .heavy)).monospacedDigit()
                Text("mph").font(.title3).foregroundStyle(.white.opacity(0.75))
            }
        }
    }
}
