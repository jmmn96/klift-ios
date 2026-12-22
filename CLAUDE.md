# Klift for iPhone: context for Claude

The SwiftUI app for Klift. The API, the web app, AWS and all decision records (ADRs) live in the
`klift` repo, normally checked out next to this one at `../klift`. Read its ADR 0026 first.

## Rules

- Every change gets a GitHub issue first, and the PR closes it. Lasting decisions get an ADR in `../klift/docs/decisions`.
- The repo rules of `klift` hold here too: no personal data, team ids or tokens in the repo; never loosen security.
- Tokens live only in the Keychain (`KliftKit/Sources/KliftKit/TokenStore.swift`). The API gets the access token only.
  Sign-out clears the phone, then revokes the refresh token (ADR 0017).
- Being offline or a server error never signs the user out. Only a refused refresh token does.
- Product rules come from `klift`: kg everywhere, records are real rep maxes, warm-up sets don't count.
- No third-party packages so far. Adding one needs a reason and an ADR.

## Working here

- Logic goes in `KliftKit` with a test; `Klift/` holds screens and `AppModel`.
- Tests: `cd KliftKit && swift test`. Build: `xcodebuild -project Klift.xcodeproj -scheme Klift
  -destination 'generic/platform=iOS Simulator' build`.
- UI test: README.md. Run it against a local server when a screen or the editor changes, and look at its screenshots.
- The rules of the lift editor (klift ADR 0021) are in `LiftDraft.swift`; keep them the same as `web/app.js`.
- A new lift is POSTed once. `API.save` reads the log before any second try, so a lost answer never makes a duplicate.
- The database pauses after 5 idle minutes, so `API.write` wakes it with a read first.
- `Klift.xcodeproj` uses synchronized folders: adding a file to `Klift/` needs no project change.
- In an `.xcconfig`, `//` starts a comment, so `KLIFT_API_HOST` is a host without `https://`.
- The app target runs on the main actor by default; `KliftKit` does not.
