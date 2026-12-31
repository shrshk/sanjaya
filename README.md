<img src="docs/logo/sanjaya-mac.svg" width="128" alt="Sanjaya's logo: a golden eye with a chariot wheel for its iris and a chariot's orange flag above it">

# Sanjaya

Use a Mac from an iPhone or iPad. The top half shows the Mac's screen, the bottom half is a trackpad. Its
Mac keys light up when there is something to type into, and fade when you point. On a folding iPhone the two halves meet at the fold.

Sanjaya, in the Mahabharata, is given the sight to describe a far-off battlefield to a king who stays in his palace.
He is also the king's charioteer, so the eye in the logo has a chariot's wheel in it and a chariot's flag above it.

**This is a preview for developers.** You build both apps yourself with Xcode. It has been used on one iPhone and one Mac so far, and
nobody outside the project has reviewed its security yet. It gives full control of a Mac, so try it on one you can afford to.

- **No accounts, servers or analytics.** The phone talks to the Mac directly, on the local network or over your own
  Tailscale network.
- **Paired devices only:** you scan a QR code on the Mac once, and every session is encrypted. See
  [Security](docs/SECURITY.md).

## Use

1. On the Mac, with Xcode and XcodeGen installed, run `make setup`. There is no ready-made download yet.
2. Put the phone app on your iPhone, as in [The phone app](#the-phone-app).
3. On the Mac, click **Set Up**. A wizard leads through the two permissions, Accessibility and Screen Recording, and asks where you will
   use Sanjaya:
   - **Home Wi-Fi only:** nothing else to install.
   - **Anywhere, with Tailscale:** the wizard helps you get [Tailscale](https://tailscale.com) on both devices.
4. Scan the code at the end with the iPhone's Camera app, or with Sanjaya.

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
not tell macOS about their text fields. For those there is a keyboard button in the bar.

**Unless the phone is folded like a laptop,** the Mac's picture fills the screen, and the arrow at the right end of the bar hides
and shows the trackpad. On an open folding iPhone or an iPad it starts hidden. While it is hidden, tap the picture to
click and drag it with two fingers to scroll. When it opens, the picture shrinks so that all of the Mac stays in view.

On a narrow screen, like a closed iPhone Duo, the keys are laid out like a phone's. `#+=` shows the rest of them.

The bar along the fold shows the Mac's open apps. Tap one to bring it forward. The grid button beside them
opens the Mac's view of all apps.

**Try it without a Mac:** the phone app has a demo, a pretend Mac inside the phone.

**After a crash** the Mac app opens itself again, usually within seconds. Quitting it from its menu keeps it closed.

**Voice is optional and off at first.** Turn it on in the Mac's setup, or later under Voice in its Sanjaya menu. It needs
[Skyfall](https://github.com/PycKamil/skyfall), a separate app, open on the Mac. Nothing else in Sanjaya does. Hold the
microphone key, say what you want, and let go: Skyfall gets your words and does it. Slide away before letting go to throw them
away.

English needs nothing more. Hindi and Telugu are extra choices beside it: the Mac turns them into English first, with a model that is
in memory only while you talk and for two minutes after. The phone shows the English. A quick tap on
the microphone goes to the next language, and the letter on it shows which one it hears.

**Text size** in the ⋯ menu makes everything on the Mac larger while the phone is connected, by switching the Mac's display to
one of its own smaller sizes. The size and the windows on the desktop in view go back when the session ends.

## Build

You need Xcode 27.1 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The phone app also needs
[Rust](https://rustup.rs), for the Hindi and Telugu voice packs. For those two languages, also run
`bash Tools/get-translation.sh` before building the Mac app. It needs `brew install cmake ninja` and downloads about 900 MB once.

```sh
make test
make -j2 build
```

No Apple account is needed to build. To keep the Mac's permissions across rebuilds, copy `Config/Local.xcconfig.example` to
`Config/Local.xcconfig` and fill in your team.

### The phone app

It needs an Apple account in Xcode. A free one works, but the app then stops opening after 7 days and has to be installed again.

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`. Fill in your team and an identifier of your own.
2. Run `bash Tools/get-voice.sh`, then `make gen`.
3. Open `Sanjaya.xcodeproj`, choose the ClientiOS scheme and your iPhone, and press Run.

`Tools/install-phone.sh` does the same from the command line. The top of the script says what it needs.

The Mac app needs macOS 26, the phone app iOS 26. The fold layout needs iOS 27.1.

## Docs

- [Roadmap](docs/ROADMAP.md): what comes next
- [Plan](docs/PLAN.md): the phases and when each is done
- [Decisions](docs/DECISIONS.md): what was measured and chosen
- [Privacy](docs/PRIVACY.md): what goes where, and what is stored
- [Security](docs/SECURITY.md): what protects the Mac, and what does not
- [Protocol](docs/PROTOCOL.md): the wire format

MIT licensed. The phone app includes [TinyASR](https://github.com/dkaraush/tinyasr) (Apache 2.0) for Hindi and Telugu, and
[Silero VAD](https://github.com/snakers4/silero-vad) (MIT). With those languages, the Mac app includes
[IndicTrans2](https://github.com/AI4Bharat/IndicTrans2) (MIT), [CTranslate2](https://github.com/OpenNMT/CTranslate2) (MIT) and
[sentencepiece](https://github.com/google/sentencepiece) (Apache 2.0).
