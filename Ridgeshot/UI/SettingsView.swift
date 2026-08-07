import SwiftUI
import MillerKit
import RidgeshotCore

struct SettingsView: View {
    @EnvironmentObject private var session: GameSession
    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var haptics: HapticsManager
    @EnvironmentObject private var units: UnitsPreference
    @EnvironmentObject private var ageGate: AgeGateService
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bulletTrailColor", store: SharedDefaults.store) private var bulletTrailColor: String = BulletTrailColor.amber.rawValue
    /// True while the Declared Age Range sheet is up — disables the row
    /// so a double-tap can't fire two overlapping system requests.
    @State private var ageCheckRunning = false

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
                Section("Sound") {
                    Toggle("Music", isOn: $audio.musicEnabled)
                    Toggle("Sound effects", isOn: $audio.sfxEnabled)
                }
                Section("Feel") {
                    Toggle("Haptics", isOn: $haptics.enabled)
                }
                Section {
                    // Custom NavigationLink picker so every colour
                    // renders its actual swatch on both the Settings
                    // row AND inside the destination list. The
                    // default inline `Picker` collapses each Label
                    // to plain text on iOS, dropping the
                    // `foregroundStyle(c.swiftUIColor)` we set on
                    // the icon.
                    NavigationLink {
                        BulletTrailColorPickerList(selection: $bulletTrailColor)
                    } label: {
                        HStack {
                            Text("Bullet trail")
                                .foregroundStyle(.primary)
                            Spacer()
                            let current = BulletTrailColor(rawValue: bulletTrailColor) ?? .amber
                            Image(systemName: "circle.fill")
                                .foregroundStyle(current.swiftUIColor)
                                .shadow(color: .black.opacity(0.15), radius: 1)
                            Text(current.displayName)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Cinematic")
                } footer: {
                    Text("Color of the tracer streak that follows the bullet during the cinematic chase-cam after a hit.")
                        .font(.footnote)
                }
                // Age verification — the ONLY discovery affordance for the
                // age-gated 3D animal targets. Gated content is hidden
                // entirely elsewhere (no locked picker entries), so adults
                // need this row to find + run the one-time Declared Age
                // Range check. Visible only while verification is still
                // possible (not yet verified, iOS 26.2+, no screenshot
                // override); it disappears once verified and the animal
                // mode simply appears in the target pickers.
                if ageGate.canRequestVerification {
                    Section {
                        Button {
                            haptics.uiSelect()
                            ageCheckRunning = true
                            Task {
                                await ageGate.requestAdultVerification()
                                ageCheckRunning = false
                            }
                        } label: {
                            HStack {
                                Label("Age Verification", systemImage: "person.badge.shield.checkmark")
                                Spacer()
                                if ageCheckRunning { ProgressView() }
                            }
                        }
                        .disabled(ageCheckRunning)
                    } header: {
                        Text("Age Verification")
                    } footer: {
                        Text("Some target styles are 18+. Verify your age once with Apple's age check to add 3D animal targets to the target picker.")
                            .font(.footnote)
                    }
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

                LoveThisAppSection(app: .ridgeshot)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            // Post-verification feedback. Success needs no alert (the row
            // disappears and the gated modes appear) but every other
            // outcome explains itself: sub-18 bracket, declined sharing,
            // "no age range on this Apple Account" (with the Settings
            // path to add one), or an app-config error — instead of the
            // old silent no-op the user read as "it's broken".
            .alert(
                "Age Verification",
                isPresented: Binding(
                    get: { ageGate.feedbackMessage != nil },
                    set: { if !$0 { ageGate.clearLastOutcome() } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(ageGate.feedbackMessage ?? "")
            }
        }
    }

    private static var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}

/// Destination list for the bullet-trail colour. Each row is a full
/// HStack with a coloured swatch + name + checkmark so every colour
/// renders its actual shade.
private struct BulletTrailColorPickerList: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(BulletTrailColor.allCases) { c in
                Button {
                    selection = c.rawValue
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "circle.fill")
                            .font(.title3)
                            .foregroundStyle(c.swiftUIColor)
                            .shadow(color: .black.opacity(0.15), radius: 1)
                        Text(c.displayName)
                            .foregroundStyle(.primary)
                        Spacer()
                        if selection == c.rawValue {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                                .fontWeight(.semibold)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .navigationTitle("Bullet trail")
        .navigationBarTitleDisplayMode(.inline)
    }
}
