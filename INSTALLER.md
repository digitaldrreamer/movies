# macOS installers

Create private installers without an Apple Developer account:

~~~sh
zsh Scripts/package-installer.sh --unsigned
~~~

The output is in build/installers/0.1.0-unnotarized:

- Nocturne-0.1.0-universal-unnotarized.dmg — drag the app into Applications.
- Nocturne-0.1.0-universal-unnotarized.pkg — install into /Applications.
- INSTALL.txt and SHA256SUMS.txt.

Both contain the same release build for Apple Silicon and Intel, macOS 14 or later,
including the universal media libraries and torrent helper. Packaging validates the
original dependency hashes and signs copies from the inside out. It keeps the
existing development app in build/Nocturne.app and any installed app untouched.
No system security settings are changed. The pkg has no install scripts and does
not launch the app. It prevents relocation to a development copy elsewhere.

## First launch of the free, private build

An ad hoc signature verifies bundle integrity but does not establish a Developer ID.
Apple may block the first launch after downloading or transferring the app.
Attempt to open it, then use System Settings > Privacy & Security > Open Anyway
and confirm Open. This is an exception for this app; managed Macs may disallow it.

See [Apple's instructions](https://support.apple.com/en-us/102445).
A locally successful launch does not prove the experience of a quarantined download
on another Mac. Intel and macOS 14 runtime behavior have not been tested here.

## Developer ID and notarization

For distribution accepted under normal Gatekeeper settings, enroll in the
[Apple Developer Program](https://developer.apple.com/programs/), then install
Developer ID Application and Developer ID Installer certificates with their
private keys in your local Keychain. A free Apple account or self-signed
certificate does not replace these certificates.

Store notarization credentials locally using the interactive prompt:

~~~sh
xcrun notarytool store-credentials Nocturne
~~~

Do not put account passwords or signing keys in the project or chat. Once set up:

~~~sh
zsh Scripts/package-installer.sh \
  --developer-id 'Developer ID Application: YOUR NAME (TEAMID)' \
  --installer-id 'Developer ID Installer: YOUR NAME (TEAMID)' \
  --notary-profile Nocturne
~~~

The same values can be set in NOCTURNE_DEVELOPER_ID, NOCTURNE_INSTALLER_ID and
NOCTURNE_NOTARY_PROFILE. The script requires explicit --unsigned for the private
build, or all three release settings. It never silently falls back to ad hoc signing.

The release path signs all libraries and the helper, enables hardened runtime for
executables, notarizes and staples the app, then builds, signs, notarizes and staples
both containers. Gatekeeper assessment must pass before it reports success.
Receipts are retained next to the artifacts. This path requires valid credentials
and has not been exercised on this Mac. The executable-memory exception is for mpv's
LuaJIT; library validation stays enabled. Developer ID playback needs verification.

Notarization avoids the unidentified-developer/malware-verification block. macOS may
still display its normal first-open confirmation, and managed or App Store-only
policies may impose additional restrictions. No installer can guarantee no prompts
on every Mac.

Preserve and resolve the public redistribution requirements already recorded in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) before a public release.
