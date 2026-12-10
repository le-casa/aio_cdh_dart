// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'package:aio_cdh_dart/aio_cdh_dart.dart';
import 'package:test/test.dart';

/// The digits in these names are made up. The captured advertisements had
/// the name `Heater` followed by four digits.
void main() {
  group('scoreHcaloryAdvertisement', () {
    test('the service and the name together score the most', () {
      expect(
        scoreHcaloryAdvertisement(
          serviceUuids: ['0000bd39-0000-1000-8000-00805f9b34fb'],
          localName: 'Heater1234',
        ),
        hcaloryAdvertisementMaxScore,
      );
      expect(hcaloryAdvertisementMaxScore, 100);
    });

    test('the service alone is nearly as sure', () {
      // Capture: 17 of 348 advertisements carried no name.
      expect(scoreHcaloryAdvertisement(serviceUuids: ['bd39']), 90);
      expect(
        scoreHcaloryAdvertisement(serviceUuids: ['bd39'], localName: 'Stove'),
        90,
      );
    });

    test('the name alone is a weak sign', () {
      expect(scoreHcaloryAdvertisement(localName: 'Heater0042'), 30);
      expect(
        scoreHcaloryAdvertisement(
          serviceUuids: ['0000fff0-0000-1000-8000-00805f9b34fb'],
          localName: 'Heater0042',
        ),
        30,
      );
    });

    test('neither is not an Hcalory heater', () {
      expect(scoreHcaloryAdvertisement(), 0);
      expect(scoreHcaloryAdvertisement(localName: 'Air Heater'), 0);
      expect(
        scoreHcaloryAdvertisement(
          serviceUuids: [
            '0000fff0-0000-1000-8000-00805f9b34fb',
            '0000ffe0-0000-1000-8000-00805f9b34fb',
            '0000180a-0000-1000-8000-00805f9b34fb',
          ],
        ),
        0,
      );
    });

    test('the service is found in any usual spelling', () {
      for (final uuid in [
        'bd39',
        'BD39',
        '0xBD39',
        '0xbd39',
        '0000bd39',
        '0000BD39-0000-1000-8000-00805F9B34FB',
        ' 0000bd39-0000-1000-8000-00805f9b34fb ',
      ]) {
        expect(
          scoreHcaloryAdvertisement(serviceUuids: [uuid]),
          90,
          reason: uuid,
        );
      }
    });

    test('the service is found among others', () {
      expect(
        scoreHcaloryAdvertisement(
          serviceUuids: {'180a', '0000bd39-0000-1000-8000-00805f9b34fb'},
        ),
        90,
      );
    });

    test('a UUID that only contains bd39 does not count', () {
      for (final uuid in [
        'bd390000-0000-1000-8000-00805f9b34fb',
        '0000bd39-0000-1000-8000-000000000000',
        '0000bd3a-0000-1000-8000-00805f9b34fb',
        'bd3',
        '',
      ]) {
        expect(
          scoreHcaloryAdvertisement(serviceUuids: [uuid]),
          0,
          reason: uuid,
        );
      }
    });

    test('the name must be Heater and exactly four digits', () {
      for (final name in [
        'Heater',
        'Heater123',
        'Heater12345',
        'heater1234',
        'Heater1234-AABBCCDDEEFF',
        'Heater12a4',
        ' Heater1234',
        'MyHeater1234',
        '',
      ]) {
        expect(scoreHcaloryAdvertisement(localName: name), 0, reason: name);
      }
    });

    test('the GATT constants name the same service', () {
      expect(
        scoreHcaloryAdvertisement(serviceUuids: [HcaloryGatt.service]),
        90,
      );
      expect(HcaloryGatt.write, HcaloryGatt.notify);
      expect(HcaloryGatt.alternativeWrite, isNot(HcaloryGatt.notify));
    });
  });
}
