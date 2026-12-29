import Foundation
import SwiftUI
import notify

@main
struct CaveApp: App {
    private static let words = Bundle.main.url(forResource: "home-words", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }
        .flatMap { HomeWords([UInt8]($0), languages: Locale.preferredLanguages) }

    /// There is no line to a real home yet. A test gives other answers, and says when the next one comes.
    @State private var home = InventedHome(answers: UserDefaults.standard.stringArray(forKey: "answers") ?? [])

    var body: some Scene {
        WindowGroup {
            if CommandLine.arguments.contains("-fixtures") {
                FixtureBrowser()
            } else if let words = Self.words {
                HomeView(screen: HomeScreen(home.shown, names: home.names, words: words),
                         invented: InventedHome.sentence(in: Locale.preferredLanguages))
                    .task {
                        var token: Int32 = 0
                        notify_register_dispatch("cave.next-answer", &token, .main) { _ in home.isAsked() }
                    }
            } else {
                // Without its words the app has none of its own. So it takes a sentence of the system.
                ContentUnavailableView(CocoaError(.fileReadCorruptFile).localizedDescription, systemImage: "exclamationmark.triangle")
            }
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
