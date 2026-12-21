# Eiland

A Dynamic Island for your MacBook, with a notepad inside.

Music, calls, timers, downloads, your own activities and system alerts live around the notch, beside your menu bar icons and never over them. Drag anything onto it, or press ⌃⌥K and type, and it lands on your notepad. On a Mac without a notch, Eiland floats as a pill at the top of the screen.

![Eiland showing music, the notepad, a download, a drop, three activities and a timer, with the menu bar icons in view](docs/preview.png)

*Drawn by the app itself during its self test, on a made-up background.*

- **Native.** Swift and SwiftUI, no dependencies, no private APIs. Close to no CPU use at rest.
- **Private.** No account, no tracking. Your notes stay on your Mac.
- **Out of the way.** Eiland finds out where your menu bar icons begin and stays off them.
- **Yours to fill.** `eiland run make` shows your build in the notch, and a Shortcut or Siri can put a delivery, a match or a timer there.
- **Two languages.** Dutch on a Mac set to Dutch, English everywhere else.

*Eiland* is Dutch for *island*.

## Install

**[Download Eiland.dmg](https://github.com/Tomm-ich/MacOS-Dynamic-Island/releases/latest/download/Eiland.dmg)** for macOS 14.4 or later, on Apple Silicon or Intel.

1. Open the file and drag Eiland to Applications.
2. Open Eiland. macOS says that it could not verify the app. Click **Done**.
3. Go to **System Settings** > **Privacy & Security**, scroll down and click **Open Anyway**.

You do this once. macOS asks because Eiland is not notarized by Apple, which takes a paid developer account. GitHub builds every release from the source code you see here.

Eiland has no Dock icon. Right-click the island for all options.

<details>
<summary>Install from Terminal</summary>

```bash
curl -fL https://github.com/Tomm-ich/MacOS-Dynamic-Island/releases/latest/download/Eiland.zip -o "$TMPDIR/Eiland.zip" && { pkill -x Eiland; rm -rf /Applications/Eiland.app; ditto -xk "$TMPDIR/Eiland.zip" /Applications; } && open /Applications/Eiland.app
```

This also replaces an older version. Your notes and settings stay.

macOS does not show that warning for files downloaded this way, so you skip steps 2 and 3. Only do this if you trust this project.
</details>

<details>
<summary>Build it yourself</summary>

You need the Command Line Tools (`xcode-select --install`). Building takes about a minute.

```bash
git clone https://github.com/Tomm-ich/MacOS-Dynamic-Island.git && cd MacOS-Dynamic-Island && ./scripts/build-app.sh && open dist/Eiland.app
```
</details>

## The essentials

| Do this | To get this |
|---|---|
| Press and hold the island | Open it, with controls |
| Click the island | Go to the app behind the activity |
| Swipe sideways with two fingers | Hide the activity under the pointer |
| Drag something onto the notch | Add it to your notepad |
| Press ⌃⌥K | Open the notepad and start typing |
| Right-click | See all options |

**The [guide](docs/GUIDE.md) covers everything else**: the notepad, calls, the terminal command, Shortcuts and Siri, settings and troubleshooting.

## What it cannot do

- Show Live Activities of other apps, or navigation. macOS does not give apps access to those.
- Answer or end a call, or tell who is calling. It shows that you are in a call and for how long. For the rest, click it to go to the app.
- Recognize a call in a browser. macOS only says that the browser uses the microphone.
- Show downloads outside your Downloads folder.
- Show music from a browser. Only Spotify and Apple Music offer this officially.
- Ring a timer while your Mac sleeps. It rings as soon as you open it again.

## Development

```bash
swift test
```

The self test and the layout of the code are described in the [guide](docs/GUIDE.md#for-developers).

## License

[MIT](LICENSE)
