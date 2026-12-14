import SwiftUI

struct NotificationPreferencesView: View {
    @Bindable var store: NotificationCenterStore

    var body: some View {
        Form {
            Section("System Notification Permission") {
                LabeledContent("iOS Status", value: store.permissionState.rawValue)

                if store.permissionState == .notDetermined {
                    Button("Enable Notifications") {
                        Task { await store.requestPermissionIfAllowed() }
                    }
                    .tint(AppTheme.mutedVermilion)
                } else if store.permissionState == .denied {
                    Text("Notifications are currently disabled in iOS Settings. Open Settings → SparkFlow → Notifications to re-enable alerts.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }

            Section("Task & Agent Alerts") {
                Toggle("Approval Alerts (TASK_APPROVAL)", isOn: $store.preferences.approvalAlerts)
                Toggle("Task Completion Alerts", isOn: $store.preferences.taskCompletionAlerts)
                Toggle("Agent Failure Alerts", isOn: $store.preferences.agentFailureAlerts)
                Toggle("Agent Progress Alerts", isOn: $store.preferences.agentProgressAlerts)

                if store.preferences.agentProgressAlerts {
                    Picker("Progress Frequency", selection: $store.preferences.progressFrequency) {
                        ForEach(ProgressNotificationFrequency.allCases) { freq in
                            Text(freq.rawValue).tag(freq)
                        }
                    }
                }
            }

            Section("AI Usage & Budget Warnings") {
                Toggle("AI Quota Warnings", isOn: $store.preferences.aiQuotaWarnings)
                if store.preferences.aiQuotaWarnings {
                    Picker("Warning Threshold", selection: $store.preferences.quotaThresholdPercent) {
                        Text("50%").tag(50)
                        Text("80%").tag(80)
                        Text("90%").tag(90)
                        Text("100%").tag(100)
                    }
                }
                Toggle("Monthly Budget Warnings", isOn: $store.preferences.budgetAlerts)
            }

            Section("Provider-Specific Notifications") {
                Toggle("Gemini Notifications", isOn: $store.preferences.geminiAlertsEnabled)
                Toggle("Antigravity Notifications", isOn: $store.preferences.antigravityAlertsEnabled)
            }

            Section("Delivery & Quiet Hours") {
                Toggle("Quiet Hours", isOn: $store.preferences.quietHoursEnabled)
                if store.preferences.quietHoursEnabled {
                    Stepper("Start: \(store.preferences.quietHoursStartHour):00", value: $store.preferences.quietHoursStartHour, in: 0...23)
                    Stepper("End: \(store.preferences.quietHoursEndHour):00", value: $store.preferences.quietHoursEndHour, in: 0...23)
                }
                Toggle("Notification Sounds", isOn: $store.preferences.playSounds)
                Toggle("Show Content Previews", isOn: $store.preferences.showContentPreviews)
            }
        }
        .navigationTitle("Notification Preferences")
        .task {
            await store.refreshPermissionStatus()
        }
    }
}
