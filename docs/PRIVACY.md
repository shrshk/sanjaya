# Privacy

Sanjaya has no accounts, no servers, no analytics, no ads and no crash reporting. Its makers receive nothing.

## What goes where

| What | Goes to | Kept |
|---|---|---|
| The Mac's screen | Your paired phone or iPad, encrypted, while you are connected | Never |
| Your typing, taps and pointer moves | Your Mac, encrypted | Never |
| Text you paste with the paste button | Your Mac, encrypted. The clipboard is read only when you tap that button | Never |
| Names and icons of the Mac's open apps | Your paired device, for the bar along the fold | Until the session ends |
| Your voice, while you hold the microphone key | Nowhere. Apple's recognition (English) or TinyASR (Hindi, Telugu) turns it into text, both on the phone | Never |
| The text of what you said, if you turned voice on | Your Mac, encrypted, and there to Skyfall if it is open. Hindi and Telugu are turned into English on that Mac first, without the internet | Not by Sanjaya. Skyfall keeps its own history, which its settings can turn off |
| The camera's picture | Nowhere. It is only used to find the pairing code | Never |
| Face ID | Nowhere. iOS only says whether it was you | Never |

The Mac asks other apps where their windows are and whether a text field has the focus. It never reads titles or text, apart from
Skyfall's own request field, to check that what you said arrived there whole.

## What is stored

- **On each device:** its own key, in the keychain, never synced.
- **On the Mac:** the names and public keys of the devices you paired.
- **On the phone:** your Macs' names, public keys and network addresses, and your settings.
- **In the Mac's own log:** when a session starts and ends, the picture's size, speed and errors. No keys, text or pictures.

Removing a device or a Mac in the app removes its entry. Deleting the app removes its settings, but keys can stay in the
keychain.

## What others on your network can see

- **While something is paired or pairing,** the Mac announces its name on the local network, like file sharing does.
- **During a session,** that two devices talk to each other, and how much. Not what they say.

## Tailscale

It is optional, and it is another company's service with its own account and privacy policy. Tailscale's servers help your
devices find each other. Sanjaya's own encryption runs inside it, so Tailscale cannot see the screen or what you type. Sanjaya only
looks at whether Tailscale is installed and connected on the Mac.

[Security](SECURITY.md) says what protects a session and what does not.
