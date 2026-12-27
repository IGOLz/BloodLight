<p align="center">
  <a href="https://github.com/IGOLz/BloodLight/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/IGOLz/BloodLight?style=for-the-badge&color=dc1f3a"></a>
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-171719?style=for-the-badge">
  <img alt="Blood 0.0.25" src="https://img.shields.io/badge/Blood-0.0.25-dc1f3a?style=for-the-badge">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-171719?style=for-the-badge">
  <a href="LICENSE"><img alt="MIT" src="https://img.shields.io/badge/license-MIT-171719?style=for-the-badge"></a>
</p>
<p align="center"><img src=".github/assets/icon.png" width="118" alt=""></p>
<h1 align="center">BloodLight</h1>
<h3 align="center">Press ⌥ Space to find an app, file, or folder on your Mac.</h3>
<p align="center"><img src=".github/assets/search.webp" width="680" alt="BloodLight showing Mail and Maps above matching files and folders"></p>
<p align="center">
  <a href="https://github.com/IGOLz/BloodLight/releases/latest">Download</a> ·
  <a href="#features">Features</a> · <a href="#screenshots">Screenshots</a> ·
  <a href="#build-from-source">Build</a> · <a href="#contributing">Contributing</a>
</p>

## Why

Type `ma` and Mail and Maps come first, even if you have thousands of matching documents.
[Blood](https://blood-lang.org/) ranks names already in memory while macOS looks for more files in the background.

## Install

Download the DMG from the [latest release](https://github.com/IGOLz/BloodLight/releases/latest), drag BloodLight to Applications, then open it.
The universal app runs on Apple silicon and Intel Macs with macOS 15 or later. macOS 26 and later use Liquid Glass behind the panel. Earlier versions use a blurred system material.

You can also install from the [Homebrew tap](https://github.com/IGOLz/homebrew-tap). If Homebrew asks you to trust the [cask](https://github.com/IGOLz/homebrew-tap/blob/main/Casks/bloodlight.rb), review it and run `brew trust --cask igolz/tap/bloodlight` before installing.

```sh
brew install --cask igolz/tap/bloodlight
brew upgrade --cask --greedy bloodlight
brew uninstall --cask bloodlight
```

> [!NOTE]
> BloodLight leaves Spotlight’s shortcut alone. If another app uses ⌥ Space, choose a different shortcut in the pulse menu under **Settings → General**. Turn on **Open at login** there to have BloodLight ready after a restart.

## Features

| Shortcut | Action |
| --- | --- |
| ⌥ Space | Show or hide search |
| ↑ / ↓ | Move through results |
| Return | Open the selection |
| ⌘ Return | Reveal it in Finder |
| ⌘ , | Open Settings |
| Esc | Dismiss search |

Click a result to open it. Try initials like `vsc` for Visual Studio Code or `sfr` for Safari.
Search ignores case and accents. Files and folders match by name.

<details>
<summary>What gets searched and when</summary>

BloodLight checks the system and user Applications folders up to three levels deep, plus Safari, Finder and the CoreServices utilities. Reopening the panel refreshes the app list after 30 seconds.

At launch, BloodLight reads visible items at the top of your home folder and asks Spotlight for up to 8,192 entries in Desktop, Documents, Downloads, Pictures, Movies, Music and synced folders. Reopening the panel refreshes this snapshot after five minutes.

With at least two UTF-8 bytes of input, BloodLight starts two Spotlight queries after a 38 ms pause. One looks for prefixes and one for substrings. Each takes up to 384 candidates from visible home directories, iCloud Drive, local cloud-provider folders, Shared and mounted local volumes. A new keystroke stops both queries.

The panel lists up to 12 apps and 24 files or folders. If a broad search misses a file, type more of its name. Live results depend on Spotlight indexing and the files macOS lets the app see.

[The Blood engine](Search/Rank.blood) checks a 64-bit character mask before scoring a name. It keeps a bounded list of matches and merges results from both file indexes. [The macOS host](App) uses Swift 6, AppKit and SwiftUI for keyboard input, system queries, windows, settings and updates.

</details>

## Screenshots

<p align="center">
  <img src=".github/assets/bar.webp" width="680" alt="Collapsed search bar in dark mode"><br><br>
  <img src=".github/assets/light.webp" width="680" alt="Calendar and Calculator above documents in light mode">
</p>

## Privacy

Queries and file names stay on your Mac. Search indexes live in memory. BloodLight keeps no search history and includes no analytics.
[Sparkle](https://sparkle-project.org/) contacts GitHub at launch and daily to check for releases. You can turn this off in **Settings → Updates**. A dot beside the menu bar icon signals an available update. Automatic installation is off by default.

## Build from source

Use an Apple silicon Mac with Xcode 27, [Blood 0.0.25](https://github.com/anomalyco/blood#get-started) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
blood check
blood test
scripts/dev-app.sh
```

The script compiles both Blood library slices, generates the Xcode project and opens **BloodLight Dev** from your Applications folder. It has a separate bundle ID and settings, a badged icon and no update checks. Use `scripts/dev-app.sh --build` to skip installation.

<details>
<summary>Tests, timings and release builds</summary>

```sh
blood lint
scripts/bench.sh report
python3 Tests/RankingChecks.py
scripts/dev-app.sh --smoke
scripts/dev-app.sh --capture
node --test Tests/ReleaseIssuesChecks.cjs
```

The benchmark reports median and 95th percentile lookup times for installed apps and 10,000 synthetic names. The optional argument also times file index preparation and a live metadata query. Lookup timings exclude rendering, disk access and icon loading. The smoke test exercises the AppKit editor and keyboard navigation. Capture mode uses example names in memory.

For releases, increment both version fields in [project.yml](project.yml) and the version in [package.blood](package.blood).
The maintainer needs a Developer ID certificate, the Sparkle signing key in Keychain and notarization credentials in an untracked `.release.env`.
Run `RELEASE_NOTES=ReleaseNotes.md scripts/release.sh` for the notarized DMG, ZIP, checksums and signed appcast.
After pushing the matching commit, `scripts/publish.sh` uploads all assets to a draft before publishing and updates the Homebrew cask.

</details>

## Contributing

[Report a bug or suggest a feature](https://github.com/IGOLz/BloodLight/issues/new/choose). For a ranking issue, include a sample query and the order you expected. Replace private names with examples. Fixes reference issues using `Refs #N`. The release workflow closes issues marked `ready-for-release` in the matching version milestone.

## Acknowledgements

[Look](https://github.com/kunkka19xx/look/blob/67a87cade141600c63be2796863cee30610cc8cb/core/engine/src/scoring.rs) informed the bounded result list.
[SuperCmd](https://github.com/SuperCmdLabs/SuperCmd/blob/2da7b9e5dec0199a972a59cece402c85f729d5d7/src/renderer/src/utils/root-search-ranking.ts) informed the match tiers and word-boundary rules.
The panel takes visual cues from Apple Spotlight and the [Blood website](https://blood-lang.org/).

## License

[MIT](LICENSE). See [third-party notices](App/Notices.txt) for Blood and Sparkle.
