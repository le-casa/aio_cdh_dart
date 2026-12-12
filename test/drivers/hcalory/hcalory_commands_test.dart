// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'package:aio_cdh_dart/aio_cdh_dart.dart';
import 'package:aio_cdh_dart/src/drivers/hcalory/hcalory_commands.dart';
import 'package:test/test.dart';

import 'support.dart';

const celsius = HcaloryTemperatureUnit.celsius;
const fahrenheit = HcaloryTemperatureUnit.fahrenheit;

String encoded(HcaloryFrame frame) => hexOf(frame.encode());

/// The frame for [command], as hex.
String frameFor(
  HeaterCommand command, {
  HcaloryTemperatureUnit unit = celsius,
}) => encoded(HcaloryCommands.forCommand(command, unit: unit));

/// The rejection [command] gets.
CommandRejectedException rejection(HeaterCommand command) {
  try {
    HcaloryCommands.forCommand(command, unit: celsius);
  } on CommandRejectedException catch (e) {
    return e;
  }
  fail('$command was not rejected');
}

void main() {
  group('the PIN frame', () {
    test('for 0000 is the captured frame, byte for byte', () {
      expect(encoded(HcaloryCommands.pin('0000')), commandHex(pinVector));
    });

    test('puts each digit in its own byte (source only, no capture)', () {
      expect(hexOf(HcaloryCommands.pin('1234').content), '0101020304');
      expect(hexOf(HcaloryCommands.pin('9070').content), '0109000700');
    });

    test('takes exactly four digits', () {
      for (final pin in ['', '000', '00000', '12a4', ' 123', '١٢٣٤']) {
        expect(
          () => HcaloryCommands.pin(pin),
          throwsArgumentError,
          reason: '"$pin"',
        );
      }
    });
  });

  group('the clock message', () {
    test('for 18:40:15 on a Tuesday is the captured frame, byte for '
        'byte', () {
      // 2026-12-08 was a Tuesday.
      expect(
        encoded(HcaloryCommands.clock(DateTime(2026, 12, 8, 18, 40, 15))),
        commandHex(clockVector),
      );
    });

    test('carries the time and weekday of the capture the next morning', () {
      // Capture: the timer command sent at 10:31:37 on Wednesday
      // 2026-12-09 starts 0a 1f 25 03, the same four bytes a clock message
      // carries.
      final timers = frameOf(
        commandHex('Timers: read the next morning, Wednesday'),
      );
      final clock = HcaloryCommands.clock(DateTime(2026, 12, 9, 10, 31, 37));
      expect(clock.content.sublist(0, 4), timers.content.sublist(0, 4));
      expect(clock.content, [10, 31, 37, 3, 0]);
    });

    test('numbers the other days Monday 1 to Sunday 7 (source only, no '
        'capture)', () {
      // 2026-12-07 was a Monday.
      for (var day = 0; day < 7; day++) {
        final clock = HcaloryCommands.clock(DateTime(2026, 12, 7 + day, 0, 0));
        expect(clock.content, [0, 0, 0, day + 1, 0]);
      }
    });

    test('uses the time as given, with no change of zone', () {
      final clock = HcaloryCommands.clock(
        DateTime.utc(2026, 12, 8, 23, 59, 58),
      );
      expect(clock.content, [23, 59, 58, 2, 0]);
    });
  });

  group('button frames', () {
    test('every captured button is rebuilt byte for byte', () {
      final byCode = {for (final b in HcaloryButton.values) b.code: b};
      var checked = 0;
      for (final entry in commandVectors) {
        if (entry['dataPoint'] != '04') continue;
        final label = entry['label'] as String;
        final code = frameOf(entry['hex'] as String).content.last;
        expect(byCode, contains(code), reason: label);
        expect(
          encoded(HcaloryCommands.button(byCode[code]!)),
          entry['hex'],
          reason: label,
        );
        checked++;
      }
      expect(checked, 11);
    });

    test('fan only is the one button with no capture and no vector', () {
      final captured = {
        for (final entry in commandVectors)
          if (entry['dataPoint'] == '04')
            frameOf(entry['hex'] as String).content.last,
      };
      final uncaptured = [
        for (final button in HcaloryButton.values)
          if (!captured.contains(button.code)) button,
      ];
      expect(uncaptured, [HcaloryButton.fanOnly]);
    });

    test('on is the frame captured starting the heater', () {
      // Capture, 2026-12-10 16:08:35: sent with the heater off, and the
      // state byte went to 80 0.33 s later.
      expect(
        encoded(HcaloryCommands.button(HcaloryButton.on)),
        commandHex(buttonOnVector),
      );
    });

    test('fan only uses the captured frame with its code (source only, no '
        'capture)', () {
      // The captured off frame with its last content byte and checksum
      // changed.
      final off = commandHex(buttonOffVector);
      expect(off, '000200010001000e040000090000000000000000010e');
      expect(
        encoded(HcaloryCommands.button(HcaloryButton.fanOnly)),
        '000200010001000e0400000900000000000000000815',
      );
    });
  });

  group('the set-temperature frame', () {
    test('for 27 °C is the captured frame, byte for byte', () {
      expect(
        encoded(HcaloryCommands.targetTemperature(27, unit: celsius)),
        commandHex(setTarget27CVector),
      );
    });

    test('for 103 °F is the captured frame, byte for byte', () {
      const celsiusFor103F = (103 - 32) * 5 / 9;
      expect(
        encoded(
          HcaloryCommands.targetTemperature(celsiusFor103F, unit: fahrenheit),
        ),
        commandHex(setTarget103FVector),
      );
    });

    test('converts Celsius to whole Fahrenheit degrees', () {
      int sent(double value) =>
          HcaloryCommands.targetTemperature(value, unit: fahrenheit).content[0];
      // Hardware and capture, 2026-12-08: the heater itself turned 40 °C
      // into 104 °F and 74 °F into 23 °C.
      expect(sent(40), 104);
      expect(sent(23), 73);
      expect(sent(23.3), 74);
      expect(sent(0), 32);
      expect(sent(22), 72);
    });

    test('rounds to a whole degree in Celsius', () {
      int sent(double value) =>
          HcaloryCommands.targetTemperature(value, unit: celsius).content[0];
      expect(sent(21.4), 21);
      expect(sent(21.5), 22);
      expect(sent(0), 0);
      expect(sent(40), 40);
    });

    test('says which unit the value is in', () {
      expect(HcaloryCommands.targetTemperature(20, unit: celsius).content, [
        20,
        0x00,
      ]);
      expect(HcaloryCommands.targetTemperature(20, unit: fahrenheit).content, [
        68,
        0x01,
      ]);
    });

    test('refuses a value outside 0 to 40 °C in either unit', () {
      for (final unit in HcaloryTemperatureUnit.values) {
        for (final value in [-1.0, 41.0, 100.0, double.nan, double.infinity]) {
          expect(
            () => HcaloryCommands.targetTemperature(value, unit: unit),
            throwsRangeError,
            reason: '$value ${unit.name}',
          );
        }
      }
    });
  });

  group('the set-level frame', () {
    test('for level 10 is the captured frame, byte for byte', () {
      expect(encoded(HcaloryCommands.level(10)), commandHex(setLevel10Vector));
    });

    test('takes 1 to 10', () {
      for (var level = 1; level <= 10; level++) {
        expect(HcaloryCommands.level(level).content, [level]);
      }
      expect(() => HcaloryCommands.level(0), throwsRangeError);
      expect(() => HcaloryCommands.level(11), throwsRangeError);
    });
  });

  group('the frame for each HeaterCommand', () {
    test('StopHeater is the captured off button', () {
      expect(frameFor(const StopHeater()), commandHex(buttonOffVector));
    });

    test('SetHeatingMode is the captured mode button', () {
      expect(
        frameFor(const SetHeatingMode(HeatingMode.temperature)),
        commandHex(buttonTemperatureVector),
      );
      expect(
        frameFor(const SetHeatingMode(HeatingMode.level)),
        commandHex(buttonGearVector),
      );
    });

    test('SetHeatingLevel is the captured set-level frame', () {
      expect(frameFor(const SetHeatingLevel(10)), commandHex(setLevel10Vector));
    });

    test('SetTargetTemperature is the captured frame in the heater\'s '
        'unit', () {
      expect(
        frameFor(const SetTargetTemperature(27)),
        commandHex(setTarget27CVector),
      );
      expect(
        frameFor(
          const SetTargetTemperature((103 - 32) * 5 / 9),
          unit: fahrenheit,
        ),
        commandHex(setTarget103FVector),
      );
    });

    test('StartHeating is the captured button 02', () {
      expect(frameFor(const StartHeating()), commandHex(buttonOnVector));
    });

    test('StartVentilation is button 08 (source only, no capture)', () {
      expect(
        frameFor(const StartVentilation()),
        encoded(HcaloryCommands.button(HcaloryButton.fanOnly)),
      );
    });

    test('SetFanLevel has no frame and is rejected as unsupported', () {
      final e = rejection(const SetFanLevel(5));
      expect(e.reason, CommandRejection.unsupported);
      expect(e.command, const SetFanLevel(5));
    });

    test('a value the heater does not take is rejected as out of range', () {
      expect(
        rejection(const SetHeatingLevel(11)).reason,
        CommandRejection.outOfRange,
      );
      expect(
        rejection(const SetHeatingLevel(0)).reason,
        CommandRejection.outOfRange,
      );
      expect(
        rejection(const SetTargetTemperature(41)).reason,
        CommandRejection.outOfRange,
      );
      expect(
        rejection(const SetTargetTemperature(-0.6)).reason,
        CommandRejection.outOfRange,
      );
    });

    test('the message id is passed on', () {
      final frame = HcaloryCommands.forCommand(
        const StopHeater(),
        unit: celsius,
        messageId: 7,
      );
      expect(frame.messageId, 7);
      expect(frame.encode()[2], 7);
    });
  });
}
