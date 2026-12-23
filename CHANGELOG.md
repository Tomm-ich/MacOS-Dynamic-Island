# What changed

The newest version is on top. You download it from the [releases page](https://github.com/Tomm-ich/MacOS-Dynamic-Island/releases), and [Updating](docs/GUIDE.md#updating) tells how to replace the one you have.

## 3.3 (23 December 2026)

**New**

- **Calendar.** Your month and your day in the island, an alert five minutes before an event, and a button to join the call. Off until you turn it on.
- **Drop a file on the island** to send it with AirDrop, make it smaller or convert it.
- **Shuffle and repeat** in the player, and **Add to Favorites** for Apple Music.
- **Show New Songs.** The island opens for a moment when another song begins. Off until you turn it on.
- **Slide to a time.** Drag sideways over the times in the overview for a timer of any length, up to three hours.
- **Keep It Small.** The closed island shows only a picture, with at most one circle beside it.
- **Liquid Glass** for the island without a notch, on macOS 26 or later.
- Ready-made [examples](examples/README.md) for scripts, and a page that tells what changed on the [website](https://tomm-ich.github.io/MacOS-Dynamic-Island/whats-new.html).

**Fixed**

- The island comes back to its place after sleep, when you connect or remove a screen, and when you switch to another user and back.
- Without a notch, the island also makes way for films and games that fill the screen without a space of their own.
- A click where a round button was a moment ago now closes the island.

## 3.2 (22 December 2026)

**New**

- **Focus, with breaks.** 25 minutes of work, a break of 5, and a long break after four rounds.
- **Keep Awake.** Your Mac and its screen stay on for as long as you choose.
- **Open With the Keyboard.** Open the island with a shortcut and walk through its pages with the arrows.
- **Show On** and **Hide in Full Screen**, to choose where the island shows.
- The battery of your headphones in the overview.
- For scripts: `eiland status`, times such as `--until 40m`, `--if-running`, and progress from inside `eiland run`.

**Better**

- Your own activities survive a restart of Eiland and of your Mac.
- Alerts that matter wait until you are back at your Mac.
- You can reach every activity when there are more than three.
- While a timer runs, the numbers in the overview add time to it.
- Without a notch, the pill makes way for a menu right beside it.
- A mistake in an `eiland://` link shows in the island.

**Fixed**

- A timer that ended while your Mac was asleep no longer rings hours later. It tells you when it ended.
- Changing the clock of your Mac no longer changes a timer.
- Hebrew and Arabic titles move the right way.

## 3.1 (22 December 2026)

**New**

- **Volume and brightness in the island**, instead of in the pop-up of macOS. Off until you turn it on.
- **Only in the Island.** Eiland shows you how to see your music and your AirPods once instead of twice.

## 3.0 (22 December 2026)

**New**

- **One shape with the notch.** The notch itself grows, and opens into one large island.
- **A real island on a Mac without a notch**: a loose pill that opens into a floating island.
- **Icons Make Room.** Menu bar icons close to the notch step aside when the island needs the space.
- Round buttons for your other activities, the overview and the options.

**Better**

- A click opens the island. Before, you had to press and hold.
- With VoiceOver you can open and close the island, and hear the time that is left.
- The album cover stays until the next one is there.
- On a Mac with a notch there is no second green light for the camera.

**Fixed**

- A right click opens the menu again. In the download of version 2.2 it did nothing.
- An activity that you planned with `--at` always starts, also when many others are running.

**Gone**

- The notepad. [Your notes are still there](docs/GUIDE.md#coming-from-version-2).

## 2.2 (22 December 2026)

**New**

- **Calls** in FaceTime, WhatsApp, Discord, Zoom, Teams and Slack, and recordings in Voice Memos and QuickTime Player.
- **More alerts**: silent, Wi-Fi off, no internet, a hotspot, AirPlay, and Bluetooth keyboards, mice and controllers.
- **More for your own activities**: `--value`, `--until`, `--at` and `--alert`, and a button to end one.
- **Shortcuts and Siri**, through links such as `eiland://timer?duration=12`.

**Better**

- Three activities also fit in a full menu bar.
- The music steps aside while you look at the player itself.
- A swipe hides the activity under the pointer.

**Fixed**

- The microphone dot also notices an app that was already playing sound.

## 2.1 (21 December 2026)

**Better**

- The island opens and closes as one smooth shape again.
- On a Mac without a notch, the pill keeps its round shape while it opens.

**Fixed**

- In full screen, the island no longer takes the place of your icons when the menu bar slides in.
- An icon in a full menu bar no longer blinks when an app starts while the island is at rest.
- A download that finishes while the island is open is still announced when you close it.

## 2.0 (21 December 2026)

**New**

- **Downloads**, with their progress.
- **AirPods and other Bluetooth audio** show up as soon as they connect.

**Better**

- The island stays beside your menu bar icons, instead of over them.
- The charging alert appears sooner.

## 1.1 (21 December 2026)

The first release.

**New**

- Music from Spotify and Apple Music, a timer, and alerts of your Mac.
- The `eiland` command, to follow a command in Terminal.
- A notepad, which went away in version 3.0.
- English and Dutch.
