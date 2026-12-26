# PoloDrive

A personal iPhone app that records how I drive my 2021 Volkswagen Polo, with the phone's GPS and motion sensors only. Nothing leaves the phone.
Not a CarPlay app: CarPlay connecting and disconnecting only starts and ends a trip, through two Shortcuts automations.

Decisions and why: [docs/specs](docs/specs/2026-12-26-polodrive-design.md).

## Status

Phase 1, recording: built and tested (64 tests, and a simulated drive with the app killed in the middle). Waiting for the first drives.

Car picture for Phase 5: in work, see `tools/car`.

Phase 2, automatic trips: built. To be proven by five drives in a row without touching the phone.

## Install

The newest green **Build** run under Actions on GitHub has `PoloDrive-unsigned.ipa`. (`codemagic.yaml` can make it too, if billing is on there.) Install it with Sideloadly, exactly as for the bike app: same Apple ID every time,
**Use automatic bundle ID** left as it was the first time. Or on a Mac:

```bash
brew install xcodegen
xcodegen
open PoloDrive.xcodeproj
```

Choose your team under Signing & Capabilities and run. If Xcode asks for another bundle identifier, change it in `project.yml` once and never again: a
different one installs a second, empty app.

With a free Apple ID the app stops opening after 7 days. Install it over the old one and the trips stay. Deleting the app deletes the trips.

## Drive test for Phase 1

Before: Home > allow location, then "Always". Settings > Set Up CarPlay Automations.

1. Lock the phone and plug it in. Drive about 30 minutes with Google Maps running. Include a tunnel, flyover or basement if there is one.
2. Unplug. After a little more than 3 minutes, open the app.
3. The trip page lists every gap. **No GPS signal** is normal where there is none. **App was not running** is a bug: send the log from Settings > Debug.
4. Compare the distance with the car's trip meter.
5. In the middle of another drive, with someone else driving, swipe the app away and open it again. It must be the same trip.

Only the car can prove: recording with the phone locked, the start from the automation, motion data, battery use. With wired CarPlay the phone charges, so
battery use shows only on a drive without the cable, started by hand.

## The car picture

`tools/car` builds my Polo as a smooth shape and renders it with Blender. The shape was fitted to photos: the outlines must agree, with the official length, width,
height and wheelbase held fixed. The photos themselves are not in this repository, because they belong to others.

```bash
python3 tools/car/parts.py build/polo.npz 5
blender --background --factory-startup --python tools/car/polo.py -- build/polo.npz build/hero.png hero 128
```

## Work on it

```bash
swift test
```

`Sources/TripCore` holds everything that can be tested without a phone and also runs on Linux. `App/` compiles only on a Mac. The job
**Screens and a simulated drive** takes pictures and records a simulated drive with a kill in the middle.
