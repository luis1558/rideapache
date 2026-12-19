# Ride Apache iOS port

Port the Android app Ride Apache (`RideApache.apk`, cr.apachenav.app v3.1.7) to iPhone with the same behavior.
Status: **paused by the user** — T1–T6 implemented and compile-verified; resume when the user says so. Next: T7 device test, then the pending gaps below.
User's bike: **Apache RTR 160 4V** → choose model "RTR 160" (`model = 1`, TFT 160 protocol over TVSM, XOR key 235 with 234 fallback; Android log: "Tablero nuevo de la RTR 160 4V detectado (TVSM)"). If its dash exposes service 00005500 instead, the classic protocol is used automatically.
Analysis of the Android app: `docs/android-analysis.md`. Decompiled source: `reference/android-decompiled/`.

## Specs

- S1: "debe ser igual a esa, solo es adaptarla" — the iOS app reproduces the Android app's features and screens (home, moto, avisos, ajustes, viaje, crash, sos, tecnico).
- S2: Language Swift + SwiftUI ("usemos swift para programar").
- S3: Build on Linux with **xtool** (SwiftPM, iOS SDK extracted from Xcode.xip). Fallback: GitHub Actions macOS runner producing an unsigned IPA.
- S4: Install and auto-renew with **SideStore** over WiFi ("usemos SideStore para renovar por wifi automaticamente"). Free Apple ID: 7-day certs, 3 active apps, no paid entitlements.
- S5: Navigation turn data to the dashboard, at zero cost ("no tengo dinero para pagar 25 usd"). iOS cannot read Waze/Maps notifications or screen (Android uses NotificationListenerService + AccessibilityService). Chosen solution: **Apple MapKit** — free, no API key, no billing. `MKLocalSearch` (+ `MKLocalSearchCompleter`) for destination search, `MKDirections` for the route (`MKRoute.steps`: Spanish instruction text, distance, polyline; `expectedTravelTime` for ETA). Own guidance engine: snap location to route, current step + distance to next maneuver, remaining distance/time, off-route detection and reroute, maneuver picto derived from instruction text and polyline turn angle, roundabout exit number parsed from text. Keep behind a `NavProvider` protocol (Google Navigation SDK or Ferrostar can be added later).
- S6: BLE protocol ported 1:1 to CoreBluetooth (Apache classic 5500/5502/5503 and TVSM 5456534d…/5352; 310, 160, Raider variants; XOR keys 234/235, checksum, key detection, write queue with pacing, reconnect). Details in `docs/android-analysis.md` §2.
- S7: iOS replacements: background modes `bluetooth-central` + `location`; peripheral identifier instead of MAC; no explicit bond (system pairing); SOS via `MFMessageComposeViewController` + `tel:` (user confirms); crash alert via time-sensitive notification; status frame net/signal sent as constants (net 2, sig 3); `UIDevice.batteryLevel` for battery digit; self-updater dropped (SideStore); calls alert via CallKit `CXCallObserver` (state only, no name); message alerts not possible.

## Tasks

| ID | Specs | Task | Route | Commit |
|---|---|---|---|---|
| T1 | S2-S4 | Project base: SwiftPM + xtool + SwiftUI hello screen, GitHub Actions workflow building unsigned IPA, small MapKit spike (MKDirections route printed as steps) to validate MapKit links with xtool. | inline | done (see git log) |
| T2 | S6 | BLE core: frame builders (navFrame, clock, status, alert, keep310/keepRaider, send310/160/Raider), xor310/xorK/sumOk/detectKey, picto maps, write queue, connect/reconnect. Unit tests asserting exact bytes from the Android logic. | inline/worker | — |
| T3 | S5, S6 | MapKit guidance engine (route progress, reroute, maneuver/roundabout parsing) → Nav (picto, dist, line1/line2, remaining, ETA) and port of `sendNav` policy (GPS mode, DIST. REST., LLEGA hh:mm, timeouts). In-app destination search (MKLocalSearch). Unit tests for instruction parsing and progress math. | inline/worker | — |
| T4 | S1, S7 | GPS/TripTracker (background CoreLocation), trips persistence, speed alert, 0–60, auto start/save. | — | — |
| T5 | S1 | SwiftUI screens + settings (UserDefaults keys as in Android prefs). | — | — |
| T6 | S1, S7 | SOS, crash detection (CoreMotion 4 g), fuel, oil, parking, data recorder, técnico page. | — | — |
| T7 | S3, S4 | Device validation on iPhone via SideStore: background with screen off, real dashboard test per model. | — | — |

## Layout (decided at T2)

- `Core/` — separate SwiftPM package `RideApacheCore`, Foundation only (no Apple frameworks), tested on Linux with `swift test --scratch-path <dir>`. Subfolders per area: `BLE/`, `Nav/`, `Trip/`, `Safety/` (tests mirror under `Core/Tests/RideApacheCoreTests/<Area>/`).
- `RideApache/` — the xtool app package; depends on `../Core`. Holds CoreBluetooth/CoreLocation/MapKit/SwiftUI glue (compile-checked by `xtool dev build`, not unit-tested).
- Source of truth for behavior: `docs/android-analysis.md` and `reference/android-decompiled/` (gitignored, local only).

## Open risks / to verify

- MapKit linking with xtool on Linux (expected fine: part of the iOS SDK).
- MapKit quality in Costa Rica: fewer POIs than Google; no live traffic rerouting like Waze. Instruction wording must be parsed robustly (Spanish locale).
- Background guidance + BLE with screen off on real iPhone.
- MODELS table incomplete in decompile; `tftVar` default inconsistent (3 vs 1); keep310 byte 9 for 160; 310/Raider marked "test mode" in Android.
- Fuel defaults stored as float bit patterns — decode before porting.

## Log

- L1 (user, original request): "quiero hacer es app que es pra moto apache, tvs y otrsa de la misma marca pero en iphone … si hago una aplicacion web con pwa tendria acceso a gps, bluetooth, contactos y demas ? o si o si necesito una app nativa?"
- L2 (user): "usemos SideStore para renovar por wifi automatiamente y usemos swift para programar. que alternativas para linux tenemos para compilar?"
- L3 (user): "para que sepas que funciones tendra aqui en el proyecto esta la version para android, debe ser igual a esa, solo es adaptarla en linux. primero analizala para que sepas como funciona, alli esta el apk"
- L4 (user, on navigation): "toca navegacion propia pero si es garantizado? si saldran todos los lugares asi como waze y map? tenia entendido que eso si se puede busca la forma de lograr eso que maps o waze logre"
- L5 (user): "investiga de nuevo, soluciona eso de raiz" → research result: Google Navigation SDK turn-by-turn data feed (S5). Discarded: reading Waze on iOS (impossible), Waze SDK (Android-only partners), ANCS bridge (nav apps don't post turn text on iOS).
- L6 (user): "guarda todo el plan para empezar cuando yo te diga" → plan saved; no implementation until the user says to start.
- L7 (user): "antes la idea es encontrar una alternativa gratis a lo de navegacion no tengo dinero para pagar 25 usd" → options: MapKit, Ferrostar+OSM, Mapbox (needs card). User chose **MapKit**. S5, T1, T3 and risks rewritten.
- L8 (user): "ya hice el repo en git"; xtool login failed (anisette server 502) so SDK installed with `xtool sdk install Xcode_27.3.xip`; unsigned IPA is signed by SideStore. User: "arranca T1 ... encargate tu de escoger la mejor decision".
- T1 evidence: `scripts/build-ipa.sh` builds `dist/RideApache.ipa` (arm64 Mach-O, MapKit linked) on Linux. Needs env `unset XDG_*`, `APPIMAGE_EXTRACT_AND_RUN=1` only in sandboxed shells. `zip` missing → bsdtar fallback. GitHub Actions workflow is unvalidated. MapKit route spike compiled but not run on a device.
- Core progress: T2 pure part (frames, crypto, write queue, dash session) bf1f69c; T3 NavParser + sendNav policy 4d27b43, guidance engine 21669ab; T4 TripTracker + parking 2362aae. 65 tests pass on Linux. Pending for T2-T4: CoreBluetooth/CoreLocation/MapKit glue in RideApache/ (compile-only).
- Incident: session killed by Linux OOM during a swift compile; recovered, nothing lost. Tests now run with `ulimit -v 6000000; swift test -j 1 --scratch-path .build`.
- Decompiler reconstructions to validate on a real dash: keep310 byte 9 for 160 (AM=1 assumed); NavParser keyword lists for slight/straight/arrive; Parking refine condition (accuracy <= first+5 m or first older than 2 min).
- T6 core (worker): SOS, crash, fuel, oil, settings keys, recorder formatter; 104 tests pass. Java corrections to the analysis doc: crash divisor 9.81; km/L blend kept only in (8, 90); tank accepted in (3, 40). `Core/.build` had been committed by mistake in 0c6e7a0; untracked (already in .gitignore).
- Platform glue (worker): Services/ BikeBLE, LocationService, NavService, SafetyService, FileTripStore, AppModel; Info.plist with background modes + usage strings. Compile-verified with xtool; untested on device. UUIDs verified vs Android: classic 00005500/5502/5503/5504-d102-11e1-9b23-000240198212, TVSM 5456534d-5647-5341-5342-454e544f5251 + write 00005352-0000-1000-8000-00805f9b34fb. Not ported: dash test modes, Parking.save on disconnect, OsmAnd/Waze. Time-sensitive notification likely downgraded on a free Apple ID. T5 must build the bike picker (`discovered`/`pair`) and present `MessageComposeView` for `safety.pendingSos`.
- T5 (worker): SwiftUI screens (home, navegar, moto, model picker, avisos, ajustes, viaje, sos, crash, tecnico). Compile-verified; dist/RideApache.ipa built (debug, unsigned). Gaps: no route preview before Iniciar, scan = forget+connect, no CallKit/data recorder/parking-save services, Ronin/Jupiter model ids assumed (both blocked status 2), BikeData max counters not resettable. Next: T7 device test via SideStore.
- L9 (user): "guarda todo para cuando te diga seguir avanzando con lo que falta, mi moto es una apache 160 4v" → paused. Evidence: BikeService$3 logs model==1 TVSM as RTR 160 4V; the picker label "RTR 160 2V (tablero conectado)" is misleading — rename it in ModelPickerView to "RTR 160 4V" when resuming.

## Resume checklist (pending)

1. T7: install dist/RideApache.ipa with SideStore; test permissions, Navegar (Spanish steps), scan/connect the 160 4V, clock/rider on dash, arrows during a route, background with screen off. Ask for Técnico log captures.
2. Rename the model picker entry to "RTR 160 4V" (model 1).
3. Service gaps: route preview before Iniciar (NavService), scan-only without forget (BikeBLE), parking save on disconnect, data recorder service, resettable BikeData max counters, CallKit call-state alert.
4. Validate decompiler reconstructions on the real dash: keep310 byte 9 for 160 (AM=1), NavParser keyword lists, parking refine rule.
5. Push the local commits after 23d0013 (user runs `git push`).
