#if canImport(ActivityKit)
import ActivityKit
import Foundation

struct DriveAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var fix: RoadFix?
        var mph: Int
    }
    var started: Date
}
#endif
