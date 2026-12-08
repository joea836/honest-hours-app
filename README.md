# Honest Hours: hours and pay calculator for iPhone

A private iPhone app for hourly and shift workers: clock in and out, breaks, overnight shifts,
overtime, pay period totals and a timesheet that adds up.

## What is here

- `HonestHours.xcodeproj` – the Xcode project. Open it in Xcode 16 or later; nothing else to install.
- `HonestHours/` – the app's screens (SwiftUI). Every file in this folder is part of the app.
- `HonestHoursUITests/` – tests that drive the real app on an iPhone simulator and take screenshots.
- `PayEngine/` – a Swift package with three parts:
  - `PayEngine`: the hours-and-pay maths. Pure Swift, no screens, no storage.
  - `ScreenModels`: what each screen shows (text and numbers), worked out without SwiftUI so it can be tested anywhere.
  - `HoursStore`: the saved-data models (SwiftData), clocking in and out, saving, copying and deleting shifts, adding and archiving jobs, and the bridge to the maths. Apple platforms only.

## Running the tests

On a Mac: `cd PayEngine && swift test`, then run the `HonestHours` scheme's tests in Xcode for the app itself.

On Linux (maths and screen logic only): `docker run --rm -v "$PWD/PayEngine":/pkg -w /pkg swift:6.1-noble swift test`

The tests include 29 numbered cases (T1–T29) covering breaks, overnight shifts, overtime, clock changes and rounding.

## Cloud builds

- `Tests` workflow: the plain-Swift tests on Linux, on every push.
- `App` workflow: builds the app on a Mac, runs the saved-data tests and the on-device tests, and
  force-pushes the screenshots to the `ci-screenshots` branch. It only runs when app code changes,
  because Mac minutes are limited.

## Fonts

The design uses Barlow and Barlow Condensed, from Google Fonts, under the SIL Open Font Licence.
The font files and the licence (`OFL.txt`, which must ship with them) are in `HonestHours/Fonts/`.
The app registers them at launch; if they are ever missing it falls back to Apple's condensed font.
