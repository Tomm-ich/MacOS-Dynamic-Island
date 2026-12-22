Version 3.1 is about seeing things once. macOS has its own pop-ups for some of what the island shows, and now you can do something about that.

**New**

- **Volume and brightness in the island.** Eiland can handle those keys, so the pop-up of macOS no longer shows. This is off until you turn it on. It needs no permission, and the keys go back to macOS as soon as Eiland quits, also after a crash.
- **Music only once.** Since macOS 27.3 your song also shows in the menu bar. Eiland asks once whether you want that, opens the right page in System Settings, and tells you when it is done.
- **AirPods only once.** The pop-up of macOS can only go if your AirPods no longer switch to your Mac by themselves. Eiland tells you how, and what that costs, so you can choose.

You find all three in the menu, under **Only in the Island**. The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md#only-in-the-island) explains how it works, and which pop-ups cannot go.

**Update from an earlier version**

Right-click the island and choose **Quit Eiland**. In version 2.2, hold **Control** and click instead. Then open the new Eiland.dmg and replace the app in Applications. Your settings stay. macOS checks the new version again, as described below.

Coming from version 2? The notepad is gone, but [your notes are still there](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md#coming-from-version-2).

**Install**

1. Download **Eiland.dmg** below, open it and drag Eiland to Applications.
2. Open Eiland. macOS says that it could not verify the app. Click **Done**.
3. Go to **System Settings** > **Privacy & Security**, scroll down and click **Open Anyway**.

You do this once per version. macOS asks because Eiland is not notarized by Apple, which takes a paid developer account. GitHub built these files from the source code of this release.

Needs macOS 14.4 or later. Runs on Apple Silicon and Intel. The Intel version was tested with Rosetta, not yet on an Intel Mac. The island without a notch was tested on a Mac that has one, not yet on a Mac without. The volume and brightness keys were tested on the built-in keyboard with macOS 27.3.

New here? The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md) starts with your first five minutes.
