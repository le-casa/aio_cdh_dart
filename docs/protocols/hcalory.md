# Hcalory

What is known about Hcalory's own Bluetooth module, and how well. See
`README.md` in this folder for what "hardware", "source" and "lead" mean.

Upstream source referred to below:
[Spettacolo83/homeassistant-diesel-heater](https://github.com/Spettacolo83/homeassistant-diesel-heater)
(MIT), commit `abd04f7e`, file
`diesel_heater_ble/src/diesel_heater_ble/protocol.py`.

## Checked on hardware

### Fan only has its own 1 to 10 level

Hardware, project owner's heater, 2026-12-08, seen on the heater's own
controls. Turning the fan on presents a 1 to 10 level setting even when
the heating mode is set to temperature. So the fan-only level is separate
from the heating mode and from the heating level.

Not yet seen over Bluetooth: which command sets it and which status byte
reports it. Upstream expects state nibble `C` and mode `3` in fan only,
and marks its ventilation command "unverified".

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
| Level or target | 22 | `01` | level 1 | To be confirmed against the display |
| Auto start/stop | 23 | `02` | disabled | Upstream only |
| Supply voltage | 24-25 | `01 04` | 260, big-endian. 26.0 V if tenths of a volt | Scale not confirmed: 26.0 V only makes sense on a 24 V system |
| Body temperature | 26 sign, 27-28 | `00 08 fc` | 230.0 °C | Plausible for a running burner |
| Cabin temperature | 29 sign, 30-31 | `00 00 d2` | 21.0 °C | Sure |
| Unit flag | 37 | `00` | Celsius | Only one value seen |
| CO reading | 12-13 | `ff ff` | probably "no sensor" | Guess |
| Altitude mode | 18 | `00` | off | Guess |
| Unknown | 14-15, 32-33, 34, 36, 38 | `01 f4`, `00 7c`, `50`, `01`, `01` | 500, 124, 80, 1, 1; constant | Not decoded |

Only bytes 27-28 changed across the six frames (230.0 to 232.0 °C).

**Disagreements found**

- Upstream's docstring (line 2151) calls the voltage little-endian; its
  code and the data are big-endian.
- Le'Casa's earlier notes had the frame template one byte short and said
  the module usually advertises no name. Both are wrong for this heater.

## Open questions

- **Holding the link.** Upstream's status query is data point `0A0A`,
  and its payload carries the time of day and weekday, which the heater
  uses to set its clock (upstream lines 2413-2418, 2507-2549). It is
  what the maker's app sends, but it is not a pure read, so it has not
  been sent yet.
- **Voltage scale.** Needs the supply voltage read from the controller's
  display, or a meter, at the same moment as a capture.
- **Fan-only level.** Capture status in fan only at several levels. Byte
  22 is the first place to look, then the unknown bytes.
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
