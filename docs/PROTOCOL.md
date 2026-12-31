# Sanjaya protocol, version 0

One TLS 1.3 connection between a host (the Mac) and a client (the phone or iPad), on TCP port 47800. Each side shows its
own key and accepts only the other's pinned one. `docs/SECURITY.md` says why.

## Framing

Every message is a 5-byte header and a payload.

| Bytes | Field | Type |
|---|---|---|
| 0-3 | Payload length, header not counted | `u32` |
| 4 | Message type | `u8` |
| 5... | Payload | |

- Integers and floats are big-endian. `f32` is IEEE 754.
- A length over the limit closes the connection before any payload is read: 8 MiB for `videoFrame`, 64 KiB for
  everything else.
- A receiver skips a type it does not know, and ignores extra bytes after the fields it knows. A payload that is too
  short closes the connection.
- Times are `u64` nanoseconds on the sender's own monotonic clock. They only mean something to the other side after the
  clock offset from `ping` and `pong` is applied.

## Messages

| Type | Name | From | Payload |
|---|---|---|---|
| `0x01` | `hello` | both | version `u16`, role `u8` (0 host, 1 client), name length `u8`, name UTF-8 |
| `0x02` | `bye` | both | reason `u8` |
| `0x03` | `ping` | both | id `u32`, sent `u64` |
| `0x04` | `pong` | both | id `u32`, the ping's sent time `u64`, received `u64`, replied `u64` |
| `0x10` | `videoConfig` | host | stream `u32`, codec `u8` (1 H.264, 2 HEVC), width `u16`, height `u16`, fps `u8`, set count `u8`, then for each parameter set: length `u16`, bytes |
| `0x11` | `videoFrame` | host | stream `u32`, frame `u32`, captured `u64`, flags `u8` (bit 0 keyframe), then the NAL units |
| `0x12` | `keyframeRequest` | client | reason `u8` (0 start, 1 decode error, 2 reconnect, 3 foreground) |
| `0x13` | `pictureSpace` | client | width `u16`, height `u16`: the pixels there are for the picture |
| `0x14` | `frameArrived` | client | frame `u32` |
| `0x20` | `key` | client | usage `u16`, state `u8` (0 up, 1 down, 2 repeated) |
| `0x21` | `pointerMove` | client | dx `f32`, dy `f32` |
| `0x22` | `button` | client | button `u8` (0 left, 1 right, 2 middle), state `u8` (0 up, 1 down), click count `u8` |
| `0x23` | `scroll` | client | dx `f32`, dy `f32`, phase `u8` (0 began, 1 changed, 2 ended, 3 cancelled) |
| `0x24` | `text` | client | UTF-8, 4096 bytes at most |
| `0x25` | `pointerTo` | client | x `f32`, y `f32`, from 0, 0 at the picture's top left to 1, 1 at its bottom right |
| `0x26` | `bringForward` | client | app `i32` |
| `0x27` | `textSize` | client | size `u8` (0 normal, 1 large, 2 larger) |
| `0x28` | `showAllApps` | client | none |
| `0x29` | `request` | client | UTF-8, 4096 bytes at most: what the user asked for in words |
| `0x2a` | `talking` | client | language `u8` (0 Hindi, 1 Telugu): somebody began to talk in it |
| `0x2b` | `spoken` | client | language `u8`, then UTF-8, 4096 bytes at most: a request the host turns into English first |
| `0x30` | `cursorShape` | host | hot spot x and y, width, height, all `f32` in points, then a PNG of 60,000 bytes at most |
| `0x31` | `cursorPlace` | host | x `f32`, y `f32` in points from the display's top left, display width and height `f32`, moves `u32` |
| `0x32` | `textFocused` | host | none |
| `0x33` | `apps` | host | count `u8`, 200 at most, then for each: app `i32`, flags `u8` (bit 0: in front), name length `u8`, name UTF-8 |
| `0x34` | `appIcon` | host | app `i32`, then a PNG of 60,000 bytes at most |
| `0x35` | `addresses` | host | count `u8`, 8 at most, then for each: length `u8`, UTF-8 |
| `0x36` | `requestResult` | host | `u8`: 0 taken, 1 the assistant is not open, 2 it did not take it, 3 the host is not sure what was meant |
| `0x37` | `assistant` | host | `u8` bits: 0 voice is on, 1 Hindi, 2 Telugu. Sent when a session starts and when the choice changes; without bit 0 the client hides voice |
| `0x38` | `understood` | host | UTF-8, 4096 bytes at most: the English of a `spoken` request |
| `0x40` | `pair` | client | the code from the QR, 16 bytes |
| `0x41` | `paired` | host | none |

A message that makes no sense from that side is ignored once a session runs.

## Rules

**Session.** The client sends `hello` as soon as TLS is up. The host answers with its own `hello` when it lets the client
in, and that starts the session. Before it, the host closes the connection on anything but `hello`, `pair`, `ping` and
`pong`. The lower of the two versions is used; a side that cannot speak it sends `bye` with reason 1. Both sides ping every
second, and five seconds of silence end the session. A new session replaces the one before it, which gets reason 3. `bye` reasons: 0 user ended it, 1 version, 2 host going to
sleep, 3 another client took over, 4 protocol error.

**Pairing.** The QR code is `sanjaya://pair?v=0&k=…&c=…&n=…&p=…&a=…`: the host's key fingerprint (SHA-256 of the X9.63
public key) and the one-time code, both in base64, then its Bonjour name, its port and any number of addresses. The client
sends `pair` right after `hello`. With the right code the host stores the client's key and answers `paired`, then `hello`.

**Video.** `videoConfig` comes before the first frame and again whenever the codec, size or parameter sets change, with
a new stream number. The next frame is then a keyframe. NAL units keep the encoder's own form: a 4-byte length, then the
unit. There are no start codes. Frame numbers rise by one for each frame sent, and a frame the host dropped before
encoding uses no number. The client drops frames whose stream number is not the current one.

**Picture size.** The client sends `pictureSpace` once the session runs and whenever the space changes. The host then fits
the picture into it, never larger than its display. From the first one on, the host leaves the pointer out of the picture
and sends `cursorShape` and `cursorPlace` instead, unless macOS does not tell it the pointer's shape.

**Text size.** The client sends `textSize` once the session runs and whenever the user changes it. The host then switches its
display, which brings a new `videoConfig`. It goes back to normal when the session ends, or ten seconds after a lost one.

**Frames on their way.** The client answers every `videoFrame` with `frameArrived`, even one it cannot show. That covers all
frames before it too. The host limits how many frames are unanswered and encodes only its newest picture when there is
room. Without any answers there is no limit.

**Pointer place.** `moves` counts the `pointerMove` and `pointerTo` messages of this session that the place includes. The
client moves its own pointer at once and takes the host's place only when `moves` equals the number it has sent.

**Addresses.** The host sends `addresses` when a session starts. The client keeps them in place of those from the QR code.

**Text focus.** The host sends `textFocused` when a text element gets the focus during the session, and after every left
click that leaves one focused. It says nothing about which element it is or what is in it.

**Apps.** `app` is a process identifier. The host sends the whole list whenever it changes, and each icon once.

**Keys.** `usage` is a USB HID keyboard usage (page 0x07), so the message names a physical key and the Mac's own layout
decides the character. Modifiers are keys like any other (0xE0 to 0xE7). `fn` has no HID usage on that page and is sent
as `0xFF00`. The host keeps the set of keys and buttons that are down and releases them all when the session ends for
any reason.

**Pointer and scroll.** Values are points on the Mac's display, after the client's acceleration curve. With `ended`, dx and dy
are the speed of the fingers in points a second, and the Mac lets the page coast from there. `cancelled` stops it.

**Clock offset.** With `t1` sent, `t2` received, `t3` replied and `t4` the arrival of the `pong`, the other clock is ahead
by `((t2 - t1) + (t3 - t4)) / 2` and the round trip is `(t4 - t1) - (t3 - t2)`. The client keeps the offset from the
shortest recent round trip.

**Privacy.** `key` and `text` payloads are never logged, at any level, on either side.
