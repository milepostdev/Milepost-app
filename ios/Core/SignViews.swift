#if canImport(SwiftUI)
import SwiftUI

extension Color {
    static let guide = Color(red: 0, green: 0.42, blue: 0.31)      // highway guide sign green
}

/// Amber from 3 over the limit, red from 10 over.
func overColor(_ mph: Int, limit: Int?) -> Color? {
    guard let limit else { return nil }
    return mph - limit >= 10 ? Color(red: 0.81, green: 0.09, blue: 0.09) : mph - limit >= 3 ? Color(red: 1, green: 0.69, blue: 0) : nil
}

struct LimitSign: View {
    var limit: Int?
    var size: CGFloat = 64
    var body: some View {
        VStack(spacing: 0) {
            Text("SPEED\nLIMIT").font(.system(size: size * 0.17, weight: .bold)).multilineTextAlignment(.center)
            Text(limit.map(String.init) ?? "--").font(.system(size: size * 0.52, weight: .heavy)).monospacedDigit()
        }
        .foregroundStyle(.black)
        .frame(width: size * 0.86, height: size * 1.06)
        .background(RoundedRectangle(cornerRadius: size * 0.09).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: size * 0.06).strokeBorder(.black, lineWidth: size * 0.03).padding(size * 0.035))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(limit.map { "Speed limit \($0)" } ?? "Speed limit unknown")
    }
}

extension RoadFix {
    var title: String { aka.isEmpty ? road : road + " / " + aka }
    var milepostText: String? { milepost.map { String(format: "MM %.2f", ($0 * 100).rounded(.down) / 100) } }
    var shortDirection: String {
        ["Northbound": "NB", "Southbound": "SB", "Eastbound": "EB", "Westbound": "WB"][direction] ?? ""
    }
}
#endif
