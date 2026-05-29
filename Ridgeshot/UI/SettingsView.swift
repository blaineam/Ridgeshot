import SwiftUI
import RidgeshotCore

struct SettingsView: View {
    @EnvironmentObject private var session: GameSession
    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var haptics: HapticsManager
    @EnvironmentObject private var units: UnitsPreference
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bulletTrailColor", store: SharedDefaults.store) private var bulletTrailColor: String = BulletTrailColor.amber.rawValue

    var body: some View {
        NavigationStack {
            Form {
                Section("Units") {
                    Picker("Distance", selection: $units.units) {
                        ForEach(DistanceUnits.allCases) { unit in
                            Text(unit.displayName).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Picker("Targets", selection: $session.preferredTargetMode) {
                        ForEach(TargetMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Targets")
                } footer: {
                    Text("Olympic uses the classic 10-ring paper boss. 3D Animals cycles whitetail → turkey → boar, two shots per animal before it changes.")
                        .font(.footnote)
                }
                Section("Sound") {
                    Toggle("Music", isOn: $audio.musicEnabled)
                    Toggle("Sound effects", isOn: $audio.sfxEnabled)
                }
                Section("Feel") {
                    Toggle("Haptics", isOn: $haptics.enabled)
                }
                Section {
                    Picker("Bullet trail", selection: $bulletTrailColor) {
                        ForEach(BulletTrailColor.allCases) { c in
                            Label(c.displayName, systemImage: "circle.fill")
                                .foregroundStyle(c.swiftUIColor)
                                .tag(c.rawValue)
                        }
                    }
                } header: {
                    Text("Cinematic")
                } footer: {
                    Text("Color of the tracer streak that follows the bullet during the cinematic chase-cam after a hit.")
                        .font(.footnote)
                }
                Section("Help") {
                    Button("Replay tutorial") {
                        session.resetTutorial()
                        haptics.uiSelect()
                        dismiss()
                    }
                }
                Section("About") {
                    LabeledContent("Version", value: Self.appVersion)
                    Link("Support", destination: URL(string: "https://ridgeshot.app/support")!)
                    Link("Privacy", destination: URL(string: "https://ridgeshot.app/privacy")!)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private static var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}
