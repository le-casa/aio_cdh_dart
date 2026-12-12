# Test vectors

Real frames captured from real heaters, one folder per protocol family.
They are what a parser or a command builder is tested against, and the
examples the protocol notes in `docs/protocols/` quote.

## What is here

`hcalory/status_frames.json`: 32 status frames from the project owner's
24 V Hcalory heater, covering every state seen: off, standby after an auto
stop, each start-up step, heating in temperature and in gear mode, each
shut-down step, fan only, Fahrenheit, feet, plateau mode on and off, an
altitude offset of each sign, and a fault with each of the two codes
seen, 8 and 10. Three more are the frames around a fault: the single
shut-down frame that came between heating and the second E08 fault, and
the frames either side of a fault clearing. Each has a label, when it was
captured, which capture it is from, the hex, and the values a parser
should produce. The five fault frames also give `faultCode`.

`hcalory/command_frames.json`: one example of each command the maker's
app sent to that heater, with the heater's reply where there was one, and
the on button (`02`), which only Le'Fuego has sent.

## Where they came from

All from one heater, 2026-12-08 to 2026-12-11:

- `snoop`: the phone's Bluetooth snoop log while the maker's app was
  connected to the heater, 2026-12-08 and 12-09;
- `app-log`: the maker's app's own log of the frames it received;
- `direct`: a computer connected to the heater, sending only the PIN and a
  clock message;
- `snoop-driver`: the phone's Bluetooth snoop log while Le'Fuego, which
  uses this library's driver, was connected, 2026-12-10 and 12-11. The
  fault frames and the on button are from it. The heater's controller
  showed E08 during the first fault; its display was not checked while
  the heater sent code 10.

The raw logs are not in this repository. Frames are copied byte for byte;
nothing here is made up or edited. None of them carries a device address,
a name or a serial number.

## Format

Each file is a JSON object with `family`, a `description`, the `checksum`
rule and a `frames` list. `hex` is the whole frame as lower-case hex with
no spaces. In the status file, `decoded` gives temperatures in the frame's
own `temperatureUnit`, and altitude and offset in its `heightUnit`; a
driver converts to Celsius and metres afterwards.

`test/vectors_test.dart` checks every frame here against the length and
checksum rules in `docs/protocols/hcalory.md`, with no driver code. The
tests in `test/drivers/hcalory/` then run the driver against them: every
status frame through the parser, and every command frame rebuilt byte for
byte by the encoder.
