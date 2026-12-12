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

**Hcalory** (source: codes 1 to 10 are the maker's own table, from
Hcalory's product manual for the M98 heater, 2022, section 7,
"Description of LCD E code display":
<https://cdn.shopify.com/s/files/1/0565/0507/3707/files/Hcalory-M98-Product-Manual.pdf>).
That manual is for another model than the heater the captures come from,
so the table is taken to hold across Hcalory's heaters. One code is
checked on hardware (2026-12-11): the heater sent code 8, its controller
showed E08, and its owner reads that fault as a flame-out, as the manual
does. A second has been seen on the wire (capture, 2026-12-11): the
heater sent code 10 twice, each time at the end of a start that tried to
light twice and never warmed, which is what the manual gives for E10.
The controller's display was not checked while it sent code 10, so that
it showed E10 is not confirmed. See "A fault" in `hcalory.md`. No other
code has been seen.

| Code | The manual's wording | The driver's kind of fault |
| --- | --- | --- |
| E01 | 12 V model: voltage higher than 18 V or lower than 10 V | Supply voltage out of range |
| E02 | 24 V model: voltage higher than 32 V or lower than 20 V | Supply voltage out of range |
| E03 | Glow plug short circuit or open circuit | Glow plug |
| E04 | Oil pump short circuit or open circuit | Fuel pump |
| E05 | The temperature of the shell is high, exceeding 260 °C | Overheating |
| E06 | Fan short circuit, open circuit, or fan magnet too far from the Hall sensor | Fan |
| E07 | The controller has detected a wiring harness connection failure | Communication |
| E08 | Extinguished: out of fuel, pump fault, air in the fuel line, or blocked intake or exhaust | Flame out |
| E09 | Case sensor short circuit or open circuit | Sensor |
| E10 | Ignition failure: failed to start after two tries | Failed start |
| E11 | Not in the manual | Carbon monoxide alarm |

E11 is source only: it is a carbon monoxide alarm in
[Spettacolo83/homeassistant-diesel-heater](https://github.com/Spettacolo83/homeassistant-diesel-heater),
`const.py`, commit `abd04f7e`. That file's names for codes 1 to 10 differ
from the manual's (it has 8 as high voltage) and are not used here; it
says itself that they are older names the maker's app does not establish.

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
