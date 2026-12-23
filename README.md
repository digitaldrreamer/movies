# Nocturne

A native, local-first cinema app for macOS. SwiftUI and AppKit render the interface;
bundled mpv and rqbit handle video and peer-to-peer playback on the Mac. No hosted
Nocturne backend carries video.

The design source is [movie-console.pen](movie-console.pen). Implementation lives in
[Sources/Nocturne](Sources/Nocturne). The local app is build/Nocturne.app.

## Build and open

~~~sh
swift build --jobs 4
zsh Scripts/package-app.sh
open build/Nocturne.app
~~~

Swift 6 Command Line Tools are sufficient. The package targets macOS 14 and later;
the current build was exercised on Apple Silicon, macOS 26. Intel and older macOS
versions have not been tested. The local bundle is ad hoc signed, not notarized.

The verified native libraries are in Vendor/MediaLibraries on this workstation.
For a fresh checkout, follow [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and use
Scripts/prepare-media-libraries.py with a verified library bundle. Without those
libraries, AVPlayer is a fallback for supported local/direct files; authenticated
torrent streaming needs the bundled mpv library.

## Installers

See [INSTALLER.md](INSTALLER.md) for the universal DMG and PKG installer workflow.
Run `zsh Scripts/package-installer.sh --unsigned` for a private, unnotarized build.
Developer ID signing and notarization require an Apple Developer Program membership.

## Current behavior

- Real Cinemeta catalog, search, artwork, title details, series and episodes.
- One source list across Torrentio, TorrentsDB, Peerflix, YTS and EZTV. Matching
  info hash and file index merge, retaining provider attribution and trackers.
  The same title in different encodes, languages or torrent files remains distinct.
- Results appear as providers finish. One unavailable provider does not discard
  another's results. Previously returned sources remain visible with a saved date.
- Auto, 4K, 1080p and 720p choices. Automatic selection ranks reported quality,
  peers, codec and provenance, then monitors actual player startup/buffering.
  Startup failures or sustained buffering can try up to four alternatives.
  An explicit quality never silently downgrades.
- Local files, direct video URLs, magnets and torrent files. Video stays on the
  Mac; rqbit's local HTTP interface uses a random loopback port and an ephemeral
  credential. Its API is not advertised on the LAN.
- SQLite profile-specific watchlists and viewing progress. Optional six-digit
  profile passcodes use salted PBKDF2 and Keychain, with persisted retry cooldown.
  Optional launch unlock uses Touch ID or the Mac password.
- No fictional movie data or scores. Offline, show cached titles, cached artwork,
  saved sources and local video. Available partial torrent buffers retain their
  torrent metadata for resuming. Incomplete buffers may need a connection when
  playback reaches a missing piece. The blurred empty state appears only when
  there is no cached catalog or available local video.
- Documentary collection: official DW Documentary, PBS FRONTLINE, ARTE.tv
  Documentary and NFB feeds, plus documentary films rated at least 7.5 by the
  catalog. Publisher cards also open their full collections. Broad archive uploads
  are not included in the default collection.
- Trailer viewing fills the viewing area, using YouTube's official embedded
  player. Its end event shows Replay, Go back and Watch movie. Movie playback
  continues through the native player. Official publisher YouTube releases use
  the same full-window viewer. YouTube may restrict individual releases.
- OpenSubtitles search, SDH filtering, local subtitle import and timing adjustment.
  Add your free API key/account token in Connections. Community reviews use an
  optional free TMDB API read token. Credentials are kept in Keychain.
- Responsive window layout, including ultrawide. Artwork fills the window,
  collections add columns and panels stay anchored to the edge. Film aspect ratios
  are preserved.

## Keyboard

Use arrows to move focus, Enter to activate and Escape to go back. Focused list
items scroll into view. Enter on a text field begins editing; its normal editing
keys then apply. Native menus and dialogs retain their own keyboard handling.

During native playback: Space pauses, Left/Right seek ten seconds, Up/Down adjust
volume, S opens subtitles and F toggles full screen. Command-O opens a video or
torrent file; Command-F opens search.

## Verification

~~~sh
swift run --jobs 4 nocturne-checks
.build/debug/nocturne-cli doctor
~~~

The standalone check runner is used because this Mac's Command Line Tools do not
include XCTest. It checks profile isolation and persistence, safe SQL parameters,
progress bounds, subtitle timing, source validation and identity, free-source
filtering, partial provider failure, exact quality selection, eight window sizes
and spatial focus direction.

Scripts/check-native-player.c rendered a synthetic video through the bundled
libmpv into an offscreen OpenGL framebuffer, verifying decoding, progression,
pause and a seek to 30 seconds. Scripts/check-torrent-engine.py verified
authenticated API access, metadata-only file selection, ranged streaming and a
complete, hash-matching download between two loopback-only rqbit instances.
That test disables DHT, trackers, LAN discovery and public peers.

The --render-layouts=PATH flag renders static SwiftUI layout artifacts. This substitutes
static viewport content for AppKit scroll surfaces, which ImageRenderer cannot
render. These are layout checks, not screenshots of an interactive session.

Live checks returned catalog data and P2P stream metadata from the five configured
providers. They do not establish that every title has peers or will play. The
Moviebox guest catalog responded, but its player resolver returned an unreadable
response, so it is not listed as a working adapter.

Interactive UI and YouTube completion behavior remain to be verified: automatic
approval review rejected computer control of this newly built app. TMDB reviews
and OpenSubtitles have not been live tested because no credentials were supplied.
Cloud accounts, synced passkeys and cross-device recovery are not implemented.
