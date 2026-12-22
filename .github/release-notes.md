Version 3.2 makes Eiland more dependable, and adds a few things that people like in other apps for the notch.

**New**

- **Focus, with breaks.** 25 minutes of work, a break of 5, and a long break after four rounds. The island offers the next step, and you decide when it starts.
- **Keep Awake.** Your Mac and its screen stay on for as long as you choose. Click the line in the overview to turn it off. It stops by itself when the battery runs low.
- **Open With the Keyboard.** Choose a shortcut, walk through the pages with the arrows, and press Space to pause the music or the timer. Off until you turn it on.
- **Show On** and **Hide in Full Screen.** Choose which screen has the island, and whether it shows beside the notch in full screen.
- **The battery of your headphones** is in the overview, not only in the alert.
- **More for scripts:** `eiland status`, times such as `--until 40m`, `--if-running`, and progress from inside `eiland run`.

**Better**

- Your own activities survive a restart of Eiland and of your Mac. A command that you follow finds the island again.
- Alerts that matter wait until you are back at your Mac.
- With more than three activities you can reach every one of them, and the overview.
- While a timer runs, the numbers in the overview add time instead of starting over.
- A timer that ended while your Mac was asleep tells you so, instead of ringing hours later. Changing the clock no longer changes a timer.
- Without a notch, the pill makes way for a menu right beside it. A timer that rings also shows in full screen, so that you can stop it.
- A mistake in an `eiland://` link shows in the island.
- Hebrew and Arabic titles move the right way.

The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md) explains all of it.

**Update from an earlier version**

Right-click the island and choose **Quit Eiland**. In version 2.2, hold **Control** and click instead. Then open the new Eiland.dmg and replace the app in Applications. Your settings stay. macOS checks the new version again, as described below.

Coming from version 2? The notepad is gone, but [your notes are still there](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md#coming-from-version-2).

**Install**

1. Download **Eiland.dmg** below, open it and drag Eiland to Applications.
2. Open Eiland. macOS says that it could not verify the app. Click **Done**.
3. Go to **System Settings** > **Privacy & Security**, scroll down and click **Open Anyway**.

You do this once per version. macOS asks because Eiland is not notarized by Apple, which takes a paid developer account. GitHub built these files from the source code of this release.

Needs macOS 14.4 or later. Runs on Apple Silicon and Intel. The Intel version was tested with Rosetta, not yet on an Intel Mac. The island without a notch was tested on a Mac that has one, not yet on a Mac without. The volume and brightness keys were tested on the built-in keyboard with macOS 27.3. **Show On** was not yet tested with a second screen, and full screen was not yet tested on a Mac without a notch.

New here? The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md) starts with your first five minutes.
