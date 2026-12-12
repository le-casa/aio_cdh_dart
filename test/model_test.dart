// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'package:aio_cdh_dart/aio_cdh_dart.dart';
import 'package:test/test.dart';

void main() {
  const error = HeaterError(
    category: HeaterErrorCategory.flameOut,
    rawCode: 8,
    displayCode: 'E08',
    vendorLabel: 'Flame out',
  );

  HeaterState full() => const HeaterState(
    phase: RunPhase.running,
    rawPhase: 5,
    heatingMode: HeatingMode.temperature,
    heatingLevel: 6,
    targetTemperature: 21,
    fanLevel: 5,
    cabinTemperature: 18.5,
    bodyTemperature: 164,
    supplyVoltage: 13.1,
    altitude: 310,
    carbonMonoxide: 3,
    error: error,
  );

  group('HeaterState', () {
    test('needs only a phase, and leaves the rest null', () {
      const state = HeaterState(phase: RunPhase.off);
      expect(state.phase, RunPhase.off);
      expect(state.rawPhase, isNull);
      expect(state.heatingMode, isNull);
      expect(state.heatingLevel, isNull);
      expect(state.targetTemperature, isNull);
      expect(state.fanLevel, isNull);
      expect(state.cabinTemperature, isNull);
      expect(state.bodyTemperature, isNull);
      expect(state.supplyVoltage, isNull);
      expect(state.altitude, isNull);
      expect(state.carbonMonoxide, isNull);
      expect(state.error, isNull);
    });

    test('states with the same values are equal and hash the same', () {
      // Built at run time so the two are not one canonical constant.
      final a = full().copyWith();
      final b = full().copyWith();
      expect(identical(a, b), isFalse);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('a difference in any one field makes states unequal', () {
      final base = full();
      final changed = [
        base.copyWith(phase: RunPhase.off),
        base.copyWith(rawPhase: 6),
        base.copyWith(heatingMode: HeatingMode.level),
        base.copyWith(heatingLevel: 7),
        base.copyWith(targetTemperature: 22),
        base.copyWith(fanLevel: 6),
        base.copyWith(cabinTemperature: 19),
        base.copyWith(bodyTemperature: 165),
        base.copyWith(supplyVoltage: 13.2),
        base.copyWith(altitude: 311),
        base.copyWith(carbonMonoxide: 4),
        base.copyWith(
          error: const HeaterError(
            category: HeaterErrorCategory.overheat,
            rawCode: 3,
            displayCode: 'E03',
          ),
        ),
      ];
      for (final state in changed) {
        expect(state, isNot(base));
      }
    });

    test('copyWith with nothing given keeps every field', () {
      expect(full().copyWith(), full());
    });

    test('copyWith replaces only the fields given', () {
      final next = full().copyWith(
        phase: RunPhase.coolingDown,
        bodyTemperature: 96,
      );
      expect(next.phase, RunPhase.coolingDown);
      expect(next.bodyTemperature, 96);
      expect(
        next.copyWith(phase: RunPhase.running, bodyTemperature: 164),
        full(),
      );
    });

    test('copyWith sets a field to null when null is given', () {
      final cleared = full().copyWith(
        rawPhase: null,
        heatingMode: null,
        heatingLevel: null,
        targetTemperature: null,
        fanLevel: null,
        cabinTemperature: null,
        bodyTemperature: null,
        supplyVoltage: null,
        altitude: null,
        carbonMonoxide: null,
        error: null,
      );
      expect(cleared, const HeaterState(phase: RunPhase.running));
    });

    test('toString names the phase', () {
      expect(full().toString(), contains('RunPhase.running'));
    });
  });

  group('HeaterError', () {
    test('has value equality', () {
      HeaterError make({
        HeaterErrorCategory category = HeaterErrorCategory.flameOut,
        int rawCode = 8,
        String displayCode = 'E08',
        String? vendorLabel = 'Flame out',
      }) => HeaterError(
        category: category,
        rawCode: rawCode,
        displayCode: displayCode,
        vendorLabel: vendorLabel,
      );

      expect(make(), error);
      expect(make().hashCode, error.hashCode);
      expect(make(category: HeaterErrorCategory.unknown), isNot(error));
      expect(make(rawCode: 2), isNot(error));
      expect(make(displayCode: 'E-08'), isNot(error));
      expect(make(vendorLabel: null), isNot(error));
    });
  });

  group('ranges', () {
    test('LevelRange includes both ends', () {
      const range = LevelRange(1, 10);
      expect(range.contains(0), isFalse);
      expect(range.contains(1), isTrue);
      expect(range.contains(10), isTrue);
      expect(range.contains(11), isFalse);
      expect(LevelRange(1, 5 + 5), range);
      expect(const LevelRange(1, 9), isNot(range));
    });

    test('TemperatureRange includes both ends and refuses NaN', () {
      const range = TemperatureRange(8, 32);
      expect(range.contains(7.9), isFalse);
      expect(range.contains(8), isTrue);
      expect(range.contains(32), isTrue);
      expect(range.contains(32.1), isFalse);
      expect(range.contains(double.nan), isFalse);
      expect(TemperatureRange(8, 30.0 + 2), range);
      expect(const TemperatureRange(8, 30), isNot(range));
    });
  });

  group('HeaterCapabilities', () {
    test('derives the heating modes from the ranges', () {
      expect(const HeaterCapabilities().heatingModes, isEmpty);
      expect(
        const HeaterCapabilities(levelRange: LevelRange(1, 6)).heatingModes,
        {HeatingMode.level},
      );
      expect(
        const HeaterCapabilities(
          targetTemperatureRange: TemperatureRange(8, 32),
        ).heatingModes,
        {HeatingMode.temperature},
      );
      expect(FakeHeater.defaultCapabilities.heatingModes, {
        HeatingMode.level,
        HeatingMode.temperature,
      });
    });

    test('says whether a fan level exists', () {
      expect(const HeaterCapabilities(ventilation: true).hasFanLevel, isFalse);
      expect(FakeHeater.defaultCapabilities.hasFanLevel, isTrue);
    });

    test('refuses a fan level without ventilation', () {
      expect(
        () => HeaterCapabilities(fanLevelRange: LevelRange(1, 10)),
        throwsA(isA<AssertionError>()),
      );
    });

    test('has value equality', () {
      HeaterCapabilities make({int maxLevel = 10, bool fan = true}) =>
          HeaterCapabilities(
            levelRange: LevelRange(1, maxLevel),
            targetTemperatureRange: const TemperatureRange(8, 32),
            ventilation: true,
            fanLevelRange: fan ? const LevelRange(1, 10) : null,
          );

      expect(make(), FakeHeater.defaultCapabilities);
      expect(make().hashCode, FakeHeater.defaultCapabilities.hashCode);
      expect(make(maxLevel: 6), isNot(FakeHeater.defaultCapabilities));
      expect(make(fan: false), isNot(FakeHeater.defaultCapabilities));
    });

    test('has no restart hold-off unless one is given', () {
      expect(const HeaterCapabilities().restartHoldOff, isNull);
      expect(FakeHeater.defaultCapabilities.restartHoldOff, isNull);
      expect(
        const HeaterCapabilities(restartHoldOff: Duration(seconds: 90))
            .restartHoldOff,
        const Duration(seconds: 90),
      );
    });

    test('the restart hold-off is part of equality and of toString', () {
      const none = HeaterCapabilities(levelRange: LevelRange(1, 10));
      const held = HeaterCapabilities(
        levelRange: LevelRange(1, 10),
        restartHoldOff: Duration(seconds: 90),
      );
      expect(held, isNot(none));
      expect(
        held,
        const HeaterCapabilities(
          levelRange: LevelRange(1, 10),
          restartHoldOff: Duration(seconds: 90),
        ),
      );
      expect(
        held.hashCode,
        const HeaterCapabilities(
          levelRange: LevelRange(1, 10),
          restartHoldOff: Duration(seconds: 90),
        ).hashCode,
      );
      expect(
        held,
        isNot(
          const HeaterCapabilities(
            levelRange: LevelRange(1, 10),
            restartHoldOff: Duration(seconds: 91),
          ),
        ),
      );
      expect(held.toString(), contains('restartHoldOff: 0:01:30.000000'));
      expect(none.toString(), contains('restartHoldOff: null'));
    });

    test('a restart hold-off does not make validate turn a start down', () {
      const held = HeaterCapabilities(
        levelRange: LevelRange(1, 10),
        restartHoldOff: Duration(seconds: 90),
      );
      expect(() => held.validate(const StartHeating()), returnsNormally);
    });
  });

  group('HeaterCommand', () {
    test('commands with the same values are equal', () {
      expect(StartHeating(), const StartHeating());
      expect(StopHeater(), const StopHeater());
      expect(StartVentilation(), const StartVentilation());
      expect(
        SetHeatingMode(HeatingMode.values.first),
        const SetHeatingMode(HeatingMode.level),
      );
      expect(SetHeatingLevel(2 + 1), const SetHeatingLevel(3));
      expect(SetTargetTemperature(20.0 + 1), const SetTargetTemperature(21));
      expect(SetFanLevel(2 + 1), const SetFanLevel(3));
    });

    test('commands of different kinds or values are not equal', () {
      expect(const StartHeating(), isNot(const StartVentilation()));
      expect(const StopHeater(), isNot(const StartHeating()));
      expect(const SetHeatingLevel(3), isNot(const SetFanLevel(3)));
      expect(const SetHeatingLevel(3), isNot(const SetHeatingLevel(4)));
      expect(
        const SetHeatingMode(HeatingMode.level),
        isNot(const SetHeatingMode(HeatingMode.temperature)),
      );
      expect(
        const SetTargetTemperature(21),
        isNot(const SetTargetTemperature(22)),
      );
    });
  });

  group('HeaterDescription', () {
    test('has value equality', () {
      HeaterDescription make(String family, String name) =>
          HeaterDescription(family: family, displayName: name);

      expect(make('fake', 'Demo heater'), make('fake', 'Demo heater'));
      expect(
        make('fake', 'Demo heater'),
        isNot(make('hcalory', 'Demo heater')),
      );
      expect(make('fake', 'Demo heater'), isNot(make('fake', 'Bus heater')));
    });
  });
}
