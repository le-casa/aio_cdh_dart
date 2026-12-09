// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'package:aio_cdh_dart/aio_cdh_dart.dart';
import 'package:test/test.dart';

Matcher rejects(HeaterCommand command, CommandRejection reason) => throwsA(
  isA<CommandRejectedException>()
      .having((e) => e.command, 'command', command)
      .having((e) => e.reason, 'reason', reason)
      .having((e) => e.message, 'message', isNotEmpty),
);

void main() {
  const all = HeaterCapabilities(
    levelRange: LevelRange(1, 10),
    targetTemperatureRange: TemperatureRange(8, 32),
    ventilation: true,
    fanLevelRange: LevelRange(1, 5),
  );
  const nothing = HeaterCapabilities();
  const levelOnly = HeaterCapabilities(levelRange: LevelRange(1, 6));
  const temperatureOnly = HeaterCapabilities(
    targetTemperatureRange: TemperatureRange(5, 35),
  );
  const fanWithoutLevel = HeaterCapabilities(
    levelRange: LevelRange(1, 6),
    ventilation: true,
  );

  group('StartHeating', () {
    test('is allowed with any heating mode', () {
      all.validate(const StartHeating());
      levelOnly.validate(const StartHeating());
      temperatureOnly.validate(const StartHeating());
    });

    test('is unsupported with no heating mode', () {
      expect(
        () => nothing.validate(const StartHeating()),
        rejects(const StartHeating(), CommandRejection.unsupported),
      );
    });
  });

  group('StopHeater', () {
    test('is always allowed', () {
      all.validate(const StopHeater());
      nothing.validate(const StopHeater());
    });
  });

  group('StartVentilation', () {
    test('is allowed with ventilation', () {
      all.validate(const StartVentilation());
      fanWithoutLevel.validate(const StartVentilation());
    });

    test('is unsupported without ventilation', () {
      expect(
        () => levelOnly.validate(const StartVentilation()),
        rejects(const StartVentilation(), CommandRejection.unsupported),
      );
    });
  });

  group('SetHeatingMode', () {
    test('is allowed for a mode the heater has', () {
      all.validate(const SetHeatingMode(HeatingMode.level));
      all.validate(const SetHeatingMode(HeatingMode.temperature));
      levelOnly.validate(const SetHeatingMode(HeatingMode.level));
      temperatureOnly.validate(const SetHeatingMode(HeatingMode.temperature));
    });

    test('is unsupported for a mode the heater lacks', () {
      const toTemperature = SetHeatingMode(HeatingMode.temperature);
      const toLevel = SetHeatingMode(HeatingMode.level);
      expect(
        () => levelOnly.validate(toTemperature),
        rejects(toTemperature, CommandRejection.unsupported),
      );
      expect(
        () => temperatureOnly.validate(toLevel),
        rejects(toLevel, CommandRejection.unsupported),
      );
    });
  });

  group('SetHeatingLevel', () {
    test('is allowed at both ends of the range', () {
      all.validate(const SetHeatingLevel(1));
      all.validate(const SetHeatingLevel(10));
    });

    test('is out of range just outside it', () {
      for (final level in [0, 11, -3]) {
        final command = SetHeatingLevel(level);
        expect(
          () => all.validate(command),
          rejects(command, CommandRejection.outOfRange),
        );
      }
      // A level the default range takes can be too high for another heater.
      expect(
        () => levelOnly.validate(const SetHeatingLevel(7)),
        rejects(const SetHeatingLevel(7), CommandRejection.outOfRange),
      );
    });

    test('is unsupported without a level mode', () {
      expect(
        () => temperatureOnly.validate(const SetHeatingLevel(3)),
        rejects(const SetHeatingLevel(3), CommandRejection.unsupported),
      );
    });
  });

  group('SetTargetTemperature', () {
    test('is allowed at both ends of the range and between whole degrees', () {
      all.validate(const SetTargetTemperature(8));
      all.validate(const SetTargetTemperature(32));
      all.validate(const SetTargetTemperature(21.5));
    });

    test('is out of range just outside it, and for NaN', () {
      for (final celsius in [7.9, 32.1, -40.0, double.nan]) {
        final command = SetTargetTemperature(celsius);
        expect(
          () => all.validate(command),
          throwsA(
            isA<CommandRejectedException>()
                .having((e) => e.command, 'command', same(command))
                .having((e) => e.reason, 'reason', CommandRejection.outOfRange),
          ),
        );
      }
    });

    test('is unsupported without a temperature mode', () {
      expect(
        () => levelOnly.validate(const SetTargetTemperature(21)),
        rejects(const SetTargetTemperature(21), CommandRejection.unsupported),
      );
    });
  });

  group('SetFanLevel', () {
    test('is allowed at both ends of the range', () {
      all.validate(const SetFanLevel(1));
      all.validate(const SetFanLevel(5));
    });

    test('is out of range just outside it', () {
      for (final level in [0, 6]) {
        final command = SetFanLevel(level);
        expect(
          () => all.validate(command),
          rejects(command, CommandRejection.outOfRange),
        );
      }
    });

    test('is unsupported when the fan has no level', () {
      expect(
        () => fanWithoutLevel.validate(const SetFanLevel(3)),
        rejects(const SetFanLevel(3), CommandRejection.unsupported),
      );
      expect(
        () => levelOnly.validate(const SetFanLevel(3)),
        rejects(const SetFanLevel(3), CommandRejection.unsupported),
      );
    });
  });

  test('the exception prints the command and the reason', () {
    const exception = CommandRejectedException(
      SetFanLevel(11),
      CommandRejection.outOfRange,
      'Fan level 11 is outside 1 to 10.',
    );
    expect(
      exception.toString(),
      'CommandRejectedException: SetFanLevel(11): '
      'Fan level 11 is outside 1 to 10.',
    );
  });
}
