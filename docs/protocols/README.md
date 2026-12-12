# Protocol notes

One file per protocol family. Each fact carries its source and how far it
has been checked:

- **Hardware:** seen on a real heater, with the date and who checked.
- **Capture:** read from captured frames, with the date. The frames quoted
  as examples are kept in `test/vectors/`; raw logs are not kept here.
- **Source:** taken from someone else's code or documentation, not yet
  checked here.
- **Lead:** from Le'Casa's earlier attempt or a single unconfirmed report.

The survey behind these notes is `../research/ble-protocols-and-flutter-plan.md`.

## Error codes differ by family

Do not share one error table across families. Two tables are in play so
far, and they disagree on almost every number.

**Hcalory** (source: the same eleven codes are in
[Spettacolo83/homeassistant-diesel-heater](https://github.com/Spettacolo83/homeassistant-diesel-heater),
`const.py`, commit `abd04f7e`). That file itself says the maker's app
establishes only the codes E01 to E11 and not these meanings, which it
keeps as older names. One fault has been captured here (2026-12-11): the
heater sent code 8 and its controller showed E08, which checks that
number and nothing about what it means; see "A fault" in `hcalory.md`.
No other code has been seen. The Hcalory driver maps each code to a kind
of fault by this table, so treat the kind as a guess and the code as the
thing to show:

| Code | Meaning |
| --- | --- |
| E01 | Ignition failure |
| E02 | Flame out |
| E03 | Overheating |
| E04 | Fan fault |
| E05 | Fuel pump fault |
| E06 | Sensor fault |
| E07 | Low voltage |
| E08 | High voltage |
| E09 | Communication fault |
| E10 | Carbon monoxide high |
| E11 | Carbon monoxide critical |

**AA66 frames and the Vevor-style display** (source: the survey; it
confirms only 1 = voltage, 8 = lack of fuel and 10 = startup failure, and
says the mapping to the display's E-codes was derived by comparison and
needs a hardware check). The rest of this table is the commonly published
one and is unconfirmed:

| Code | Meaning |
| --- | --- |
| E01 | Supply voltage too low |
| E02 | Supply voltage too high |
| E03 | Glow plug fault |
| E04 | Fuel pump fault |
| E05 | Overheating |
| E06 | Fan motor fault |
| E07 | Communication fault |
| E08 | Flame out or no fuel |
| E09 | Temperature sensor fault |
| E10 | Failed to start |

AA55 frames use a third numbering (1 = startup failure, 2 = lack of fuel,
3 = supply voltage, per the survey).

The Le'Fuego prototype currently steps through the second table for every
heater. It needs to pick the table from the heater's family.
