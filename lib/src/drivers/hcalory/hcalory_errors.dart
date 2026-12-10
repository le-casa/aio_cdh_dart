// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import '../../model/heater_error.dart';

/// The Hcalory fault codes, E01 to E11, and the kind of fault each is.
///
/// Source only: the table in `docs/protocols/README.md`, whose eleven codes
/// are in Spettacolo83/homeassistant-diesel-heater, `const.py`, commit
/// `abd04f7e`. No fault has been captured on a heater, so neither the codes
/// nor their meanings are checked. That file itself says the meanings are
/// not established by the maker's app, only the codes E01 to E11, so an app
/// should show [HeaterError.displayCode] and treat the category as a guess.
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
/// table writes it. A code outside the table gets
/// [HeaterErrorCategory.unknown]. No maker's wording is known, so
/// [HeaterError.vendorLabel] is left out.
HeaterError hcaloryError(int code) => HeaterError(
  category: _categories[code] ?? HeaterErrorCategory.unknown,
  rawCode: code,
  displayCode: 'E${code.toString().padLeft(2, '0')}',
);
