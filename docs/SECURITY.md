# Security

Sanjaya gives a phone full control of a Mac. This page says what protects that, and what does not.

## What protects it

- **Only paired devices get in.** Each device makes its own P-256 key on first use and keeps it in its keychain, never
  synced. Both sides show their key in every connection and accept only keys they have pinned.
- **Everything is encrypted** with TLS 1.3 in Network.framework. There is no unencrypted mode, in debug builds either. No
  certificate authority, host name or date is trusted. Session resumption is off, so a removed phone cannot come back with
  an old ticket.
- **Pairing needs the Mac's screen.** The QR code holds the Mac's key fingerprint and a random 16-byte code. The code works
  once, for five minutes, and stops after five wrong tries. The Mac listens to nothing else from a device before the code
  is right.
- **A pairing link from outside the app needs a yes on the phone**, because any web page could open one.
- **Unknown devices cost little.** They are refused during the TLS handshake while no pairing window is open, at most eight
  unproven connections are kept, and each has ten seconds.
- **Input from the network is checked** before it is used: lengths, enum values and numbers that are not finite.
- **Nothing private is logged**: no keys, no text, no pictures.
- **When a session ends for any reason**, the Mac releases every key and button the phone held.
- **The phone asks for Face ID or its passcode** when Sanjaya opens, and again after a minute in the background. This is on
  unless the user turns it off. The Mac's screen is covered in the app switcher.
- **With nothing paired, the Mac does not listen.** The port opens only for paired devices or while the pairing window is open.
- **It is visible.** The menu bar icon changes while a phone is connected, and the menu can disconnect or remove it.

## What does not

- **Whoever can pass the phone's Face ID or passcode can control the Mac.** The check is made by the app on the phone; the
  Mac cannot verify it. Remove a lost phone in the Mac's menu under Paired Devices.
- **Whoever photographs the QR code first can pair with it.** Close the window if someone else can see the screen.
- **The Mac's name is announced on the local network** through Bonjour, like file sharing does. The port is open on every
  network the Mac is on, Tailscale included, and only the key check protects it. Choosing Home Wi-Fi only keeps the Tailscale
  address from the phone. It does not close the port there.
- **Traffic size and timing can be seen**, as with any encrypted stream.
- **Software running as the same user on the Mac** can read what Sanjaya can. That is outside what it can defend against.
- **No outside review** has been done.
