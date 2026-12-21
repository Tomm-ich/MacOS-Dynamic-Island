# Eiland guide

- [Your first five minutes](#your-first-five-minutes)
- [Moving around the island](#moving-around-the-island)
- [Notepad](#notepad)
- [Music](#music)
- [Timer](#timer)
- [Downloads](#downloads)
- [Alerts and the privacy dot](#alerts-and-the-privacy-dot)
- [Terminal](#terminal)
- [Settings](#settings)
- [Troubleshooting](#troubleshooting)
- [Updating](#updating)
- [Your files, and uninstalling](#your-files-and-uninstalling)
- [For developers](#for-developers)

## Your first five minutes

1. **Install and open the app.** See [Install](../README.md#install). A short welcome appears at the notch.
2. **Open the island.** Move the pointer to the notch, then press and hold. You see the overview, with timers and your battery.
3. **Write a note.** Press ⌃⌥K, type something and press Return. The island closes and you are back where you were.
4. **Play a song** in Spotify or Apple Music. macOS asks whether Eiland may control the player. Allow it to get the artwork and working buttons.
5. **Keep it around.** Right-click the island and choose **Open at Login**.

At rest the island is exactly as large as the notch, so there is nothing to see. That is on purpose. On a Mac without a notch you see a small black pill in the middle of the menu bar. Right-click the island and choose **Show Demo** to see it in action. Everything in the demo also happens for real: plugging in, connecting AirPods and downloading a file.

## Moving around the island

| Do this | To get this |
|---|---|
| Press and hold | Opens the island, with controls |
| Click | Opens the app behind the activity. If there is no app, opens the island |
| Swipe down with two fingers | Opens the island |
| Swipe up | Closes the island, or dismisses an alert |
| Swipe sideways | Hides the activity. In an open island: goes to the next page |
| Swipe sideways at rest | Brings back a hidden activity |
| Press Escape in the notepad | Closes the notepad |
| Right-click | Opens the menu |

Up to three activities show at once: one in the island and two in circles beside it. Press and hold a circle to open that activity.

![One activity in the island and two in circles, beside the menu bar icons](images/activities.png)

**Your menu bar icons stay in view.** Eiland looks where they begin and fits in the room beside the notch. With little room you see fewer circles, or only the essence of an activity on the left of the notch. An open island hangs below the menu bar.

Would you rather open the island with a click, or by pointing at it? Right-click and choose **Expand By**.

## Notepad

For anything you want to keep for a moment, without opening an app.

![The notepad with a link, a picture, text and a file](images/notepad.png)

### Add something

- **Type.** Press ⌃⌥K anywhere, type and press Return.
- **Drag.** Drag text, a link, a picture or files towards the notch. The island opens as you come near.
- **Paste.** Open the notepad and press ⌘V, or click the paste button. Pictures and files work too.
- **From another app.** Select something, open that app's menu in the menu bar and choose **Services** > **Add to Notepad**.
- **From Terminal.** `eiland note "buy milk"` or `pbpaste | eiland note`.

![The island as a drop zone](images/drop.png)

### Use a note

- **Click** a note to copy it.
- **Drag** a note into another app.
- **Hover over** a note to edit, open or delete it. Deleted something by mistake? Click **Undo**.

Half-typed text stays in the field when the island closes. If you were editing a note, the change is saved. Press Escape to discard it.

A file you drag onto the notepad stays where it is; the notepad only remembers the place. Pictures you paste are copied, and so are files from a temporary folder, such as a fresh screenshot.

## Music

![Music in the open island](images/music.png)

Works with Spotify and Apple Music. Drag the time bar to jump, or click the artwork to go to the player. Paused music stays in the island for half a minute.

If you do not allow Eiland to control the player, you still see the title and artist, but no artwork and no working buttons. You can change this later in **System Settings** > **Privacy & Security** > **Automation**.

## Timer

![A running timer](images/timer.png)

Open the island and pick a time, or right-click and choose **New Timer** for more choices. From Terminal, any duration works: `eiland timer 12`.

The alarm rings for a minute, or until you stop it. If you are typing in the notepad, it stays open and shows a stop button. A running or paused timer survives a restart of the app.

## Downloads

![A download in the open island](images/download.png)

A download shows its progress in the island. When it finishes, a short alert tells you. Click that alert to see the file in Finder. Several downloads at once show as one activity.

This works for browsers and apps that share their progress with macOS and save in your **Downloads** folder. It was tested with Firefox and Chrome. Eiland does not need access to your files for this. Very small downloads are done before there is any progress to show, so you only get the alert.

Chrome keeps the name of a file to itself until it has arrived, so there you see **Download** instead of the name.

## Alerts and the privacy dot

![The alert for connected AirPods](images/airpods.png)

![The charging alert](images/charging.png)

- **Alerts** appear when you plug in or unplug, when the battery is low, when AirPods or other Bluetooth audio connect, when a download is done, and when you unlock your Mac. For AirPods you also see the battery, if macOS knows it.
- **An orange dot** means an app is using the microphone. **A green dot** means the camera is on. Open the overview to see which app uses the microphone.

Alerts wait while the island is open. When it closes, you see only what is still news: a finished download is kept for two minutes, a charger or headphones for a few seconds.

## Terminal

Put the `eiland` command in your path once. Run this, then open a new Terminal window:

```bash
mkdir -p ~/.local/bin && ln -sf /Applications/Eiland.app/Contents/Helpers/eiland ~/.local/bin/eiland && { grep -qs '\.local/bin' ~/.zshrc || echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc; }
```

If Eiland isn't in Applications, change the path in that line.

### Follow a command

![A build in the open island](images/task.png)

```bash
eiland run make
eiland run --title "Building firmware" --icon hammer.fill -- pio run
```

You see how long it runs, and whether it worked. `eiland run` passes on the exit code of your command, so you can use it in scripts. It also works when the app is not running.

Without `--title`, the island shows only the program and its first word, such as `git push`. That keeps passwords and tokens off your screen.

### Show progress from a script

```bash
eiland start backup --title "Backup" --icon externaldrive.fill --progress 0
for step in 1 2 3 4; do
  sleep 1
  eiland update backup --progress $((step * 25)) --text "Part $step of 4"
done
eiland stop backup --done
```

Replace `sleep 1` with your own work.

### All commands

| Command | What it does |
|---|---|
| `eiland run [options] <command>` | Follows a command until it ends |
| `eiland start <name> [options]` | Begins an activity |
| `eiland update <name> [options]` | Changes it |
| `eiland stop <name>` | Ends it. Add `--done` or `--failed` to show the result |
| `eiland timer <duration>` | Starts a timer: `25` (minutes), `90s`, `5:00`, `1h15` |
| `eiland timer stop` | Stops the timer |
| `eiland note <text>` | Adds a note |
| `eiland demo` | Shows a demo |

| Option | Value |
|---|---|
| `--title` | First line |
| `--text` | Second line |
| `--progress` | 0 to 100, or `unknown` for a spinner |
| `--icon` | A name from Apple's free app [SF Symbols](https://developer.apple.com/sf-symbols/) |
| `--color` | green, orange, red, yellow, purple, pink, white or cyan |

Up to ten activities can run at once. Activities you start with `eiland start` end after eight hours.

## Settings

Everything is in the menu: right-click the island, or click **…** when it is open.

- **Expand By**: press and hold, click, or hover.
- **Live Activities**: switch each kind of activity or alert on or off.
- **Shortcut ⌃⌥K for Notepad**: turn it off if you use that shortcut for something else.
- **Open at Login**: start Eiland with your Mac.

Eiland follows **Reduce motion** and **Increase contrast** in System Settings > Accessibility, and describes its contents to VoiceOver.

## Troubleshooting

**macOS does not want to open Eiland.** Click **Done**, go to **System Settings** > **Privacy & Security**, scroll down and click **Open Anyway**. The button shows up only after you tried to open Eiland.

**I do not see anything.** At rest the island is hidden by the notch. Right-click the notch: if a menu opens, Eiland is running.

**The music buttons do nothing, or there is no artwork.** Allow Eiland in **System Settings** > **Privacy & Security** > **Automation**.

**⌃⌥K does nothing.** Right-click the island. If the menu says that another app uses the shortcut, change it in that app.

**Add to Notepad is missing from Services.** Open Eiland once and restart the other app. You can switch the item on in **System Settings** > **Keyboard** > **Keyboard Shortcuts** > **Services**.

**The island covers a menu of an app.** Eiland can see where the icons on the right begin, but macOS does not tell where the menus on the left end. In an app with many menus the left edge of an activity can cover the last one. Swipe the activity away sideways. Swipe sideways again at rest to bring it back.

**An icon in the menu bar disappears for a moment.** macOS hides icons when the menu bar is full. To find out how much room there is, Eiland now and then adds an invisible icon for a fraction of a second. In a full menu bar it does this only while the island shows something, when an app starts or quits, or when you switch to another space or screen.

**A download does not show.** Check that the browser saves in **Downloads**, and that **Live Activities** > **Downloads** is on in the menu.

**`eiland: command not found`.** Open a new Terminal window, or repeat the step under [Terminal](#terminal).

**macOS asks for permission again after an update.** Without a paid certificate, each version is a new app to macOS. If you build Eiland yourself with an Apple Development certificate in your keychain, the permission stays.

**The notepad says it cannot save.** Your disk may be full. What you typed stays in the field until saving works.

## Updating

Choose **Quit Eiland** in the menu, download the new version from the [releases page](https://github.com/Tomm-ich/MacOS-Dynamic-Island/releases) and replace the app in Applications. Your notes and settings stay. macOS checks the new version again, as it did the first time.

## Your files, and uninstalling

| What | Where |
|---|---|
| Notes | `~/Library/Application Support/Eiland/notes.json` |
| Pictures and copied files | `~/Library/Application Support/Eiland/Attachments` |

If the notes file is ever damaged, Eiland sets it aside as `notes-damaged-….json` instead of overwriting it.

Eiland sends nothing. It fetches one thing from the internet: album artwork, from the address Spotify provides. It does not look for updates.

To uninstall, turn off **Open at Login**, choose **Quit Eiland**, and move the app to the Trash. To remove your notes as well, delete the `Eiland` folder above. To remove the settings, run `defaults delete local.eiland`.

## For developers

| Folder | Contents |
|---|---|
| `Sources/EilandCore` | Logic without a user interface: activities, geometry, notes on disk, the command protocol, languages |
| `Sources/Eiland` | The app. `IslandModel` decides what shows, `IslandWindow` handles the window, pointer, keyboard and drags |
| `Sources/Eiland/Services` | Music, audio, power, downloads, privacy, notepad, the room in the menu bar and the command server |
| `Sources/Eiland/Views` | SwiftUI views |
| `Sources/EilandCLI` | The `eiland` command |
| `scripts` | Builds the app bundle, its icon and the downloads |

Run the unit tests:

```bash
swift test
```

The self test plays through every state in the real window, checks the outcome and saves pictures. It stays out of sight. Only part 1, which opens a menu, and part 4, which uses your keyboard for a few seconds, ask you to leave the Mac alone. Part 5 only makes pictures of the notepad. Part 6 checks that nothing is ever drawn over the menu bar icons, and tests downloads and headphones.

```bash
swift build && mkdir -p .build/pictures/downloads && EILAND_DOWNLOADS=.build/pictures/downloads .build/debug/Eiland --selftest .build/pictures 2
```

| Variable | Effect |
|---|---|
| `EILAND_FLOATING=1` | Shows the style for Macs without a notch |
| `EILAND_FOLDER=<folder>` | Runs a separate copy with its own notes, next to the real one |
| `EILAND_DOWNLOADS=<folder>` | Watches another folder than Downloads |
| `EILAND_LANGUAGE=en` or `nl` | Overrides the language |
| `EILAND_SHOW=1` | Shows the self test on screen |
| `EILAND_IDENTITY=-` | Makes the build script sign without a certificate |

To make a release, raise `VERSION` and `BUILD` in `scripts/build-app.sh`, update `.github/release-notes.md`, and push a tag such as `v2.2`. GitHub tests the code, builds the app for Apple Silicon and Intel, and publishes it.

Texts in the app are written as `tr("English", "Nederlands")`, so both languages stay together.
