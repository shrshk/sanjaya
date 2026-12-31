# Decisions

Newest first within a phase. The plan is `PLAN.md`; this file wins where they differ.

## Opening again after a crash, and a demo, 2026-12-31

- **A second copy of the Mac app waits at a pipe** and opens the app when the pipe closes without a goodbye. It needs no launch agent
  and no new permission, and takes 9 MB. On purpose crashed after a minute, the app listened again 2 s later. When it
  lived less than a minute, the watcher waits a minute, so a crash at the start does not repeat all the time.
- **The demo answers the same messages as a Mac**, on the phone. `DemoMac` is the state, with tests, and `DemoScreen` draws it into
  the layer the video uses, so zoom, pointer, keys and the app bar are the real ones. It uses no network and saves nothing.

## Voice is a choice, and other languages become English first, 2026-12-31

- **Voice is off until chosen on the Mac**, each language but English is one more choice, and the Mac refuses what was not
  chosen. English loads nothing of ours. TinyASR leaves the phone's memory when the language goes back to English.
- **Understanding comes from a model, not from lists of phrases.** Skyfall was right on 20 of 20 English commands, so other
  languages are turned into English for it. The same 20 commands through its model, deciding only:

  | Commands in | As they were said | English first |
  |---|---|---|
  | Hindi | 16 | 19 |
  | Hindi with English words | 17 | 19 |
  | Telugu | 14 | 18 |
  | Telugu with English words | 18 | 18 |

- **IndicTrans2 (200M, 8-bit) for both languages.** On an M2 with 8 GB: 49 ms for a command, 88 ms at worst of 121, 309 MB while
  loaded, 0.2 to 0.9 s to load, which happens while the person still talks. Apple's translator took 0.3 to 0.4 s for Hindi
  and has no Telugu. Apple's language model and Gemma 3 1B turned "do not" into "do".
- **A search over more candidates (beam 4) is twice as slow and no better**: 74 of 80 right, the same as beam 1.
- **It loses the "not" of some Telugu verbs**, 3 of 30 negative commands in both languages. `TranslatedRequest.keepsNot` looks for
  a "not" in what was said, and without one in the English nothing is done and the phone says so. It is the one place
  that knows words of a language, and it can only stop a request.
- **The model runs in a program of its own**, so it can neither crash a session nor stay in memory. `Tools/Translate` also shrinks
  the published model from 847 to 214 MB; all 121 answers stayed the same.
- **The full stop is taken off before translating.** Speech recognition adds one, and the model then wrote "Close the notes.p", which
  Skyfall did not understand.
- **The microphone's sound travels as 16-bit numbers.** Apple's `AnalyzerInput` ends the app when it gets floating-point sound, which
  happened on the phone at the first Hindi word. `SpeechSoundTests` goes through it.
- **The person picks the language, with a tap on the microphone.** In the first try by voice, Hindi and Telugu were spoken while
  the phone listened in English: Skyfall got "Notes Close Karo". TinyASR's language detector is too unsure on such short commands
  that mix in English words: 21 of 24 English, 16 of 16 Hindi and 4 of 8 Telugu ones, spoken by macOS voices.

## Hindi and Telugu, 2026-12-31

- **TinyASR writes them down on the phone.** It is the first third-party code in the app: Apache 2.0, no dependencies of its
  own, pinned to one commit by `Tools/get-voice.sh`. The packs come with the app, so the phone downloads nothing.
- **It needs 0.3 s of silence around the words and the app names as hints.** Without them it missed one of eight spoken
  samples and wrote "North's" for "Notes". The samples were macOS voices, not people.
- **Sanjaya only takes the greeting off.** With "Hey Sanjaya" in front, Skyfall's rules miss "close Notes". Everything else
  is left as it was said. For a day Sanjaya also turned "notes close karo" into "close Notes"; that belongs in
  Skyfall's own word lists, where everybody gets it.

## The Mac app crashed in a long session, 2026-12-31

- **A closure kept bare in `OSAllocatedUnfairLock` gets one more wrapper each time it is read.** The one called for every
  answer from the phone overflowed the stack after 24 minutes. `SharedCallback` keeps it in a struct, and its test makes
  200,000 calls.

## Keyboard on a narrow screen, 2026-12-31

- **Under 560 points wide it is a phone's keyboard,** not a shrunken Mac one: letters are 45 points wide instead of 30 on a
  closed iPhone Duo. The Mac's own keys sit in a row above, and the rarer ones on a second page.
- **A thumb may roll 18 points and still type.** With the 8 points of the large keyboard it lost letters and hid the keys.
- **The picture gets only the height it can use,** and the keys get the rest.

## Voice, 2026-12-31

- **Skyfall gets requests through its text field.** It has no other way in for one. Sanjaya opens the field with Skyfall's
  shortcut, posts the keys to Skyfall's process alone, and presses Return only when the field says exactly the request.
- **Letting go sends it.** The words show while talking, and sliding away throws them away. Skyfall asks before risky steps.
- **Speech becomes text on the phone** with `DictationTranscriber`, because it takes hints: the names of the open apps.

## Setup and privacy, 2026-12-30

- **A wizard on the Mac, one thing at a time.** One click starts both of macOS's permission questions, and each step goes on by
  itself once macOS confirms it. Apple does not let an app turn those permissions on.
- **The user chooses between home Wi-Fi and Tailscale.** Home is preselected because it needs nothing
  else, unless Tailscale is already connected.
- **The Mac listens on IPv4 only.** With Network.framework's listener for both kinds of address, nothing connected to the
  Mac's Tailscale address, also with no TLS and no other options, while ordinary sockets worked. A second listener for IPv6
  on the same port is refused with "address in use".
- **The QR code is a link**, so the iPhone's Camera app can open it.
- **Face ID is on from the start.** A paired phone is a key to the Mac, so the safe choice is the default. Coming back within a
  minute does not ask again.
- **The Mac listens only when there is someone to let in.**
- **No ready-made Mac app yet.** One that opens without a warning needs notarization, which needs a paid Apple account.

## Larger text, 2026-12-30

- **The Mac's display switches to one of its own smaller sizes** while the phone is connected. Everything gets larger at once,
  in every app, with a public API. Resizing single windows would not make their text larger, only show less around them. A
  virtual display could also take the phone's exact shape, but needs a private API.
- **The change is made for this app only**, so macOS undoes it if the app quits or crashes.
- **Windows go back where they were**, unless the user moved them meanwhile. Accessibility only tells about the desktops in
  view, so macOS decides about windows on the others.

## Less delay on real Wi-Fi, 2026-12-30

The first long session with a phone showed 0.6 to 2.3 s of delay for its first 25 s, at 1 to 5 frames a second, and spikes of
150 to 350 ms after that.

- **Cause: the encoder shares out its bits by the frames' times.** On a slow network fewer frames go out, so each got larger,
  up to 975 KB in a test at 2 frames a second against about 20 KB at 60. That made the network slower still.
- **The encoder now sees evenly spaced frames**, whatever the real times are. The real time travels beside the frame.
- **The bitrate follows the network**, from 3 to 12 Mbps. A trip 50 ms slower than the quickest one cuts it by 30 percent at
  most five times a second, and quick trips add 20 percent a second. It was a fixed 20 before.
- **The quickest trip of the whole session decides how many frames may be on their way.** Only the last 60 counted before, so
  a slow spell looked like a long distance and the queue was allowed to grow.
- **A picture that stands still is sent up to 12 more times**, which sharpens it. This happens only when nothing else is on
  its way.
- **VideoToolbox's data rate limits did not help.** With a page of text that changes all at once, the first frame stayed
  above 320 KB with `DataRateLimits` and with a constant bitrate. A lower average did: 90 to 270 KB at 5 Mbps against 380 to
  470 KB at 20.

### Keys and trackpad

- **Each key is a layer with its label drawn once.** A press changes one color. Before, every press drew all keys again on the
  thread that also reads touches.
- **What the Mac needs is sent before anything is drawn.**
- **Coasting after a scroll runs on the Mac**, so Wi-Fi cannot make it stutter. The phone sends only the speed.

## One surface that follows the user, 2026-12-30

The owner wants the trackpad first and the keys to come up by themselves, and pointed at taco's videos for the direction.
The look, the icons and the code here are our own.

- **The lower half is a bare trackpad until there is something to type into.** The Mac tells the phone when a text element
  gets the focus or is clicked. It asks Accessibility for the element's role only, never its text. Moving the pointer
  fades the keys. A button does both by hand, for apps that do not describe their text fields.
- **A tap on the bare trackpad clicks.** Two fingers belong together there however far apart they are, because nobody
  types on it.
- **The keys wait 0.28 s after a click**, so the second tap of a double click never types a letter.
- **What had the focus before the session does not bring up the keys.** The app opens as a trackpad.
- **The open apps are on a bar along the fold.** Tapping one works like a click in the Dock.

## Less delay, 2026-12-29

After the first session on the real phone, which the owner found too slow. The log of that session showed encode p50 at
about 16.5 ms, against 10 ms in the tests. Moonlight, Sunshine and RustDesk were read for ideas. Their code is GPL or
AGPL and none of it is used here.

- **The picture is only as large as the phone can show.** Before, the phone got all 2940x1912 pixels.
- **The phone draws the pointer** and moves it with the finger. The Mac's place corrects it afterwards. This needs
  `NSCursor.currentSystem`, which Apple says will return nothing in a later macOS. The pointer then goes back into the
  picture.
- **Three frames on their way at most**, more on a long trip. The Mac keeps its newest picture until there is room, before
  encoding, so no encoded frame is ever left out. RustDesk also waits for its viewer.
- **The keyboard is redrawn only when a key changes**, not at every touch.

Drawn frames on the M2, HEVC at 20 Mbps, 60 frames a second for 2 seconds each:

| Size | Setting | Encode p50 / p95 ms | Mbps |
|---|---|---|---|
| 2560x1664 | expected 60 fps | 6.8 / 7.2 | 18.7 |
| 2560x1664 | expected and maximum 120 fps | 6.4 / 6.8 | 18.3 |
| 2560x1664 | times halved, as Sunshine does | 6.5 / 7.1 | 21.5 |
| 2560x1664 | low-latency mode | 12.5 / 12.9 | 2.8 |
| 1280x832 | expected 60 fps | 2.6 / 2.9 | 8.6 |
| 1280x832 | low-latency mode | 4.2 / 4.5 | 1.1 |

Telling the encoder to expect more frames gains next to nothing, so it stays at 60. In the simulator the picture was
1146x746 and encoding took 5 ms. Delay over Wi-Fi is still to be measured on the phone.

## Phases 2 to 4, 2026-12-29

### Built together, with encryption from the start

The owner wants to review the app on the phone, not each phase. The plan allowed an unencrypted debug build until phase 4.
That build would have taken key presses from anyone on the network, so it was never made: pairing and TLS came first.

### Connection

- **One listener, always on**, TCP port 47800. Unknown keys are refused in the handshake.
- **The phone tries Bonjour and every address from the QR code at once** and greets only the first that answers. The
  addresses include the Mac's Tailscale one, so phase 5 may already work. That is not tested.
- **A slow network drops frames, not time.** See "Less delay" above for how.
- **One session at a time, and the newest wins**, because it is usually the same phone on another network.
- **The display stays on during a session.** The owner's Mac locks when its display sleeps.

### Input

- **The phone repeats held keys**, not the Mac: macOS does not repeat injected ones. Only arrows and delete repeat, because
  holding any other key is how a drag starts.
- **Tapping a modifier keeps it down for the next key or click.** Shortcuts then work with one thumb.
- **Two mouse buttons under the space bar**, for dragging with a second finger.
- **A tap on the picture clicks there.** Not in the plan.
- **Caps lock goes through IOKit**, because a caps lock key event does not switch it.

### Tested in the iPhone Duo simulator, folded

Pairing, the encrypted session, video at the lock screen's 30 frames a second, and pausing and resuming. Resuming starts the
picture in about a second. The simulator ran on the Mac it was showing, so its 6 ms delay says nothing about Wi-Fi.

## Phase 1, 2026-12-29

### Capture at every refresh, not at 1/60 s

Asking `SCStream` for a frame interval of 1/60 s loses frames on a 60 Hz display. Measured with `--codec-spike rate`,
4 seconds each, one small square moving:

| Frame interval | Queue | Frames a second | Gap p50 / p95 / max ms |
|---|---|---|---|
| 1/60 | 4 | 57.3 | 16.7 / 16.7 / 33.3 |
| 1/60 | 8 | 57.2 | 16.7 / 16.7 / 33.3 |
| 1/120 | 4 | 60.0 | 16.7 / 16.7 / 16.7 |
| 1/120 | 8 | 41.8 | 16.7 / 16.7 / 1150 |
| 0 (every refresh) | 4 | 60.0 | 16.7 / 16.7 / 16.7 |
| 0 (every refresh) | 8 | 60.0 | 16.7 / 16.7 / 16.7 |

The 1150 ms gap came once and is not explained: macOS reported 62 idle frames, as if nothing was moving.

**Chosen:** interval 0 on displays up to 60 Hz, 1/60 s on faster ones. No faster display was at hand to test.

### Loopback runs

With `--loopback-check` on the same MacBook Air, unlocked: a steady 60 frames a second at 2940x1912, encode p50 about 10 ms,
1304 frames in the window, none dropped or corrupted. The stream came back by itself after a switch to 1920x1200 and back,
and after display sleep and wake. No frames came about 2.5 s after waking, probably because the lock screen stands still.
Whether the picture returns after an unlock has not been tested yet.

For phase 7: capture went on delivering frames while the Mac was locked. What was in them was not looked at.

### Stream behaviour

- **Capture runs only while something shows the picture**: the loopback window now, a connected phone from phase 2.
- **One way to recover.** Display sleep, wake, a new resolution and capture errors all close the stream and the encoder
  and open new ones. After an error the wait doubles from 1 s up to 15 s.
- **Keyframes come only on request.** The last picture is kept, so a request is answered on a still screen, where macOS
  sends no new frame.
- **Dropping happens before encoding**, when three frames are already inside the encoder.
- **The Mac's stop button counts.** When the user stops the capture from the menu bar, it stays stopped.

## Phase 0, 2026-12-29

### Codec: HEVC

Measured with `make codec-spike` on an M2 MacBook Air, macOS 27.0.1: 2940x1912 frames at 60 fps, 300 frames a run,
hardware encoder, real-time mode, no frame reordering. The frames are drawn, not captured: scrolling 13 pt text, a still
sidebar, a moving photo, and a switch between a light and a dark window three times a second. That is harder than normal
use. PSNR compares brightness with the original every half second; higher is better.

| Codec | Asked Mbps | Low-latency mode | Encoded | Encode p50 / p95 / max ms | Decode p50 ms | Mbps | First frame KB | PSNR mean / worst dB |
|---|---|---|---|---|---|---|---|---|
| H.264 | 10 | on | 296 of 300 | 18.5 / 19.3 / 70.7 | 2.2 | 10.0 | 154 | 42.5 / 38.3 |
| HEVC | 10 | on | 296 of 300 | 19.1 / 20.1 / 54.4 | 2.4 | 9.9 | 154 | 46.5 / 41.7 |
| H.264 | 15 | on | 300 of 300 | 18.6 / 24.8 / 53.4 | 2.6 | 15.1 | 213 | 49.0 / 45.4 |
| HEVC | 15 | on | 300 of 300 | 19.6 / 38.0 / 53.0 | 2.3 | 13.9 | 208 | 52.1 / 51.3 |
| H.264 | 20 | on | 300 of 300 | 18.3 / 34.6 / 63.2 | 2.5 | 18.5 | 244 | 51.9 / 49.4 |
| HEVC | 20 | on | 300 of 300 | 19.5 / 43.7 / 54.6 | 2.5 | 14.1 | 236 | 52.2 / 51.9 |
| H.264 | 20 | off | 300 of 300 | 14.3 / 41.6 / 50.8 | 2.6 | 16.8 | 294 | 48.7 / 47.2 |
| HEVC | 20 | off | 300 of 300 | 10.4 / 18.9 / 29.9 | 2.5 | 17.5 | 390 | 45.8 / 43.0 |

A second run gave the same sizes and PSNR, and medians within 0.7 ms. The p95 values move by up to 20 ms between runs,
because the Mac was doing other work, so only the medians are used here.

- At the same bitrate in low-latency mode, HEVC is 3 to 4 dB better at 10 and 15 Mbps and costs about 1 ms more.
- VideoToolbox's low-latency mode (`EnableLowLatencyRateControl`) is **slower** here, 19 ms against 10 ms for HEVC. It
  buys quality and a smaller first frame.
- The low-latency encoder rejects `PrioritizeEncodingSpeedOverQuality` with -12900, although `VTCompressionProperties.h`
  lists the two together for cloud gaming. With low-latency mode off, the property is accepted, and those rows use it.
- 10 Mbps is too little for this picture: the encoder dropped 4 of 300 frames.

**Chosen:** HEVC at 20 Mbps, low-latency mode off, speed over quality. It takes 10 ms of the 60 ms target. Phase 1's
encoder keeps low-latency mode as a setting, and phase 2's overlay decides between them on whole capture-to-display
delay, because a bigger frame also takes longer to send.

**On the real screen**, through `SCStream`, with a page of scrolling text covering the display:

| Codec | Asked Mbps | Low-latency mode | Encoded | Encode p50 / p95 / max ms | Decode p50 ms | Mbps | First frame KB | PSNR mean / worst dB |
|---|---|---|---|---|---|---|---|---|
| H.264 | 10 | on | 179 of 181 | 17.4 / 39.5 / 94.2 | 1.2 | 7.1 | 162 | 52.1 / 51.6 |
| HEVC | 10 | on | 177 of 181 | 18.0 / 19.4 / 38.6 | 2.3 | 2.6 | 157 | 52.0 / 51.5 |
| H.264 | 15 | on | 181 of 181 | 17.9 / 19.7 / 34.2 | 2.4 | 3.7 | 229 | 52.6 / 52.5 |
| HEVC | 15 | on | 181 of 181 | 18.4 / 21.1 / 38.4 | 2.1 | 2.5 | 220 | 52.1 / 51.8 |
| H.264 | 20 | on | 181 of 181 | 17.4 / 18.5 / 38.1 | 2.7 | 3.5 | 269 | 52.6 / 52.5 |
| HEVC | 20 | on | 181 of 181 | 18.8 / 22.0 / 39.9 | 2.3 | 2.3 | 241 | 52.6 / 52.4 |
| H.264 | 20 | off | 181 of 181 | 13.5 / 14.5 / 27.7 | 2.6 | 3.7 | 299 | 52.9 / 50.3 |
| HEVC | 20 | off | 181 of 181 | 9.7 / 10.5 / 27.2 | 2.4 | 4.0 | 393 | 49.4 / 47.5 |

The choice stands: 9.7 ms at the median and 10.5 ms at p95. Plain scrolling needs far less than 20 Mbps. The 181 frames
are only about 36 a second; the capture setting behind that is under phase 1.

To run it again on a Mac where the signed app has the permission:

```sh
open -n "build/host/Build/Products/Debug/Sanjaya Host.app" --args --codec-spike screen
cat "$TMPDIR/codec-spike-screen.txt"
```

### Fold: a public API exists, iOS 27.1

Read in the iOS 27.2 SDK and compiled against it with an iOS 26 target.

- **Layout:** SwiftUI's `ArrangementView { } secondary: { }` with `.arrangementViewStyle(.split.axes(.vertical))` puts one
  view above the fold and one below. UIKit has `UIArrangementViewController`.
- **Where the fold is:** `GeometryProxy.reservedRegions(kind: .division)`, or `UIView.reservedRegions(kind:)`. The region is
  active only while the phone is folded; flat, it is inactive and has no width.
- **Posture:** `.onHingeChange` and `UIHingeInteraction` report closed, partially open or fully open, and an angle.
  Apple's documentation says not to use them for layout, only when the hinge itself is an input.

Phase 6 will use the split arrangement, and the reserved region if the split puts the divide in the wrong place. The
fixed split is for flat iPhones, iPads and iOS 26. What the region does when the phone is closed is not documented, so
phase 6 has to test it on a device.

Sources: [UIHingeInteraction](https://developer.apple.com/documentation/uikit/uihingeinteraction),
[Strike a pose with adaptive layouts on iPhone Duo](https://developer.apple.com/videos/play/tech-talks/111463/).

**Corrected 2026-12-31:** a split with only the vertical axis shows nothing but its first view when the screen is wider than
high and not folded. Open flat and sideways, the bar, the trackpad and the keys were gone. The split arrangement is now
used only while an active division region lies across the screen. In every other position the picture has the whole screen
and the pad slides in below it. The picture shrinks to stay whole. The owner tried a large picture that follows the
pointer and preferred this. The Mac keeps sending the large size, so the video does not start again whenever the pad opens.

### Deployment targets: macOS 26, iOS 26

- macOS 26 is the last version for Intel Macs, and an Intel Mac may be a host later.
- iOS 26 covers older iPhones and iPads. Fold code sits behind `if #available(iOS 27.1, *)`.
- Building needs Xcode 27.1 or later.

### Smaller choices

- **Module names** are `SanjayaProtocol`, `SanjayaTransport`, `SanjayaCrypto` and `SanjayaVideo`. A module called `Protocol` or
  `Transport` clashes too easily.
- **Keys** travel as USB HID usages, not Mac key codes: they name a physical key, and the Mac's layout picks the character.
- **The codec spike runs inside the host app** (debug builds only). The Screen Recording permission it needs is then the
  one phase 1 needs, so the owner grants it once.
- **Signing** is ad-hoc unless `Config/Local.xcconfig` names a team. macOS ties the permission to the signature, so an
  ad-hoc build loses it at every rebuild.
- **The name** is Sanjaya. In the Mahabharata he is given divine sight and tells the king, in his palace, what happens on
  a far-off battlefield. The plan calls the app Hinge, which is also a well-known dating app. On 2026-12-29 the US App
  Store had two Bhagavad Gita apps with Sanjaya in the name and no remote desktop app. Phase 9 still does the real
  trademark check. The plan's `HINGE_PRIVATE_API` is `SANJAYA_PRIVATE_API` here, and its `_hinge._tcp` is
  `_sanjaya._tcp`.
