<img src="docs/logo/sanjaya-mac.svg" width="128" alt="Sanjaya's logo: an open eye with a chariot wheel for its iris; the gap between its lids is the fold">

# Sanjaya

Use a Mac from an iPhone or iPad. The top half shows the Mac's screen, the bottom half is a trackpad. Its
Mac keys light up when there is something to type into, and fade when you point. On a folding iPhone the two halves meet at the fold.

Sanjaya, in the Mahabharata, is given the sight to describe a far-off battlefield to a king who stays in his palace.
He is also the king's charioteer, so the eye in the logo has a wheel in it. The gap between its lids is the fold.

**Early work.** Pairing, live video, typing, pointer, clicks and scrolling work from an iPhone. The delay is being worked on.

- **No accounts, servers or analytics.** The phone talks to the Mac directly, on the local network or over your own
  Tailscale network.
- **Paired devices only:** you scan a QR code on the Mac once, and every session is encrypted. See
  [Security](docs/SECURITY.md).

## Use

1. On the Mac, with Xcode and XcodeGen installed, run `make setup`. There is no ready-made download yet.
2. Click **Set Up**. A wizard leads through the two permissions, Accessibility and Screen Recording, and asks where you will
   use Sanjaya:
   - **Home Wi-Fi only:** nothing else to install.
   - **Anywhere, with Tailscale:** the wizard helps you get [Tailscale](https://tailscale.com) on both devices.
3. Scan the code at the end with the iPhone's Camera app, or with Sanjaya.

The phone asks for Face ID when you open Sanjaya. You can turn that off in the ⋯ menu.

| On the lower half | Does |
|---|---|
| Tap | Clicks, or types the key when the keys show |
| Drag | Moves the pointer, and the keys fade |
| Drag with two fingers | Scrolls |
| Tap with two fingers | Right-clicks |
| Pinch, here or on the picture | Zooms the picture up to five times. It follows the pointer |
| Swipe left or right with three fingers | Goes to the next or previous desktop |
| Swipe up with three fingers | Opens Mission Control, and closes it again |
| Hold until it buzzes, then drag | Drags. Arrows and delete repeat instead |
| Tap ⌘, ⌥, ⌃, ⇧ or fn | Keeps it down for the next key or click |

A tap on the picture clicks there. The keys come up by themselves when a text field on the Mac gets the focus. Some apps do
not tell macOS about their text fields. For those there is a button at the right end of the bar.
On a narrow screen, like a closed iPhone Duo, the keys are laid out like a phone's. `#+=` shows the rest of them.

The bar along the fold shows the Mac's open apps. Tap one to bring it forward. The grid button beside them
opens the Mac's view of all apps.

**Voice is optional.** It needs [Skyfall](https://github.com/PycKamil/skyfall), a separate app, open on the Mac. Nothing else in
Sanjaya does. Hold the microphone key, say what you want in English, Hindi or Telugu, and let go: Skyfall gets your words and
does it. Slide away before letting go to throw them away. The ⋯ menu has the language. Without Skyfall on the Mac the
microphone does not show; after installing it, connect again.

**Text size** in the ⋯ menu makes everything on the Mac larger while the phone is connected, by switching the Mac's display to
one of its own smaller sizes. The size and the windows on the desktop in view go back when the session ends.

## Build

You need Xcode 27.1 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The phone app also needs
[Rust](https://rustup.rs), for the Hindi and Telugu voice packs.

```sh
make test
make -j2 build
```

No Apple account is needed to build. `Tools/install-phone.sh` signs the phone app and installs it. To keep the Mac's permissions across rebuilds, copy
`Config/Local.xcconfig.example` to `Config/Local.xcconfig` and fill in your team.

The Mac app needs macOS 26, the phone app iOS 26. The fold layout needs iOS 27.1.

## Docs

- [Roadmap](docs/ROADMAP.md): what comes next
- [Plan](docs/PLAN.md): the phases and when each is done
- [Decisions](docs/DECISIONS.md): what was measured and chosen
- [Privacy](docs/PRIVACY.md): what goes where, and what is stored
- [Security](docs/SECURITY.md): what protects the Mac, and what does not
- [Protocol](docs/PROTOCOL.md): the wire format

MIT licensed. The phone app includes [TinyASR](https://github.com/dkaraush/tinyasr) (Apache 2.0) for Hindi and Telugu, and
[Silero VAD](https://github.com/snakers4/silero-vad) (MIT).
