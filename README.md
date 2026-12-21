# Eiland

A Dynamic Island for your MacBook, with a notepad inside.

Music, timers, terminal commands and system alerts live around the notch. Drag anything onto it, or press ⌃⌥K and type, and it lands on your notepad. On a Mac without a notch, Eiland floats as a pill at the top of the screen.

![Eiland showing music, the notepad, a running task, a drop, three activities and a timer](docs/preview.png)

*Drawn by the app itself during its self test, on a made-up background.*

- **Native.** Swift and SwiftUI, no dependencies, no private APIs. Close to no CPU use at rest.
- **Private.** No account, no tracking. Your notes stay on your Mac.
- **Scriptable.** `eiland run make` shows your build in the notch.
- **Two languages.** Dutch on a Mac set to Dutch, English everywhere else.

*Eiland* is Dutch for *island*.

## Install

You need macOS 14.4 or later, Apple Silicon, and the Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/Tomm-ich/MacOS-Dynamic-Island.git && cd MacOS-Dynamic-Island && ./scripts/build-app.sh && open dist/Eiland.app
```

Building takes about a minute. An app you build yourself opens without a security warning. To keep it, drag `dist/Eiland.app` to your Applications folder.

Eiland has no Dock icon. Right-click the island for all options.

## The essentials

| Do this | To get this |
|---|---|
| Press and hold the island | Open it, with controls |
| Click the island | Go to the app behind the activity |
| Swipe sideways with two fingers | Hide the activity |
| Drag something onto the notch | Add it to your notepad |
| Press ⌃⌥K | Open the notepad and start typing |
| Right-click | See all options |

**The [guide](docs/GUIDE.md) covers everything else**: the notepad, the terminal command, settings and troubleshooting.

## What it cannot do

- Show Live Activities of other apps, phone calls, AirDrop or navigation. macOS does not give apps access to those.
- Show music from a browser. Only Spotify and Apple Music offer this officially.
- Ring a timer while your Mac sleeps. It rings as soon as you open it again.

## Development

```bash
swift test
```

The self test and the layout of the code are described in the [guide](docs/GUIDE.md#for-developers).

## License

[MIT](LICENSE)
