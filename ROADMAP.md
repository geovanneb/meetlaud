# Roadmap

Where Meetlaud is going. No dates: this is a volunteer project, and things ship when they are solid. Want to help with something here? Comment on its issue, or open one.

## Now: getting to 1.0

Every 1.0 feature is built, on iPhone and on Android. What is left is proving it on real devices and real meetings.

- [ ] Real-device runs: 3-hour recordings with the screen locked, phone calls and AirPods interrupting, power loss
- [ ] Summaries of real long meetings, in all four languages (synthetic 1-hour and 3-hour runs already pass on iPhone 17)
- [ ] Speaker recognition across meetings with real voices
- [ ] Manual VoiceOver and Reduce Motion passes
- [ ] Native review of the Japanese, Portuguese, and Spanish text
- [ ] Siri on a device, and Lock Screen controls for the player
- [ ] Android on more phones: from 4 GB entry-level to recent flagships, and Xiaomi, Samsung, and Pixel system quirks
- [ ] Slow phones and long jobs: saving, speakers, and summaries that show progress and never hang ([SP-9](docs/research/SP-9-slow-devices.md))
- [ ] Android's counterparts of the iOS extras: Home Screen widgets, a Quick Settings tile, app shortcuts, and system search
- [ ] The Get Things Done connector on Android
- [x] Android on [Google Play](https://play.google.com/store/apps/details?id=com.meetlaud.app)
- [x] iPhone and iPad on the [App Store](https://apps.apple.com/us/app/meetlaud-ai-meeting-notes/id6842917511), with the "Data Not Collected" label
- [ ] Public TestFlight, for testing new versions before they reach the App Store

## Next

- **Live transcription**, while you record
- **Import your own model** from Files, clearly marked as untested
- **Watch apps**: start and stop recording from the wrist, on Apple Watch and Wear OS
- **Connectors that wake up**: deliver to your computer even when the app is closed
- More summary templates, written by people who use them

## Later

- **Desktop apps** for video-call meetings
- **Faster AI on Android** with each phone's GPU or NPU, where it helps
- More interface languages

## Not planned

These go against the core promise, so they are out of scope: accounts, cloud sync of our own, analytics, bots that join meetings, and hardware.
