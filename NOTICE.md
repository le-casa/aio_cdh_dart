# Third-party notices

aio_cdh_dart contains no third-party code. This file lists the open-source
projects whose published protocol knowledge was used or compared against,
with the licence found in each repository, and what was taken.

Only facts about the protocol were taken: which byte means what, which
command does what. No code was copied or translated. Each fact is marked in
`docs/protocols/` with the project it came from, and is checked against a
capture of a real heater before a driver relies on it.

| Project | Licence | Read at | What was taken |
| --- | --- | --- | --- |
| [Spettacolo83/homeassistant-diesel-heater](https://github.com/Spettacolo83/homeassistant-diesel-heater) | MIT, Copyright (c) 2025 Sebastian Majchrzak | commit `abd04f7e` | Hcalory protocol facts, for comparison with captures: the frame and checksum rule, status field positions, button codes, the PIN and clock messages, value limits, the fault-code list. See `docs/protocols/hcalory.md`. |
| [JC-Conner/hcalory-ble](https://github.com/JC-Conner/hcalory-ble) | MIT, Copyright (c) 2024 Evan Foster, Copyright (c) 2026 JC-Conner | commit `7e045400` | Hcalory protocol facts, for comparison with captures: state and mode values, button codes, status field positions. See `docs/protocols/hcalory.md`. |

The survey in `docs/research/` cites further projects as reading; nothing
from them is used in the library or its protocol notes yet. They are added
here when that changes.

Runtime and development dependencies are listed in `pubspec.yaml` and carry
their own licences.
