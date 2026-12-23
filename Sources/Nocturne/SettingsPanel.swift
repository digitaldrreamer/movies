import SwiftUI
import AppKit
import NocturneCore

struct SettingsPanel: View {
    @EnvironmentObject private var model: AppModel
    @State private var section = "Playback"
    @State private var tmdb = ""
    @State private var subtitles = ""
    @State private var subtitleToken = ""
    @State private var addon = ""
    @State private var message: String?
    @State private var clearing = false
    var body: some View {
        PanelShell(title: "Make yourself at home.", subtitle: "Preferences, connections and your people.", width: 1080) {
            HStack(spacing: 18) {
                ForEach(["Playback", "Connections", "Profiles"], id: \.self) { value in
                    CinemaAction(title: value, primary: section == value, compact: true) { section = value }
                }
            }
            FocusScroll {
                VStack(alignment: .leading, spacing: 28) {
                    switch section {
                    case "Connections": connections
                    case "Profiles": profiles
                    default: playback
                    }
                }.padding(.vertical, 6)
            }
            if let message { Text(message).font(.system(size: 19)).foregroundStyle(Cinema.amber) }
            HStack {
                Text("Nocturne 0.1 · Native on macOS").font(.system(size: 18)).foregroundStyle(Cinema.muted)
                Spacer()
                CinemaAction(title: "Save preferences", icon: "checkmark", primary: true, compact: true, action: save).frame(width: 270)
            }
        }
        .onAppear {
            tmdb = model.vault.read("tmdb") ?? ""; subtitles = model.vault.read("opensubtitles") ?? ""
            subtitleToken = model.vault.read("opensubtitlesToken") ?? ""
        }
        .confirmationDialog("Remove Nocturne's downloaded torrent cache? Your original video files, profiles and watchlists are kept.", isPresented: $clearing) {
            Button("Clear torrent cache", role: .destructive) {
                do {
                    model.stopPlayback()
                    let cache = try TorrentController.cacheDirectory()
                    let children = try FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)
                    for child in children { try FileManager.default.removeItem(at: child) }
                    message = "Torrent cache cleared."
                } catch { message = error.localizedDescription }
            }
        }
    }
    private var playback: some View {
        VStack(alignment: .leading, spacing: 30) {
            settingHeading("Storage & network", text: "The native torrent engine runs on this Mac. Video never passes through a hosted Nocturne server.")
            CinemaStepper(title: "Cache budget · GB", value: $model.cacheGB, range: 1...500, step: 5)
            Text("Checked against the selected file and free disk space before a torrent starts.").font(.system(size: 19)).foregroundStyle(Cinema.muted)
            CinemaStepper(title: "Download · MB/s (0 = unlimited)", value: $model.downloadMB, range: 0...100)
            CinemaStepper(title: "Upload · MB/s (0 = unlimited)", value: $model.uploadMB, range: 0...50)
            CinemaAction(title: "Clear torrent cache…", icon: "internaldrive", compact: true) { clearing = true }.frame(width: 290)
            Divider()
            settingHeading("Comfort & access", text: "macOS reduced transparency and contrast preferences are respected.")
            Toggle("Reduce motion", isOn: $model.reduceMotion).font(.system(size: 24)).toggleStyle(.switch)
                .cinemaFocusable { model.reduceMotion.toggle() }
            Toggle("Require Mac authentication at launch", isOn: $model.deviceUnlock).font(.system(size: 24)).toggleStyle(.switch)
                .cinemaFocusable { model.deviceUnlock.toggle() }
                .onChange(of: model.deviceUnlock) { _, value in
                    if value {
                        Task {
                            do { if !(try await CredentialVault.authenticate(reason: "Enable device unlock for Nocturne.")) { model.deviceUnlock = false } }
                            catch { model.deviceUnlock = false; message = error.localizedDescription }
                        }
                    }
                }
            Text("Device unlock uses Touch ID or your Mac password. Profiles use optional six-digit passcodes.").font(.system(size: 19)).foregroundStyle(Cinema.muted)
        }
    }
    private var connections: some View {
        VStack(alignment: .leading, spacing: 24) {
            settingHeading("One list. Multiple free sources.", text: "Only peer-to-peer streams are accepted from these providers. No paid debrid account is required. Individual providers may be unavailable.")
            ForEach(model.addonProviders) { provider in
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(provider.name).font(.system(size: 24, weight: .medium))
                        Text(provider.root).font(.system(size: 18)).foregroundStyle(Cinema.muted)
                    }
                    Spacer()
                    Button("Remove") { model.addonProviders.removeAll { $0.id == provider.id } }.buttonStyle(.plain).foregroundStyle(Cinema.muted)
                }.padding(22).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
            }
            HStack {
                NativeTextField(prompt: "Free add-on manifest URL", text: $addon)
                IconAction(title: "Add source provider", icon: "plus.circle", action: addProvider)
            }
            Divider()
            settingHeading("Metadata & reviews", text: "Cinemeta provides the catalog without a key. An optional free TMDB API token enables community reviews.")
            NativeTextField(prompt: "TMDB API read access token (optional)", text: $tmdb, secure: true)
            settingHeading("OpenSubtitles", text: "Use your API key and account token. Your account's download allowance applies.")
            NativeTextField(prompt: "OpenSubtitles API key", text: $subtitles, secure: true)
            NativeTextField(prompt: "OpenSubtitles account token", text: $subtitleToken, secure: true)
            Text("Credentials are stored in macOS Keychain. Saving a credential does not verify the provider connection.").font(.system(size: 18)).foregroundStyle(Cinema.muted)
            HStack(spacing: 25) {
                Link("TMDB", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                Link("OpenSubtitles", destination: URL(string: "https://www.opensubtitles.com/consumers")!)
            }.font(.system(size: 20)).foregroundStyle(Cinema.focus)
        }
    }
    private var profiles: some View {
        VStack(alignment: .leading, spacing: 25) {
            settingHeading("Your people", text: "Each profile has its own saved list and viewing progress.")
            ForEach(model.profiles) { profile in
                HStack(spacing: 22) {
                    Avatar(index: profile.avatar, size: 84)
                    Text(profile.name).font(.system(size: 28, weight: .medium))
                    if model.vault.hasPasscode(profileID: profile.id) { Image(systemName: "lock.fill").foregroundStyle(Cinema.muted) }
                    Spacer()
                    CinemaAction(title: "Edit profile", icon: "pencil", compact: true) { model.editProfile(profile) }.frame(width: 210)
                }.padding(20).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 18))
            }
            CinemaAction(title: "Add profile", icon: "plus", compact: true) { model.editProfile(nil) }.frame(width: 240)
            CinemaAction(title: "Switch profile", icon: "person.crop.circle", compact: true) { model.switchProfile() }.frame(width: 240)
        }
    }
    private func settingHeading(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 29, weight: .medium))
            Text(text).font(.system(size: 20)).foregroundStyle(Cinema.muted).lineSpacing(5)
        }
    }
    private func save() {
        do {
            try model.vault.save(tmdb.trimmingCharacters(in: .whitespacesAndNewlines), account: "tmdb")
            try model.vault.save(subtitles.trimmingCharacters(in: .whitespacesAndNewlines), account: "opensubtitles")
            try model.vault.save(subtitleToken.trimmingCharacters(in: .whitespacesAndNewlines), account: "opensubtitlesToken")
            model.savePreferences()
        } catch { message = error.localizedDescription }
    }
    private func addProvider() {
        guard var components = URLComponents(string: addon.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme == "https", let host = components.host, components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else {
            message = "Use an HTTPS manifest URL without account credentials or a query string."; return
        }
        if components.path.hasSuffix("/manifest.json") { components.path = String(components.path.dropLast(14)) }
        guard let root = components.url?.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")),
              !model.addonProviders.contains(where: { $0.root == root }) else { message = "That provider is already in your list."; return }
        model.addonProviders.append(AddonProvider(name: host, root: root)); addon = ""; message = "Provider added. Free peer-to-peer results will be combined with the others."
    }
}
