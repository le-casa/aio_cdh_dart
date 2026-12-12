// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'package:aio_cdh_dart/aio_cdh_dart.dart';
import 'package:aio_cdh_dart/src/drivers/hcalory/hcalory_errors.dart';
import 'package:test/test.dart';

import 'support.dart';

/// The run phase each state byte seen on the heater maps to.
const phaseOfState = {
  '80': RunPhase.selfTest,
  '81': RunPhase.selfTest,
  '83': RunPhase.selfTest,
  '87': RunPhase.igniting,
  '85': RunPhase.running,
  '44': RunPhase.coolingDown,
  '45': RunPhase.coolingDown,
  '43': RunPhase.coolingDown,
  '41': RunPhase.coolingDown,
  'C1': RunPhase.ventilating,
  'FF': RunPhase.fault,
};

HcaloryStatus statusOf(String hex) {
  final status = HcaloryStatus.tryParse(frameOf(hex));
  if (status == null) throw StateError('Not a status frame: $hex');
  return status;
}

void main() {
  group('every captured status frame', () {
    test('parses to the values recorded beside it', () {
      for (final entry in statusVectors) {
        final label = entry['label'] as String;
        final decoded = entry['decoded'] as Map<String, dynamic>;
        final status = statusOf(entry['hex'] as String);

        expect(status.isReply, decoded['kind'] == 3, reason: label);
        expect(decoded['coPpmRaw'], 0xFFFF, reason: label);
        expect(status.carbonMonoxide, isNull, reason: label);
        expect(
          status.carbonMonoxideLimit,
          decoded['coShutdownPpm'],
          reason: label,
        );
        expect(
          status.stateByte,
          int.parse(decoded['state'] as String, radix: 16),
          reason: label,
        );
        expect(status.run.name, decoded['run'], reason: label);
        expect(status.fuelPump, decoded['fuelPump'], reason: label);
        expect(status.glowPlug, decoded['glowPlug'], reason: label);
        expect(status.fan, decoded['fan'], reason: label);
        expect(status.mode.name, decoded['mode'], reason: label);
        expect(status.faultCode, decoded['faultCode'], reason: label);
        expect(status.setValue, decoded['setValue'], reason: label);
        expect(status.autoStartStop, decoded['autoStartStop'], reason: label);
        expect(status.voltage, decoded['voltage'], reason: label);
        expect(
          status.bodyTemperature,
          decoded['bodyTemperature'],
          reason: label,
        );
        expect(
          status.cabinTemperature,
          decoded['cabinTemperature'],
          reason: label,
        );
        expect(status.temperatureUnit, switch (decoded['temperatureUnit']) {
          'C' => HcaloryTemperatureUnit.celsius,
          'F' => HcaloryTemperatureUnit.fahrenheit,
          final other => fail('$label: unit $other'),
        }, reason: label);
        expect(status.altitude, decoded['altitude'], reason: label);
        expect(status.heightUnit, switch (decoded['heightUnit']) {
          'm' => HcaloryHeightUnit.metres,
          'ft' => HcaloryHeightUnit.feet,
          final other => fail('$label: unit $other'),
        }, reason: label);
        expect(status.plateauMode, decoded['plateauMode'], reason: label);
        expect(status.altitudeOffset, decoded['altitudeOffset'], reason: label);
      }
    });

    test('maps to the run phase its state byte stands for', () {
      for (final entry in statusVectors) {
        final label = entry['label'] as String;
        final decoded = entry['decoded'] as Map<String, dynamic>;
        final state = statusOf(entry['hex'] as String).toHeaterState();
        final stateByte = decoded['state'] as String;

        if (stateByte == '00') {
          // Off and standby share the state byte: standby keeps a target
          // and has auto start-stop on.
          final standby =
              decoded['autoStartStop'] == true && decoded['setValue'] != 0;
          expect(
            state.phase,
            standby ? RunPhase.standby : RunPhase.off,
            reason: label,
          );
        } else {
          expect(phaseOfState, contains(stateByte), reason: label);
          expect(state.phase, phaseOfState[stateByte], reason: label);
        }
        expect(state.rawPhase, int.parse(stateByte, radix: 16), reason: label);
        // Only the fault frames carry a code.
        final code = decoded['faultCode'] as int?;
        expect(state.error?.rawCode, code, reason: label);
        expect(state.phase == RunPhase.fault, code != null, reason: label);
        expect(state.carbonMonoxide, isNull, reason: label);
      }
    });

    test('reports its set value in the one field its mode gives it', () {
      for (final entry in statusVectors) {
        final label = entry['label'] as String;
        final decoded = entry['decoded'] as Map<String, dynamic>;
        final state = statusOf(entry['hex'] as String).toHeaterState();
        final value = decoded['setValue'] as int;
        final celsius = decoded['temperatureUnit'] == 'C';

        switch (decoded['mode']) {
          case 'temperature':
            expect(state.heatingMode, HeatingMode.temperature, reason: label);
            if (celsius) expect(state.targetTemperature, value, reason: label);
            expect(state.targetTemperature, isNotNull, reason: label);
            expect(state.heatingLevel, isNull, reason: label);
            expect(state.fanLevel, isNull, reason: label);
          case 'gear':
            expect(state.heatingMode, HeatingMode.level, reason: label);
            expect(state.heatingLevel, value, reason: label);
            expect(state.targetTemperature, isNull, reason: label);
            expect(state.fanLevel, isNull, reason: label);
          case 'fanOnly':
            expect(state.heatingMode, isNull, reason: label);
            expect(state.fanLevel, value, reason: label);
            expect(state.heatingLevel, isNull, reason: label);
            expect(state.targetTemperature, isNull, reason: label);
          case 'standby':
            expect(state.heatingMode, isNull, reason: label);
            expect(
              state.targetTemperature,
              value == 0 ? isNull : value,
              reason: label,
            );
            expect(state.heatingLevel, isNull, reason: label);
            expect(state.fanLevel, isNull, reason: label);
          case 'fault':
            // Byte 21 holds the code and byte 22 was 0: nothing is set.
            expect(value, 0, reason: label);
            expect(state.heatingMode, isNull, reason: label);
            expect(state.targetTemperature, isNull, reason: label);
            expect(state.heatingLevel, isNull, reason: label);
            expect(state.fanLevel, isNull, reason: label);
          default:
            fail('$label: mode ${decoded['mode']}');
        }
      }
    });

    test('keeps Celsius readings as they are', () {
      for (final entry in statusVectors) {
        final decoded = entry['decoded'] as Map<String, dynamic>;
        if (decoded['temperatureUnit'] != 'C') continue;
        final label = entry['label'] as String;
        final state = statusOf(entry['hex'] as String).toHeaterState();
        expect(
          state.bodyTemperature,
          decoded['bodyTemperature'],
          reason: label,
        );
        expect(
          state.cabinTemperature,
          decoded['cabinTemperature'],
          reason: label,
        );
        expect(state.supplyVoltage, decoded['voltage'], reason: label);
      }
    });

    test('reports altitude in metres whichever unit the frame is in', () {
      for (final entry in statusVectors) {
        final label = entry['label'] as String;
        final decoded = entry['decoded'] as Map<String, dynamic>;
        final state = statusOf(entry['hex'] as String).toHeaterState();
        // The heater read 940 to 970 m through the night of 2026-12-08,
        // and 1020 to 1100 m on 12-10 and 12-11; in feet it sent 3149.6 or
        // 3182.4, which are 960 and 970 m.
        final metres = switch (decoded['altitude']) {
          3149.6 => 960,
          3182.4 => 970,
          final double value => value.round(),
          final other => fail('$label: altitude $other'),
        };
        expect(state.altitude, metres, reason: label);
        expect(state.altitude, inInclusiveRange(940, 1100), reason: label);
      }
    });
  });

  group('named frames, in full', () {
    test('heating in temperature mode, target 25 °C', () {
      expect(
        statusOf(statusHex(heating25C)).toHeaterState(),
        const HeaterState(
          phase: RunPhase.running,
          rawPhase: 0x85,
          heatingMode: HeatingMode.temperature,
          targetTemperature: 25,
          cabinTemperature: 19,
          bodyTemperature: 38,
          supplyVoltage: 25,
          altitude: 970,
        ),
      );
    });

    test('Fahrenheit is converted: 104 °F, body 439 °F, cabin 66 °F', () {
      final status = statusOf(statusHex(heating104F));
      expect(status.temperatureUnit, HcaloryTemperatureUnit.fahrenheit);
      expect(status.setValue, 104);
      expect(
        status.toHeaterState(),
        const HeaterState(
          phase: RunPhase.running,
          rawPhase: 0x85,
          heatingMode: HeatingMode.temperature,
          targetTemperature: 40,
          cabinTemperature: 18.9,
          bodyTemperature: 226.1,
          supplyVoltage: 25,
          altitude: 960,
        ),
      );
    });

    test('Fahrenheit and feet together: 74 °F and 3149.6 ft', () {
      expect(
        statusOf(statusHex(heatingFeet)).toHeaterState(),
        const HeaterState(
          phase: RunPhase.running,
          rawPhase: 0x85,
          heatingMode: HeatingMode.temperature,
          targetTemperature: 23.3,
          cabinTemperature: 20,
          bodyTemperature: 236.1,
          supplyVoltage: 25,
          altitude: 960,
        ),
      );
    });

    test('gear mode at level 10', () {
      expect(
        statusOf(statusHex(gearLevel10)).toHeaterState(),
        const HeaterState(
          phase: RunPhase.running,
          rawPhase: 0x85,
          heatingMode: HeatingMode.level,
          heatingLevel: 10,
          cabinTemperature: 21,
          bodyTemperature: 236,
          supplyVoltage: 26,
          altitude: 960,
        ),
      );
    });

    test('fan only at level 5, in Fahrenheit and feet', () {
      expect(
        statusOf(statusHex(fanOnlyLevel5F)).toHeaterState(),
        const HeaterState(
          phase: RunPhase.ventilating,
          rawPhase: 0xC1,
          fanLevel: 5,
          cabinTemperature: 20.6,
          bodyTemperature: 30,
          supplyVoltage: 26,
          altitude: 970,
        ),
      );
    });

    test('standby after an auto stop keeps its target', () {
      final status = statusOf(statusHex(standbyAfterAutoStop));
      expect(status.autoStartStop, isTrue);
      expect(
        status.toHeaterState(),
        const HeaterState(
          phase: RunPhase.standby,
          rawPhase: 0x00,
          targetTemperature: 22,
          cabinTemperature: 21,
          bodyTemperature: 40,
          supplyVoltage: 26,
          altitude: 970,
        ),
      );
    });

    test('off after the off button has no target', () {
      final status = statusOf(statusHex(offAfterManualStop));
      expect(status.autoStartStop, isFalse);
      expect(
        status.toHeaterState(),
        const HeaterState(
          phase: RunPhase.off,
          rawPhase: 0x00,
          cabinTemperature: 32,
          bodyTemperature: 50,
          supplyVoltage: 26,
          altitude: 950,
        ),
      );
    });

    test('an auto stop keeps the target while shutting down, the off '
        'button does not', () {
      final auto = statusOf(statusHex(shutDownAuto)).toHeaterState();
      expect(auto.phase, RunPhase.coolingDown);
      expect(auto.targetTemperature, 22);
      final manual = statusOf(statusHex(shutDownManual)).toHeaterState();
      expect(manual.phase, RunPhase.coolingDown);
      expect(manual.targetTemperature, isNull);
    });

    test('the altitude offset is in whole units and takes its sign', () {
      final feet = statusOf(statusHex(heatingOffsetFeet));
      expect(feet.altitudeOffset, 300);
      expect(feet.heightUnit, HcaloryHeightUnit.feet);
      final metres = statusOf(statusHex(heatingOffsetMetres));
      expect(metres.altitudeOffset, -900);
      expect(metres.heightUnit, HcaloryHeightUnit.metres);
    });

    test('a status frame sent as a reply reads the same as a pushed one', () {
      final reply = statusOf(replyHex(setTarget27CVector));
      expect(reply.isReply, isTrue);
      expect(reply.toHeaterState().targetTemperature, 27);
      expect(reply.toHeaterState().phase, RunPhase.running);

      final hello = statusOf(
        replyHex('Button 00: hello, sent after connecting'),
      );
      final pushed = statusOf(statusHex(standbyAfterAutoStop));
      expect(hello.isReply, isTrue);
      expect(pushed.isReply, isFalse);
      expect(hello, pushed);
      expect(hello.hashCode, pushed.hashCode);
    });
  });

  // Capture, 2026-12-11: the heater was in a fault that its controller
  // showed as E08. Every frame of it had state ff, byte 21 at 08 and byte
  // 22 at 00.
  group('the captured fault, E08 on the controller', () {
    test('is a fault with raw code 8, shown as E08', () {
      for (final label in [faultE08, faultE08NineHoursOn]) {
        final status = statusOf(statusHex(label));
        expect(status.stateByte, 0xFF, reason: label);
        expect(status.modeByte, 0x08, reason: label);
        expect(status.setValue, 0, reason: label);
        expect(status.run, HcaloryRun.fault, reason: label);
        expect(status.mode, HcaloryMode.fault, reason: label);
        expect(status.faultCode, 8, reason: label);

        final state = status.toHeaterState();
        expect(state.phase, RunPhase.fault, reason: label);
        expect(state.rawPhase, 0xFF, reason: label);
        expect(state.error, isNotNull, reason: label);
        expect(state.error?.rawCode, 8, reason: label);
        expect(state.error?.displayCode, 'E08', reason: label);
      }
    });

    test('the first frame, in full: no mode, level or target, readings '
        'as usual', () {
      expect(
        statusOf(statusHex(faultE08)).toHeaterState(),
        HeaterState(
          phase: RunPhase.fault,
          rawPhase: 0xFF,
          cabinTemperature: 26,
          bodyTemperature: 10,
          supplyVoltage: 25,
          altitude: 1080,
          error: hcaloryError(8),
        ),
      );
    });

    test('nine hours on it is the same fault, with the readings moved', () {
      expect(
        statusOf(statusHex(faultE08NineHoursOn)).toHeaterState(),
        HeaterState(
          phase: RunPhase.fault,
          rawPhase: 0xFF,
          cabinTemperature: 20,
          bodyTemperature: 22,
          supplyVoltage: 25,
          altitude: 1100,
          error: hcaloryError(8),
        ),
      );
    });

    test('the set bits of ff are not read as parts running', () {
      final status = statusOf(statusHex(faultE08));
      expect(status.fan, isFalse);
      expect(status.glowPlug, isFalse);
      expect(status.fuelPump, isFalse);
    });

    test('the code is not byte 22, which stayed at 0', () {
      // The reading this driver had before the capture gave E00.
      final status = statusOf(statusHex(faultE08));
      expect(status.setValue, 0);
      expect(status.error?.displayCode, isNot('E00'));
    });

    test('the last frame captured before it was heating in gear mode at '
        'level 1', () {
      expect(
        statusOf(statusHex(gearLevel1BeforeFault)).toHeaterState(),
        const HeaterState(
          phase: RunPhase.running,
          rawPhase: 0x85,
          heatingMode: HeatingMode.level,
          heatingLevel: 1,
          cabinTemperature: 24,
          bodyTemperature: 230,
          supplyVoltage: 26,
          altitude: 1020,
        ),
      );
    });
  });

  group('what is not a status frame', () {
    test('another data point is not parsed', () {
      expect(HcaloryStatus.tryParse(frameOf(replyHex(pinVector))), isNull);
      expect(
        HcaloryStatus.tryParse(frameOf(replyHex(timersReadVector))),
        isNull,
      );
      expect(
        HcaloryStatus.tryParse(frameOf(commandHex(buttonOffVector))),
        isNull,
      );
    });

    test('a status data point of another length is not parsed', () {
      // No capture: the content of a real frame, one byte short and one
      // byte long.
      final content = frameOf(statusHex(heating25C)).content;
      for (final length in [0, 26, 29, 31]) {
        final frame = HcaloryFrame(
          kind: HcaloryFrameKind.pushed,
          dataPoint: HcaloryDataPoint.status,
          content: [
            for (var i = 0; i < length; i++) i < 30 ? content[i] : 0x00,
          ],
        );
        expect(HcaloryStatus.tryParse(frame), isNull, reason: '$length');
      }
    });
  });

  // Capture, 2026-12-11, later the same day: two faults with byte 21 at 0a,
  // each straight after a start that never lit. The maker's manual calls
  // E-10 an ignition failure after two tries. The controller's display was
  // not checked for these.
  group('the captured fault with code 10', () {
    test('is a fault with raw code 10, shown as E10, a failed start', () {
      for (final label in [faultE10, faultE10BeforeClearing]) {
        final status = statusOf(statusHex(label));
        expect(status.stateByte, 0xFF, reason: label);
        expect(status.modeByte, 0x0A, reason: label);
        expect(status.setValue, 0, reason: label);
        expect(status.faultCode, 10, reason: label);

        final state = status.toHeaterState();
        expect(state.phase, RunPhase.fault, reason: label);
        expect(
          state.error,
          const HeaterError(
            category: HeaterErrorCategory.ignitionFailure,
            rawCode: 10,
            displayCode: 'E10',
          ),
          reason: label,
        );
        expect(state.heatingMode, isNull, reason: label);
        expect(state.targetTemperature, isNull, reason: label);
      }
    });

    test('differs from the E08 fault frame in nothing but the code, the '
        'readings and the checksum', () {
      // No byte marks whether a start would be taken: see "A fault" in
      // docs/protocols/hcalory.md.
      final e08 = bytesOf(statusHex(faultE08AsItBegan));
      final e10 = bytesOf(statusHex(faultE10));
      final differing = [
        for (var i = 0; i < e08.length; i++)
          if (e08[i] != e10[i]) i,
      ];
      // 21 the code; 25 the supply (25.0 and 24.0 V); 27-28 the body (64
      // and 30 °C); 42 the checksum.
      expect(differing, [21, 25, 27, 28, 42]);
    });
  });

  // Capture, 2026-12-11: how the second E08 fault began and how a fault
  // cleared.
  group('into and out of a captured fault', () {
    test('the frame before E08 is a shut-down step with mode 0', () {
      final status = statusOf(statusHex(stopBeforeFaultE08));
      expect(status.stateByte, 0x45);
      expect(status.modeByte, 0x00);
      expect(status.setValue, 0);
      final state = status.toHeaterState();
      expect(state.phase, RunPhase.coolingDown);
      expect(state.error, isNull);
      expect(state.bodyTemperature, 66);
    });

    test('the frame after it is the fault, with the body still warm', () {
      final state = statusOf(statusHex(faultE08AsItBegan)).toHeaterState();
      expect(state.phase, RunPhase.fault);
      expect(state.error, hcaloryError(8));
      expect(state.bodyTemperature, 64);
    });

    test('the frame after the fault cleared is the first start-up step, in '
        'temperature mode with the stored target', () {
      final status = statusOf(statusHex(startAfterFault));
      expect(status.stateByte, 0x80);
      expect(status.mode, HcaloryMode.temperature);
      final state = status.toHeaterState();
      expect(state.phase, RunPhase.selfTest);
      expect(state.error, isNull);
      expect(state.targetTemperature, 25);
    });
  });

  // Two codes have been captured, 8 and 10. These cases go past them: each
  // frame is the captured fault frame with the bytes in question changed
  // and the checksum put right. That another fault puts its number where
  // these put 08 and 0a is taken from those captures.
  group('a fault other than the ones captured, no capture', () {
    final fault = statusHex(faultE08);

    test('another number in byte 21 is that code', () {
      final state = statusOf(withByte(fault, {21: 0x03})).toHeaterState();
      expect(state.phase, RunPhase.fault);
      expect(
        state.error,
        const HeaterError(
          category: HeaterErrorCategory.glowPlug,
          rawCode: 3,
          displayCode: 'E03',
        ),
      );
      expect(state.heatingMode, isNull);
      expect(state.heatingLevel, isNull);
      expect(state.targetTemperature, isNull);
      expect(state.fanLevel, isNull);
    });

    test('a code outside the table is still a fault', () {
      final state = statusOf(withByte(fault, {21: 0x2A})).toHeaterState();
      expect(state.phase, RunPhase.fault);
      expect(
        state.error,
        const HeaterError(
          category: HeaterErrorCategory.unknown,
          rawCode: 42,
          displayCode: 'E42',
        ),
      );
    });

    test('a number that is also a mode is the code, not a mode', () {
      for (final code in [0x01, 0x02, 0x03]) {
        final status = statusOf(withByte(fault, {21: code, 22: 0x05}));
        expect(status.mode, HcaloryMode.fault, reason: '$code');
        final state = status.toHeaterState();
        expect(state.error?.rawCode, code, reason: '$code');
        expect(state.heatingMode, isNull, reason: '$code');
        expect(state.heatingLevel, isNull, reason: '$code');
        expect(state.targetTemperature, isNull, reason: '$code');
        expect(state.fanLevel, isNull, reason: '$code');
      }
    });

    test('byte 21 at 0 is a fault with no code, not E00', () {
      final status = statusOf(withByte(fault, {21: 0x00}));
      expect(status.mode, HcaloryMode.fault);
      expect(status.faultCode, isNull);
      final state = status.toHeaterState();
      expect(state.phase, RunPhase.fault);
      expect(state.error, isNull);
    });

    test('byte 22 is not read as the code, whatever it holds', () {
      // Spettacolo83/homeassistant-diesel-heater reads the code from byte
      // 22. On the captured heater it was 0 beside a code of 8.
      final status = statusOf(withByte(fault, {22: 0x03}));
      expect(status.faultCode, 8);
      expect(status.toHeaterState().error?.displayCode, 'E08');
      final none = statusOf(withByte(fault, {21: 0x00, 22: 0x03}));
      expect(none.faultCode, isNull);
      expect(none.toHeaterState().error, isNull);
    });
  });

  // No negative temperature and no carbon monoxide reading has been
  // captured, and the only fault state byte captured is ff. These cases
  // come from the open-source projects named in docs/protocols/hcalory.md.
  // Each frame here is a real captured frame with the bytes in question
  // changed and the checksum put right.
  group('from sources only, no capture', () {
    final real = statusHex(heating25C);

    test('a state byte with a high half of f other than ff is a fault '
        'too', () {
      for (final stateByte in [0xF0, 0xF5]) {
        final status = statusOf(withByte(statusHex(faultE08), {20: stateByte}));
        expect(status.run, HcaloryRun.fault, reason: '$stateByte');
        expect(status.fuelPump, isFalse, reason: '$stateByte');
        final state = status.toHeaterState();
        expect(state.phase, RunPhase.fault, reason: '$stateByte');
        expect(state.rawPhase, stateByte, reason: '$stateByte');
        expect(state.error?.displayCode, 'E08', reason: '$stateByte');
      }
    });

    test('mode 08 under a state byte that shows no fault is a fault with '
        'no code', () {
      final status = statusOf(withByte(real, {20: 0x00, 21: 0x08, 22: 0x00}));
      expect(status.run, HcaloryRun.off);
      expect(status.mode, HcaloryMode.fault);
      expect(status.faultCode, isNull);
      final state = status.toHeaterState();
      expect(state.phase, RunPhase.fault);
      expect(state.error, isNull);
      expect(state.heatingMode, isNull);
    });

    test('a sign byte of 01 makes a temperature negative', () {
      // Body -12.0, cabin -5.0.
      final status = statusOf(
        withByte(real, {26: 0x01, 27: 0x00, 28: 0x78, 29: 0x01, 31: 0x32}),
      );
      expect(status.bodyTemperature, -12.0);
      expect(status.cabinTemperature, -5.0);
      expect(status.toHeaterState().cabinTemperature, -5.0);
    });

    test('a negative Fahrenheit reading converts to Celsius', () {
      // Cabin -4.0 °F is -20.0 °C.
      final state = statusOf(
        withByte(real, {29: 0x01, 30: 0x00, 31: 0x28, 37: 0x01}),
      ).toHeaterState();
      expect(state.cabinTemperature, -20.0);
    });

    test('a carbon monoxide word other than ffff is a reading', () {
      final status = statusOf(withByte(real, {12: 0x00, 13: 0x23}));
      expect(status.carbonMonoxide, 35);
      expect(status.toHeaterState().carbonMonoxide, 35);
    });
  });

  // Values the heater never sent. The parser must not call them a phase it
  // knows.
  group('values never seen, no capture', () {
    final real = statusHex(heating25C);

    test('a state byte with an unknown bit set is an unknown phase', () {
      for (final state in [0x88, 0x90, 0xA5, 0x48, 0xD1]) {
        final status = statusOf(withByte(real, {20: state}));
        expect(status.run, HcaloryRun.unknown, reason: '$state');
        expect(status.toHeaterState().phase, RunPhase.unknown);
        expect(status.toHeaterState().rawPhase, state);
      }
    });

    test('something running with no phase bit is an unknown phase', () {
      final status = statusOf(withByte(real, {20: 0x01}));
      expect(status.run, HcaloryRun.unknown);
      expect(status.toHeaterState().phase, RunPhase.unknown);
    });

    test('an unknown mode byte reports no mode, level or target', () {
      final status = statusOf(withByte(real, {21: 0x05}));
      expect(status.mode, HcaloryMode.unknown);
      final state = status.toHeaterState();
      expect(state.phase, RunPhase.running);
      expect(state.heatingMode, isNull);
      expect(state.heatingLevel, isNull);
      expect(state.targetTemperature, isNull);
      expect(state.fanLevel, isNull);
    });

    test('an auto start-stop byte other than 01 or 02 is not known', () {
      expect(statusOf(withByte(real, {23: 0x00})).autoStartStop, isNull);
    });

    test('off with auto start-stop on and no target is off', () {
      final off = statusHex(offAfterManualStop);
      final state = statusOf(withByte(off, {23: 0x01})).toHeaterState();
      expect(state.phase, RunPhase.off);
    });

    test('a target kept with auto start-stop off is off, not standby', () {
      final standby = statusHex(standbyAfterAutoStop);
      final state = statusOf(withByte(standby, {23: 0x02})).toHeaterState();
      expect(state.phase, RunPhase.off);
      expect(state.targetTemperature, 22);
    });
  });

  group('the Hcalory error table', () {
    test('maps each of its eleven codes', () {
      const expected = {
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
      expected.forEach((code, category) {
        final error = hcaloryError(code);
        expect(error.category, category, reason: '$code');
        expect(error.rawCode, code);
        expect(error.displayCode, 'E${code.toString().padLeft(2, '0')}');
        expect(error.vendorLabel, isNull);
      });
    });

    test('follows the manual: 8 is a flame-out', () {
      expect(hcaloryError(8).category, HeaterErrorCategory.flameOut);
      expect(hcaloryError(8).displayCode, 'E08');
    });

    test('gives 1 and 2 a voltage fault without a direction', () {
      expect(hcaloryError(1).category, HeaterErrorCategory.voltage);
      expect(hcaloryError(2).category, HeaterErrorCategory.voltage);
    });

    test('gives a code outside the table the unknown category', () {
      for (final code in [0, 12, 255]) {
        expect(hcaloryError(code).category, HeaterErrorCategory.unknown);
        expect(hcaloryError(code).rawCode, code);
      }
      expect(hcaloryError(0).displayCode, 'E00');
      expect(hcaloryError(255).displayCode, 'E255');
    });
  });
}
