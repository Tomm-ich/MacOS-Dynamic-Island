# Eiland

A Dynamic Island for your Mac.

Music, calls, timers, downloads, your own activities and system alerts live in the notch. The notch itself grows: a little wider when something is going on, and into one large shape when you open it. On a Mac without a notch, such as an iMac or a MacBook Neo, you get a real, loose Dynamic Island at the top of the screen.

![Eiland closed beside the menu bar icons, and opened with music, a timer and a download](docs/preview.png)

*Drawn by the app itself during its self test, on a made-up background.*

- **Native.** Swift and SwiftUI, no dependencies. Close to no CPU use at rest.
- **Not twice.** If you like, volume and brightness show in the island instead of in the pop-up of macOS. For music and AirPods, Eiland shows you which switch to turn.
- **Private.** No account, no tracking. What you put in the island stays on your Mac.
- **Out of the way.** Closed, the island stays beside your menu bar icons. Icons close to the notch step aside when it needs the space.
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

This also replaces an older version. Your settings stay.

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
| Click the island | Open it, with controls |
| Click the artwork or the round button on it | Go to the app behind the activity, such as your music player |
| Point at the open island | See buttons for your other activities, the overview and the options |
| Swipe sideways with two fingers | Hide the activity under the pointer |
| Right-click | See all options |

**The [guide](docs/GUIDE.md) covers everything else**: calls, your menu bar icons, the terminal command, Shortcuts and Siri, settings and troubleshooting.

Did you use the notepad of version 2? It is gone, but [your notes are still there](docs/GUIDE.md#coming-from-version-2).

## What it cannot do

- Show Live Activities of other apps, or navigation. macOS does not give apps access to those.
- Take over every pop-up of macOS. The [guide](docs/GUIDE.md#only-in-the-island) tells which ones can go.
- Answer or end a call, or tell who is calling. It shows that you are in a call and for how long. For the rest, a button takes you to the app.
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
