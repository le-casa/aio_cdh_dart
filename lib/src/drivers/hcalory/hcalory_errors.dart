// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import '../../model/heater_error.dart';

/// The Hcalory fault codes and the kind of fault each is.
///
/// Codes 1 to 10 are the maker's own table: Hcalory's product manual for
/// the M98 heater (2022), section 7, "Description of LCD E code display",
/// written out in `docs/protocols/README.md`. That manual is for another
/// model than the heater the captures come from, so the table is taken to
/// hold across Hcalory's heaters and is checked on hardware for one code
/// only: on 2026-12-11 the heater sent code 8 while its controller showed
/// E08, the manual calls E-08 "Extinguished", and the heater's owner reads
/// that fault as a flame-out. Code 10 was on the wire twice the same day,
/// each time at the end of a start that never lit, which is what the
/// manual gives for E-10; the controller's display was not checked for it.
/// The other codes have not been seen.
///
/// Codes 1 and 2 are both a supply voltage out of range, 1 on a 12 V
/// heater and 2 on a 24 V one, above or below; the code does not say
/// which way.
///
/// Code 11 is not in the manual. It is a carbon monoxide alarm in
/// Spettacolo83/homeassistant-diesel-heater, `const.py`, commit
/// `abd04f7e`: source only. That file's names for 1 to 10 differ from the
/// manual's and are not used; it says itself that they are older names
/// the maker's app does not establish.
///
/// Other protocol families number their faults differently; this table is
/// for Hcalory alone.
const Map<int, HeaterErrorCategory> _categories = {
  1: HeaterErrorCategory.voltage,
  2: HeaterErrorCategory.voltage,
  3: HeaterErrorCategory.glowPlug,
  4: HeaterErrorCategory.fuelPump,
  5: HeaterErrorCategory.overheat,
  6: HeaterErrorCategory.fan,
  7: HeaterErrorCategory.communication,
  8: HeaterErrorCategory.flameOut,
  9: HeaterErrorCategory.sensor,
  10: HeaterErrorCategory.ignitionFailure,
  11: HeaterErrorCategory.carbonMonoxide,
};

/// The [HeaterError] for an Hcalory fault [code].
///
/// The display code is `E` and the number in two digits, as the heater's
/// controller showed code 8 (hardware, 2026-12-11). A code outside the
/// table gets [HeaterErrorCategory.unknown]. [HeaterError.vendorLabel] is
/// left out: the manual's wording is in `docs/protocols/README.md`.
HeaterError hcaloryError(int code) => HeaterError(
  category: _categories[code] ?? HeaterErrorCategory.unknown,
  rawCode: code,
  displayCode: 'E${code.toString().padLeft(2, '0')}',
);
