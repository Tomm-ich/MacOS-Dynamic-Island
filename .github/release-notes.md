From now on, Eiland updates itself. Version 3.4 also shows video and other sound, and lets the bars move with what you hear.

**New**

- **Eiland updates itself.** Once a day it asks GitHub whether there is a new version, and puts it in place at a quiet moment. It only accepts a version that is signed with the key of this project, and the old version comes back if the new one does not start. You can turn it off: right-click the island and choose **Eiland**.
- **Video and other sound.** Apple TV, QuickTime Player and VLC get a player in the island, with buttons to go ten seconds back or forward. Does something play in a browser? Then you see its icon and the moving bars, with buttons to pause and to go there.
- **Titles From Every App.** Also shows the title and picture of YouTube, Netflix and other apps. Apple has no official way for this, so it can stop working after an update of macOS. That is why it is off until you turn it on.
- **Bars Follow the Sound.** The bars beside the music move with what you hear. macOS asks permission for that as soon as something plays. Eiland does not record, store or send the sound. Off until you turn it on.
- **Each download apart.** Several downloads at once? Open the island and click **4 downloads** (or however many there are). It folds out into a list with the name of every file, how far it is and how large it is.
- **Set Up.** These choices on one page, at the first start and later in the menu.

**Better**

- The bar for volume and brightness glides while you hold the key, and keeps up when you press quickly.
- When you click quickly, the buttons, the time bar, the covers and the months of the calendar keep up without a jump.
- From now on, macOS keeps the permissions you gave when a new version comes.

The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md) explains all of it.

**Update from 3.3 or earlier, by hand for the last time**

Right-click the island and choose **Quit Eiland**. In version 2.2, hold **Control** and click instead. Then open the new Eiland.dmg and replace the app in Applications. Your settings stay. macOS checks the new version as described below, and asks once more for the permissions you gave before.

Coming from version 2? The notepad is gone, but [your notes are still there](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md#coming-from-version-2).

**Install**

1. Download **Eiland.dmg** below, open it and drag Eiland to Applications.
2. Open Eiland. macOS says that it could not verify the app. Click **Done**.
3. Go to **System Settings** > **Privacy & Security**, scroll down and click **Open Anyway**.

You do this once. macOS asks because Eiland is not notarized by Apple, which takes a paid developer account. GitHub built these files from the source code of this release.

Needs macOS 14.4 or later. Works on Macs with Apple Silicon and with Intel, with and without a notch.

**Not tried in daily use yet:** real films in every player, the titles of every site and app, the bars with AirPods, and the first automatic update. All of it passes the tests that come with the source code.

Did you run into something? [Report a problem](https://github.com/Tomm-ich/MacOS-Dynamic-Island/issues/new?template=problem.yml).

New here? The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md) starts with your first five minutes.
