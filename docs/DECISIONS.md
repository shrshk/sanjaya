# Decisions

Newest first within a phase. The plan is `PLAN.md`; this file wins where they differ.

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

### Loopback runs so far

With `--loopback-check` on the same MacBook Air:

- **Awake, a small square moving:** 58 to 60 frames a second encoded at 2940x1912, encode p50 10 ms (one stretch at
  16 ms). The stream came back by itself after a switch to 1920x1200 and back. This run's count of frames sent to the
  window was wrong, because two readers shared one counter.
- **Counter fixed, but the Mac was locked with its screen saver on:** 30 frames a second, which is the screen saver's own
  rate. The video layer reported 757 frames, none dropped and none corrupted, and both resolution changes recovered.
- **Still to run:** 60 frames a second in the window with the Mac unlocked, and display sleep and wake.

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
