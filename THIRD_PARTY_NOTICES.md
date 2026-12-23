# Native dependencies and media

This is a private local implementation build. No third-party application UI or
application source is bundled.

## rqbit

- Source: https://github.com/ikatson/rqbit/tree/v9.1.0
- Release: https://github.com/ikatson/rqbit/releases/tag/v9.1.0
- Asset: rqbit-osx-universal, 36,351,632 bytes.
- Release SHA-256: de978a3ddd9732181745a76d054faccd4df3e3caaae98e487292fea6637f1f73
- Copyright 2021 Igor Katson, Apache License 2.0.
- License and notice: Sources/Nocturne/Resources/Licenses.

The package script applies a local ad hoc signature to its copied binary. The
original source resource retains the checksum above.

## mpv and native dependency libraries

The 44-library dependency closure of libmpv was extracted from the official IINA
1.5.0 native dependency bundle. IINA itself, Sparkle, its UI and its application
code are not bundled.

- Official release: https://github.com/iina/iina/releases/tag/v1.5.0
- Download: IINA.v1.5.0.dmg, 113,048,935 bytes.
- Verified SHA-256: 8fad50479b10e09645053457cec46bd53d054ced2242cfe68f74586735a20dc7
- mpv source and licensing: https://github.com/mpv-player/mpv
- FFmpeg source and licensing: https://ffmpeg.org/legal.html
- IINA dependency build project: https://github.com/iina/mpv-build

The original library files and hashes are listed in Vendor/media-library-manifest.json.
The local package signs copied libraries without changing their code. GPL text is
included under Resources/Licenses. Public redistribution requires preserving each
dependency's license/notice and providing the corresponding source and build
materials required by its license. This local build has not been prepared as a
public distribution package.

## Catalogs, sources, subtitles and publisher video

Catalog metadata/artwork: Cinemeta, with rating source shown in the UI.
Optional community reviews: TMDB. Optional subtitles: OpenSubtitles.
These services are contacted directly by the Mac.

Free torrent metadata adapters: Torrentio, TorrentsDB, Peerflix, YTS and EZTV.
Only peer-to-peer entries are admitted by add-on adapters; paid debrid streams and
external-player URLs are excluded.

Publisher releases and trailers use the official YouTube embedded player and its
visible controls. The client identifies itself using the application bundle ID,
following https://developers.google.com/youtube/terms/required-minimum-functionality.

Design reference artwork and photograph attribution:
Sources/Nocturne/Resources/ASSETS.md. Fictional title/score data is not used by
the app. The supplied profile illustrations are retained for the private study;
their public redistribution rights have not been established.
