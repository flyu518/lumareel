# Lumareel

> **Local-first desktop video player with async subtitles, playlists, downloads and a calm cinematic UI.**

Lumareel is a Flutter desktop app for Windows and macOS. It is built around two ideas:

- **Local first**: your media library, playlists, progress, thumbnails and subtitles stay on your machine. Cloud providers are opt-in.
- **Async subtitles first**: instead of squeezing speech recognition into 24-second playback windows, Lumareel downloads/opens a video, then runs a resumable local (or cloud) pipeline to produce original, translated and bilingual subtitles.

Windows is the first target; the project is structured so the same codebase can be built on macOS.

## Status

Early development. The product plan and interactive HTML prototype are ready; the Flutter app scaffold has just been created.

- [x] Product plan and UX audit — [docs/PRODUCT_PLAN.md](docs/PRODUCT_PLAN.md)
- [x] Interactive HTML prototype — [design/prototype/index.html](design/prototype/index.html)
- [x] Flutter project scaffold (Windows + macOS)
- [ ] Local playback vertical slice: open file, play, seek, subtitles, resume
- [ ] Media library, video lists and series/episode lists
- [ ] URL parsing, playlist detection and download queue
- [ ] Async subtitle studio (local Whisper/LLM + cloud providers)
- [ ] Clipboard quick-capture, quick-open and global hotkey
- [ ] Timeline hover preview, intro/outro skip, A-B loop
- [ ] Screenshot, recording and utility tools
- [ ] Packaging, updater and macOS validation

## Prototype

The design prototype is a single, offline HTML file. All data in it is mock data (it does not actually play video, download, load models or call APIs).

- Open [`design/prototype/index.html`](design/prototype/index.html) in a browser.
- Details and interaction list: [`design/prototype/README.md`](design/prototype/README.md).

## Repository layout

```text
.
├─ lib/                  Flutter application code
├─ windows/              Windows runner (Flutter generated)
├─ macos/                macOS runner (Flutter generated)
├─ test/                 Flutter tests
├─ design/prototype/     HTML UX prototype and screenshots
├─ docs/                 Product plan, architecture and self-audit
└─ pubspec.yaml
```

## Development

Requirements:

- Flutter 3.50.4+ (Dart 3.14.4+)
- Visual Studio 2022 Build Tools with the Desktop development with C++ workload
- Windows 10/11 SDK (tested with 10.0.22621.0)

```powershell
flutter pub get
flutter run -d windows
```

Build a release installer/bundle:

```powershell
flutter build windows
```

On this machine Flutter is installed at `C:\Users\14545\flutter` and its `bin` directory has been added to the user PATH.

## Roadmap and open questions

See [docs/PRODUCT_PLAN.md](docs/PRODUCT_PLAN.md), especially:

- §2 feature inventory (P0 / P1 / P2)
- §8 MVP acceptance criteria
- §9 self-audit: open issues, missing features and design risks

## License

License not finalized yet. The project may bundle or invoke ffmpeg, libmpv (via media_kit), yt-dlp and local model runtimes; their licenses need to be reviewed before choosing the repository license and distributing binaries.
