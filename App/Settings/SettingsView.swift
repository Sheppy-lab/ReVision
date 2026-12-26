import ReVisionCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var preferences = model.preferences
        NavigationStack {
            Form {
                if let mac = model.mac.paired {
                    PairedMac(mac: mac)
                } else {
                    PairingForm()
                }

                Section("Saving") {
                    Picker("Best quality", selection: $preferences.quality) {
                        ForEach(VideoQuality.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    Toggle("Include captions", isOn: $preferences.savesCaptions)
                }

                Section {
                    ForEach(SkipSegment.Category.allCases, id: \.self) { category in
                        Toggle(category.settingName, isOn: skips(category))
                    }
                } header: {
                    Text("Skip automatically")
                } footer: {
                    Text("Viewers mark these parts through SponsorBlock. They're looked up when a video is saved, so skipping works offline too.")
                }
            }
            .navigationTitle("Settings")
        }
    }

    private func skips(_ category: SkipSegment.Category) -> Binding<Bool> {
        Binding {
            model.preferences.skipping.contains(category)
        } set: { isOn in
            if isOn { model.preferences.skipping.insert(category) } else { model.preferences.skipping.remove(category) }
        }
    }
}

private struct PairedMac: View {
    @Environment(AppModel.self) private var model
    let mac: MacConnection.Mac

    var body: some View {
        Section {
            LabeledContent(mac.name, value: model.mac.isReachable ? "Connected" : "Not answering")
            Button("Forget this Mac", role: .destructive) { model.mac.forget() }
        } header: {
            Text("Your Mac")
        } footer: {
            if !model.mac.isReachable {
                Text("Check that ReVision Companion is running and that both are on the same network. Saved videos play either way.")
            }
        }
        .task {
            while !Task.isCancelled {
                await model.mac.checkReachability()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

private struct PairingForm: View {
    @Environment(AppModel.self) private var model
    /// One of the Macs that were found, or nil to use the typed address.
    @State private var chosen: URL?
    @State private var typedAddress = ""
    @State private var code = ""
    @State private var problem: String?
    @State private var isPairing = false

    var body: some View {
        let nearby = model.mac.nearby
        Section {
            if model.mac.isLookingForbidden {
                Label("ReVision can't use your network. Turn it on in Settings › Privacy & Security › Local Network.", systemImage: "wifi.exclamationmark")
            } else if nearby.isEmpty {
                LabeledContent("Looking for your Mac") { ProgressView() }
            } else {
                Picker("Mac", selection: $chosen) {
                    ForEach(nearby) { Text($0.name).tag(Optional($0.address)) }
                    Text("Another address").tag(URL?.none)
                }
            }
            if chosen == nil {
                TextField("Or type its address, such as my-mac.local", text: $typedAddress)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            TextField("Code shown on your Mac", text: $code)
                .keyboardType(.numberPad)
            Button("Pair") { Task { await pair() } }
                .disabled(address == nil || code.filter(\.isNumber).count != 6 || isPairing)  // the Mac shows "123 456"
        } header: {
            Text("Your Mac")
        } footer: {
            if let problem {
                Text(problem).foregroundStyle(.red)
            } else {
                Text("Start ReVision Companion on your Mac, then type the 6-digit code it shows.")
            }
        }
        .onAppear { model.mac.startLooking() }
        .onDisappear { model.mac.stopLooking() }
        .onChange(of: nearby) {
            // Picks the first Mac found, and lets go of one that went away.
            if !nearby.contains(where: { $0.address == chosen }), typedAddress.isEmpty { chosen = nearby.first?.address }
        }
    }

    private var address: URL? {
        chosen ?? MacConnection.address(from: typedAddress)
    }

    private func pair() async {
        guard let address else { return }
        isPairing = true
        defer { isPairing = false }
        do {
            try await model.mac.pair(with: address, code: code)
        } catch CompanionError.wrongCode {
            problem = "That code isn't right. After a few tries your Mac shows a new one."
            code = ""
        } catch CompanionError.unreachable {
            problem = "Nothing answered there. Check that ReVision Companion is running and that both are on the same network."
        } catch CompanionError.refused(let message) {
            problem = message
        } catch {
            problem = error.localizedDescription
        }
    }
}

extension SkipSegment.Category {
    fileprivate var settingName: String {
        switch self {
        case .sponsor: "Sponsor reads"
        case .selfpromo: "Self-promotion and merch"
        case .interaction: "“Like and subscribe” reminders"
        case .intro: "Intros"
        case .outro: "End cards and credits"
        }
    }
}
