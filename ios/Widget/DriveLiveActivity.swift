import ActivityKit
import SwiftUI
import WidgetKit

@main
struct MilepostWidgets: WidgetBundle {
    var body: some Widget { DriveLiveActivity() }
}

struct DriveLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DriveAttributes.self) { context in
            DriveCard(state: context.state, stale: context.isStale)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let f = context.state.fix
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading) {
                        Text("\(f?.road ?? "Milepost") \(f?.shortDirection ?? "")").font(.headline)
                        if let mp = f?.milepostText { Text(mp).monospacedDigit() }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) { LimitSign(limit: (f?.limitRoad ?? "").isEmpty ? f?.limit : nil, size: 44) }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        NextStreet(fix: f, size: 24)
                        Spacer()
                        Text("\(context.state.mph) mph").font(.title2.bold()).monospacedDigit()
                    }
                }
            } compactLeading: {
                Text(f?.ahead.first?.name ?? f?.road ?? "Milepost").font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.6)
            } compactTrailing: {
                Text(f?.ahead.first.map { RoadEngine.distance($0.miles) } ?? "").font(.caption.bold()).monospacedDigit()
            } minimal: {
                Text("\(context.state.mph)").font(.caption.bold()).monospacedDigit()
            }
            .keylineTint(.guide)
        }
        .supplementalActivityFamilies([.small])     // the CarPlay Dashboard and Apple Watch layout
    }
}

struct NextStreet: View {
    var fix: RoadFix?
    var size: CGFloat
    var body: some View {
        if let n = fix?.ahead.first {
            VStack(alignment: .leading, spacing: 0) {
                Text(n.name).font(.system(size: size, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
                Text(RoadEngine.distance(n.miles)).font(.system(size: size * 0.75, weight: .semibold)).monospacedDigit()
            }
        } else {
            Text(fix == nil ? "Finding road" : "No cross street ahead").font(.system(size: size * 0.7, weight: .semibold))
        }
    }
}

struct DriveCard: View {
    @Environment(\.activityFamily) private var family
    var state: DriveAttributes.ContentState
    var stale: Bool

    var body: some View {
        Group { if family == .small { car } else { phone } }
            .foregroundStyle(.white)
            .opacity(stale ? 0.5 : 1)        // dimmed when GPS has gone quiet
    }

    private var place: some View {
        HStack(spacing: 6) {
            Text("\(state.fix?.road ?? "Milepost") \(state.fix?.shortDirection ?? "")").lineLimit(1).minimumScaleFactor(0.6)
            if let mp = state.fix?.milepostText { Text(mp).monospacedDigit().lineLimit(1).fixedSize() }
        }
    }

    private var car: some View {
        VStack(alignment: .leading, spacing: 2) {
            NextStreet(fix: state.fix, size: 22)
            Spacer(minLength: 0)
            place.font(.system(size: 16, weight: .heavy))
            HStack(spacing: 8) {
                Text("\(state.mph) mph").foregroundStyle(overColor(state.mph, limit: state.fix?.limit) ?? .white)
                if let l = state.fix?.limit { Text((state.fix?.limitRoad ?? "").isEmpty ? "Limit \(l)" : "\(state.fix?.limitRoad ?? "") limit \(l)").lineLimit(1).minimumScaleFactor(0.6) }
            }.font(.system(size: 13, weight: .bold)).monospacedDigit()
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var phone: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                NextStreet(fix: state.fix, size: 30)
                place.font(.title3.bold())
            }
            Spacer()
            VStack(spacing: 0) {
                Text("\(state.mph)").foregroundStyle(overColor(state.mph, limit: state.fix?.limit) ?? .white).font(.system(size: 34, weight: .heavy)).monospacedDigit()
                Text("mph").font(.caption)
            }
            VStack(spacing: 2) {
                LimitSign(limit: state.fix?.limit, size: 56)
                if let r = state.fix?.limitRoad, !r.isEmpty { Text(r).font(.caption2.bold()) }
            }
        }.padding(14)
    }
}
