# Kabs

Kabs is a Kirigami client for Audiobookshelf, forked from
[Absigami](https://gitlab.com/13werwolf13/absigami) by Markov Dmitry
Mikhailovich. Kabs is not affiliated with or endorsed by the Audiobookshelf
project.

Absigami is a fine app, but we want a new look and feel. This fork starts
from the Absigami source code and keeps the GPL-3.0 license. The app name,
desktop entry, icon, settings folder, keychain entry, MPRIS name, and OAuth
scheme are changed to Kabs, so you can install Kabs next to Absigami.

## Support Kabs

Kabs is developed by T'Van Calvin. If you like Kabs, you can send a tip on
Cash App: [$tvancalvin](https://cash.app/$tvancalvin).

## Features

- Browse and search your Audiobookshelf library
- Stream audiobooks with playback progress tracking
- Playback speed (0.5x-3x) saved per book, sleep timer presets (15/30/45/60
  minutes, end of chapter, end of track, end of book) with a 20-second
  volume fade, rewind on resume, and volume boost
- Player bar with adjustable back/forward skip steps, time left at the
  current speed, current chapter name, a chapter list, chapter marks on
  the progress bar, a choice of overall-book or current-chapter progress
  bar, and a small player settings panel for speed, volume boost, progress
  bar, and sleep timer
- Bookmarks (book page or the B key) with play-from-here, quick speed
  button, keyboard shortcuts (Space, arrows, N/P, B), and a roll-up mini
  player window
- The last library tab, section, filters, sort, view type, and cover size
  are restored on start
- The loaded book stays in the player after a restart, paused at the latest
  server progress (or the local position when offline)
- Read ebooks (EPUB, PDF, FB2, MOBI, comic books) with a native reader
- Optional RSVP speed-reading mode
- Library filters (genre, tag, language, narrator, finished state), grid and
  list views, cover size, bulk select, and Recently Added / Listen Again
  shelves
- Author pages, listening statistics, collections and playlists management,
  and playlist queue playback
- Podcast library view with RSS feed subscribe
- Login with local accounts or OpenID Connect (SSO), and saved account
  profiles on one device
- Cache books for offline listening
- MPRIS integration, system tray controls, notifications, and close-to-tray
- Accent colors (including Pink), light/dark themes, and compact mode
- Credential storage via Qt6 Keychain
- Single instance enforcement
- Multiple locales

## Requirements

- Qt6 (Core, Quick, QuickControls2, Widgets, Network, Multimedia, DBus, Pdf,
  LinguistTools)
- KF6 Kirigami
- KF6 IdleTime
- KF6 Archive
- Qt6 Keychain

On Fedora:

```sh
sudo dnf install cmake gcc-c++ make qt6-qtbase-devel qt6-qtdeclarative-devel \
    qt6-qtmultimedia-devel qt6-qtpdf-devel qt6-qttools-devel \
    kf6-kirigami-devel kf6-kidletime-devel kf6-karchive-devel \
    qtkeychain-qt6-devel extra-cmake-modules
```

## Build and install

```sh
make build
sudo make install
```

`make install` puts the binary in `/usr/local/bin/kabs`, the desktop entry in
`/usr/local/share/applications/kabs.desktop`, and the icon in
`/usr/local/share/icons/hicolor/scalable/apps/kabs.svg`.

Run from the build folder:

```sh
make run
```

## AppImage

Release AppImages are published on the
[GitHub releases page](https://github.com/tvancalvin/Kabs/releases).

To build an AppImage locally on Fedora (the script bundles the Qt6/KF6
libraries, QML modules, plugins, and Breeze action icons from this system):

```sh
make build
./packaging/build-appimage.sh
```

The result is written to `dist/Kabs-<version>-x86_64.AppImage`. The script
downloads `appimagetool` into `build-appimage/tools` the first time it runs.

## OpenID Connect login

SSO login opens the sign-in page in your system browser. After a successful
login the browser hands the result back to Kabs through the `kabs://oauth`
URL scheme. The `kabs.desktop` file registers this scheme. Add
`kabs://oauth` to the **Allowed Mobile Redirect URIs** field in the
Audiobookshelf server settings.

## Differences from Absigami

- Binary name: `kabs` (Absigami: `absigami`)
- Organization and application name: `kabs`
- Desktop entry and icon: `kabs.desktop`, `kabs.svg`
- OAuth callback scheme: `kabs://oauth`
- MPRIS service: `org.mpris.MediaPlayer2.kabs`
- Single-instance lock and socket names: `kabs`
- Keychain service name: `kabs`
- Settings file: `~/.config/kabs/kabs.conf`
- Cache and temporary folder names use `kabs`

## License

GPL-3.0. See `LICENSE`. The original Absigami copyright and license are kept.
