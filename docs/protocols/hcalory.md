# Hcalory

What is known about Hcalory's own Bluetooth module, and how well. See
`README.md` in this folder for what "hardware", "source" and "lead" mean.

Upstream source referred to below:
[Spettacolo83/homeassistant-diesel-heater](https://github.com/Spettacolo83/homeassistant-diesel-heater)
(MIT), commit `abd04f7e`, file
`diesel_heater_ble/src/diesel_heater_ble/protocol.py`.

## Checked on hardware

### Fan only has its own 1 to 10 level

Hardware, project owner's heater, 2026-12-08. Turning the fan on presents
a 1 to 10 level setting even when the heating mode is set to temperature,
so the fan-only level is separate from the heating mode and from the
heating level. First seen on the heater's own controls, then over
Bluetooth the same day (see "Fan-only capture" below): in fan only the
level is reported in byte 22 of the status frame.

Not yet known: which command sets it. Upstream marks its ventilation
command "unverified".

### Read-only capture, 2026-12-08

One heater, from a Mac with `bleak`. The only bytes written were one PIN
frame. The heater was heating in level mode at level 1 the whole time.

**Advertisement**

- Service `0xBD39`, connectable, about 46 ms between advertisements.
- Local name `Heater` followed by four digits, present in most
  advertisements (331 of 348).
- Manufacturer data: company `0x0110`, 14 bytes, starting
  `02 02 00 03 06 bd bd 02`; the last six bytes look like the module's
  address. Upstream's rule classes this advertisement as its `MVP2_2`
  variant.

**GATT**

- One visible service, `0xBD39`. MTU 247.
- `0xBDF7`: write, write without response.
- `0xBDF8`: notify, read, write, write without response. Reading it
  returns 20 zero bytes.

**Link behaviour**

- Nothing is sent before the PIN. An unauthenticated link is dropped by
  the heater after about 3.5 s (seen twice).
- After a correct PIN the heater pushes a status frame about once a
  second (0.93 to 1.02 s apart), but drops the link about 6 s later if
  nothing else is written (seen once). Holding a link open therefore
  needs a periodic write; see "Open questions".

**Frames**

```
00 0k 00 01 00 01 00 <dp hi> <dp lo> 00 00 <len> <payload...> <sum>
```

`k` is 2 for a command, 3 for a reply, 1 for a pushed status. The data
point is at bytes 7-8, the payload length at byte 11, and the last byte
is the sum of bytes 8 up to the one before it, modulo 256.

PIN `0000`, written to `0xBDF7` without response (bytes confirmed against
upstream lines 2551-2601):

```
00 02 00 01 00 01 00 0a 0c 00 00 05 01 00 00 00 00 12
```

Reply 150 ms later; byte 17 is `01` for accepted:

```
00 03 00 01 00 01 00 0b 0c 00 00 06 01 00 00 00 00 01 14
```

Pushed status, data point `2303`, 43 bytes, checksum valid on all six
frames captured:

```
00 01 00 01 00 01 00 23 03 00 00 1e ff ff 01 f4 00 00 00 00 85 02 01 02
01 04 00 08 fc 00 00 d2 00 7c 50 00 01 00 01 00 00 00 47
```

| Field | Bytes | Seen | Reading | How sure |
| --- | --- | --- | --- | --- |
| State | 20 | `85` | high nibble 8 heating, low nibble 5 running | Layout sure; not compared with the display |
| Mode | 21 | `02` | level mode | Fairly sure |
| Level or target | 22 | `01` | level 1 | Fairly sure; byte 22 was later seen tracking the fan level |
| Auto start/stop | 23 | `02` | disabled | Upstream only |
| Supply voltage | 24-25 | `01 04` | 260, big-endian: 26.0 V | Confirmed by the owner: a 24 V system |
| Body temperature | 26 sign, 27-28 | `00 08 fc` | 230.0 °C | Plausible for a running burner |
| Cabin temperature | 29 sign, 30-31 | `00 00 d2` | 21.0 °C | Sure |
| Unit flag | 37 | `00` | Celsius | Only one value seen |
| CO reading | 12-13 | `ff ff` | probably "no sensor" | Guess |
| Altitude mode | 18 | `00` | off | Guess |
| Unknown | 14-15, 32-33, 34, 36, 38 | `01 f4`, `00 7c`, `50`, `01`, `01` | 500, 124, 80, 1, 1; constant | Not decoded |

Only bytes 27-28 changed across the six frames (230.0 to 232.0 °C).

### Fan-only capture, 2026-12-08

Same heater, about 25 minutes later, running in fan only. The link was
held for 126.7 s and 126 status frames were logged while the owner
stepped the fan level on the heater's controller. Frames written: the PIN
frame once, and the query below every 5 s. Nothing else.

**Holding the link.** The query is data point `0A0A` with the local time
as payload (hour, minute, second, ISO weekday 1-7, then `00`), built as
upstream does (lines 2507-2549), sent every 5 s (upstream's interval for
Hcalory):

```
00 02 00 01 00 01 00 0a 0a 00 00 05 10 37 1d 02 00 75
```

That is 16:55:29 on a Tuesday. The heater sends no reply frame to it, but
the link stays up, and status keeps arriving about once a second, with an
extra frame within 0.2 s of a value changing. Whether the heater's clock
is actually set by it was not observable.

First frame of the capture:

```
00 01 00 01 00 01 00 23 03 00 00 1e ff ff 01 f4 00 00 00 00 c1 03 05 02
01 04 00 03 5c 00 02 b2 00 7c 50 00 01 01 01 00 00 00 c6
```

| Field | Bytes | Seen | Reading | How sure |
| --- | --- | --- | --- | --- |
| State | 20 | `c1` throughout | high nibble C = fan only | Sure |
| Mode | 21 | `03` throughout | 3 while in fan only | Sure for this heater |
| Fan level | 22 | `05`, then `06` to `0a` one step at a time, then down to `02` | the fan level, 1 to 10 | Sure: it followed presses on the controller |
| Supply voltage | 24-25 | `01 04` and `00 fa` | 26.0 V and 25.0 V | Scale confirmed: tenths of a volt, the owner's system is 24 V |
| Body temperature | 27-28 | 860 falling to 750 | 86.0 falling to 75.0 °F, cooling after the earlier heating | Sure |
| Cabin temperature | 30-31 | 690, 680, 700 | 69.0, 68.0, 70.0 °F | Sure |
| Unit flag | 37 | `01` (it was `00` in the first capture) | Fahrenheit | Sure: confirmed by the owner |

Every other byte was constant, including the unknowns at 14-15, 32-33,
34, 36 and 38.

**Unit flag.** Byte 37 was `00` in the first capture, when the cabin read
21.0, and `01` in this one, when it read 69.0 (20.6 °C). The owner
confirmed switching the controller to Fahrenheit between the two
captures. So byte 37 = 1 means Fahrenheit, and the temperatures in the
frame are then in Fahrenheit too: the body temperature here was 86.0
falling to 75.0 °F. A driver has to convert them, since the library works
in Celsius.

**Disagreements found**

- Upstream's docstring (line 2151) calls the voltage little-endian; its
  code and the data are big-endian.
- Le'Casa's earlier notes had the frame template one byte short and said
  the module usually advertises no name. Both are wrong for this heater.

## Open questions

Commands are to be learned by recording the maker's app with Android's
Bluetooth HCI snoop log while it is used, not by decompiling the app, so
that this library's sources stay captures and other people's open code.

- **Fan level command.** The status byte is known; the command that
  sets the fan level is not.
- **Clock.** Whether the `0A0A` query really sets the heater's clock.
- **Other states.** Off, temperature mode, cooling down and a fault have
  not been captured.
- **Commands.** `0E04` (button), `0607` (level) and `0706` (target and
  unit) are from upstream only; none has been sent.
- **Wrong PIN.** Behaviour with a refused PIN has not been tested.

## Leads, not yet checked here

- An older module type uses service `0xFFF0`, which other brands'
  modules share (survey and upstream).
- The survey lists nine Hcalory variants in upstream; only this one has
  been looked at.
- Error table: see `README.md` in this folder.
