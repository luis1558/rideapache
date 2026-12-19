> Source: decompilation of RideApache.apk (cr.apachenav.app v3.1.7) with androguard, 2026-12-18.
> Decompiled Java kept in `reference/android-decompiled/`. Line refs `bs.txt:N` point to `reference/android-decompiled/bs.txt`.

# Ride Apache (cr.apachenav.app v3.1.7, versionCode 14) — iOS port map

Evidence is `BikeService.java` or `bs.txt` unless noted. `bs.txt:N` is a line in the filtered copy. I did not read all of MainActivity's layout code.

**Decompiler caveat:** the decompiler prints floats and doubles as raw integer bit patterns. I decoded these:
- floats: 1077936128=3.0, 1092616192=10.0, 1103626240=25.0, 1114636288=60.0, 1132593152=200.0, 1148846080=1000.0, 1080452710=3.6
- doubles: 4652007308841189376=1000, 4636737291354636288=100, 4621819117588971520=10, 4643985272004935680=300, 4639481672377565184=150, 4626322717216342016=20, 4629137466983448576=30, 4663319084467748864=6000

## 1. Screens (MainActivity; pages swapped by `show(name)`)

Pages are home, moto, avisos, ajustes, crash, sos, viaje and tecnico.

- **home** (`homePage` :1569):
  - Avatar and a "RIDE Apache" header.
  - An orange "setup" bar ("Arreglar ›") shown when permissions or access are missing.
  - A hero card showing the model name (tap to change), three stats (Rutas al tablero, Avisos, Máx km/h), and a route chip (tap opens `routeMenu` :3673: active route, close route, reset counters).
  - The bike image has a status chip on top and an SOS button at bottom-left. SOS needs a **3 s hold** with a countdown, a 60 ms buzz and a 1 s tick (`sosTouch` :2585). It calls `Sos.fire` and falls back to the SOS page if there are no contacts.
  - Tile row 1 opens Waze, Maps, OsmAnd or HERE via `openApp` (:3131), which launches the app or goes to the store.
  - Tile row 2 holds Viaje, Mi moto, Avisos and Ajustes.
  - The big **connection card** ("Conectar / Usando Bluetooth") has an animated `ConnCard` background. It runs `onConnectTap` (:3115): no saved MAC opens `moto`, connected asks to disconnect, otherwise `startBike` (:4296). A round FAB sits beside it.
- **moto** (:3073): "Buscar mi moto" runs a BLE scan. Results are listed, with bonded devices from `listBonded`. Choosing one saves prefs `mac` and `name`.
- **Model picker** (`pickModel` :3282): saves prefs `model`.
  - Entries: RTR 200 4V (status "0", Probada), Ronin ("2", Próximamente), RTR 160 2V ("1", Compatible), Jupiter ("2"), and others the decompiler dropped (:786).
  - `model==1` selects the 160 protocol and `model==6` selects Raider (`is160`/`isRaider`, :588/:597).
  - Status "2" models are blocked with a toast.
  - **Uncertain:** the full MODELS table was truncated by the decompiler. Re-check the resources or smali.
- **avisos** (:1153): toggles `calls` and `msgs` (default true), plus "Probar con una llamada falsa" (`testCall`). Only the contact name is shown, never the message body.
- **ajustes** (:959):
  - Model card.
  - Rider name (max 16 characters, saved as `rider`, default "RIDER").
  - Tiles: Bluetooth y ubicación, Flechas de Waze y Maps (notification access), Leer Waze en pantalla (accessibility), Ahorro de batería, Contactos de emergencia, Hora del tablero (12 h or 24 h, `h24`), Actualizaciones, Opiniones (feedback), Color de la app (8 accents, `accent`), Foto de la moto (custom image).
  - "Compartir Ride Apache".
  - Tapping the footer enables tech mode (`tech()`).
- **viaje** (`viajePage` :4545):
  - Live and historical trip stats and a "Viaje nuevo" button.
  - Previous trips list with share (`shareTrip`).
  - Tiles: Alerta de velocidad (cycles limits 0/80/90/100/110/120), Cambio de aceite (`editOil` :1400), Moto estacionada (`openParking` :3151, which opens a `geo:` intent), Compartir último viaje, Viajes automáticos (`auto`), Gasolina (`editFuel` :1351), Gasolineras cerca (`geo:0,0?q=gasolinera`).
  - Also best 0–60, record speed, and RPM/odometer from `BikeData`.
- **crash** (:1284, shown by the `crash` and `crashOk` intents): countdown screen with an "Estoy bien" cancel button, plus an enable switch.
- **sos** (:4180): three contacts picked from the contact picker (`pickContact`), a "call first contact" switch, a test SOS and the crash toggle.
- **tecnico** (:4364): test frames and a data recorder.
  - Test buttons: Flecha de prueba, Probar estado/hora/batería/mensaje, Prueba 310 (4 steps), Formato 310 (`tftVar` 0–3, A–D).
  - Other controls: Emparejar (bond), Compartir registro, Canal de pruebas (`betaKey`), Canal alterno 5503 (`ch5503`).
  - Data recorder: Grabar/Parar, Marca, Compartir.
  - A live log view of the last 150 lines.
- **Updater, usage and feedback:** `onResume` calls `Usage.add("aperturas")` and `Usage.maybeSend`. Feedback is sent via `sendFeedback`.
- **First-run flow:** `startBike` asks for permissions, starts the foreground service, then prompts once for a battery exemption (`askedBattery`).

## 2. BikeService (BLE core)

**Timers**
- `tick` (`$4`) runs every 400 ms (`BikeService$4`).
- `gpsWatch` (`$2`) runs every 60 s. It restarts GPS if the last fix is older than 45 s, re-ensures the OsmAnd link, runs `NavListener.fix`, and calls `Usage.maybeSend`.
- The Waze-enabled check runs every 30 s.

**Connect**
- `connectGatt(autoConnect=false, TRANSPORT_LE)` with a 15 s `connectTimeout` (:452).
- After connecting: `requestMtu(185)`, then `discoverServices` after 800 ms.
- On disconnect (`$3`): if it was ready, `Parking.save`, then `tripEnd` after 90 s. Retry after 3 s. Status codes 5, 8, 15, 133 and 137 increment `fails`.
- After 2 failures, `createBond()` is attempted once (`maybeBond` :807).
- A write error of 5, 8 or 15 is logged as "pide emparejar".

**Service discovery** (`$3.onServicesDiscovered`)
- Service `00005500-…` (Apache classic): the write characteristic is `…5502`, or `…5503` if prefs `ch5503` is set. Characteristic `5504` is read once.
- Otherwise TVSM service `5456534d-…` with write characteristic `00005352-…`, or the first characteristic with write properties (0x0C).
  - Raider (`model==6`): `tft=true`, `xorKey=0`, `keyFixed`.
  - Any other model: `tft=true`. `xorKey=235` if 160, else 234.
- Services starting with `00005351` are reported as unsupported.
- Subscribe to all notify/indicate characteristics by writing the 0x2902 descriptor in sequence (`subscribeNext` :1650). Then read `5504`, then set `ready`, then `handshake`.

**Write queue and pacing**
- `enqueue(bytes, withResponse, pauseAfterMs)` pushes to a deque.
- `pump` sends one write at a time. `busy` is cleared in `onCharacteristicWrite`, which then waits `pauseAfter` ms before the next one.
- Write type: with-response if the characteristic lacks write-no-response, or if the item asks for it and write is supported. Otherwise no-response.
- A 300 ms `writeTimeout` guards each write.
- If `writeCharacteristic` returns false, the item is re-pumped after 100 ms.
- The tick sends nothing while the queue holds 4 or more items.

**Apache classic (`!tft`) handshake** (:538)
1. `0100`, with response, pause 1000.
2. ASCII `VApache RTR$`, pause 50.
3. `statusFrame`, pause 100.
4. `5711`, pause 50.
5. `sendClock`.
6. `M<dash(rider,15)>$`, pause 100. `sendClock` and the `M…$` frame are then sent a second time.

**Apache classic frames**
- **Nav** (`navFrame` :854): `'N' | hi | lo | kmFlag | picto | (hasLine2 ? 2 : 1) | line1 ASCII | '$'`.
  - `val = round(dist*10)`, 16-bit big-endian.
  - Metres of 1000 or more convert to km. Km is capped at 6000.
  - If there is a line2, a second frame `'O'+line2+'$'` follows, with pause 100 after the first.
- **Alert** (:alert, `$4`): `<type char><TEXT>$`. Types: `'C'` call (67, default), `'I'`, `'S'`, `'M'` for messages. NavListener uses 73 (`'I'`).
  - Text is NFD-stripped, only 0x20–0x7E, `$` removed, at most 18 characters, uppercased.
  - Priority in the tick: test frames, then an active alert, then nav (`sendNav`), then idle.
- **Idle:** every tick sends `4c5b`, and sends `statusFrame` if more than 10 s have passed since the last one (`lastStatus`).
- **Clock** (`sendClock` :1310): `[0x48 'H', hour, minute, ampm]`, pause 100. 12 h mode: `hour%12 (0→12)`, `ampm` is 0 for AM and 1 for PM. 24 h mode: raw hour, `ampm=0`. Resent when the minute changes or after 60 s.
- **Status** (`statusFrame` :1601): 6 bytes `[0x58, 1, net, 0, 0, sig]`.
  - `net`: E=0, H=1, 4G/5G=2, H+=3, 3G=4 (from `getDataNetworkType`, `netByte` :882).
  - `sig` is `SignalStrength.getLevel()` clamped to 0–3. Fallback is net 2, sig 3.
  - `sigLevel` is set from it, and is -1 until the first read.
  - **iOS:** neither value is available, so send constants (net 2, sig 3).

**TFT (310/160/Raider) frames**
- `tick310` runs every 400 ms via `$4`. If `rx310At==0` it toggles `keepXor` (310) or `xorKey` 234↔235 (160, unless `keyFixed`) every 6 s until the dash replies.
- **Keepalive:** a 20-byte frame every 2 s (`lastKeep`, with response).
- **Nav:** every 1 s.
- `detectKey(rx)` runs on every notification with `rx[19]==0xFF`. It tries `xorKey`, then the other of 234/235, then 0, applying XOR to bytes 2..18 and checking `sumOk`. A match sets `keyFixed` and `xorKey`.

**Checksums and XOR** (all with `buf[19]=0xFF`)
- `sumOk`: `buf[18] == 255 - (Σ buf[0..17] mod 256)`.
- `xor310(buf)`: sets `buf[18] = 255 - (Σ buf[0..17] mod 256)`, then XORs bytes 2..18 with `xorKey` (234 if the key is 0).
- `xorK(buf)`: same checksum, but XOR only if `xorKey!=0`.
- `unxor`: XORs bytes 2..18 with the key and does not recompute the checksum.

**keep310 / keepRaider** (:606/:709)
- Layout: `[0]=0x5B [1]=0x4A`, `[2]=hex(sig*16+bat)` (the digits `sig` and `bat` concatenated, then `parseInt` base 16), `[3]` = 0 (310) / 0xFF (160) / 0xFF (Raider).
- `[4]=0`, `[5]=2` (310 and Raider) or 0 (160), `[6]` = hour12 (0→12), `[7]` = minute, `[8]` = second.
- `[9]`: 310 is 1 if PM, 160 is 1 if AM (the decompiled branch is murky), Raider is PM.
- `[10]` = 0 (Raider), `[11]` = 2 if the signal is known (160 and Raider), `[12]` = day, `[13]` = month, `[14]` = year%100, `[19]` = 0xFF.
- `sig` = `min(5, sigLevel+2)`, or 4 if unknown.
- `bat` = `clamp(1..5, (battery% + 19)/20)` for 310/160. Raider maps thresholds ≤10→0, ≤24→1, ≤49→2, ≤74→3, else 4.
- 310 is XORed with `xor310` when `keepXor`. 160 uses `xorK`. Raider is not XORed.

**TFT nav frames** (two frames: `N` then `O`)
- **send310** (:1261): `[0]=0x5A` if variant is 0 or 1, else `0x5B`.
  - `[1]=0x4E`, `[2..3]` = distance in metres (16-bit big-endian, 0–65535), `[4..5]` = param, `[6..8]` = remaining distance in metres (24-bit big-endian; falls back to the distance if ≤0).
  - `[9]` = picto, `[10]=1`, `[11]=1`, `[19]=0xFF`. XORed (`xor310`) if variant is 1 or 3.
  - Text frame: `[0]=0x5B [1]=0x4F`, then up to 16 characters of `clean310(text)`, `[19]=0xFF`. XORed only if the variant is 1 or 3.
  - The variant comes from prefs `tftVar` (default 3 in the service, 1 in the UI; **inconsistent**).
  - In normal operation, text is `line1 + " " + line2`, `picto` is remapped (22→0, 24→3, 99→7), and distance is in metres.
- **send160** (:1204): `[0..1]='Z','N'`, `[2..3]` = distance (min 1, max 65535, big-endian), `[6..8]` = remaining distance. `[9]` = `picto160()`, or 34 if the picto is 8 and the distance is ≤20. `[10]=1`, `[11]` = 1 unless that arrive case applies, `[14]` = 1 (far), 3 (<65 m with a turn picto) or 4, or 5 (straight picto 7, or distance >1000). `[19]=0xFF`, sent with `xorK`. Text frame `[0..1]='[','O'`, 16-character text, `xorK`.
- **sendRaider** (:1483): sends the `[O` text frame first (pause 400), then `ZN`: `[2..3]` = distance, `[6..8]` = remaining, `[9]` = `pictoRaider()`, `[10]=1`, `[11]=1`, `[19]=0xFF`. No XOR.
- **Picto maps:** `picto160` and `pictoRaider` are at :1010 and :1054. Input meanings: 0, 1, 2 = left, 3 = U-turn/straight area, 4/5 = right, 6 = U-turn, 7 = straight, 8 = destination, 22 = left turn, 24 = right turn, 66/68/70 = roundabout exits 3/2/1.

**sendNav logic** (:1341): this is the central policy for when to send what, so port it carefully.
- Junk text (`WazeReader.junk`) is blanked out.
- If the distance is ≤0, the picto is straight (7) and a remaining distance exists, the distance becomes the remaining distance.
- For Waze or Maps with GPS on and more than 4 s since `navAt`: subtract `(TripTracker.distM - navGps)` from the distances once more than 20 m has been travelled. This is "GPS mode".
- Every call increments a counter. It resets to 1 whenever the distance is ≤300 m (non-km). It wraps at 40.
- For counter values 30–34 with remaining and distance differing by more than 150 m, the frame shows remaining distance with "DIST. REST." and picto 8.
- For counter 35 and above with an ETA, the frame shows "LLEGA <eta>".
- Otherwise: send the normal `navFrame`, plus the `O` frame if there is a line2.
- A frame with no distance and a straight picto is not sent. A warning is logged at most once per 60 s.

**onNav / onNavEnd**
- `onNav` (:950) ignores a muted source (manually closed) for 60 s. It also ignores a second source while the first is under 15 s old, so only one route is active.
- Test route: 15 s (`test()`).
- `onNavEnd` clears the route when its source ends.
- The `$4` tick drops the nav if there is no data for 120 s. Exceptions: Maps and HERE are held for up to 1 h, Waze up to 45 min when GPS is on and more than 30 m remain (GPS mode).

**Meters:** `meters(d, km) = km ? d*1000 : d`.

**Foreground service** (`onStartCommand`): channel "bike", ongoing notification "Ride Apache activa", a 12 h wake lock, and it starts `TripTracker` and `Crash`. A `powerRx` receiver handles power-save and screen on/off events via `keepAlive`: GPS restart, NotificationListener rebind, wake lock.

**Other:** `Parking.save` runs on disconnect.

## 3. Navigation input

- **NavListener** (`NotificationListenerService`), `onNotificationPosted`:
  - `handleAlerts` first handles calls (category `call`, `fullScreenIntent` or text containing "entrante" or "incoming") and messages. App-to-tag map `appTag`: WA, MSN, TG, SMS, IG, SIG, TT, FB, using the title only. Messages are rate-limited to one per title per 15 s.
  - Navigation (`isNav`): `com.waze`, `com.google.android.apps.maps`, `net.osmand*`. Sources are "Waze", "Maps" and "OsmAnd". It reads title, text, bigText, subText and infoText from `extras`, and the ongoing flag (flags & 2) except for Waze.
  - `NavParser.parse(title, text, bigText, subText, infoText)` handles Spanish and English.
  - If parsing fails, it reads RemoteViews text (`remoteTexts`), which has no iOS equivalent.
  - HERE (`com.here.app.maps`): `handleHere` maps the notification's small-icon resource name (e.g. `notification_arrive`, `roundabout…exit3`, `sharp_left`) via `hereNav`, plus the distance from the text.
- **NavParser** (`parse` :… ):
  - Distance regex: `(\d+(?:[.,]\d+)?)\s*(km|m|mi|ft|pies)\b`. ft or pies × 0.3048 → m; mi × 1.609 → km.
  - Remaining distance is taken from the 4th and 5th fields.
  - ETA regex: `\b([01]?\d|2[0-3]):([0-5]\d)\s*(a.m.|p.m.)?`.
  - Direction keywords: izquierda/izq./left vs derecha/der./right. If both appear, the earlier one wins.
  - Rules in order:
    1. "recalcul|rerout|nueva ruta|buscando ruta" → picto 99, "RECALCULANDO".
    2. roundabout words → picto 66/68/70 or 6 by exit number (regex or ordinals), "ROTONDA" / "SALIDA n".
    3. "has llegado|you will arrive" with no turn word → picto 8, "DESTINO".
    4. U-turn → picto 6.
    5. sharp turn words → picto 1 or 4, "GIRO FUERTE".
    6. slight, keep or exit words → picto 2 or 5, "SALIDA" / "MANTENGASE".
    7. plain left or right → picto 22 or 24, "GIRE".
    8. straight words ("sigue", "continue", "recto"…) → picto 7, "SIGA RECTO".
    9. a distance only → picto 7 with the street name as line2.
  - `dash()` uppercases, strips accents, keeps `[A-Z0-9 .:\-/]`, and limits line1 to 13 characters and line2 to 16.
- **WazeReader** (AccessibilityService):
  - Reads the on-screen text of `com.waze` (depth ≤25, ≤60 texts, ≥700 ms between reads).
  - Picks the shortest text containing a distance as the turn distance, and `NavParser.parse`s it with all texts joined.
  - Remaining distance is any "km/mi" text that is bigger than the turn distance. ETA is any short `hh:mm` text.
  - `junk()` filters Waze header/ID strings.
  - `BikeService.checkWaze` warns every 30 s if the service is off, with a notification that links to Accessibility Settings.
- **OsmandLink**: binds to OsmAnd's AIDL service `net.osmand.aidl.OsmandAidlServiceV2` (`IOsmAndAidlInterface`), transaction 66, and gets callback code 5 (`CB_UPDATE_NAV`). `onDirection` reads `turnType`, `distanceTo`, `exitNumber`, `streetName`, `leftDistance` and `leftTime`. Turn types 1–14 map to pictos in `map()`. Distance converts to km when it is ≥1000 m. ETA is now + `leftTime`. No data for 90 s ends the route.

## 4. Other modules

Each module's SharedPreferences file and keys:

| Module | Prefs | Keys / behavior |
|---|---|---|
| App config | `cfg` | `mac`, `name`, `model`, `rider`, `h24`, `tftVar`, `ch5503`, `calls`, `msgs`, `accent`, `betaKey`, `updCheck`, `askedBattery`, `askedPhone` |
| stats | `stats` | counters `rutas`, `avisos`, `conex` |
| Sos | `sos` | `n0..n2` (name), `p0..p2` (phone), `call` (default true), `crash` (default true) |
| Parking | `parking` | `lat` and `lon` (double bits), `acc`, `at` |
| Trips | `trips` | `list` (JSON array, up to 50 trips), `cur` (snapshot), `auto` (default true), `limit`, `best060`, `record` |
| Fuel | `fuel` | `odo`, `left`, `price`, `tank`, `kml`, `prevFull` |
| Oil | `oil` | `last` (km), `every` (km, default 2500, minimum 100) |
| Usage | `uso` | `id`, `modelo`, `origen`, `sentDay`, counters |

- **Sos** (`Sos.java`):
  - Up to 3 contacts. `fire` sends a multipart SMS to each one: `SOS: <rider> necesita ayuda (enviado desde Ride Apache, en moto). Ubicacion: https://maps.google.com/?q=lat,lon (hace N min)`. If the SOS was triggered by a fall, the text is "posible caida en moto de <rider>. No cancelo la alerta en 30 s".
  - If the "call" switch is on, it then fires `ACTION_CALL` to the first contact, and shows the "SOS ENVIADO" alert on the dash for 8 s.
  - Location comes from `TripTracker.lastLoc(600000)`, else `getLastKnownLocation` over gps, network and fused.
- **Crash** (`Crash.java`, `$1`, `$2`):
  - Accelerometer at normal rate. Magnitude/9.81 ≥ 4.0 g (divisor decoded from float bits 1092416963) with the bike moving within the last 5 s (speed ≥25 km/h, from `BikeData` if fresh, else GPS) starts the watch.
  - The watch runs every 500 ms. If speed stays ≤3 km/h for 3 s it begins the countdown. A 15 s timeout means false alarm.
  - Countdown: 30 s, 1 s tick. The dash shows "CAIDA? SOS EN n S" (alert type `caida`), the phone vibrates (200 ms, or 400 ms under 10 s), and a full-screen "¿Estás bien?" notification with an "Estoy bien" action appears. At 0 it fires `Sos.fire(ctx, true)`.
  - Requires `crash` enabled and at least one contact.
- **TripTracker** (`TripTracker.java`):
  - GPS at 1 Hz. Rejects fixes with accuracy >25 m. Speed = `loc.speed*3.6`, discarded if >200.
  - `distM` accumulates only while `riding`, while the bike odometer is stale (>120 s), at speed 3–200 km/h, and with a jump under max(150 m, dt*70).
  - Max speed and moving time are tracked from GPS only when `BikeData` is not fresh. Otherwise the bike's own speed feeds `onBike`.
  - Auto trip start: speed >10 km/h for more than 4 s. Auto save: stopped (<3 km/h) for 10 min.
  - A snapshot is saved every 60 s as `cur`, and recovered on the next start (≥0.1 km).
  - Saved JSON per trip: `start`, `end`, `max`, `km` (rounded to 0.1), `moving`, `litros`, plus `rpm` and `vmax` if available.
  - Over-limit alert: speed > limit+2 for 3 s, at most once per 20 s: "VELOCIDAD n" on the dash plus a beep.
  - 0–60: starts when speed ≤3, and stops at ≥60. Kept if 2.5–30 s.
  - **Bike odometer:** `bikeOdo` adds Δ×100 m (odo unit = 0.1 km) when 0<Δ≤50.
- **BikeData** (`BikeData.java`) parses notifications from characteristic `5501` only:
  - `'A'` (65): speed = `b[1]`, rpm = `b[4]<<8|b[5]`.
  - `'Z'`: `z=b[1]`.
  - `'O'` (79): `odo3 = b[1..3]` 24-bit (×0.1 km), which also triggers `Oil.check` and `Fuel.check`.
  - `'P'` (80): `p=b[1]`.
  - "Fresh" means within 3 s. TVSM/TFT bikes do not supply this data.
- **Parking** (`Parking.java`): on disconnect, saves the last fix (≤2 min old) or the best last-known location. It then runs a one-shot GPS refine for 60 s and replaces the stored fix if it is more accurate by a margin or the original is old.
- **Fuel** (`Fuel.java`):
  - Defaults: tank 12 L (decoded from the decompiled float), 1094713344 as stored, km/L default from 1108082688. **Decode both before porting.**
  - `fill(liters, price, full)` stores the odometer and updates the remaining litres. If the previous fill was full and this one is full too, it computes km/L and blends it with the old value (about 0.4 old, 0.6 new, from the bit patterns). The result is kept only if it is strictly between 8 and 90 km/L (3–40 is the accepted tank size in `setTank`).
  - `rangeKm = leftL × kml`.
  - Alerts: remaining range ≤40 km → "GASOLINA ~n KM" (level 1). ≤15 km → level 2. Each level is shown once per fill, with a local notification.
- **Oil** (`Oil.java`): `left = last + every − odoKm`. When ≤100 km (alert at most every 2 h), the dash shows "ACEITE EN n KM", or "TOCA CAMBIO ACEITE" at ≤0. "Lo cambié hoy" sets `last` to the current odometer km.
- **Usage** (`Usage.java`): once per day, POSTs JSON `{id, version, modelo, android, origen, waze, maps, osmand, here, rutas, avisos, conex, aperturas}` to `https://rideapache.yagok18.workers.dev/uso`. Source is the install source.
- **DataRecorder** (`DataRecorder.java`): text file `filesDir/grabaciones/moto_yyyyMMdd_HHmmss.txt`, max 8 MB. Pipe-separated lines: `ms | HH:mm:ss.SSS | source | hex | text | gps_kmh | repeats`. Logs RX changes, TX (excluding `4c5b`), marks, notes and a 2 s GPS beat.
- **Updater** (`Updater.java`):
  - Checks `…/version.json` every 6 h (1 h with a beta key; beta via `…/beta/version.json` with header `x-beta`).
  - Fields: `code`, `name`, `notes`, `sha256`. If the code is higher it prompts, downloads `/RideApache.apk` (or `/beta/…`), verifies SHA-256, and installs via `PackageInstaller`. The app uses `ApkProvider` (FileProvider-like) for this.

## 5. Android APIs with no direct iOS equivalent

| Android | Why | iOS alternative |
|---|---|---|
| `NotificationListenerService` (Waze, Maps, OsmAnd, HERE turn text) | iOS apps cannot read other apps' notifications | No equivalent. Use Apple Maps via MapKit (`MKRoute`/`MKRoute.Step`) with your own turn-by-turn, or CarPlay. Or ask the user to navigate inside Ride Apache. Waze has a deep link scheme but no turn feed |
| `AccessibilityService` reading Waze | iOS offers no cross-app accessibility reading | None |
| Call and message alerts via notification text | Same restriction | `CXCallObserver` gives only call state, with no caller name. ANCS is for BLE accessories only, and the app is the central here, so it can't use it. Fall back to showing "Llamada" or nothing |
| `SmsManager` (silent SMS) | iOS blocks silent SMS | `MFMessageComposeViewController` (user must tap Send), or a backend SMS service (Twilio) with the user's consent |
| `ACTION_CALL` | no silent calling | `tel:` URL opens the dialer and needs a tap |
| `READ_PHONE_STATE` (network type, signal level) | no public API | Send constants (net 2, sig 3) in `statusFrame`/`keep310` |
| `REQUEST_INSTALL_PACKAGES` and `PackageInstaller` self-update | not allowed | Use TestFlight or the App Store. Keep `version.json` only as an informational check |
| Foreground service with partial wake lock | no such concept | Declare background modes `bluetooth-central` and `location` (continuous GPS). Keep the BLE session with state restoration (`CBCentralManager` `restoreIdentifier`). Timers are not guaranteed in background, so drive the 400 ms tick from `didUpdateLocation`, BLE callbacks, or a `Timer` while the app is in foreground |
| `ACTION_POWER_SAVE_MODE`, battery exemption | not applicable | Use `UIDevice.batteryLevel` for the TFT battery digit, and Low Power Mode notifications for a warning |
| `PowerManager.PARTIAL_WAKE_LOCK` | none | Not needed with the background modes above |
| `BluetoothDevice.createBond()` | iOS pairs automatically when the characteristic requires encryption | Remove `maybeBond`. Reading or writing a protected characteristic triggers the system pairing prompt |
| MAC address (`getRemoteDevice(mac)`) | CoreBluetooth exposes no MAC | Store the peripheral `identifier` (UUID) and use `retrievePeripherals(withIdentifiers:)`. Scan by service UUID `00005500-…` and `5456534d-…` |
| BLE connect with `requestMtu(185)` | MTU is negotiated automatically | Check `maximumWriteValueLength`. Frames here are ≤20 bytes |
| Reading BLE write type (`PROPERTY_WRITE` vs `NO_RESPONSE`) | similar | Pick `.withResponse` or `.withoutResponse` the same way, and queue with `peripheralIsReady(toSendWriteWithoutResponse:)` |
| `AIDL` binding to OsmAnd | none | OsmAnd has no iOS equivalent API. Drop it |
| Accelerometer (`TYPE_ACCELEROMETER`) | available | `CMMotionManager`. A 4 g threshold in m/s² maps to `userAcceleration` or `acceleration` in g |
| `LocationManager` GPS provider | available | `CLLocationManager` with `allowsBackgroundLocationUpdates`, `desiredAccuracy` best, `pausesLocationUpdatesAutomatically=false`. Speed is `CLLocation.speed` (m/s) |
| `Vibrator` | limited | `UIImpactFeedbackGenerator` (foreground only), or a local notification sound |
| `ToneGenerator` beep | available | `AudioServicesPlaySystemSound` |
| `TelephonyManager` | none | see above |
| Contact picker (`ACTION_PICK` phone) | available | `CNContactPickerViewController` |
| Custom home-screen / SharedPreferences | n/a | `UserDefaults` suites with the same names, and a JSON file for trips |
| Full-screen "¿Estás bien?" notification | restricted | `UNNotificationCategory` with an "Estoy bien" action and time-sensitive or critical alert entitlement (Apple approval needed for critical) |
| Share intents (`shareLog`, `shareTrip`) | available | `UIActivityViewController` |
| Pick bike photo | available | `PHPickerViewController` |
| Permission list | | `NSBluetoothAlwaysUsageDescription`, `NSLocationWhenInUse`/`Always`, `NSMotionUsageDescription`, `NSContactsUsageDescription`, notifications |

## Uncertainties

- The MODELS table and the exact `model` index for each bike are incomplete in the decompile (:786). Check the resources or smali.
- `tftVar` defaults differ: 3 in `BikeService.var310()` (:1964) and 1 in the UI.
- In `keep310`, byte 9 is hard to read for the 160 branch.
- Raider/310 TFT protocols are labelled "test mode" in the logs, so real-dash validation was likely not finished.
- The 4 g and other float thresholds were decoded from bit patterns, so verify them against the smali.
- I did not read the RemoteViews fallback in full, the `sosPage` and `viajePage` layout code, or `sendFeedback` internals.
