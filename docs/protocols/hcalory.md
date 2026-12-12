# Hcalory

A reference for Hcalory's own Bluetooth module (service `0xBD39`), written
from captures of one heater: the project owner's 24 V unit. See `README.md`
in this folder for what "hardware", "capture", "source" and "lead" mean.
Every fact below says how it was checked and when.

## Where the facts come from

| Tag | What it is |
| --- | --- |
| **direct** | Captures taken from a computer talking to the heater, 2026-12-08, 16:21 to 16:57. A scan, then two connections with nothing written, one with only the PIN, one with the PIN and a clock message every 5 s. |
| **snoop** | The phone's Bluetooth snoop log while the maker's app was connected and used: one connection from 2026-12-08 18:40 to 2026-12-09 10:31. 51,442 frames, 32,271 of them status frames. Every frame passes the checksum rule below. |
| **app log** | The maker's app's own log, 2026-12-08 18:13 to 20:27. It prints each frame it receives and how it decodes it, so it gives the app's name and value for each field. |
| **fault snoop** | The phone's Bluetooth snoop log while Le'Fuego, which uses the driver in this library, was connected: 2026-12-10 16:08 to 17:14 with the heater running, then 2026-12-11 07:38 to 17:28, in which the heater was in four faults and was started three times. The first of those faults its controller showed as E08. 23,968 status frames from 12-10 16:16 on, 20,807 of them in a fault. Every status frame passes the checksum rule below. |
| **[1]** | [Spettacolo83/homeassistant-diesel-heater](https://github.com/Spettacolo83/homeassistant-diesel-heater) (MIT), commit `abd04f7e`, `diesel_heater_ble/src/diesel_heater_ble/protocol.py` and `const.py`. |
| **[2]** | [JC-Conner/hcalory-ble](https://github.com/JC-Conner/hcalory-ble) (MIT), commit `7e045400`, `README.md` and `custom_components/hcalory_ble/hcalory_client/heater.py`. Same protocol; it calls the model HBH1S / HBH-3. |
| **manual** | Hcalory's product manual for the M98 heater, 2022, section 7, "Description of LCD E code display". Another model than this heater; used for what the fault codes mean. The link is in `README.md` in this folder. |

The raw logs are not in this repository. The example frames quoted here
are real, and are kept with their decoded values in
`test/vectors/hcalory/`. Times are the phone's or the computer's local
time. Hex is shown with `|` between the header, the data point header, the
content and the checksum.

## Connecting

### Advertisement

Capture, direct, 2026-12-08 (348 advertisements).

- Service `0xBD39`, connectable, about 46 ms between advertisements.
- Local name `Heater` followed by four digits, present in 331 of 348.
- Manufacturer data: company `0x0110`, 14 bytes, starting
  `02 02 00 03 06 bd bd 02`. The last six bytes are the module's address,
  low byte first (snoop, 2026-12-08: they match the address in the
  connection event). [1] classes a payload starting `02 02` as its
  `MVP2_2` variant.

### GATT

Capture, direct and snoop, 2026-12-08. Both saw the same layout.

- One visible service, `0xBD39`. The heater offers an MTU of 247.
- `0xBDF7`: write, write without response.
- `0xBDF8`: notify, read, write, write without response. Reading it
  returns 20 zero bytes.
- Commands are accepted on either characteristic. The direct captures
  wrote to `0xBDF7`. The maker's app wrote every one of its 19,130 frames
  to `0xBDF8`, the characteristic it also takes notifications from, as a
  write without response.
- Replies and status always arrive as notifications on `0xBDF8`.

### Authenticating

Capture, direct and snoop, 2026-12-08.

- Nothing is sent by the heater before the PIN. An unauthenticated link
  was dropped by the heater after about 3.5 s (direct, seen twice).
- The PIN is one frame, data point `0C`: `01` then the four digits. This
  heater takes `0000`. Only `0000` has been sent here; [1] sends one byte
  per digit. Whether every heater of this family arrives with `0000` has
  not been checked and no source says: [1] builds its PIN frame with 1234
  unless told otherwise.

  ```
  00 02 00 01 00 01 00 0a | 0c 00 00 05 | 01 00 00 00 00 | 12
  ```

- The reply came 125 to 150 ms later: the same content with `01` added.
  [1] reads that last byte as 1 = accepted.

  ```
  00 03 00 01 00 01 00 0b | 0c 00 00 06 | 01 00 00 00 00 01 | 14
  ```

- Status frames start by themselves 0.3 to 0.5 s after the reply.

### Holding the link

- With the PIN and nothing else written, the heater dropped the link
  about 6 s after the PIN (direct, 2026-12-08, seen once). Six status
  frames arrived first.
- With a clock message (data point `0A`) every 5 s, the link was held for
  126.7 s until the capture ended (direct, 2026-12-08).
- The maker's app sends the clock message every 3 s (19,002 of them,
  3.04 s apart at the median) and held one connection for 15 h 51 min
  (snoop, 2026-12-08 to 12-09).

### What the maker's app sends on connecting

Capture, snoop, 2026-12-08 18:40:11 to 18:40:18. Times are seconds after
it enabled notifications.

| At | Sent | Came back |
| --- | --- | --- |
| 0.0 | enable notifications on `0xBDF8` | |
| 1.4 | PIN (`0C`) | reply 0.13 s later, then pushed status |
| 2.3 | unit query (`0B`) | reply |
| 2.6 | button `00` | a status frame of kind 3 |
| 2.9, 3.2 | unit query again, twice | reply each time |
| 4.2 | button `00` again | a status frame of kind 3 |
| 4.5 | first clock message (`0A`), then one every 3 s | nothing |
| 5.4, 5.7 | timer list read (`05`), twice | the list each time |

## Frame layout

Capture, snoop: all 51,442 frames fit this. Field names in the second
column are the ones the maker's app prints in its log (app log,
2026-12-08).

| Byte | App's name | Meaning |
| --- | --- | --- |
| 0 | `versionHexStr` | Always `00`. |
| 1 | `cmdTypeHexStr` | Kind: `01` pushed status, `02` command, `03` reply. |
| 2 | `messgID` | Always `00`. |
| 3 | `totalFrame` | Always `01`. |
| 4 | `frameSeq` | Always `00`. |
| 5 | `encryHexStr` | `01` on every frame except the timer commands the app sends, which have `00`. The content is readable either way. |
| 6-7 | `payloadLength` | Number of bytes after the header, big-endian. |
| 8 | `dpIDHexStr` | Data point id: which command or report this is. |
| 9 | `dpTypeHexStr` | Always `00`. |
| 10-11 | `dpLength` | Number of content bytes, big-endian. |
| 12.. | `dpContentHexStr` | Content. |
| last | `dpChecksum` | Low byte of the sum of bytes 8 up to the byte before it. |

Example, set the target to 27 °C (snoop, 2026-12-08 18:51:21):

```
00 02 00 01 00 01 00 07 | 06 00 00 02 | 1b 00 | 23
```

`00 07` is seven bytes after the header; `06` is the data point; `00 02`
is two content bytes; `06 + 02 + 1b = 23`.

Two things a reader has to handle:

- **One notification can carry two frames.** Three notifications in the
  night did, for example a 43-byte status frame followed at once by an
  18-byte timer reply (snoop, 2026-12-08 18:40:17). Split on the length in
  bytes 6-7.
- **A reply to a command can be a status frame.** It is then the usual
  43-byte status frame with kind `03` instead of `01`.

## Status frame (data point `03`)

43 bytes. Pushed without being asked, and also sent as the reply to
button `00` and to a set-temperature command.

Example: heating in temperature mode, target 25 °C (snoop, 2026-12-08
18:48:13).

```
00 01 00 01 00 01 00 23 | 03 00 00 1e |
ff ff 01 f4 00 00 00 00 85 01 19 01 00 fa 00 01 7c 00 00 be
00 25 e4 00 01 00 00 00 00 00 | f3
```

| Byte | Field | In the example | App's name | How it was checked |
| --- | --- | --- | --- | --- |
| 12-13 | CO reading, ppm | `ff ff` | `currentCoPpm` | App log. `ff ff` in every frame; [1] treats that value as no reading. |
| 14-15 | CO shut-down limit, ppm | `01 f4` = 500 | `shutdownCoPpm` | App log. Never changed. |
| 16 | A "highland gear" | `00` | `highlandGear` | App log for the name. `00` in every frame; meaning unknown. |
| 17-19 | Unknown | `00 00 00` | | `00` in every frame. |
| 20 | State bits; `ff` in a fault | `85` | `deviceStateHex` | See "State byte" and "A fault". |
| 21 | Mode; the fault code in a fault | `01` | `deviceState` | See "Mode and byte 22" and "A fault". |
| 22 | Target or level; `00` in a fault | `19` = 25 | `tempOrGear` | See "Mode and byte 22" and "A fault". |
| 23 | Auto start-stop | `01` = on | `isAutomaticStartStop` | App log: `01` true, `02` false. Snoop: button `05` flipped it. |
| 24-25 | Supply voltage ×10 | `00 fa` = 25.0 V | `voltage` | App log. Seen: 24.0, 25.0, 26.0. The owner's system is 24 V. |
| 26 | Sign of body temperature | `00` | | `00` in every frame. [1] reads `01` as negative. |
| 27-28 | Body temperature ×10 | `01 7c` = 38.0 | `shellTemp` | App log. 22.0 to 240.0 °C seen, and 10.0 with the heater cold in the fault of 2026-12-11. In the unit of byte 37. |
| 29 | Sign of cabin temperature | `00` | | `00` in every frame. [1] reads `01` as negative. |
| 30-31 | Cabin temperature ×10 | `00 be` = 19.0 | `ambientTemp` | App log. 18.0 to 38.0 °C seen, and up to 43.0 on 2026-12-11. In the unit of byte 37. |
| 32 | Sign of altitude | `00` | | `00` in every frame. Taken to be a sign byte by its place. |
| 33-34 | Altitude ×10 | `25 e4` = 970.0 m | `altitude` | App log. 940.0 to 970.0 m through the night; 3149.6 or 3182.4 in feet. 1010.0 to 1100.0 m on 2026-12-10 and 12-11. In the unit of byte 38. |
| 35 | A "scene id" | `00` | `sceneId` | App log for the name. `00` in every frame. |
| 36 | Plateau mode | `01` = on | `isHighlandMode` | App log: `01` true, `00` false. Snoop: button `09` flipped it. |
| 37 | Temperature unit | `00` = °C | `temperatureUnit` | App log: `00` Celsius, `01` Fahrenheit. Hardware, 2026-12-08: the owner confirmed the controller was in Fahrenheit when it read `01`. |
| 38 | Height unit | `00` = m | `heightUnit` | App log: `00` metre, `01` foot. |
| 39 | Sign of altitude offset | `00` | | `01` = negative, see below. |
| 40-41 | Altitude offset | `00 00` | `altitudeOffsetHeight` | Whole units, not tenths: the app log reads `00 01 2c` as 300.0 with the unit in feet and `01 03 84` as −900.0 in metres. |
| 42 | Checksum | `f3` | | |

Every temperature seen ended in a whole degree (last digit 0), and so did
every voltage, so the ×10 scale rests on the app log's own decoding.

The app's log also prints `errorCode`, `cleanOutModeIsRunning` and
`isTurnOnCoWarning`. The last two never changed, so which bytes they come
from is not known. `errorCode` was empty in every frame of that log, in
which no fault happened; the maker's app was not connected during the
faults of 2026-12-11, so what it prints for one has not been seen. See "A
fault" for where the code was on the wire.

### State byte (20)

Bits, from the app log's decoding of each value (2026-12-08): bit 0 fan
(`fanIsRunning`), bit 1 glow plug (`ignitionPlugIsRunning`), bit 2 fuel
pump (`oilPumpIsRunning`). The high two bits give the phase: bit 7 set
alone is heating, bit 6 set alone is shutting down, both set is fan only.

| Value | Phase | Running | When seen |
| --- | --- | --- | --- |
| `00` | off | nothing | off, and standby after an auto stop |
| `80` | heating, starting | nothing | first 2 s of a start |
| `81` | heating, starting | fan | next 8 s |
| `83` | heating, starting | fan, glow plug | next 70 s; again for 26 to 28 s before a second try at lighting |
| `87` | heating, starting | fan, glow plug, pump | next 46 s when the burner lit; 120 s, then 70 s on the second try, when it did not |
| `85` | heating | fan, pump | steady burn, held for 13 h 13 min |
| `44` | shutting down | pump | first second of a stop |
| `45` | shutting down | pump, fan | next 7 to 9 s; also one frame, with no stop sent, between `85` and a fault (2026-12-11) |
| `43` | shutting down | glow plug, fan | next 51 to 52 s |
| `41` | shutting down | fan | until the body reads 50.0 °C |
| `c1` | fan only | fan | fan only (direct, 2026-12-08) |
| `ff` | fault | not read as parts, see "A fault" | every frame of the four faults of 2026-12-11 (fault snoop) |

The app's log calls `80` to `87` "starting" (`heatingIsStarting`) except
`85`, and every `4x` value "stopping" (`heatingIsStopping`). Example,
start-up step `83` (snoop, 2026-12-08 18:46:16):

```
00 01 00 01 00 01 00 23 | 03 00 00 1e |
ff ff 01 f4 00 00 00 00 83 01 16 01 01 04 00 01 7c 00 00 b4
00 25 e4 00 01 00 00 00 00 00 | ef
```

### Mode and byte 22

| Byte 21 | Mode | Byte 22 | How it was checked |
| --- | --- | --- | --- |
| `00` | standby | `00` after the off button; the last target after an auto stop | Snoop, 2026-12-08 and 12-09. App log name `STANDBY`. |
| `01` | temperature | target, in the unit of byte 37 | Snoop: followed every set-temperature command. App log name `HEATING_TEMPERATURE_AUTOMATIC`. |
| `02` | gear (level) | level 1 to 10 | Snoop: followed every set-level command. App log name `HEATING_MANUAL_SHIFT_GEAR`. |
| `03` | fan only | fan level 1 to 10 | Direct, 2026-12-08: followed presses on the heater's controller, 5 up to 10 and down to 2. |
| `08` or `0a`, with state `ff` | not a mode: the fault code | `00` | Fault snoop, 2026-12-11: `08` while the controller showed E08, `0a` after two starts that never lit. See "A fault". |

Targets seen: 0 to 40 in Celsius and 32 to 104 in Fahrenheit, which are
the same range (snoop and app log, 2026-12-08). [1] uses the same limits.

Example, gear mode at level 10 (snoop, 2026-12-08 19:02:11):

```
00 01 00 01 00 01 00 23 | 03 00 00 1e |
ff ff 01 f4 00 00 00 00 85 02 0a 02 01 04 00 09 38 00 00 d2
00 7b 08 00 01 00 01 00 00 00 | 44
```

Example, fan only at level 5, Fahrenheit (direct, 2026-12-08 16:55:29):

```
00 01 00 01 00 01 00 23 | 03 00 00 1e |
ff ff 01 f4 00 00 00 00 c1 03 05 02 01 04 00 03 5c 00 02 b2
00 7c 50 00 01 01 01 00 00 00 | c6
```

### A fault

Hardware and capture (fault snoop), 2026-12-11. Four faults were seen that
day on one heater, with two codes. The first was already under way when
the phone connected; the other three were seen to begin, and three of the
four were seen to clear.

| Fault | Code (byte 21) | First frame | Last frame | What came before | How it ended |
| --- | --- | --- | --- | --- | --- |
| 1 | `08` | 07:38:55, already in the fault | 17:04:35 | Not captured: `85` at 17:14:34 the day before, see "How each fault began" | Button `02` |
| 2 | `08` | 17:09:38 | 17:12:10 | `85`, then one frame of `45` | Button `02` |
| 3 | `0a` | 17:17:07 | 17:19:21 | `87`, in a start that never lit | Button `02` |
| 4 | `0a` | 17:24:20 | still there when the log ends, 17:28:31 | `87`, in a start that never lit | Not seen |

The heater's controller showed E08 during fault 1 (hardware, the heater's
owner). What it showed during the others was not checked.

The first frame of fault 1, and of fault 3:

```
00 01 00 01 00 01 00 23 | 03 00 00 1e |
ff ff 01 f4 00 00 00 00 ff 08 00 02 00 fa 00 00 64 00 01 04
00 2a 30 00 01 00 00 00 00 00 | db

00 01 00 01 00 01 00 23 | 03 00 00 1e |
ff ff 01 f4 00 00 00 00 ff 0a 00 02 00 f0 00 01 2c 00 00 c8
00 2a f8 00 01 00 00 00 00 00 | 27
```

What every one of the 20,807 fault frames has in common:

- **The state byte is `ff`.** [2] says the same. No other value with a
  high half of `f` was seen.
- **The code is in byte 21.** It was `08` in all 20,474 frames of faults 1
  and 2 and `0a` in all 333 frames of faults 3 and 4. `08` is the 8 the
  controller showed, and neither is a value byte 21 had outside a fault.
  That any other fault puts its number in the same byte is taken from
  these two.
- **Byte 22 is `00`, not the code.** Before fault 1 the heater had last
  been seen in gear mode at level 1, and before the others in temperature
  mode with a target of 25; neither was kept. [1] reads the code from byte
  22, which would give 0 here.
- **The low bits of `ff` are not parts running.** Read as bits they would
  say fan, glow plug and pump are all on. In fault 1 the body read 10.0 °C
  in the first frame and 10 to 24 °C through nine and a half hours.
  Whether the fan runs in the first minutes of a fault is not shown by the
  frames.
- **Nothing in the frame says how long the fault has lasted, or whether a
  start would be taken.** Across all 20,807 fault frames the only bytes
  that take more than one value are byte 21 (the code), the readings
  (supply 24-25, body 27-28, cabin 30-31, altitude 33-34) and the
  checksum. Bytes 12 to 20, 22, 23, 26, 29, 32 and 35 to 41 are the same
  in every one. A frame from the time a start was ignored and one from
  the time a start was taken differ only in readings.
- **Nothing else in the frame marks the fault.** Compared with the 5,731
  normal frames in the same logs, only bytes 20 and 21 hold values not
  seen outside a fault. Bytes 12 to 19, 23 and 35 to 41 were as on other
  days (auto start-stop off, plateau mode on, Celsius, metres).
- **The readings keep working.** The body went from 10.0 to 24.0 °C in
  fault 1 and from 64.0 down to 48.0 in the two and a half minutes of
  fault 2; the cabin moved between 19.0 and 43.0 °C, and the altitude
  read 1080.0 to 1100.0 m. For the supply see "The supply reading" below.
- **Frames come once a second**, whatever mode the heater was in before:
  of the 20,800 intervals within a connection, 19,220 were 1 s and 1,580
  were 2 s. The heater had been in temperature mode, where frames come
  every 2 s, before faults 2, 3 and 4.
- **The fault holds until something clears it.** Fault 1 was there in the
  first frame of each of four connections (07:38:55, 09:29:38, 16:25:04,
  17:04:29) and lasted at least 9 h 25 min. Through that time only the PIN
  and the clock message were sent.

#### How each fault began

**Fault 1 (E08): not captured.** The timeline, from the two logs:

| When | What was seen |
| --- | --- |
| 2026-12-10 16:08:11 | State `00`, mode `00`: off. |
| 16:08:35 | Button `02` sent; state `80` 0.33 s later, in gear mode. Then `81` and `83`. The log ends at 16:08:48. |
| 16:16:35 | A new connection: `85`, gear mode, level 3. |
| 16:58:51 | Level set to 2, then 1. Still `85`. |
| 17:14:34 | Last frame before the fault: `85`, gear mode, level 1, body 230.0 °C, supply 26.0 V. The phone closed the link a second later. |
| 2026-12-11 07:38:55 | First frame of the next connection, 14 h 24 min later: `ff`, `08`, body 10.0 °C. |

So that fault began at some point in those 14 hours, long enough before
07:38 for the body to be cold, and the states it passed through are not
known.

**Fault 2 (E08): a burn that died, seen once.** The heater had been
started from fault 1 at 17:04:35 and reached `85` at 17:06:41 in the usual
way.

| When | What was seen |
| --- | --- |
| 17:06:41 | `85`, temperature mode, target 25, body 42 °C. |
| 17:07:51 | Body at 90 °C, 70 s into `85`. It read 90 for the next 16 s and did not go higher; on other days it passed 200 °C. |
| 17:08:09 to 17:09:35 | Still `85`, the body falling: 82 °C at 17:08:41, 68 °C at 17:09:31. |
| 17:09:37.98 | One frame of state `45` with mode `00` and byte 22 `00`, body 66 °C. No stop had been sent. |
| 17:09:38.99 | `ff`, `08`, body 64 °C: the fault, 1.0 s later. |

```
00 01 00 01 00 01 00 23 | 03 00 00 1e |
ff ff 01 f4 00 00 00 00 45 00 00 02 00 fa 00 02 94 00 00 c8
00 2a f8 00 01 00 00 00 00 00 | d6
```

`85` lasted 176 s in all, the last 90 s of it with the body falling. The
`45` frame is the same state and mode the off button gives in the second
step of a shut-down; here it lasted one frame and no `44`, `43` or `41`
was seen on either side.

**Faults 3 and 4 (code 10): a start that never lit, seen twice.** Each
followed a start by button `02`, and the two ran alike:

| State | Before fault 3 | Before fault 4 |
| --- | --- | --- |
| `80` | not seen | 2.0 s |
| `81` | 10.0 s | 8.0 s |
| `83` | 68.0 s | 70.1 s |
| `87` | 120.2 s | 120.1 s |
| `83` again | 28.1 s | 26.0 s |
| `87` again | 69.1 s | 70.1 s |
| `ff`, `0a` | 4 min 58 s after the button | 4 min 58 s after the button |

The body did not warm at any point: it fell from 48 to 30 °C before fault
3 and from 28 to 24 °C before fault 4. Where a start that lit left `87`
for `85` after 46 s, these stayed in `87` for 120 s, went back to `83`,
tried `87` once more for 70 s and then faulted. That is two tries at
lighting, and the manual's E-10 is "ignition failure: failed to start
after two tries". The fault came straight from `87`, with no shut-down
state between.

#### After a fault begins the heater ignores the on button for a while

Capture, fault snoop, 2026-12-11. Button `02` was sent five times in
faults whose first frame was captured. Times are from that first `ff`
frame.

| Sent | Fault | After the fault began | Body | What followed |
| --- | --- | --- | --- | --- |
| 17:10:02.63 | 2, `08` | 23.6 s | 58 °C | Nothing: no reply, state `ff` in every frame after. |
| 17:10:09.39 | 2, `08` | 30.4 s | 58 °C | Nothing. |
| 17:12:09.69 | 2, `08` | 150.7 s | 48 °C | `81` 2.48 s later. |
| 17:18:17.39 | 3, `0a` | 69.8 s | 28 °C | Nothing. |
| 17:19:22.50 | 3, `0a` | 135.0 s | 28 °C | `80` 1.19 s later. |

- **The wait ends somewhere between 70 and 135 s after the fault
  begins.** 69.8 s is the latest press that was ignored and 135.0 s the
  earliest that was taken; nothing was sent in between, so where in that
  gap it ends is not known. Three ignored and two taken, on one heater,
  with two codes.
- **It follows the time, not the body temperature.** The press at 69.8 s
  was ignored and the one at 135.0 s taken with the body at 28 °C both
  times, and a press was ignored at 58 °C and taken at 48 °C.
- **An ignored press leaves no trace.** There is no frame of kind `03`
  and no change in any status byte. The heater sends no reply to button
  `02` when it takes it either, so the status frames that follow are the
  only sign.
- **No frame says the wait is over**, as set out above.
- Whether the wait is the same for every code, on other heaters, or
  after a fault that began with the heater cold has not been seen.

#### How a fault clears

Capture, fault snoop, 2026-12-11. Button `02` cleared a fault and started
the heater three times out of three, once the wait above was over. The
state went from `ff` straight to a start-up state; no `00` was seen
between.

| Fault | Button `02` sent | Last `ff` frame | First frame after | Then |
| --- | --- | --- | --- | --- |
| 1 | 17:04:35.36, 17:04:36.48 and 17:04:37.42 | 17:04:35.81 | `81` at 17:04:39.66 | `83` at 17:04:45.65 |
| 2 | 17:12:09.69 | 17:12:10.03 | `81` at 17:12:12.17 | `83` at 17:12:22.21 |
| 3 | 17:19:22.50 | 17:19:21.69 | `80` at 17:19:23.69 | `81` at 17:19:25.69, `83` at 17:19:33.71 |

The frames either side of fault 3 clearing:

```
00 01 00 01 00 01 00 23 | 03 00 00 1e |
ff ff 01 f4 00 00 00 00 ff 0a 00 02 01 04 00 01 18 00 00 d2
00 2a f8 00 01 00 00 00 00 00 | 32

00 01 00 01 00 01 00 23 | 03 00 00 1e |
ff ff 01 f4 00 00 00 00 80 01 19 02 01 04 00 01 18 00 00 d2
00 2a f8 00 01 00 00 00 00 00 | c3
```

- **It comes back in temperature mode with a stored target.** After fault
  1 the first frame had mode `01` and target 23, though the heater had
  last been seen in gear mode at level 1 the evening before. The target
  was then set to 25, and the starts after faults 2 and 3 came back with
  25.
- **Which of the three presses in fault 1 the heater took is not shown.**
  They were 1.1 s and 0.9 s apart. One more `ff` frame came 0.45 s after
  the first press, then no frame for 3.8 s, then `81`. Counting back from
  `83` by the 10 s that `80` and `81` take in a start puts the start at
  about the first press. Pressing three times did nothing else that the
  frames show.
- **Fault 1 was more than nine hours old** when it was cleared, so that
  clear says nothing about the wait.
- Whether the off button, the heater's own controller or cutting the
  power clears a fault has not been tried.

#### The supply reading

An observation with no explanation. In each of the three faults seen to
begin, the supply reading stepped up to 26.0 V between 61 and 63 s after
the first `ff` frame and stayed there: at 61.1 s in fault 2, 63.1 s in
fault 3 and 62.1 s in fault 4. Before the step it read 25.0 V, with a few
frames at 24.0. In fault 1, hours old when first seen, it read 25.0 V in
all 20,347 frames, so the reading comes back down at some point. The step
is not the end of the wait: the press at 69.8 s came after it and was
ignored. What changes in the heater at that moment is not known.

#### What the codes mean

**E08 is a flame-out.** The manual calls E-08 "Extinguished" and lists
running out of fuel, a pump fault, air in the fuel line and a blocked
intake or exhaust as causes, and the heater's owner reads the fault the
same way (hardware, 2026-12-11). That fits what was captured: before
fault 1 the heater was last seen burning and was cold when next seen, and
fault 2 came after a burn in which the body stopped warming at 90 °C and
fell for a minute and a half. [2] names byte 21 at `08` "ignition
failed", which is close. [1] calls code 8 high voltage, a name it keeps
from older code and says the maker's app does not establish; the capture
does not support it: the supply read 26.0 V in the last frame before
fault 1 and 24.0 to 26.0 V in every fault frame, as on other days. Which
of the manual's causes it was is not known.

**Code 10 is taken to be E10, a failed start.** The manual calls E-10
"ignition failure: failed to start after two tries", and both times the
code came at the end of a start with two tries in it and no warming. The
controller's display was not checked while byte 21 was `0a`, so that it
showed E10 is not confirmed on hardware.

**No byte reports the burn level in temperature mode.** While heating in
temperature mode the only bytes that changed all night were 22 to 25, 27
to 28, 30 to 31, 33 to 34 and 36 to 41, all accounted for above (snoop,
22,902 frames).

### Units

Hardware and capture, 2026-12-08. When byte 37 is `01`, the target and
both temperatures in the frame are in Fahrenheit; when byte 38 is `01`,
the altitude is in feet. Switching unit converts the target on the
heater: 40 °C became 104 °F, 74 °F became 23 °C. A driver has to convert,
since the library works in Celsius. Example, Fahrenheit (snoop,
2026-12-08 18:51:35): target `68` = 104, body `11 26` = 439.0 °F, cabin
`02 94` = 66.0 °F.

```
00 01 00 01 00 01 00 23 | 03 00 00 1e |
ff ff 01 f4 00 00 00 00 85 01 68 01 00 fa 00 11 26 00 02 94
00 25 80 00 01 01 00 00 00 00 | 71
```

### How often it is pushed

Capture, snoop and app log (about 33,500 intervals) and direct. The rate
follows the mode, not whether the burner is lit:

| Mode (byte 21) | Interval |
| --- | --- |
| `00` standby, including shut-down | 1.0 s |
| `01` temperature, including start-up | 2.0 s |
| `02` gear | 1.0 s |
| `03` fan only | about 1.0 s |
| the fault code, in a fault | 1.0 s (fault snoop, 2026-12-11) |

In temperature mode a frame was sometimes missed (797 gaps of 4 s among
23,009). In fan only an extra frame came within 0.2 s of a level change.

## Commands

All are kind `02`. "No reply" means no frame of kind `03` came back; the
effect shows in a pushed status frame 0.3 to 2.5 s later. One real
example of each is in `test/vectors/hcalory/command_frames.json`.

| Data point | Purpose | Content | Reply |
| --- | --- | --- | --- |
| `04` | Button | eight `00` bytes, then a button code | only to button `00` |
| `05` | Timers | time, weekday, operation, then the list | the list |
| `06` | Target temperature | value, unit (`00` °C, `01` °F) | a status frame |
| `07` | Level | one byte, 1 to 10 | none |
| `09` | Altitude offset | sign, two-byte value, unit (`00` m, `01` ft) | none |
| `0A` | Clock | hour, minute, second, weekday, `00` | none |
| `0B` | Temperature unit query | `02`, then `00` or `01` | `02`, then the heater's unit |
| `0C` | PIN | `01`, then four digits | content plus `01` |

### `04` button

Capture, snoop. Each code was sent by the maker's app and its effect read
from the status frames that followed, except `02`, which Le'Fuego sent
(fault snoop).

| Code | Effect | Seen |
| --- | --- | --- |
| `00` | Nothing changes; the heater replies with a status frame of kind 3. Sent twice on connecting. | 2026-12-08 18:40:14 |
| `01` | Off. State went to `44` 0.33 s later. | 2026-12-09 08:01:33 |
| `02` | On. From off, state went to `80` 0.33 s later, in gear mode. In a fault it clears the fault and starts the heater, `ff` to `80` or `81` in 1.2 to 2.5 s, unless the fault began less than 70 to 135 s before: then nothing changes. No reply either way. | 2026-12-10 16:08:35 from off; 2026-12-11 17:04:35, 17:12:09 and 17:19:22 from a fault; ignored at 17:10:02, 17:10:09 and 17:18:17 |
| `05` | Toggle auto start-stop. Byte 23 went `01` to `02`, and back on the next press. | 2026-12-08 18:52:43, 19:06:42, 19:06:46 |
| `06` | Temperature mode. Byte 21 went `02` to `01`. | 2026-12-08 19:06:34 |
| `07` | Gear mode. Byte 21 went `01` to `02`. | 2026-12-08 19:00:25 |
| `09` | Toggle plateau mode. Byte 36 went `01` to `00`, and back on the next press. | 2026-12-08 18:57:42, 18:57:47 |
| `0A` | Celsius. Byte 37 went `01` to `00`. | 2026-12-08 18:56:03 |
| `0B` | Fahrenheit. Byte 37 went `00` to `01`. | 2026-12-08 18:51:35 |
| `0C` | Metres. Byte 38 went `01` to `00`. | 2026-12-08 19:06:57 |
| `0D` | Feet. Byte 38 went `00` to `01`. | 2026-12-08 18:55:56 |

Button `05` sent in gear mode changed nothing: byte 23 stayed `02` (seen
once, 2026-12-08 19:06:25).

The on button was not sent in the captures of 2026-12-08 and 12-09: the
one start seen then was an auto restart. Le'Fuego sent it nine times on
2026-12-10 and 12-11, once with the heater off and eight times in a
fault; see "A fault" for those. It has not been sent while the heater was
in standby, starting, heating, shutting down or in fan only, so what it
does there is not known. Button `08`, which [2] gives for fan only, has
still never been sent.

```
00 02 00 01 00 01 00 0e | 04 00 00 09 | 00 00 00 00 00 00 00 00 01 | 0e   off
00 02 00 01 00 01 00 0e | 04 00 00 09 | 00 00 00 00 00 00 00 00 02 | 0f   on
```

### `06` target temperature and `07` level

Capture, snoop, 2026-12-08: 48 set-temperature and 7 set-level commands.

- `06` takes the value and the unit. The reply, 0.11 to 0.17 s later, is
  a status frame of kind 3 already showing the new target. The app sent
  the unit the heater was in each time. It was accepted during start-up
  (state `83`) as well as while heating.

  ```
  00 02 00 01 00 01 00 07 | 06 00 00 02 | 67 01 | 70      103 °F
  ```

- `07` takes one byte. There is no reply; the level showed in a pushed
  status frame 0.3 to 0.5 s later. Sent only in gear mode.

  ```
  00 02 00 01 00 01 00 06 | 07 00 00 01 | 0a | 12          level 10
  ```

### `09` altitude offset

Capture, snoop, 2026-12-08: seven commands. Status bytes 39 to 41 took
the first three content bytes exactly, within 1.2 s. The reported
altitude (bytes 33-34) did not move when the offset changed.

```
00 02 00 01 00 01 00 09 | 09 00 00 04 | 00 01 2c 01 | 3b   +300 ft
00 02 00 01 00 01 00 09 | 09 00 00 04 | 01 03 84 00 | 95   −900 m
```

### `0A` clock

Capture, snoop and direct. Hour, minute, second, weekday (Tuesday was
`02`, Wednesday `03`), then `00`. The heater sent no reply to any of the
19,002 the app sent, or to the 26 sent in the direct capture. Whether it
sets a clock in the heater is not shown by a capture; the timer replies
below carry the hour, minute and weekday back. Only those two weekdays
have been seen; [1] fills the byte with 1 for Monday up to 7 for Sunday,
which agrees with both.

```
00 02 00 01 00 01 00 0a | 0a 00 00 05 | 12 28 0f 02 00 | 5a   18:40:15, Tuesday
```

### `0B` temperature unit query

Capture, snoop, 2026-12-08: nine exchanges, on connecting and after each
unit button. The app sends `02` then `00` or `01`. The reply is `02` then
the heater's own unit: it matched status byte 37 all nine times,
including twice when the app had sent the other value. Sending `01` did
not change the heater's unit. What the leading `02` means is not known.

```
00 02 00 01 00 01 00 07 | 0b 00 00 02 | 02 01 | 10    sent, heater in Celsius
00 03 00 01 00 01 00 07 | 0b 00 00 02 | 02 00 | 0f    reply
```

### `05` timers

Capture, snoop and app log, 2026-12-08 and 12-09: 31 commands.

Sent: hour, minute, second, weekday, then the operation, `01` to write
the whole list or `02` to read it. A write is followed by six bytes per
timer. Header byte 5 is `00` on these commands and on no others.

Reply: hour, minute, weekday, one more byte, the operation, then the
list.

Six bytes per timer, named by the app's log: start hour, start minute,
end hour, end minute, enabled (`01` or `00`), repeat days as a bit mask.

- **The heater keeps the list.** A read 15 hours after the last write
  returned both timers the app had written.
- **The reply has one slot the app never wrote**, `00 00 00 00 00 ff`,
  ahead of the app's timers. The app's log does not list it. When no timer
  had been written the reply had no slots at all.
- **The fourth reply byte** was `01` or `02`, and equalled status byte 23
  (auto start-stop) at the time of each of the 34 replies seen, across
  two changes of that flag. Not otherwise confirmed.
- The app rewrites the whole list to switch one timer on or off.

```
read, nothing stored (2026-12-08 18:40:17)
00 02 00 01 00 00 00 0a | 05 00 00 05 | 12 28 10 02 02 | 58
00 03 00 01 00 01 00 0a | 05 00 00 05 | 12 28 02 01 02 | 49

write one timer, 08:00 to 23:00, enabled, repeat 23 (2026-12-08 19:11:31)
00 02 00 01 00 00 00 10 | 05 00 00 0b | 13 0b 1f 02 01  08 00 17 00 01 23 | 93
00 03 00 01 00 01 00 16 | 05 00 00 11 | 13 0b 02 02 01  00 00 00 00 00 ff  08 00 17 00 01 23 | 7b
```

## State sequences and timings

Each sequence below was seen once unless it says otherwise.

**Start-up**, an auto restart (snoop, 2026-12-08 18:46:06):

| State | Lasted |
| --- | --- |
| `80` | 2.0 s |
| `81` | 8.0 s |
| `83` | 70.1 s |
| `87` | 46.1 s |
| `85` | reached after 2 min 6 s |

The body temperature read 38 °C at `85` and passed 200 °C about three
minutes later. A start by button `02` from a fault ran the same way
(fault snoop, 2026-12-11 17:04:35): `83` for 70.1 s, `87` for 46.1 s,
then `85`.

**A start that does not light**, seen twice (fault snoop, 2026-12-11
17:12 and 17:19): `83` for 68 to 70 s, `87` for 120 s, `83` again for 26
to 28 s, `87` again for 69 to 70 s, then the fault with code 10, 4 min
58 s after the button. The table is in "A fault".

**Shut-down**, seen twice: an auto stop (app log, 2026-12-08 18:21:49)
and the off button (snoop, 2026-12-09 08:01:33).

| State | Auto stop | Off button |
| --- | --- | --- |
| `44` | 1.0 s | 0.4 s |
| `45` | 7.0 s | 8.9 s |
| `43` | 52.1 s | 51.1 s |
| `41` | 4 min 56 s | 5 min 34 s |
| `00` | reached after 5 min 56 s | reached after 6 min 35 s |

Both times the body read just over 200 °C entering `41`, and `00` came
when it read 50.0 °C.

**Fan only** (direct, 2026-12-08 16:55): state `c1`, mode `03`, for the
whole 126 s capture. How it is entered and left over Bluetooth has not
been captured.

**Into a fault**, seen three times (fault snoop, 2026-12-11): once from
`85` through a single frame of `45` to `ff` with code 8, and twice from
`87` straight to `ff` with code 10.

**Out of a fault**, seen three times (same capture): from `ff` straight
to `80` or `81` after button `02`, then the usual start-up. See "A
fault" for all six.

## Behaviour notes

- **An auto stop is a full shut-down.** With auto start-stop on, the
  target was lowered from 27 to 22 while the cabin read 25, and the heater
  went to `44` 3.2 s later and through the whole shut-down sequence. With
  the target at 27 and the cabin at 24 to 25 it had kept heating (app log,
  2026-12-08 18:21).
- **Standby after an auto stop looks like off, with two differences.**
  State `00` and mode `00` as when off, but byte 22 still holds the target
  and byte 23 is `01` (snoop, 2026-12-08 18:40). After the off button
  byte 22 is `00` (snoop, 2026-12-09 08:08); auto start-stop was off that
  time, so off with it on has not been seen.

  ```
  00 01 00 01 00 01 00 23 | 03 00 00 1e |
  ff ff 01 f4 00 00 00 00 00 00 16 01 01 04 00 01 90 00 00 d2
  00 25 e4 00 01 00 00 00 00 00 | 9d
  ```

- **Auto restart** came 2 s after the cabin first read 18 °C with the
  target at 22, with no command sent. The cabin had taken 18 minutes to
  fall from 25 (snoop and app log, 2026-12-08 18:46).
- **With auto start-stop off the heater does not stop by itself.** It
  held state `85` from 2026-12-08 18:48 to 2026-12-09 08:01 with the cabin
  reading above the target for hours, at the end 33 °C against a target
  of 20 (snoop).
- **Changes made on the heater show up in status.** The target moved in
  pushed frames with no command on the link, at 2026-12-08 19:17 (29, 28,
  29, 30, 28) and at 2026-12-09 00:00 (24 down to 21), and the fan level
  moved the same way in the direct capture (snoop and direct).
- **The temperature target survives a spell in gear mode.** It was 23
  before button `07` and 23 again after button `06` (snoop, 2026-12-08,
  seen once).
- **Fan only has its own 1 to 10 level.** Turning the fan on at the
  heater offers a level from 1 to 10 even when the heating mode is
  temperature, so it is separate from the heating level (hardware, project
  owner's heater, 2026-12-08). It is reported in byte 22 while in fan
  only (direct, same day).
- **Supply voltage** read 24.0 to 26.0 V and moved by a whole volt at a
  time.

## Differences from the open-source projects

Recorded so a reader comparing code knows which reading the captures
support on this heater. Other models may differ.

**[1] Spettacolo83/homeassistant-diesel-heater**

- It treats bytes 7-8 as a two-byte command number (`0E04`, `0706`,
  `0A0A`). On the wire that is the same for fixed-length commands, but
  byte 7 is part of a length: the timer frames carry `00 0a 05`, `00 10
  05` and `00 16 05` as the list grows.
- It reads the low half of byte 20 as a step number, with 7 as "standby,
  temperature reached with auto on". Here `87` was the 46 s step before
  `85` in a start, and an auto stop went `44`, `45`, `43`, `41`, `00`.
- It treats byte 22 as absent when off or shutting down. Here it held the
  target through an auto stop and in the standby after it.
- It reads the fault code from byte 22. Here byte 22 was `00` through
  every fault of 2026-12-11 and byte 21 held the code: the `08` the
  controller showed, and later `0a`.
- It reads byte 18 as an altitude mode that button `09` cycles through
  three values. Here byte 18 stayed `00` and button `09` flipped byte 36.
- It names button `0D` an altitude query. Here `0D` set the height unit
  to feet and `0C` set it to metres.
- It calls data point `0A` a status query. Here the heater never replied
  to it, and status is pushed whether or not it is sent.
- Its docstring calls the voltage little-endian; its code and the
  captures are big-endian.

**[2] JC-Conner/hcalory-ble**

- It reads the voltage from byte 25 alone (`78` = 12.0 V). On this 24 V
  heater the value is `01 04` = 26.0 V, so both bytes are needed.
- It reads the cabin temperature from byte 31 alone. Here the cabin
  reached `01 4a` = 33.0 °C, and `02 b2` = 69.0 in Fahrenheit.
- It takes temperatures to be Celsius always. Here they follow byte 37.
- It gives byte 22 as 0 when the heater is off. Here that held after the
  off button but not after an auto stop.
- It names `85` "running" and `87` "heating". Here `87` came before `85`
  and `85` was the steady state.
- It names byte 21 at `08` "ignition failed". Here that value came with
  state `ff` in a fault the controller showed as E08, once after a burn
  that died. The two starts that never lit ended with `0a` in that byte,
  not `08`.
- It says the heater closes the connection after every response. Here one
  connection lasted 15 h 51 min.
- It describes data point `0A` as a status query with a sequence number.
  The maker's app fills the same bytes with the time of day.
- Its commands for this model are the same frames with 12 more bytes in
  front (`02 10 00 1d 00 19 00 04 00 52 03 00`). The maker's app sent each
  frame with nothing in front. Whether this heater accepts the longer form
  has not been tried.
- Its README says a value can only be stepped; its code also sets one
  directly with data point `07`, for a target as well as a level. Here the
  app set the target with `06` and the level with `07`.

**Le'Casa's earlier attempt** (`lib/drivers/hcalory_protocol.dart` in
that repository)

- Its frame template was one byte short, and it said the module usually
  advertises no name. Neither holds for this heater.

## From the open-source projects, not yet seen in a capture

Source only. Each was read in the project named; none has been sent to or
seen from this heater. Button `02`, on, was in this table until
2026-12-10; it is now in "`04` button".

| Claim | Source |
| --- | --- |
| Button `03` steps the value up, `04` steps it down. | [2] |
| Button `08` starts fan only. | [2]; [1] lists it as unverified |
| A state byte with a high half of `f` other than `ff` means a fault. `ff` itself is confirmed, see "A fault". | [1] |
| Byte 21 at `08` means ignition failed. Seen only as the code of two faults of 2026-12-11, the first shown as E08 on the controller; the starts that failed to light ended with `0a` instead. Never seen under a state byte other than `ff`. | [2] |
| Data point `14` reads run time and fuel used for the session. | [1] |
| An older module type uses service `0xFFF0`, with `0xFFF2` to write and `0xFFF1` to notify. | [1], [2] |
| Fault code 11 is a carbon monoxide alarm. Codes 1 to 10 are from the manual, see `README.md` in this folder; [1] has other names for them, which it says the maker's app does not establish. Code 8 has been seen, as E08 on the controller, and code 10 on the wire (both 2026-12-11); the other nine have not. | [1] |
| The weekday in the clock message is 1 for Monday up to 7 for Sunday. Tuesday and Wednesday are confirmed by capture. | [1] |
| A PIN other than `0000` is sent as one byte per digit, and the last byte of the reply is 1 when it is accepted. | [1] |
| There are nine module variants, told apart by the first two bytes of the manufacturer data. | [1] |

## Leads, not yet seen in a capture

- The maker's app may not offer a target change during shut-down or in
  standby. It sent none in those periods, which a capture cannot tell
  apart from nobody pressing the control.
- Other Hcalory modules may lay the status frame out differently; only
  this one has been captured.

## Open questions

- **Fan only.** The command that starts it, the command that sets its
  level, and how it is left. Button `08` is still source only. Whether the
  heater ignores it after a fault as it ignores button `02` is not known.
- **Turning on.** Button `02` has started the heater from off (once) and
  from a fault (three times). Not seen: what it does in standby, and
  whether it comes back in the mode the heater was last in. From off it
  came up in gear mode; from a fault in temperature mode, once after the
  heater had last been seen in gear mode.
- **Timers.** Which bit of the repeat byte is which weekday (`23` was
  seen for one timer, `00` for another); whether a timer fires with no
  phone connected; what the extra slot in the reply is; whether the list
  survives a power cut.
- **The fourth byte of the timer reply.** It tracked auto start-stop; a
  capture with more changes would settle it.
- **Bytes 16 to 19 and 35.** Always `00` here.
- **Negative temperatures.** The sign bytes were never set.
- **Target in standby.** Whether the heater accepts a set-temperature
  command when off or in standby.
- **Clock.** Whether the `0A` message sets a clock, and how long status
  keeps coming without it: the one link held with no clock message was
  dropped after about 6 s, and 5 s between messages was enough.
- **Leading `02` in the unit query** and whether anything other than `02`
  is valid there.
- **Auto start-stop thresholds.** One stop (cabin 3 above the target, on
  lowering it) and one restart (cabin 4 below) have been seen.
- **Gear mode and auto start-stop.** Button `05` was ignored in gear mode
  once; whether the flag can be on in gear mode is not known.
- **A fault.** Four have been captured on one day (2026-12-11), with
  codes 8 and 10; three were seen to begin and three to clear. Still not
  known:
  - how long the heater ignores the on button after a fault begins: the
    captures put it between 70 and 135 s and no closer; whether it is the
    same for every code and every heater; and what the heater is doing in
    that time;
  - whether anything but button `02` clears a fault: the off button, the
    heater's own controller, or cutting the power;
  - whether the controller shows E10 when byte 21 is `0a`;
  - why the supply reading steps up about 62 s into a fault;
  - what the single `45` frame before the second E08 fault stands for, and
    whether a flame-out always passes through it;
  - how the first E08 fault began, overnight, with nothing connected;
  - whether every fault uses state `ff`, whether the other nine codes put
    their number in byte 21 as these two did, and whether byte 22 is ever
    anything but `00` in a fault;
  - what the maker's app shows as `errorCode`.
- **Wrong PIN.** Behaviour with a refused PIN has not been tested: whether
  the heater answers it, with what, and how soon it drops the link.
- **Weekdays.** The clock message has been seen on a Tuesday and a
  Wednesday only. Sunday as `07` rests on [1].
- **Settings outside their mode.** What a level command does in
  temperature mode, a target command in gear mode, and a mode button when
  the heater is off. [2] sets a target with the level data point, so the
  first may not be harmless.

## The driver in this library

`lib/src/drivers/hcalory/`, written from this file and tested against the
frames in `test/vectors/hcalory/`. Le'Fuego has run it against the heater
since 2026-12-09, and the fault snoop is a capture of it doing so; apart
from the faults and the on button, what those runs showed has not been
written up here. This section says which facts above each part rests on.

**Run phase.** From the state byte, with the mode byte for the two cases
it decides:

| State byte | Library's phase | Rests on |
| --- | --- | --- |
| `00`, auto start-stop on and byte 22 not 0 | standby | Capture: the two differences seen between standby after an auto stop and off. |
| `00` otherwise | off | Capture for the off button with auto start-stop off (byte 22 at 0). The other two combinations have not been seen and are taken as off. |
| `80`, `81`, `83` (heating, pump off) | self test | Capture. |
| `87` (heating, pump and glow plug on) | igniting | Capture. |
| `85` (heating, pump on, glow plug off) | running | Capture. |
| `41` to `45` | cooling down | Capture. |
| `c1` | ventilating | Capture. |
| `ff` | fault, code from byte 21 | Hardware and capture, 2026-12-11, for code 8 shown as E08; capture, the same day, for code 10. That another fault's number is in the same byte is taken from those two. |
| any other value with a high half of `f` | fault, code from byte 21 | Source [1] for the fault; never seen. |
| high half `f`, with byte 21 at `00` | fault, no code | Never seen. The driver gives no code and does not make one from byte 22. |
| any other, with byte 21 at `08` | fault, no code | Source [2] only. |
| anything else | unknown | Never seen. |

Byte 22 becomes the target in temperature mode (and in standby when it is
not 0), the level in gear mode and the fan level in fan only. Temperatures
are converted to Celsius and altitude to metres when the frame is in
Fahrenheit or feet.

**In a fault** the driver reports the phase as a fault and the error with
its code, written `E` and two digits as the controller showed it. It
reports no mode, level, target or fan level, since byte 21 holds the code
and byte 22 was `00`, and it reports the fan, glow plug and pump as not
running. Temperatures, voltage and altitude are read as usual. Until
2026-12-11 it took the code from byte 22, following [1], and so gave 0
for this fault. The kind of fault it attaches to each code is from the
table in `README.md`: the maker's manual for another model, checked on
this heater's controller for code 8 only; code 10 fits what the frames
showed. An app should always show the code.

**Commands.**

| The library's command | Sent as | Rests on | When the driver sends it |
| --- | --- | --- | --- |
| Stop | button `01` | Capture | Always, even before the first status frame. |
| Set heating mode | button `06` or `07` | Capture | Only in temperature or gear mode. |
| Set target temperature | data point `06`, in the heater's unit | Capture | Only in temperature mode. |
| Set heating level | data point `07` | Capture | Only in gear mode. |
| Start heating | button `02` | Capture, 2026-12-10 from off and 2026-12-11 from a fault. Standby rests on sources [1], [2]. | When off, in standby or in a fault. In a fault it is written at once, whatever time the fault has lasted. |
| Start fan only | button `08` | Source [2]; **not confirmed on hardware** | When off, in standby or in a fault. What it does to a fault is not known. |
| Set fan level | not sent | Nothing says how | Never; the driver reports no fan level range. |

A setting is refused outside the mode a capture showed it working in,
since what the frame does elsewhere is an open question above.

**The restart hold-off.** `HcalorySession.heaterCapabilities` gives
`restartHoldOff` as 135 seconds: the earliest, counted from the first
fault frame, that a start is known to have been taken (capture,
2026-12-11). It rests on the five presses in "After a fault begins the
heater ignores the on button for a while": three ignored, at 23.6 s,
30.4 s and 69.8 s, and two taken, at 135.0 s and 150.7 s. The real wait
ends somewhere between 70 and 135 s, so 135 s may be up to a minute
longer than a heater needs. The frames carry no marker, so the time can
only be counted from a fault the session saw begin: a session that
connects to a heater already in a fault cannot know when the fault began.
The value is information for an app. The driver does not hold a start
back, delay it or send it again: a start asked for in a fault is written
at once, and if the heater ignores it the status frames simply go on
showing the fault.

**Link.** The driver writes every frame without response, sends the PIN on
opening, and sends the clock message every 3 s as the maker's app does. It
takes the link as up at the first status frame, and as lost when the PIN
reply does not end in `01` (source [1]; a refusal has not been captured),
when no status frame comes for 10 s, or when the connection closes. It
does not send the unit query, button `00` or the timer read that the
maker's app sends on connecting: the direct capture held a link and
received status with the PIN and the clock message alone.

**The PIN to try first.** `HcalorySession.defaultPin` is `0000`, the PIN
the captured heater takes (capture, direct and snoop). It is what an app
tries before it asks for a PIN, not a fact about every heater.

**What the driver can tell about a PIN that is not taken.**

| What the driver sees | What it reports | How sure |
| --- | --- | --- |
| A PIN reply ending in `01` | `pinAccepted` is true | Capture, direct and snoop. A link lost after this was not lost over the PIN. |
| A PIN reply ending in anything else | lost, `pinRefused` | Source [1] only. No refusal has been captured, so whether a heater answers a wrong PIN at all is not known. |
| The connection closes before any PIN reply or status frame | lost, `transportClosed`, `pinAccepted` false | Not known which. A heater that ignores a wrong PIN may look like this, as a link with no PIN did after about 3.5 s (capture, direct); so does a heater that went out of range while signing in. |
| No reply and no status frame for 10 s | lost, `noStatus`, `pinAccepted` false | Not known which, as above. |

An app that counts PIN attempts should count the last two as attempts
too: the PIN was sent, and nothing says it was taken.

**Not in the driver.** Timers, the altitude offset, the unit query, and the
buttons for auto start-stop, plateau mode and units have no command in the
library yet. Their frames are in the vectors and the codec reads and
builds them. The status fields for them are read.
