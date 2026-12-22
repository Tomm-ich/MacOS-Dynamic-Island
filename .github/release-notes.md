Version 3.0 gives the island a new look. The notch itself grows, and a Mac without a notch gets a real Dynamic Island.

**New**

- **One shape with the notch.** The notch gets wider when something is going on, and grows into one large island when you open it. The open island hangs from the top of the screen and lies over the menu bar. Closed, it stays beside your icons.
- **A real island on every other Mac.** On a MacBook Neo, an older MacBook, an iMac or a Mac mini you see a loose black pill that is always there. When you open it, that same pill grows into a floating island.
- **Icons make room.** Menu bar icons close to the notch step aside while the island needs the space. On macOS 27 they wait behind the « button of macOS. You can turn this off in the menu, under **Icons Make Room**. The island steps back into the notch when you go to a menu right beside it.
- **Buttons only when you need them.** Point at the open island for your other activities, the overview and the options.

**Better**

- A click opens the island. While music plays you get the player at once, even if you hid the music. Before, you had to press and hold; that is still there under **Expand By**.
- A right click on the island opens the menu again. In the download of version 2.2 it did nothing.
- The light outline is gone. You only see it with **Increase contrast** turned on.
- On a Mac with a notch there is no second green light for the camera, because your Mac has its own.
- With VoiceOver you can open and close the island, reach the overview from the notch, and hear the time that is really left.
- The album cover of a song stays until the next one is there.
- An activity you planned with `--at` always starts, also when many others are running.
- `eiland start pizza --title=Pizza` works too, with an equals sign.
- **Add a Minute to the Timer** moved from the island to the menu.

**The notepad is gone**

Did you use the notepad of version 2? Your notes are not deleted. They stay in `~/Library/Application Support/Eiland`: the text in `notes.json`, which you can open with TextEdit, and pictures and copied files in `Attachments`. The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md#coming-from-version-2) explains how to read them. The shortcut ⌃⌥K, **Add to Notepad** in Services and `eiland note` are gone too.

**Update from an earlier version**

Hold **Control**, click the island and choose **Quit Eiland**. Then open the new Eiland.dmg and replace the app in Applications. Your settings stay. macOS checks the new version again, as described below.

**Install**

1. Download **Eiland.dmg** below, open it and drag Eiland to Applications.
2. Open Eiland. macOS says that it could not verify the app. Click **Done**.
3. Go to **System Settings** > **Privacy & Security**, scroll down and click **Open Anyway**.

You do this once per version. macOS asks because Eiland is not notarized by Apple, which takes a paid developer account. GitHub built these files from the source code of this release.

Needs macOS 14.4 or later. Runs on Apple Silicon and Intel. The Intel version was tested with Rosetta, not yet on an Intel Mac. The island without a notch was tested on a Mac that has one, not yet on a Mac without.

New here? The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md) starts with your first five minutes.
