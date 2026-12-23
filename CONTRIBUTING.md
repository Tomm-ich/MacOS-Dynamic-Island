# Helping with Eiland

You do not have to write code to help. A clear report of a problem is worth a lot. Everyone can read what you write here, so leave out anything personal.

## Report a problem

First look at [Troubleshooting](docs/GUIDE.md#troubleshooting) in the guide. Not there? [Fill in the form](https://github.com/Tomm-ich/MacOS-Dynamic-Island/issues/new?template=problem.yml). It asks what happened, what you expected, and which Mac and versions you have.

## Suggest something

[Make a suggestion](https://tomm-ich.github.io/MacOS-Dynamic-Island/suggestions.html) on the website. Tell what you would see in the island, and when. You need a free GitHub account, for this and for reporting a problem.

## Change something yourself

You need Xcode 26 or later, which is free in the App Store. The Command Line Tools alone are not enough. If the build cannot find `SwiftUIMacros`, run `sudo xcode-select -s /Applications/Xcode.app` first.

```bash
git clone https://github.com/Tomm-ich/MacOS-Dynamic-Island.git && cd MacOS-Dynamic-Island
swift test
./scripts/build-app.sh
```

The last line makes `dist/Eiland.app`. If you use Eiland already, quit it before you open that one.

[For developers](docs/GUIDE.md#for-developers) in the guide tells where everything is, and how the self test plays through every state of the island and takes pictures of it.

To send your change, make a fork on GitHub, put the change on a branch and open a pull request. One change at a time is easiest to look at. For something large, make a suggestion first, so that you do not work on it for nothing.

## The rules

- **It looks like the Dynamic Island on an iPhone.** Black, calm, and one clear thing at a time. The way the island moves stays as it is.
- **Nothing leaves the Mac.** No tracking, no account, no looking for updates. The only thing Eiland downloads is album artwork.
- **Public API only.** There is one exception: the brightness of the screen, because macOS has no public way to change it.
- **A permission only for what someone uses.** macOS asks when you turn on or use the feature that needs it, never at the start. Without the permission, everything else keeps working.
- **Every text in English and Dutch**, side by side as `tr("English", "Nederlands")`.
- **Everyone can use it.** Every button has a name for VoiceOver, and the island follows **Reduce motion** and **Increase contrast**.
- **New logic comes with a test.** Eiland uses no packages of others.
- **It works on macOS 14.4 and later.** GitHub builds with an older compiler than you may have, so keep expressions short.

Your change gets the same [MIT license](LICENSE) as the rest of Eiland.
