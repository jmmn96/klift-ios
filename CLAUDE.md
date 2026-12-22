# Klift for iPhone: context for Claude

The SwiftUI app for Klift. The API, the web app, AWS and all decision records (ADRs) live in the
`klift` repo, normally checked out next to this one at `../klift`. Read its ADR 0026 and 0029 first.

## Rules

- Every change gets a GitHub issue first, and the PR closes it. Lasting decisions get an ADR in `../klift/docs/decisions`.
- The repo rules of `klift` hold here too: no personal data, team ids or tokens in the repo; never loosen security.
- Tokens live only in the Keychain (`KliftKit/Sources/KliftKit/TokenStore.swift`). The API gets the access token only.
  Sign-out clears the phone, then revokes the refresh token (ADR 0017).
- Being offline or a server error never signs the user out. Only a refused refresh token does.
- Product rules come from `klift`: kg everywhere, records are real rep maxes, warm-up sets don't count.
- No third-party packages so far. Adding one needs a reason and an ADR.

## Screens

- The app does what the web app does, by the same rules (klift ADR 0029). When a rule changes there, change it here:
  `Records.swift` (`web/record.js`), `Plates.swift` (`plates.js`), `Muscles.swift` (`app/muscles.py`, `app.js`),
  `Plan.swift` (`routine.js`, `app.js`), `BodyMap.swift` (`body.js`).
- Five tabs, as in klift ADR 0028. System bars and buttons get Liquid Glass by themselves from iOS 26; iOS 18 is the oldest.
- `Log` is the whole `/bootstrap` answer. After a write, put the server's answer in it; a best that can go down is asked again.
- The app opens on the open session, if there is one. What is typed but not saved is a `KeptFile`, deleted at sign-out.

## Working here

- Logic goes in `KliftKit` with a test; `Klift/` holds screens and `AppModel`.
- Tests: `cd KliftKit && swift test`. Build: `xcodebuild -project Klift.xcodeproj -scheme Klift
  -destination 'generic/platform=iOS Simulator' build`.
- UI tests: README.md. Seed, then run them against a local server when a screen or the editor changes, and look at its screenshots.
- The rules of the lift editor (klift ADR 0021) are in `LiftDraft.swift`; keep them the same as `web/app.js`.
- A new lift is POSTed once. `API.save` reads the log before any second try, so a lost answer never makes a duplicate.
- The database pauses after 5 idle minutes, so `API.write` wakes it with a read first.
- `Klift.xcodeproj` uses synchronized folders: adding a file to `Klift/` needs no project change.
- In an `.xcconfig`, `//` starts a comment, so `KLIFT_API_HOST` is a host without `https://`.
- The app target runs on the main actor by default; `KliftKit` does not.
