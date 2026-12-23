<p align="center"><img src="docs/images/icon.webp" width="104" alt=""></p>
<h1 align="center">Eiland</h1>
<p align="center"><b>A Dynamic Island for your Mac.</b><br>Music, calls, timers, downloads and your own builds live in the notch.<br>No notch? Then you get a real island.</p>
<p align="center"><a href="https://github.com/Tomm-ich/MacOS-Dynamic-Island/releases/latest/download/Eiland.dmg"><b>Download for macOS</b></a> &nbsp;·&nbsp; <a href="https://tomm-ich.github.io/MacOS-Dynamic-Island/">Try it in your browser</a> &nbsp;·&nbsp; <a href="docs/GUIDE.md">Read the guide</a></p>

<picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/images/film-still.webp"><img src="docs/film.webp" width="100%" alt="A film of 45 seconds. The notch of a MacBook grows into a music player, shows a timer and a download, announces AirPods, shows the volume, makes a photo smaller that is dropped on it, and follows a build in Terminal. On a Mac without a notch, a loose island opens."></picture>

<p align="center"><sub>This is the app itself, filmed at its real speed with made-up content. The Mac, the pointer, the photo and Terminal are drawn.<br>Prefer a video you can pause? <a href="https://github.com/Tomm-ich/MacOS-Dynamic-Island/raw/main/docs/film.mp4">Download the film</a> (MP4, 5 MB, no sound).</sub></p>

## At a glance

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/glance-drop.webp" width="100%" alt="The open island with three places to drop a photo: AirDrop, Make Smaller and To PNG"><br><b>Files.</b> Drop one on the island to AirDrop it, make it smaller or convert it.</td>
<td width="50%" valign="top"><img src="docs/images/glance-event.webp" width="100%" alt="An alert in the island: Design Review in 5 minutes, on Zoom, with a green button"><br><b>Calendar.</b> See your day, hear about an event in time, and join the call with one click.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/images/glance-call-open.webp" width="100%" alt="The open island during a FaceTime call of 2 minutes and 15 seconds, with a round button"><br><b>Calls.</b> See how long you have been talking, and use the round button to go back to the call.</td>
<td width="50%" valign="top"><img src="docs/images/glance-delivery.webp" width="100%" alt="The open island with a pizza that arrives in 12 minutes and 40 seconds"><br><b>Deliveries.</b> Count down to anything, from Terminal, a Shortcut or Siri.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/images/glance-timer.webp" width="100%" alt="The open island with 4 minutes and 27 seconds left, and buttons to pause and stop"><br><b>Timers.</b> Slide to a time of up to three hours, or work in rounds with a break in between.</td>
<td width="50%" valign="top"><img src="docs/images/glance-download.webp" width="100%" alt="The open island with a download at 62 percent"><br><b>Downloads.</b> Follow the progress, and find the file in Finder when it is done.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/images/glance-score-alert.webp" width="100%" alt="An alert in the island: goal in the 12th minute, Ajax – PSV 1-0"><br><b>Your own news.</b> A score, a build, a backup: one command puts it in the notch.</td>
<td width="50%" valign="top"><img src="docs/images/glance-charging.webp" width="100%" alt="An alert in the island: charging, battery at 80 percent"><br><b>Your Mac.</b> Charging, AirPods, silent mode and Wi-Fi, for a moment and then gone.</td>
</tr>
</table>

## Why Eiland

- **It stays out of the way.** Closed, the island sits beside your menu bar icons. Icons close to the notch step aside when it needs the space.
- **It is native.** Swift and SwiftUI, no dependencies, and close to no CPU use at rest.
- **It is private.** No account, no tracking. What you put in the island stays on your Mac. The only thing Eiland downloads is album artwork.
- **It shows things once.** If you like, volume and brightness appear in the island instead of in the pop-up of macOS. For music and AirPods, Eiland shows you [which switch to turn](docs/GUIDE.md#only-in-the-island).
- **It speaks your language.** Dutch on a Mac set to Dutch, English everywhere else. *Eiland* is Dutch for *island*.

![Three activities beside the menu bar icons](docs/images/menu-bar.webp)

## What it asks for

| Permission | What for, and when macOS asks | Without it |
|---|---|---|
| **Automation**, for Spotify or Apple Music | The artwork and the buttons. When you first play a song | You still see the title and the artist |
| **Calendars** | Your events, which Eiland only reads. macOS calls it full access, because it has no choice for reading alone. When you turn on **Calendar** in the menu | Everything else works |
| **Desktop, Documents, Downloads** or another disk | To save a smaller or converted file next to the original. When you first drop a file from there | Eiland asks you where to save |

That is all. Calls, downloads, alerts and the keys for volume and brightness need no permission. Eiland does not ask for your microphone, your camera, your screen or Accessibility.

**What goes over the internet:** only the artwork of a song in Spotify, which Eiland fetches from the address that Spotify gives.

## Install

**[Download Eiland.dmg](https://github.com/Tomm-ich/MacOS-Dynamic-Island/releases/latest/download/Eiland.dmg)** for macOS 14.4 or later, on Apple Silicon or Intel.

1. Open the file and drag Eiland to Applications.
2. Open Eiland. macOS says that it could not verify the app. Click **Done**.
3. Go to **System Settings** > **Privacy & Security**, scroll down and click **Open Anyway**.

You do this once for each version. macOS asks because Eiland is not notarized by Apple, which takes a paid developer account. GitHub builds every release from the source code you see here.

Not yet tested on a Mac without a notch (only on a MacBook that has one) or on an Intel Mac (only with Rosetta). The [release notes](https://github.com/Tomm-ich/MacOS-Dynamic-Island/releases/latest) tell what else is new and untested.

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

You need Xcode 26 or later, which is free in the App Store. The Command Line Tools alone are not enough. Building takes about a minute. If the build cannot find `SwiftUIMacros`, run `sudo xcode-select -s /Applications/Xcode.app` first.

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
| Drag a file to the island | Send it with AirDrop, make it smaller or convert it |
| Drag sideways over the times | Set a timer of up to three hours |
| Swipe sideways with two fingers | Hide the activity under the pointer |
| Right-click | See all options, such as the calendar, a keyboard shortcut or keeping your Mac awake |

On a Mac without a notch the island is a loose pill, and it opens into a floating one. You use it the same way:

![The open island on a Mac without a notch](docs/images/floating.webp)

**The [guide](docs/GUIDE.md) covers everything else**: the calendar, files, calls, your menu bar icons, the terminal command, Shortcuts and Siri, settings and troubleshooting.

**The [examples](examples/README.md) are ready to use**: small scripts that show a backup, a build, a git push or Claude Code in the island.

Did you use the notepad of version 2? It is gone, but [your notes are still there](docs/GUIDE.md#coming-from-version-2).

## What it cannot do

- Show Live Activities of other apps, or navigation. macOS does not give apps access to those.
- Take over every pop-up of macOS. The [guide](docs/GUIDE.md#only-in-the-island) tells which ones can go.
- Answer or end a call, or tell who is calling. It shows that you are in a call and for how long. For the rest, a button takes you to the app.
- Recognize a call in a browser. macOS only says that the browser uses the microphone.
- Show downloads outside your Downloads folder.
- Add or change an event, or show your reminders. It only reads your calendar.
- Keep files for later. What you drop is sent or converted at once.
- Show music from a browser. Only Spotify and Apple Music offer this officially.
- Ring a timer while your Mac sleeps. When you open it again, Eiland tells you that the timer ended.

Is there something it should do? [Make a suggestion](https://tomm-ich.github.io/MacOS-Dynamic-Island/suggestions.html). Does something not work? [Report a problem](https://github.com/Tomm-ich/MacOS-Dynamic-Island/issues/new?template=problem.yml).

## Questions

**macOS warns me. Is that bad?** The warning says that Apple has not checked Eiland, not that something is wrong with it. You do not have to take our word for it: all the code is here, and you can [build it yourself](#install).

**Does it work without a notch?** Yes. You get a loose island in the middle of the menu bar.

**Does it use much battery?** At rest it does close to nothing: it waits until macOS says that something has changed. Without a notch, or with **Hide in Full Screen** on, it also looks once a second whether an app fills the screen. The use of the battery itself was not measured. Activity Monitor shows it for your Mac, under **Energy**.

**Does it replace the notifications of macOS?** No. Those stay where they are, and Eiland does not read them. It can only take the place of the pop-up for volume and brightness, if you want.

**Does it work with music in a browser?** No, only with the Spotify and Apple Music apps.

**How do I remove it?** Right-click the island, turn off **Open at Login** and choose **Quit Eiland**. Then move the app to the Trash. The guide tells [which files are left](docs/GUIDE.md#your-files-and-uninstalling).

## Development

```bash
swift test
```

[CONTRIBUTING.md](CONTRIBUTING.md) tells how to send a change, and the [guide](docs/GUIDE.md#for-developers) describes the self test and the layout of the code. What changed in each version is in [CHANGELOG.md](CHANGELOG.md). The website is in `site/`, and `scripts/publish-site.sh` puts it online.

## License

[MIT](LICENSE)

Eiland is an independent project, not made or endorsed by Apple. Dynamic Island, Mac, MacBook, AirPods and FaceTime are trademarks of Apple Inc.
