<img src="docs/logo/sanjaya-mac.svg" width="128" alt="Sanjaya's logo: an eye with a chariot wheel for its iris, split by a fold">

# Sanjaya

Use a Mac from an iPhone or iPad. The top half shows the Mac's screen, the bottom half is a trackpad. A button
slides a Mac keyboard over it, which also works as a trackpad. On a folding iPhone the two halves meet at the fold.

Sanjaya, in the Mahabharata, is given the sight to describe a far-off battlefield to a king who stays in his palace.
He is also the king's charioteer, so the eye in the logo has a wheel in it. The line across it is the fold.

**Early work.** Pairing, live video, typing, pointer, clicks and scrolling work from an iPhone. The delay is being worked on.

- **No accounts, servers or analytics.** The phone talks to the Mac directly, on the local network or over your own
  Tailscale network.
- **Paired devices only:** you scan a QR code on the Mac once, and every session is encrypted. See
  [Security](docs/SECURITY.md).

## Use

1. Start Sanjaya Host on the Mac and allow the two permissions it asks for: Screen Recording and Accessibility.
2. In its menu, choose **Pair a Phone**. In Sanjaya on the phone, scan the code.

| On the trackpad or the keyboard | Does |
|---|---|
| Tap | Clicks on the trackpad, types the key on the keyboard |
| Drag | Moves the pointer |
| Drag with two fingers | Scrolls |
| Tap with two fingers | Right-clicks |
| Hold until it buzzes, then drag | Drags. Arrows and delete repeat instead |
| Tap ⌘, ⌥, ⌃, ⇧ or fn on the keyboard | Keeps it down for the next key or click |

A tap on the picture clicks there.

## Build

You need Xcode 27.1 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
make test
make -j2 build
```

No Apple account is needed to build. `Tools/install-phone.sh` signs the phone app and installs it. To keep the Mac's permissions across rebuilds, copy
`Config/Local.xcconfig.example` to `Config/Local.xcconfig` and fill in your team.

The Mac app needs macOS 26, the phone app iOS 26. The fold layout needs iOS 27.1.

## Docs

- [Plan](docs/PLAN.md): the phases and when each is done
- [Decisions](docs/DECISIONS.md): what was measured and chosen
- [Security](docs/SECURITY.md): what protects the Mac, and what does not
- [Protocol](docs/PROTOCOL.md): the wire format

MIT licensed.
