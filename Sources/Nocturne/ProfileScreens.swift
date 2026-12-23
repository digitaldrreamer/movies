import SwiftUI
import NocturneCore

struct DeviceLockScreen: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(spacing: 30) {
            Image(systemName: "touchid").font(.system(size: 65, weight: .light)).foregroundStyle(Cinema.focus)
            DisplayTitle(text: "Your evening is waiting.", size: 64)
            Text("Unlock Nocturne with your Mac.").font(.system(size: 25)).foregroundStyle(Cinema.muted)
            CinemaAction(title: "Unlock", icon: "lock.open", primary: true) { model.unlockDevice() }.frame(width: 260)
        }.padding(65).background(FrostedSurface()).onAppear { model.unlockDevice() }
    }
}

struct WelcomeScreen: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text("NOCTURNE").font(.system(size: 27, weight: .semibold)).tracking(5)
            Spacer()
            Eyebrow(text: "A little less scrolling. A little more cinema.")
            DisplayTitle(text: "Make room\nfor a good film.", size: 112)
            Text("Your films, your people, your evening.\nA cinema that feels at home on your Mac.")
                .font(.system(size: 29)).foregroundStyle(Cinema.muted).lineSpacing(8)
            HStack(spacing: 20) {
                CinemaAction(title: "Make yourself at home", icon: "arrow.right", primary: true) { model.finishWelcome() }.frame(width: 370)
                CinemaAction(title: "Open a film", icon: "folder") { model.openLocalFile() }.frame(width: 230)
            }.padding(.top, 14)
            Spacer().frame(height: 65)
            Text("Local profiles  ·  Direct playback  ·  No subscription required")
                .font(.system(size: 19)).foregroundStyle(Cinema.muted)
        }.padding(100).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct ProfilesScreen: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(spacing: 28) {
            Text("NOCTURNE").font(.system(size: 25, weight: .semibold)).tracking(5).padding(.top, 72)
            Spacer()
            Eyebrow(text: model.managingProfiles ? "Your household" : "An evening of your own")
            DisplayTitle(text: model.managingProfiles ? "Make it yours." : "Who's watching?", size: 80)
            Text(model.managingProfiles ? "Choose a profile to change its name, artwork or passcode." : "Pick your corner of the cinema.")
                .font(.system(size: 25)).foregroundStyle(Cinema.muted)
            FocusScroll(axis: .horizontal) {
                HStack(alignment: .top, spacing: 64) {
                    ForEach(model.profiles) { profile in
                        Button {
                            if model.managingProfiles { model.editProfile(profile) } else { model.chooseProfile(profile) }
                        } label: {
                            VStack(spacing: 22) {
                                Avatar(index: profile.avatar, size: 190)
                                    .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 2))
                                    .overlay(alignment: .bottomTrailing) {
                                        if model.managingProfiles || model.vault.hasPasscode(profileID: profile.id) {
                                            Image(systemName: model.managingProfiles ? "pencil" : "lock.fill")
                                                .font(.system(size: 23)).frame(width: 48, height: 48).background(Cinema.ink, in: Circle())
                                        }
                                    }
                                Text(profile.name).font(.system(size: 28, weight: .medium)).foregroundStyle(Cinema.text)
                            }.padding(12)
                        }.buttonStyle(.plain).cinemaFocusable(priority: 6) {
                            if model.managingProfiles { model.editProfile(profile) } else { model.chooseProfile(profile) }
                        }
                    }
                    if model.profiles.count < 8 {
                        Button { model.editProfile(nil) } label: {
                            VStack(spacing: 22) {
                                Image(systemName: "plus").font(.system(size: 48, weight: .light))
                                    .frame(width: 190, height: 190).background(.white.opacity(0.06), in: Circle())
                                    .overlay(Circle().strokeBorder(.white.opacity(0.2), style: StrokeStyle(lineWidth: 2, dash: [6,8])))
                                Text("Add profile").font(.system(size: 28)).foregroundStyle(Cinema.muted)
                            }.padding(12)
                        }.buttonStyle(.plain).cinemaFocusable { model.editProfile(nil) }
                    }
                }.padding(20).frame(minWidth: 1600)
            }.frame(height: 290).padding(.top, 50)
            Spacer().frame(height: 18)
            CinemaAction(title: model.managingProfiles ? "Done" : "Manage profiles", icon: model.managingProfiles ? "checkmark" : "pencil", compact: true) {
                model.managingProfiles.toggle()
            }.frame(width: 240)
            Spacer()
            Text("Separate watchlists. Separate progress. The same good screen.")
                .font(.system(size: 19)).foregroundStyle(Cinema.muted).padding(.bottom, 60)
        }
    }
}

struct ProfileEditor: View {
    var profile: Profile?
    @EnvironmentObject private var model: AppModel
    @State private var name = ""
    @State private var avatar = 0
    @State private var locked = false
    @State private var pin = ""
    @State private var confirmation = ""
    @State private var error: String?
    @State private var deleting = false
    var body: some View {
        PanelShell(title: profile == nil ? "A space for you." : "Your profile.", subtitle: "Saved privately on this Mac.", width: 820) {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 30) {
                    ForEach(0..<3) { index in
                        Button { avatar = index } label: {
                            Avatar(index: index, size: 120)
                                .padding(7).overlay(Circle().strokeBorder(avatar == index ? Cinema.focus : .clear, lineWidth: 3))
                        }.buttonStyle(.plain).cinemaFocusable { avatar = index }.accessibilityLabel("Avatar \(index + 1)")
                    }
                }
                NativeTextField(prompt: "Profile name", text: $name)
                Toggle("Protect with a six-digit passcode", isOn: $locked).font(.system(size: 23)).toggleStyle(.switch)
                    .cinemaFocusable { locked.toggle() }
                if locked {
                    NativeTextField(prompt: profile == nil ? "Six-digit passcode" : "New passcode (leave blank to keep)", text: $pin, secure: true)
                    NativeTextField(prompt: "Confirm passcode", text: $confirmation, secure: true)
                }
                if let error { Text(error).foregroundStyle(Cinema.amber).font(.system(size: 20)) }
                HStack(spacing: 18) {
                    CinemaAction(title: "Save profile", icon: "checkmark", primary: true) {
                        do {
                            try model.saveProfile(Profile(id: profile?.id ?? UUID().uuidString, name: name, avatar: avatar),
                                                  pin: pin, confirmation: confirmation, locked: locked)
                        } catch { self.error = error.localizedDescription }
                    }
                    if profile != nil {
                        CinemaAction(title: "Delete", compact: true) { deleting = true }.frame(width: 150)
                    }
                }
                Text("A profile passcode keeps casual access separate. Your Mac account controls the local files.")
                    .font(.system(size: 18)).foregroundStyle(Cinema.muted)
            }
        }
        .onAppear {
            name = profile?.name ?? ""; avatar = profile?.avatar ?? 0
            locked = profile.map { model.vault.hasPasscode(profileID: $0.id) } ?? false
        }
        .confirmationDialog("Delete this profile and its watchlist and viewing progress?", isPresented: $deleting) {
            Button("Delete profile", role: .destructive) {
                if let profile { do { try model.deleteProfile(profile) } catch { self.error = error.localizedDescription } }
            }
        }
    }
}

struct UnlockPanel: View {
    var profile: Profile
    @EnvironmentObject private var model: AppModel
    @State private var pin = ""
    @State private var message: String?
    @State private var attempts = 0
    @State private var lockedUntil = Date.distantPast
    var body: some View {
        VStack(spacing: 25) {
            Avatar(index: profile.avatar, size: 140)
            DisplayTitle(text: "Welcome back, \(profile.name).", size: 44)
            Text("Enter your profile passcode.").font(.system(size: 23)).foregroundStyle(Cinema.muted)
            NativeTextField(prompt: "Six-digit passcode", text: $pin, secure: true).frame(width: 390).onSubmit(unlock)
            if let message { Text(message).font(.system(size: 20)).foregroundStyle(Cinema.amber) }
            CinemaAction(title: "Unlock profile", icon: "lock.open", primary: true, action: unlock).frame(width: 390)
            CinemaAction(title: "Use Mac authentication", icon: "touchid", compact: true) {
                Task {
                    do { if try await CredentialVault.authenticate(reason: "Unlock \(profile.name)'s Nocturne profile.") { model.chooseProfile(profile, unlocked: true) } }
                    catch { message = error.localizedDescription }
                }
            }.frame(width: 390)
            Button("Back to profiles") { model.panel = nil }.buttonStyle(.plain).font(.system(size: 20)).foregroundStyle(Cinema.muted)
        }.padding(60).frame(width: 850).background(FrostedSurface())
    }
    private func unlock() {
        guard Date() >= lockedUntil, model.vault.retryDelay(profileID: profile.id) <= 0 else { message = "Wait a moment before trying again, or use Mac authentication."; return }
        if model.vault.verifyPasscode(pin, profileID: profile.id) { model.chooseProfile(profile, unlocked: true) }
        else {
            attempts += 1; pin = ""
            if attempts >= 5 { lockedUntil = Date().addingTimeInterval(30) }
            message = attempts >= 5 ? "Too many attempts. Try again in 30 seconds." : "That passcode didn't match. Try again."
        }
    }
}
