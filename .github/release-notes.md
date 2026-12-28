Your home, in the notch. Version 3.5 turns off a lamp, sets the fan to another speed or closes the curtains, without leaving what you do.

![The page Home in the open island, with rooms, scenes and tiles for lamps, a fan, the heating and the curtains](https://raw.githubusercontent.com/Tomm-ich/MacOS-Dynamic-Island/v3.5/docs/images/home.webp)

**New**

- **Home.** Lamps, fans, heating, curtains, locks, speakers and scenes, in tiles that work as in the Home app of Apple. Click a picture to turn it on or off, drag over a tile to dim it, and click a name for more, such as colors or a temperature.
- **With Home Assistant** you get everything in it, with your own rooms and scenes. You sign in with your browser. Eiland never sees your password, and talks to your Home Assistant directly.
- **With Apple Home** your own shortcuts become buttons, without a slider. Apple lets no app outside the App Store into Apple Home, so this is the way that is left.
- **Doors ask first.** Unlocking a door or opening a garage takes a second click.

Home is off until you turn it on: right-click the island and choose **Home**. Only want to look around? Choose **Demo Home**, in which nothing is real.

**Better**

- A click against the top edge of the screen always opens a loose island, also when you are very quick.
- The button of the overview now shows four squares, because the house stands for your home.

**Fixed**

- Without a notch, or with Hide in Full Screen on, a timer that rings, a low battery and the volume now really show over an app that fills the screen. They stayed behind it.

The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md#home) explains how to connect your home.

**Update**

Do you have 3.4? Then Eiland updates itself, at a quiet moment. Rather now? Right-click the island, choose **Eiland** and then **Check for Updates**.

Do you have 3.3 or earlier? Then you do it by hand, for the last time. Right-click the island and choose **Quit Eiland**. In version 2.2, hold **Control** and click instead. Then open the new Eiland.dmg and replace the app in Applications. Your settings stay. macOS checks the new version as described below, and asks once more for the permissions you gave before.

Coming from version 2? The notepad is gone, but [your notes are still there](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md#coming-from-version-2).

**Install**

1. Download **Eiland.dmg** below, open it and drag Eiland to Applications.
2. Open Eiland. macOS says that it could not verify the app. Click **Done**.
3. Go to **System Settings** > **Privacy & Security**, scroll down and click **Open Anyway**.

You do this once. macOS asks because Eiland is not notarized by Apple, which takes a paid developer account. GitHub built these files from the source code of this release.

Needs macOS 14.4 or later. Works on Macs with Apple Silicon and with Intel, with and without a notch.

**Not tried in daily use yet:** a real Home Assistant, real accessories through Shortcuts, real films in every player, the titles of every site and app, the bars with AirPods, and the first automatic update. All of it passes the tests that come with the source code. Those include a Home Assistant that was built for the tests.

Did you run into something? [Report a problem](https://github.com/Tomm-ich/MacOS-Dynamic-Island/issues/new?template=problem.yml).

New here? The [guide](https://github.com/Tomm-ich/MacOS-Dynamic-Island/blob/main/docs/GUIDE.md) starts with your first five minutes.
