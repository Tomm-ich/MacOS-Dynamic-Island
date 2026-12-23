Version 3.3 brings your calendar and your files to the island, gives the music player the buttons it missed, and makes the island more dependable after sleep and with other screens.

**New**

- **Calendar.** See your month and your day in the island. Five minutes before an event it tells you and counts down, and a green button takes you to the call on Zoom, Google Meet, Microsoft Teams, Webex, FaceTime, Whereby, Jitsi or Around. Eiland only reads your calendar. Off until you choose **Calendar** in the menu.
- **Drop a file on the island.** Send it with AirDrop, make a picture or a film smaller, or convert it, for example from HEIC to JPEG or from MOV to MP4. Your original stays as it is, and the new file appears next to it.
- **Shuffle and repeat** in the player. For Apple Music there is **Add to Favorites** in the menu.
- **Show New Songs.** The island opens for a moment when another song begins. Off until you turn it on.
- **Slide to a time.** Drag sideways over the times in the overview for a timer of any length, up to three hours.
- **Keep It Small.** The closed island shows only a picture, with at most one circle beside it.
- **Liquid Glass**, for the island without a notch on macOS 26 or later. Right-click and choose **Look**. Beside a notch the island stays black, like the notch itself.
- **Ready-made [examples](https://github.com/Tomm-ich/MacOS-Dynamic-Island/tree/main/examples)** that show a backup, a long build, a git push, GitHub Actions or Claude Code in the island.

**Fixed**

- The island comes back to its place after sleep, when you connect or remove a screen, and when you switch to another user and back.
- Without a notch, the island also makes way for films and games that fill the screen without a space of their own.
- A click where a round button was a moment ago now closes the island.

The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md) explains all of it.

**Update from an earlier version**

Right-click the island and choose **Quit Eiland**. In version 2.2, hold **Control** and click instead. Then open the new Eiland.dmg and replace the app in Applications. Your settings stay. macOS checks the new version again, as described below.

Coming from version 2? The notepad is gone, but [your notes are still there](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md#coming-from-version-2).

**Install**

1. Download **Eiland.dmg** below, open it and drag Eiland to Applications.
2. Open Eiland. macOS says that it could not verify the app. Click **Done**.
3. Go to **System Settings** > **Privacy & Security**, scroll down and click **Open Anyway**.

You do this once per version. macOS asks because Eiland is not notarized by Apple, which takes a paid developer account. GitHub built these files from the source code of this release.

**What it needs, and what is not tested yet**

Needs macOS 14.4 or later. Runs on Apple Silicon and Intel.

- The Intel version was tested with Rosetta, not yet on an Intel Mac. The island without a notch was tested on a Mac that has one, not yet on a Mac without.
- The calendar was tested with made-up events, and dropping files with made-up drags of real files. AirDrop itself, and the questions that macOS asks for a calendar or a folder, were not yet tried with a real release.
- Shuffle, repeat and favorites were tested without a player that really plays.
- Sleep, a second screen, switching users and films that fill the screen were imitated in the tests.
- The volume and brightness keys were tested on the built-in keyboard with macOS 27.3.

Did you run into something? [Report a problem](https://github.com/Tomm-ich/MacOS-Dynamic-Island/issues/new?template=problem.yml).

New here? The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md) starts with your first five minutes.
