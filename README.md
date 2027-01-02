# Klift for iPhone

The iPhone app of [Klift](https://github.com/jmmn96/klift), a training log for Olympic weightlifting,
strength work and WODs. It is written in SwiftUI and uses the same API and sign-in as the web app.
Why it is native, and what the first version covers: ADR 0026 in the `klift` repo.

## Run it

1. Xcode 26 or later, with the iOS platform installed (Xcode → Settings → Components).
2. `cp Config/Local.xcconfig.example Config/Local.xcconfig`, then fill in the API host and your team id.
   Git ignores this file.
3. Open `Klift.xcodeproj`, choose a simulator or your iPhone, and press Run.

The app asks for your location while in use, only when you ask it for a route.

The app reads runs and other workouts from Apple Health, so the first build for an iPhone needs your Apple Account in Xcode → Settings → Accounts.
Apple lists Health for free accounts too.

With a free Apple ID an app installed from Xcode stops opening after 7 days. Run it again from Xcode to renew it.

## TestFlight

`Scripts/testflight.sh` makes an archive and uploads it, with the time as its build number. It needs a paid Apple Developer membership, once an
app with this bundle ID in App Store Connect, and an API key or your account in Xcode → Settings → Accounts. A build works for 90 days.

An API key doesn't sign out, as the account in Xcode can. Make a team key in App Store Connect → Users and Access → Integrations. It needs the
role Admin, because Apple signs the build with a certificate it keeps itself. Then, outside the repo:

- `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8`: the file, which you can download once. Only you may read it: `chmod 600`.
- `~/.appstoreconnect/klift.env`: two lines, `KEY_ID=…` and `ISSUER_ID=…`.

Whoever has the key can do almost everything in your App Store Connect account. Never commit or send it, and revoke it there when it may have leaked.

When the app stores something new or uses another system API, change `Klift/PrivacyInfo.xcprivacy` too.

## Tests

`cd KliftKit && swift test` runs on the Mac, without a simulator. Xcode Cloud and CI run these. With `KLIFT_LOCAL_SERVER=http://localhost:8000`
in front, they also check the app's calls against that Klift dev server.

A PR needs the Xcode Cloud check to merge (klift ADR 0076): `ci_scripts/ci_post_clone.sh` runs the KliftKit tests, then the workflow "PR - run tests"
builds the app. Keep that workflow at one Build action for the scheme `Klift` and a simulator: no Test action (it has no source code) and no Archive, because
25 hours a month are free and TestFlight builds are made on your Mac. The rule on `main` knows the check by its name, `Klift | PR - run tests | Build - iOS`:
with another name for the workflow or its action, no PR can merge until you change the rule too. The scheme `Klift` is in Git for this, so don't commit
environment variables you set in it.

CI on GitHub does the same, and is not required. GitHub often has no free Mac and then drops the run after 15 minutes; `rerun.yml` starts it again,
up to 8 attempts. Don't wait for it.

The UI tests tap through the app against a Klift server on your Mac with `AUTH_MODE=dev`, never the live
one. `seed.py` replaces that server's log with test data; it only talks to localhost, and only in dev mode.
Without a server the tests are skipped. Xcode Cloud and CI do not run them:

    python3 KliftUITests/seed.py http://localhost:8000   # before every test: each one expects a new log
    TEST_RUNNER_KLIFT_LOCAL_USER=abc TEST_RUNNER_KLIFT_LOCAL_SERVER=http://localhost:8000 xcodebuild test -project Klift.xcodeproj \
      -scheme Klift -destination 'platform=iOS Simulator,name=iPhone 17' -testLanguage en -testRegion GB

Use another name instead of `abc` every time (three letters): someone new finds no half-written draft of the test before.
`testSpanishScreens` starts the app in Spanish and keeps a screenshot of each main screen: run `seed.py` first, and look at them.
`testFirstDay` needs a server that never had a log, and is skipped on any other.

`testImportAFileWithInstructions` chooses the two CSV files of `KliftUITests/` in the Files app, and is skipped when they aren't there. Drag them onto the
simulator and save them in On My iPhone first.
`KLIFT_ROUTES=fake` gives a debug build a fixed position in Retiro park (Madrid) and streets on a grid instead of Apple Maps; `testRoute` uses it.
`KLIFT_HOURS_LATER=5` makes a debug build think it is five hours later, for a session you forgot to finish.
`KLIFT_SESSION_LOOK=list` or `oneAtATime` chooses the view of a session in a debug build, and `ask` asks again; the tests use it.
`KLIFT_LOCAL_USER=ana` makes a debug build with a local server take Ana for the one who is signed in: another name finds none of her drafts.
Debug builds also use that server when `KLIFT_LOCAL_SERVER` is set in the scheme's environment, until you sign out.

## Layout

- `Klift/`: the app's screens. New files here join the build by themselves.
- `KliftKit/`: everything that needs no screen (sign-in, tokens, API calls), with its tests.
- `KliftWidgets/`: the widgets, and the Live Activity on the lock screen and in the Dynamic Island.
- `Shared/`: what the app and the widgets both use: the rest timer, the lifter and the look.
- `Scripts/`: TestFlight, the app icons, and checks of Apple's on-device model.
- `KliftUITests/`: the UI tests and their test data.
- `Config/`: build settings. `Klift.xcconfig` is shared; `Local.xcconfig` is yours.
