# Roadmap

What comes next. `PLAN.md` is the original plan with its phases; this file wins where they differ.

## Voice control

Hold a key on the phone, talk, and the Mac does it. This is optional: only voice needs Skyfall, and the rest of Sanjaya must
keep working without it.

1. **Try Skyfall.** Run [Skyfall](https://github.com/PycKamil/skyfall) on the Mac with typed requests first. Record its
   memory, its speed and how often it does the right thing.
2. **Hold to talk, in English.** Built, being tried out. Apple's speech recognition on the phone; only the text goes to the
   Mac, which types it in Skyfall's own field.
3. **Telugu and Hindi.** Built, being tried out, with Telegram's
   [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) on the phone. Skyfall gets the words as they
   were said, without "Hey Sanjaya".
   - Test real commands, and sentences that mix in English words and app names.
   - Skyfall's model understands typed Telugu and Hindi, so nothing needs translating first (below). Offer Skyfall
     word lists for both, for app names, opening and closing, and risky words.

Not planned: approving risky steps from the phone. Skyfall's Confirm button takes only a click from real hardware, and our
own version of Skyfall is too much work.

Skyfall 0.4.1's model, 2026-12-31, on an M2 with 8 GB: the same 20 typed commands on one recorded Safari window, deciding
only, nothing carried out. Asking first about the right thing counts as right.

| Commands in | Right, of 20 |
|---|---|
| English | 20 |
| Hindi | 16 |
| Telugu | 14 |
| Hindi with English words | 17 |
| Telugu with English words | 18 |

The misses are mostly app names in Hindi or Telugu script, YouTube searches, and typing into a field. A decision took about
0.3 s; the first after starting took 59 s. The test tool's memory peaked near 770 MB.

Words wrong out of 100, as published by TinyASR's authors (FLEURS test set). Not measured here yet:

| Language | TinyASR | Apple Speech |
|---|---|---|
| English | 7.8 | 7.4 |
| Hindi | 10.4 | 26.1 |
| Telugu | 21.2 | 61.1 |

## Ready for other people

1. Demo mode: a built-in pretend Mac, to try the app without setup.
2. Clear messages when the Mac is asleep or locked, or a permission is missing.
3. Unlocking the Mac from the phone, if macOS allows it.
4. A signed Mac download, TestFlight and the App Store. These need a paid Apple Developer account.
5. Updates for the Mac app.
6. More than one screen.
7. VoiceOver labels, and a help page for use away from home.

Before release: a week of daily use, other iPhones, iPads and Macs, a recording of the network traffic, and an outside
security review.

## Later

- The remaining delay spikes near 100 ms.
- The Mac's sound, waking the Mac, hiding its screen while in use, and shortcut buttons.
