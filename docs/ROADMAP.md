# Roadmap

What comes next. `PLAN.md` is the original plan with its phases; this file wins where they differ.

## Voice control

Hold a key on the phone, talk, and the Mac does it.

1. **Try Skyfall.** Run [Skyfall](https://github.com/PycKamil/skyfall) on the Mac with typed requests first. Record its
   memory, its speed and how often it does the right thing.
2. **Hold to talk, in English.** Apple's speech recognition on the phone; only the text goes to the Mac.
3. **Telugu and Hindi.** Try Telegram's [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) on the phone, next to
   Apple's own recognition, with the same recorded sentences.
   - Test real commands, and sentences that mix in English words and app names.
   - Test whether Skyfall's model understands Telugu and Hindi text, or needs it translated to English first.
   - TinyASR would be the first third-party code in the app (Apache 2.0). It goes in only if it clearly wins.
4. **Approve from the phone** before anything risky runs on the Mac.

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
