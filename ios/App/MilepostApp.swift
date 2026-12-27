import SwiftUI

@main
struct MilepostApp: App {
    @State private var drive = DriveModel()
    var body: some Scene {
        WindowGroup { DriveView(drive: drive) }
    }
}
