# ReVision

A viewer for Apple Vision Pro that saves YouTube videos so you can watch them anywhere, with or without a connection.

<p>
  <img src="docs/theater.jpg" width="49%" alt="A sunset on a big screen in a dimmed living room. Its colors glow on the walls around it, and a small remote floats below.">
  <img src="docs/library.jpg" width="49%" alt="The library with four saved videos. Small labels tell their length and which ones are in 4K, 3D, 180° or 360°.">
</p>

- **Save** from the YouTube tab, or copy a link in the YouTube app and paste it. Up to 8K, with captions and chapters.
- **Watch** in a window or in the theater, where you choose the seat, size, distance, height, curve, glow and surroundings. There's a seat for lying down and one for planes. To get there, pinch and hold a video in your library, or pick ReVision Theater from the player's environments. Whenever you've moved, hold the Digital Crown to bring the screen back in front of you. Press it once to leave: the video pauses and waits in the window. If you had closed the theater's remote, open ReVision again to get there.
- **3D, 180° and 360°** videos play as they were filmed. ReVision works out the format by itself, and you can correct it from the player. Because they're spread all around you, these always come in at least 4K when YouTube has it. Turn the Digital Crown to see more or less of your room.
- **Skip** sponsor reads and other parts automatically, using [SponsorBlock](https://sponsor.ajay.app). This works offline too.
- **Bring your own** videos in from Files.

## How it works

Your Mac does the downloading. ReVision on the headset asks a small companion program on the Mac for a video. The companion fetches it with [yt-dlp](https://github.com/yt-dlp/yt-dlp), converts it if Vision Pro can't play it as it is, and sends it over your own network. After that the headset doesn't need the Mac.

YouTube changes often, and yt-dlp is updated to match, so keeping downloads working is a `brew upgrade` rather than a new version of the app.

## Setting up

You need a Vision Pro with visionOS 26 or later and, on the same network, a Mac with Apple silicon, [Homebrew](https://brew.sh) and Xcode 26 or later.

1. **Start the companion.** In Terminal:

   ```sh
   git clone https://github.com/Sheppy-lab/ReVision.git
   cd ReVision
   brew install yt-dlp deno ffmpeg
   python3 companion/revision_companion.py
   ```

   It shows a 6-digit code. If macOS asks whether Python may accept incoming connections, allow it.

   Next time, you can double-click `companion/Start ReVision Companion.command` instead. To have it start with your Mac, add that file under System Settings › General › Login Items & Extensions.

2. **Connect the headset to Xcode**, if you haven't before. Both need to be on the same Wi-Fi network, with IPv6 turned on in the router.

   - On Vision Pro, open Settings › General › Remote Devices and leave it open.
   - In Xcode, open the run destination menu at the top of the window, choose Manage Devices, then + and Pair Nearby Device. Older versions of Xcode have this under Window › Devices and Simulators.
   - On Vision Pro, turn on Settings › Privacy & Security › Developer Mode and let it restart. The setting only appears once you've started pairing.

3. **Install the app.** Open `ReVision.xcodeproj`. Under the ReVision target's Signing & Capabilities, choose your team. If Xcode says the bundle identifier is taken, change it to something of your own. Pick your Vision Pro as the destination and press Run.

4. **Pair them.** In ReVision, open Settings. Vision Pro asks whether ReVision may find devices on your local network. Allow it, then choose your Mac and type the code.

With a free Apple Account, the installed app stops opening after seven days, and you can have three such apps at a time. Press Run in Xcode again to renew it; your saved videos stay.

## If something doesn't work

| What you see | What to try |
| --- | --- |
| Downloads that used to work now fail | `brew upgrade yt-dlp`, then try again |
| The headset can't find the Mac | Check that both are on the same network, and that ReVision is on under Settings › Privacy & Security › Local Network on Vision Pro. You can also type the address the companion shows. |
| The big screen isn't in front of you | Hold the Digital Crown until it is. |
| Captions come on by themselves | Vision Pro shows them when the sound is off or in a language you don't speak. You can change that under Settings › Accessibility › Subtitles & Captioning. |
| YouTube wants proof you're not a bot | Wait an hour or so. The companion fetches one video at a time to make this rare. |
| 4K takes a long time | The Mac is converting it. 1080p usually needs no conversion. |

## Good to know

- YouTube's terms don't allow downloading outside its own apps, even with Premium. ReVision is for watching on your own headset, and it couldn't go on the App Store.
- The companion never uses your Google account, so it only sees what a signed-out visitor sees. Private, members-only and copy-protected videos can't be saved.
- Before a trip, open ReVision and wait until everything has moved from the list of downloads into your library. The Mac carries on while the headset is off, but a video only starts copying over while ReVision is open.
- Only paired headsets can use the companion. It deletes its copy of a video once the headset has it, or after three days.
- What goes between the Mac and the headset isn't encrypted. Use the companion at home, not on a network you share with strangers.
- Google may refuse to sign you in on the YouTube tab. Finding and saving videos works without an account.
- The glow around the screen stays off for 8K videos. It needs a video to be decoded twice, which is a lot to ask at that size.
- Skip points come from [SponsorBlock](https://sponsor.ajay.app), which shares them under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/). The companion sends it four characters of a scrambled video ID, so it never learns what you save.

## Working on it

`ReVisionCore` holds everything that doesn't need a headset, and builds on Linux too.

```sh
swift test --package-path ReVisionCore
python3 -m unittest discover companion/tests
```

The app's own tests run in the Vision Pro simulator. Some of them save videos from a stand-in companion, which has to be running first, with a few made-up videos to offer. If macOS asks whether ReVision may find devices on your local network, allow it.

```sh
python3 companion/tests/demo_videos.py demo
FAKE_CATALOG=demo/catalog.json python3 companion/tests/serve_for_tests.py 8733 "$(scutil --get LocalHostName).local" &
xcodebuild test -project ReVision.xcodeproj -scheme ReVision -destination 'platform=visionOS Simulator,name=Apple Vision Pro'
```
