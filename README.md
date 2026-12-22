# Klift for iPhone

The iPhone app of [Klift](https://github.com/jmmn96/klift), a training log for Olympic weightlifting,
strength work and CrossFit. It is written in SwiftUI and uses the same API and sign-in as the web app.
Why it is native, and what the first version covers: ADR 0026 in the `klift` repo.

## Run it

1. Xcode 26 or later, with the iOS platform installed (Xcode → Settings → Components).
2. `cp Config/Local.xcconfig.example Config/Local.xcconfig`, then fill in the API host and your team id.
   Git ignores this file.
3. Open `Klift.xcodeproj`, choose a simulator or your iPhone, and press Run.

With a free Apple ID the app stops opening after 7 days. Run it again from Xcode to renew it.

## Tests

`cd KliftKit && swift test` runs on the Mac, without a simulator.

## Layout

- `Klift/`: the app's screens. New files here join the build by themselves.
- `KliftKit/`: everything that needs no screen (sign-in, tokens, API calls), with its tests.
- `Config/`: build settings. `Klift.xcconfig` is shared; `Local.xcconfig` is yours.
