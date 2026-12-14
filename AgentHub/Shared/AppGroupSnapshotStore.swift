import Foundation
import WidgetKit

/// Non-secret App Group snapshot bridge shared between `AgentHub` and `AgentHubWidgets`.
/// Never stores API keys, GitHub tokens, Supabase service-role credentials, or private source code.
enum AppGroupSnapshotStore {
    static let appGroupIdentifier = "group.com.agenthub.shared"
    private static let snapshotKey = "agenthub.widget.snapshot.v1"

    static func save(_ snapshot: AgentHubWidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        if let sharedDefaults = UserDefaults(suiteName: appGroupIdentifier) {
            sharedDefaults.set(data, forKey: snapshotKey)
        }
        UserDefaults.standard.set(data, forKey: snapshotKey)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func load() -> AgentHubWidgetSnapshot? {
        if let sharedDefaults = UserDefaults(suiteName: appGroupIdentifier),
           let data = sharedDefaults.data(forKey: snapshotKey),
           let decoded = try? JSONDecoder().decode(AgentHubWidgetSnapshot.self, from: data) {
            return decoded
        }
        if let fallback = UserDefaults.standard.data(forKey: snapshotKey),
           let decoded = try? JSONDecoder().decode(AgentHubWidgetSnapshot.self, from: fallback) {
            return decoded
        }
        return nil
    }
}
