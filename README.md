# ReVision

A viewer for Apple Vision Pro that saves YouTube videos so you can watch them anywhere, with or without a connection.

- **Save** from the YouTube tab, or copy a link in the YouTube app and paste it. Up to 8K, with captions and chapters.
- **Watch** in a window or in the theater, where you choose the seat, size, distance, height, curve, glow and surroundings. There's a seat for lying down and one for planes.
- **3D, 180° and 360°** videos play as they were filmed. ReVision works out the format by itself, and you can correct it from the player. Because they're spread all around you, these always come in at least 4K when YouTube has it.
- **Skip** sponsor reads and other parts automatically, using [SponsorBlock](https://sponsor.ajay.app). This works offline too.
- **Bring your own** videos in from Files.

## How it works

Your Mac does the downloading. ReVision on the headset asks a small companion program on the Mac for a video. The companion fetches it with [yt-dlp](https://github.com/yt-dlp/yt-dlp), converts it if Vision Pro can't play it as it is, and sends it over your own network. After that the headset doesn't need the Mac.

YouTube changes often, and yt-dlp is updated to match, so keeping downloads working is a `brew upgrade` rather than a new version of the app.

## Setting up

You need a Mac with [Homebrew](https://brew.sh) and Xcode 26 or later, on the same network as your Vision Pro.

1. **Start the companion.** In Terminal, from this folder:

   ```sh
   brew install yt-dlp ffmpeg
   python3 companion/revision_companion.py
   ```

   It shows a 6-digit code. If macOS asks whether Python may accept incoming connections, allow it. Next time, you can double-click `companion/Start ReVision Companion.command` instead.

2. **Connect the headset to Xcode**, if you haven't before. On Vision Pro, open Settings › General › Remote Devices. On the Mac, open Xcode › Window › Devices and Simulators and pair it. Then turn on Settings › Privacy & Security › Developer Mode on Vision Pro.

3. **Install the app.** Open `ReVision.xcodeproj`. Under the ReVision target's Signing & Capabilities, choose your team. If Xcode says the bundle identifier is taken, change it to something of your own. Pick your Vision Pro as the destination and press Run.

4. **Pair them.** In ReVision, open Settings, choose your Mac and type the code.

With a free Apple Account, the installed app stops opening after seven days. Press Run in Xcode again to renew it; your saved videos stay.

## If something doesn't work

| What you see | What to try |
| --- | --- |
| Downloads that used to work now fail | `brew upgrade yt-dlp`, then try again |
| The headset can't find the Mac | Check that both are on the same network, and that ReVision is on under Settings › Privacy & Security › Local Network on Vision Pro. You can also type the address the companion shows. |
| YouTube wants proof you're not a bot | Wait an hour or so. The companion fetches one video at a time to make this rare. |
| 4K takes a long time | The Mac is converting it. 1080p usually needs no conversion. |

## Good to know

- YouTube's terms don't allow downloading outside its own apps, even with Premium. ReVision is for watching on your own headset, and it couldn't go on the App Store.
- The companion never uses your Google account, so it only sees what a signed-out visitor sees. Private, members-only and copy-protected videos can't be saved.
- Before a trip, open ReVision and wait until everything has moved from the list of downloads into your library. The Mac carries on while the headset is off, but a video only starts copying over while ReVision is open.
- Only paired headsets can use the companion. It deletes its copy of a video once the headset has it, or after three days.

## Working on it

`ReVisionCore` holds everything that doesn't need a headset, and builds on Linux too.

```sh
swift test --package-path ReVisionCore
python3 -m unittest discover companion/tests
```

The app's own tests run in the Vision Pro simulator. Some of them save a video from a stand-in companion, which has to be running first:

```sh
python3 companion/tests/serve_for_tests.py 8733 &
xcodebuild test -project ReVision.xcodeproj -scheme ReVision -destination 'platform=visionOS Simulator,name=Apple Vision Pro'
```
