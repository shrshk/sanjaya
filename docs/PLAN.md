# Foldable Mac remote: Claude Code handoff plan

2026-12-29 · Shirish Veerabattini

## Goal and scope

Build a personal remote-control app, working name **Hinge**: a Mac host streams its display to an iPhone or iPad, where the top half shows the Mac and the bottom half is a Mac keyboard that doubles as a trackpad. It is inspired by [taco](https://taco.click/iphone-duo) and starts as a personal build, with a public App Store release as the later goal.

Phases 0 to 3 give a usable remote on home Wi-Fi. Phases 4 and 5 make it safe to use away from home. Phases 6 to 8 add the fold experience, unlock and polish. Phase 9 prepares an App Store release if the personal build works out.

**Target:** 60 fps with under 60 ms capture-to-display delay on home Wi-Fi, measured by an in-app overlay from Phase 2 onward.

**Privacy stance:** no accounts, no analytics, no servers. Pairing keys, settings and any saved password stay on the user’s phone and Mac, and screen and input data travel only between those two devices.

**Out of scope:** accounts, a relay service, multiple users, audio, file transfer, and the pre-login screen after a reboot.

## Decisions and assumptions

These are the defaults the plan assumes. Change any of them before kickoff; Claude Code records later changes in `docs/DECISIONS.md`.

| Area | Default | Why |
|---|---|---|
| Remote access | Local network and Tailscale only | No servers, so nothing leaves the user’s own devices |
| Language and UI | Swift 6, SwiftUI, shared Swift package | One codebase for protocol, crypto and codec on both sides |
| Capture | ScreenCaptureKit `SCStream` at 60 fps | The supported capture path on current macOS |
| Encode | VideoToolbox hardware encoder, real-time mode, no frame reordering, keyframes on request | Lowest delay; H.264 or HEVC chosen by the Phase 0 spike |
| Decode and render | `AVSampleBufferDisplayLayer` with display-immediately frames | Hardware decode with no custom renderer; move to Metal only if measurements demand it |
| Transport | One TCP connection with no-delay, length-prefixed messages, behind a `Transport` protocol | Simple and good on Wi-Fi; video can move to UDP or QUIC datagrams in Phase 5 without touching callers |
| Discovery | Bonjour on the local network, saved Tailscale hostname when away | Bonjour does not cross a tailnet |
| Input | `CGEvent` injection on the host | Needs only the Accessibility permission |
| Pairing and encryption | QR pairing exchanges device public keys; sessions use mutual TLS 1.3 with those keys pinned | Standard TLS with forward secrecy, no custom cryptography, and no server that could read a session |
| Display fit | Letterbox first, virtual display later | The virtual display needs a private API, which App Store review rejects, so it sits behind a build flag |
| Project files | XcodeGen, builds and tests run from the command line | Text project files that Claude Code can edit and verify |

## Architecture

Two apps share one Swift package. Video flows host to client; input and control messages flow client to host, all over a single encrypted connection.

| Component | Runs on | Responsibility |
|---|---|---|
| `HostMac` | Mac, menu bar app | Permissions onboarding, capture, encode, input injection, pairing QR, paired-device list, session indicator |
| `ClientiOS` | iPhone and iPad | Mac list, QR scan, video view, keyboard and trackpad surface, latency overlay |
| `HingeKit/Protocol` | Both | Message types and binary framing, versioned |
| `HingeKit/Transport` | Both | Listener, browser, connection, reconnect, keepalive |
| `HingeKit/Crypto` | Both | Pairing payload, Keychain storage, pinned-key TLS setup |
| `HingeKit/Video` | Both | Encoder wrapper on the host, sample buffer builder on the client |

**Video path:** `SCStream` frame, hardware encode, parameter sets plus length-prefixed NAL units, send, rebuild `CMSampleBuffer`, display immediately. The host never queues stale frames: if the send backlog grows it drops frames before encoding.

**Input path:** touch on the client, classified as key, pointer move, click or scroll, sent as a small message, injected with `CGEvent` on the host. The host releases every held key and button when a session ends.

**Messages (v0):** `hello`, `videoConfig`, `videoFrame`, `keyframeRequest`, `key`, `pointerMove`, `button`, `scroll`, `text`, `ping`, `pong`, `bye`.

## Repo layout and working rules

```text
hinge/
  CLAUDE.md            working rules below, build and test commands
  project.yml          XcodeGen spec
  Makefile             make gen | build-host | build-client | test
  docs/PLAN.md         this document
  docs/DECISIONS.md    dated decisions and spike findings
  docs/PROTOCOL.md     message framing, versioned
  Packages/HingeKit/   Protocol, Transport, Crypto, Video + tests
  HostMac/
  ClientiOS/
  Tools/               loopback viewer, latency logger
```

Rules for Claude Code:

- Work one phase at a time. Stop at the end of each phase and wait for approval before starting the next.
- End each phase with the **Done when** checks: automated ones run and pasted, manual ones written as a short checklist for the owner to run on real devices.
- Check current Apple documentation before using ScreenCaptureKit, VideoToolbox, Network.framework or any fold-related API. Do not rely on memory for signatures or availability.
- Unit test everything in `HingeKit` that can run without hardware: message encode and decode, pairing payload, sample buffer construction.
- Never log keystrokes, typed text or the Mac password, at any log level.
- Ask before adding a third-party dependency. The default is none.
- Device installs, signing and permission dialogs need the owner. Say so and hand over exact steps instead of guessing.

Because a public release is the later goal, keep the code store-clean from day one: private APIs only behind the `HINGE_PRIVATE_API` compile flag, no analytics or crash-reporting SDKs, no network calls to anything except the paired device, and original naming, icons and layout rather than copies of taco’s.

## Phase 0: Bootstrap and spikes

The repo builds both apps from the command line and the two riskiest unknowns have written answers.

**Build**

- Scaffold the repo as laid out above: XcodeGen spec, Makefile, `CLAUDE.md`, both app targets, the `HingeKit` package with an empty test target.
- Spike A: capture the main display with `SCStream`, encode with VideoToolbox, write to a file. Compare H.264 and HEVC for encode time per frame and quality at 10 to 20 Mbps.
- Spike B: read current Apple documentation for how a foldable iPhone reports its hinge posture and screen regions. Record the API, or record that none is public.
- Write `docs/PROTOCOL.md` v0 with the binary framing for every message listed under Architecture.

**Done when**

- `make build-host`, `make build-client` and `make test` pass.
- `docs/DECISIONS.md` records the codec choice with numbers, the deployment targets, and the fold API finding.

## Phase 1: Mac host capture and encode

The Mac app produces a live low-delay encoded stream of its display, verified without a phone.

**Build**

- Menu bar app with a first-run screen that requests Screen Recording and explains why.
- Capture pipeline: pick the main display, 60 fps, cursor included, frames handed straight to the encoder.
- Encoder wrapper: real-time mode, no frame reordering, configurable bitrate, keyframe on request, output as parameter sets plus length-prefixed NAL units.
- Loopback debug window that decodes the host’s own stream through the same sample buffer builder the client will use.
- Log encode time per frame as p50 and p95.

**Done when**

- The loopback window shows the live desktop from the encoded stream at 60 fps.
- The stream recovers from display sleep, wake and a resolution change without restarting the app.
- Sample buffer builder tests pass against recorded frames.

## Phase 2: iPhone client video on the local network

The phone finds the Mac on home Wi-Fi and shows its screen with measured delay.

**Build**

- Transport v0: host listener advertised over Bonjour as `_hinge._tcp`, client browser, TCP with no-delay, length-prefixed messages, keepalive pings, automatic reconnect.
- Local Network permission strings and Bonjour service declaration in the client’s Info.plist.
- Client: list of discovered Macs, then a session view built on `AVSampleBufferDisplayLayer`.
- Keyframe request on decode error, on reconnect and when the app returns to the foreground.
- Latency overlay: frames carry a host timestamp, pings estimate clock offset, the overlay shows capture-to-display milliseconds, fps and bitrate.
- This phase is unencrypted. Gate it behind a debug build setting that Phase 4 deletes.

**Done when**

- The Mac screen plays on the phone at 60 fps on home Wi-Fi and the overlay reports delay.
- The session resumes after backgrounding the app and after toggling Wi-Fi.
- Protocol encode and decode tests cover every message type.

## Phase 3: Keyboard and trackpad input

The phone controls the Mac: typing, shortcuts, pointer, click, drag and scroll.

**Build**

- Host: Accessibility onboarding, then `CGEvent` injection for keys, pointer moves, buttons and scroll. Track held keys and buttons and release them all when a session ends.
- Client keyboard: full Mac layout with command, option, control, fn, escape, arrows and a function row. Haptic tick per key.
- Key repeat: confirm whether macOS repeats injected held keys. If it does not, repeat from the client on a timer.
- Trackpad on the same surface: a tap is a key, a drag past a small threshold moves the pointer, two-finger drag scrolls, two-finger tap is a right click, tap-and-hold then drag is a drag. Add a pointer acceleration curve.
- `text` message for strings that are not key presses, injected as Unicode.

**Done when**

- Typing in a text editor works, including copy, paste, app switching and Spotlight shortcuts.
- Move, click, right click, drag and scroll all work in Finder and a browser.
- Killing the client mid-press leaves no stuck modifier on the Mac.
- Gesture classifier tests cover tap, drag, scroll and the threshold edges.

## Phase 4: Pairing and encryption

Only paired devices can connect, and every byte between them is encrypted with keys that never leave the two devices.

**Build**

- Each device generates an identity key pair on first launch and keeps the private key in its Keychain, marked this-device-only.
- Host pairing screen: a QR code with the host’s public key fingerprint, a one-time code, its Bonjour name and an optional Tailscale hostname.
- Client scans the QR, connects, checks the host key against the fingerprint, and presents its own key with the one-time code. The host stores the client key.
- All sessions use mutual TLS 1.3 in Network.framework with a custom verify step that accepts only pinned keys. Delete the unencrypted debug path.
- Host: paired-device list with revoke, a visible menu bar indicator during a session, a disconnect button, and backoff after failed handshakes.

**Done when**

- An unpaired device and a revoked device are both refused.
- A packet capture of a session shows no readable frames or keystrokes.
- Tests cover pairing payload parsing, one-time code expiry and key pinning.
- `docs/SECURITY.md` states the threat model in one page.

## Phase 5: Remote access over Tailscale

The phone reaches the Mac from cellular or another network, and the stream adapts to a slower link.

**Build**

- Client connection order: Bonjour first, then the saved Tailscale hostname on a fixed port.
- Adaptive quality: watch round-trip time and send backlog. Drop frames before encoding when the backlog grows, then step down bitrate, frame rate and resolution, and step back up when the link recovers.
- Decision point: if TCP stalls make cellular use poor, move `videoFrame` to UDP or QUIC datagrams behind the `Transport` protocol. Record the measurements and the choice.
- Host option to keep the Mac awake while on power, since a sleeping Mac is unreachable.
- Clean handoff between Wi-Fi and cellular.

**Done when**

- A session over cellular through Tailscale is usable for typing and navigation.
- With Network Link Conditioner throttling the link, delay stays bounded and quality drops instead.
- Switching the phone between Wi-Fi and cellular reconnects without user action.

## Phase 6: Virtual display and fold-aware layout

The Mac picture fills the top half at native sharpness and the layout follows the device’s posture.

**Build**

- Layout: video on top and keyboard below when folded like a laptop, using the API found in Phase 0. Flat iPhones and iPads get a fixed split, plus a full-screen video mode with a floating keyboard.
- Step 1, store-safe: letterbox the stream, with pinch zoom and a pan that follows the pointer.
- Step 2, store-safe: offer to switch the Mac’s real display to the closest matching mode for the session.
- Step 3, personal builds only: a virtual display sized to the client’s video area, behind `HINGE_PRIVATE_API`.
- Stream at the client’s native pixel size. Restore the Mac’s display setup on disconnect, and on next launch after a crash.

**Done when**

- Small text on the Mac is crisp on the phone.
- The Mac’s display configuration is back to normal after a disconnect and after force-quitting the host mid-session.
- A release build compiles with no private API symbols.

## Phase 7: Wake and unlock

A locked Mac with its display asleep can be woken and unlocked from the phone.

**Build**

- Spike first: on current macOS, test what a normal user-session app can capture and inject at the lock screen. Record the result before writing any feature code.
- If the spike passes: wake the display on connect and type the password through the normal input path.
- If it fails: write up the privileged helper option with its install and review cost, and stop for a decision.
- Optional saved password: stored only in the iPhone Keychain, this-device-only, gated by Face ID on every use. It crosses only the encrypted session, is typed and then cleared from memory, and is never written or logged on the Mac.
- The feature is off by default and explained in plain words when turned on.

**Done when**

- From a locked Mac with the display asleep: connect, pass Face ID, and reach the desktop.
- A search of host and client logs after ten unlocks finds no password and no keystrokes.

## Phase 8: Polish

The app feels finished for daily use.

**Build**

- Local cursor: hide the cursor in the stream and draw it on the client from position messages, so pointer movement feels instant.
- Configurable shortcut buttons for common key combinations.
- Dictation with on-device speech recognition only, sent as `text`.
- Display picker for Macs with more than one screen.
- Clear error and empty states: Mac asleep, permission missing, not paired, network lost.
- Demo mode: a built-in fake Mac for trying the controls without a host. App review needs this in Phase 9.

**Done when**

- A week of daily use produces no stuck keys, no orphaned display settings and no crashes.
- Dictation works in airplane mode on the local network.

## Phase 9: App Store readiness

Start this phase only if the personal build has held up; it turns that build into something strangers can install and trust.

**Build**

- Distribution spike: the iOS and iPadOS client ships through the App Store. For the Mac host, test whether a sandboxed Mac App Store build can capture the screen and inject input. If it cannot, ship the host as a notarized Developer ID download linked from the client.
- Release builds contain no private APIs. Verify by scanning the binary’s symbols.
- Privacy: no analytics, crash SDKs or accounts. Add the privacy manifest, honest purpose strings for Local Network, Camera, Speech, Microphone and Face ID, and a short privacy policy page. Claim the Data Not Collected label only once a traffic capture confirms the apps contact nothing but the paired device.
- Local-only by default. If a relay is ever added for users without Tailscale, it is opt-in, end-to-end encrypted and off by default.
- Onboarding for people who have never used Tailscale: local network works with no setup, and a help page explains the away-from-home options.
- Review package: demo mode, a short video of a real session, and notes explaining each permission.
- Before submission: original name, icon and layout; a trademark check on the name; Apple’s rules on using its product names; the export compliance questions for encryption; an outside review of pairing and unlock.
- VoiceOver labels on the keyboard and controls.

**Done when**

- A TestFlight build is in the hands of a few outside testers on their own Macs.
- `docs/SECURITY.md` and the privacy policy match what the traffic capture shows.

## Risks and open questions

The two risks most likely to change the plan are the lock screen and the Mac App Store sandbox; both have a spike before any feature work depends on them.

| Risk | Where it bites | Mitigation |
|---|---|---|
| Input feels laggy even when the numbers look fine | Phases 2, 3 | Latency overlay from Phase 2; local cursor in Phase 8 |
| macOS blocks capture or input at the lock screen | Phase 7 | Spike first; privileged helper as a costed fallback |
| Sandboxed Mac App Store build cannot inject input | Phase 9 | Ship the host as a notarized download, client on the App Store |
| No public fold posture API | Phase 6 | Fixed split layout with a manual toggle |
| TCP stalls on cellular | Phase 5 | Transport protocol allows a datagram swap for video |
| Virtual display API changes or is unavailable | Phase 6 | Build flag; display mode switch and letterbox still work |
| A remote-access tool on a work Mac breaks employer policy | Any | Personal Macs only unless security signs off |

To answer before kickoff:

- [ ] Which Mac, iPhone and iPad models and OS versions will this run on? They set the deployment targets.
- [ ] Is there a paid Apple Developer Program membership? Without one, phone builds expire after about a week and TestFlight is unavailable.
- [ ] Is the private virtual display API acceptable in personal builds?
- [ ] Is Tailscale already on the Mac and phone?
- [ ] Is the name Hinge a keeper, or a placeholder until the trademark check in Phase 9?

## Kickoff prompt for Claude Code

Save this document as `docs/PLAN.md` in an empty repo, then paste the prompt below.

```text
Read docs/PLAN.md in full. It is the plan for Hinge, a Mac remote-control
app with a macOS host and an iOS client.

Start Phase 0 only. Before writing code:
1. List anything in the plan that is ambiguous or that current Apple
   documentation contradicts, and ask me about it.
2. Ask me the open questions under "Risks and open questions" that are
   still unchecked.

Then do Phase 0. Follow the working rules in the plan: one phase at a
time, check current Apple docs before using a framework API, no
third-party dependencies without asking, never log keystrokes or
passwords, private APIs only behind HINGE_PRIVATE_API.

When Phase 0's "Done when" checks pass, show me the command output,
update docs/DECISIONS.md, give me the manual checklist for anything
that needs a real device, and stop. Do not start Phase 1 until I say so.
```

For each later phase, the prompt is: `Phase N is approved. Start Phase N+1 from docs/PLAN.md and stop at its Done when checks.`
