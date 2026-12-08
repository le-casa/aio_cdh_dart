# Hcalory

## Checked on hardware

**Fan only has its own 1 to 10 level** (hardware, project owner's Hcalory
heater, 2026-12-08). Turning the fan on presents a 1 to 10 level setting
even when the heating mode is set to temperature. So fan-only level is
separate from the heating mode and from the heating level.

Still to find out:

- which command sets the fan level, and which status byte reports it;
- its range and step on other Hcalory models;
- whether the level is remembered between fan sessions.

## Leads, not yet checked here

From Le'Casa's earlier attempt (`docs/heater.md` and
`lib/drivers/hcalory_protocol.dart` in that repository). It is a first
try; nothing below counts until it is re-checked against the heater.

- The heater's own Bluetooth module (called "MVP2" in the maker's app)
  exposes service `0xBD39`, takes commands on `0xBDF7` written without
  response, and notifies replies and status on `0xBDF8`. It usually
  advertises no name.
- An older module ("MVP1") uses service `0xFFF0`, which other brands'
  modules share.
- Frame: `00 0k 00 01 00 01 <dp hi> <dp lo> 00 00 <len> <payload> <sum>`,
  with `k` = 2 command, 3 reply, 1 pushed status, and the sum taken over
  bytes 8 onwards.
- Nothing is answered until a 4-digit PIN is sent (data point `0A0C`).
  The owner's heater is reported to take `0000`.
- Data points: `0E04` button (off, on, up, down, thermostat mode, level
  mode), `0607` level, `0706` thermostat target and unit, `2303` pushed
  status.
- Status: state in the high nibble of byte 20, where `C` is reported to
  mean fan only; mode at byte 21; "level, target or fault code" at byte
  22. If that is right, byte 22 is the first place to look for the fan
  level.
- Error table: see `README.md` in this folder.

The survey (`../research/ble-protocols-and-flutter-plan.md`) lists nine
Hcalory variants in the reference Home Assistant integration; only this
one module has been looked at.
