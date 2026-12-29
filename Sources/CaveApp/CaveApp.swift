import Foundation
import SwiftUI

@main
struct CaveApp: App {
    var body: some Scene {
        WindowGroup {
            if CommandLine.arguments.contains("-fixtures") { FixtureBrowser() } else { InventedHomeView() }
        }
    }
}

/// The app shows this home as long as there is no line to a real one.
private struct InventedHomeView: View {
    private static let words = Bundle.main.url(forResource: "home-words", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }
        .flatMap { HomeWords([UInt8]($0), languages: Locale.preferredLanguages) }

    /// A test says with the word -answers what the home answers.
    @State private var home = InventedHome(answers: UserDefaults.standard.stringArray(forKey: "answers") ?? [])
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if let words = Self.words {
            HomeView(screen: home.screen(in: words), invented: InventedHome.sentence(in: Locale.preferredLanguages))
                .onChange(of: phase) { if $1 == .background { home.isAsked() } }
        } else {
            // Without its words the app has none of its own. So it takes the ones of the system.
            ContentUnavailableView(CocoaError(.fileReadCorruptFile).localizedDescription, systemImage: "exclamationmark.triangle")
        }
    }
}

private struct FixtureBrowser: View {
    private static let names = ["Measured","Measured zero","Estimated","Missing","Unsupported","Contradictory","Expired"]
    @State private var selection = 0
    private let models: [RoomModeState] = Self.loadModels()

    private static func loadModels() -> [RoomModeState] {
        do {
            guard let url = Bundle.main.url(forResource: "native-room-client-v1", withExtension: "json"),
                  let f = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? SnapshotCheck.Obj,
                  let now = SnapshotCheck.stamp(f["evaluation_now"]),
                  let cases = f["cases"] as? [SnapshotCheck.Obj], cases.count == names.count else { return [] }
            let context = SnapshotCheck.Context(siteID:"site-1",roomID:"room-1",mode:"room",now:now,offline:false,prior:nil)
            let mapped = cases.compactMap { NativeRoomPresentation.model($0, context:context) }
            guard mapped.count == names.count else { return [] }
            return mapped
        } catch { return [] }
    }
    var body: some View {
        NavigationStack {
            VStack {
                Text("Read-only synthetic fixture · no live connection")
                    .font(.footnote).foregroundStyle(.secondary)
                if models.count == Self.names.count {
                    Picker("Native fixture scenario", selection:$selection) {
                        ForEach(Self.names.indices,id:\.self) { i in Text(Self.names[i]).tag(i) }
                    }.pickerStyle(.menu).accessibilityIdentifier("fixture-scenario")
                    RoomModeView(model:models[selection])
                } else {
                    Text("Snapshot rejected. No value displayed.").accessibilityIdentifier("fixture-rejected")
                }
            }.navigationTitle("Cave Fixtures")
        }
    }
}
