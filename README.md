# Sanjaya

Use a Mac from an iPhone or iPad. The top half shows the Mac's screen, the bottom half is a Mac keyboard that is also a
trackpad. On a folding iPhone the two halves meet at the fold.

Sanjaya, in the Mahabharata, is given the sight to describe a far-off battlefield to a king who stays in his palace.

**Early work: nothing to use yet.** The Mac app captures and encodes its screen, and debug builds show the result in a
test window. The phone app is still empty.

- **No accounts, servers or analytics.** The phone talks to the Mac directly, on the local network or over your own
  Tailscale network.
- **Paired devices only** (planned): keys are exchanged by QR code and every session is encrypted.

## Build

You need Xcode 27.1 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
make test
make -j2 build
```

No Apple account is needed to build. To keep the Mac's permissions across rebuilds, copy
`Config/Local.xcconfig.example` to `Config/Local.xcconfig` and fill in your team.

The Mac app needs macOS 26, the phone app iOS 26. The fold layout needs iOS 27.1.

## Docs

- [Plan](docs/PLAN.md): the phases and when each is done
- [Decisions](docs/DECISIONS.md): what was measured and chosen
- [Protocol](docs/PROTOCOL.md): the wire format

MIT licensed.
