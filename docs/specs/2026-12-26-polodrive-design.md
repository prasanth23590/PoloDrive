# PoloDrive: design

Personal iPhone app (SwiftUI, iOS 17+) that records how the owner drives a 2021 Volkswagen Polo Highline Plus 1.0 TSI in India.
Phone sensors only. No server, no account, no OBD dongle, not a CarPlay app. Nothing needs attention while driving.

The owner's full brief is the source of truth. This note records what was decided on top of it, and why.

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Starting from the CarPlay automation | "Always" location access. The Start Trip action starts GPS itself and waits for the first position before it returns | Apple: `authorizedAlways` may "start location services at any time". Apple promises to keep the app *running* only when updates start in the foreground, so this has to be proven in the car |
| Live Activity | Not used. Kept as the fallback if background starts turn out unreliable | It is Apple's documented way to start from the background (`LiveActivityIntent`), but it appears on the CarPlay screen by itself, and the brief says the car screen shows nothing |
| Shortcuts intents | Bare Start Trip and End Trip already in Phase 1 | The riskiest part gets tested on the first drive |
| Raw motion | All of it is kept (25 Hz, about 3.5 MB an hour) until Phase 3 is tuned. Then only around events, plus 1-second summaries | The replay tool cannot find events that the first thresholds missed if the data is gone |
| Unplugging | Recording goes on for 3 minutes, then the trip is cut back to the moment of unplugging | A short CarPlay drop leaves no gap |
| Manual Stop | Ends at once, no 3 minutes | The driver said so |
| After a kill | Significant-location monitoring runs during a trip, so iOS can relaunch the app and the same trip continues | Standard location updates do not relaunch an app that was ended |
| Source of truth | One folder per trip with its samples. SwiftData is the index and can be rebuilt from the folders | A damaged or changed database never costs a trip |
| Other cars | A choice of the Volkswagens and Skodas on sale in India with the 1.0 and 1.5 TSI engines. Each trip keeps its car | Asked for on 26 December 2026. Only names, tank and rated mileage differ; recording does not depend on the car |
| 3D model (Phase 5) | RealityKit | SceneKit is deprecated since iOS 26 |

Gaps say why they happened: motion samples run without GPS, so a hole in both means the app was not running (a bug to chase), and a hole in
GPS alone means no signal (a tunnel, a basement).

## Approaches for background start

1. **"Always" access, no Live Activity (chosen).** Nothing on the car screen. Must be proven in the car.
2. Live Activity from a `LiveActivityIntent`. Documented for background starts, but shown in CarPlay.
3. The action opens the app. Fails or asks when the phone is locked.

## Taken from the bike app (KTMConnect / EasyTurn)

- Core Location setup proven on rides with the phone locked: navigation accuracy, automotive activity, no automatic pauses, `CLBackgroundActivitySession`.
- Distance measured from an anchor that moves only when the vehicle does; top speed needs neighbouring fixes to agree.
- Look: Figtree, cards, picture first, map on top of the trip page. Own accent: a deep blue after the car, so the two apps are told apart.
- XcodeGen, Codemagic, unsigned `.ipa` for Sideloadly, Blender scripts (Phase 5).

## Parts

- `Sources/TripCore` (pure Swift, runs on Linux): samples and their file format, trip state machine, quality rules, summary, gaps, recovery, export.
- `App/`: sensors, storage index, intents, screens. As thin as possible, because it can only be compiled on a Mac and proven on the phone.

## Phase 2: drives that nothing announced

- iOS wakes the app after some hundred metres (significant change) or when the phone leaves the last parking place (region of 150 m). GPS then runs for up
  to 90 seconds. A trip starts only if GPS sees the car drive (`DriveWatch`), so no parked phone can start one. Marked as detected.
- This also covers standing for 10 minutes with CarPlay connected: the trip ends, and driving on starts a new one.
- After Stop by hand nothing starts by itself for 30 minutes. A CarPlay automation still does.
- Sound going to `.carAudio` starts a trip if the app is running. Sound leaving the car ends the trip
  after 3 minutes unless the car drives on, because calls and headphones move sound too. (First drives: the End Trip automation never ran.)
- "I wasn't driving" keeps the trip but does not count it.

## Phases

1 Recording · 2 Automatic trips · 3 Driving events · 4 Score and trends · 5 Car render, fuel log, polish. Stop after each for a drive.
