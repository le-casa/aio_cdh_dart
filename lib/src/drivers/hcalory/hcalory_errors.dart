// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import '../../model/heater_error.dart';

/// The Hcalory fault codes, E01 to E11, and the kind of fault each is.
///
/// Source only: the table in `docs/protocols/README.md`, whose eleven codes
/// are in Spettacolo83/homeassistant-diesel-heater, `const.py`, commit
/// `abd04f7e`. That file itself says the meanings are not established by
/// the maker's app, only the codes E01 to E11, so an app should show
/// [HeaterError.displayCode] and treat the category as a guess.
///
/// One fault has been captured (2026-12-11): the heater sent code 8 while
/// its controller showed E08. That checks the number and the way it is
/// written for that one code. It does not check what any code means: what
/// had gone wrong was not established, and the capture starts hours after
/// the fault. The other ten codes have not been seen.
///
/// Other protocol families number their faults differently; this table is
/// for Hcalory alone.
const Map<int, HeaterErrorCategory> _categories = {
  1: HeaterErrorCategory.ignitionFailure,
  2: HeaterErrorCategory.flameOut,
  3: HeaterErrorCategory.overheat,
  4: HeaterErrorCategory.fan,
  5: HeaterErrorCategory.fuelPump,
  6: HeaterErrorCategory.sensor,
  7: HeaterErrorCategory.voltageLow,
  8: HeaterErrorCategory.voltageHigh,
  9: HeaterErrorCategory.communication,
  10: HeaterErrorCategory.carbonMonoxide,
  11: HeaterErrorCategory.carbonMonoxide,
};

/// The [HeaterError] for an Hcalory fault [code].
///
/// The display code is `E` and the number in two digits, as the Hcalory
/// table writes it and as the heater's controller showed code 8 (hardware,
/// 2026-12-11). A code outside the table gets
/// [HeaterErrorCategory.unknown]. No maker's wording is known, so
/// [HeaterError.vendorLabel] is left out.
HeaterError hcaloryError(int code) => HeaterError(
  category: _categories[code] ?? HeaterErrorCategory.unknown,
  rawCode: code,
  displayCode: 'E${code.toString().padLeft(2, '0')}',
);
