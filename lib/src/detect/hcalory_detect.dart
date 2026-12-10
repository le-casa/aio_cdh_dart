// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

/// The highest score [scoreHcaloryAdvertisement] gives.
const int hcaloryAdvertisementMaxScore = 100;

final RegExp _name = RegExp(r'^Heater[0-9]{4}$');

/// How much an advertisement looks like an Hcalory heater: 0 when it does
/// not, up to [hcaloryAdvertisementMaxScore] when it surely does.
///
/// This is the first of the three detection stages (advertisement, GATT
/// layout, read-only probe) and covers this one family. Scores from
/// different families are meant to be compared, the highest winning.
///
/// [serviceUuids] are the advertised service UUIDs in any usual spelling:
/// `bd39`, `0xBD39`, or the full 128-bit form, in either case. [localName]
/// is the advertised local name, when there is one.
///
/// | Score | What was advertised |
/// | --- | --- |
/// | 100 | service `0xBD39` and the name `Heater` with four digits |
/// | 90 | service `0xBD39` |
/// | 30 | the name alone |
/// | 0 | neither |
///
/// Capture, direct, 2026-12-08 (348 advertisements of one heater): every
/// one carried service `0xBD39`, and 331 carried a local name of `Heater`
/// followed by four digits. The service counts for most because the name
/// was missing from some advertisements and is a plain word: the survey in
/// `docs/research/` reports the same pattern on other families. A name
/// with anything after the four digits scores 0.
///
/// An older Hcalory module is said to use service `0xFFF0`
/// (Spettacolo83/homeassistant-diesel-heater and JC-Conner/hcalory-ble;
/// not seen here). It scores 0: this driver has only been checked against
/// the `0xBD39` module.
int scoreHcaloryAdvertisement({
  Iterable<String> serviceUuids = const [],
  String? localName,
}) {
  final service = serviceUuids.any(_isHcaloryService);
  final name = localName != null && _name.hasMatch(localName);
  if (service) return name ? hcaloryAdvertisementMaxScore : 90;
  return name ? 30 : 0;
}

/// Whether [uuid] is the 16-bit service `0xBD39`, written short or as a
/// full Bluetooth base UUID.
bool _isHcaloryService(String uuid) {
  var text = uuid.trim().toLowerCase();
  if (text.startsWith('0x')) text = text.substring(2);
  return text == 'bd39' ||
      text == '0000bd39' ||
      text == '0000bd39-0000-1000-8000-00805f9b34fb';
}
