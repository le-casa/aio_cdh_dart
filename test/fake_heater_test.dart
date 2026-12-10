// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'package:aio_cdh_dart/aio_cdh_dart.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

/// Odd lengths, all different, so a test cannot pass by mixing them up.
const timings = FakeHeaterTimings(
  selfTest: Duration(seconds: 7),
  igniting: Duration(seconds: 11),
  coolingDown: Duration(seconds: 13),
);

const flameOut = HeaterError(
  category: HeaterErrorCategory.flameOut,
  rawCode: 8,
  displayCode: 'E08',
);

const oneSecond = Duration(seconds: 1);

/// Runs [body] against a heater on fake time, then closes the heater and
/// checks that it left no timer behind.
void withHeater(
  void Function(FakeAsync async, FakeHeater heater) body, {
  HeaterCapabilities capabilities = FakeHeater.defaultCapabilities,
  FakeHeaterTimings timings = timings,
}) {
  fakeAsync((async) {
    final heater = FakeHeater(capabilities: capabilities, timings: timings);
    body(async, heater);
    heater.close();
    async.flushMicrotasks();
    expect(async.pendingTimers, isEmpty);
  });
}

/// Sends [command] and returns what the future completed with: null when
/// the heater took it, otherwise the error.
Object? send(FakeAsync async, FakeHeater heater, HeaterCommand command) {
  Object? error;
  var done = false;
  heater
      .send(command)
      .then(
        (_) {
          done = true;
        },
        onError: (Object e) {
          done = true;
          error = e;
        },
      );
  async.flushMicrotasks();
  expect(done, isTrue, reason: 'send did not complete');
  return error;
}

/// Sends [command] and fails the test unless the heater takes it.
void accept(FakeAsync async, FakeHeater heater, HeaterCommand command) {
  expect(send(async, heater, command), isNull);
}

Matcher isRejection(CommandRejection reason) =>
    isA<CommandRejectedException>().having((e) => e.reason, 'reason', reason);

/// Takes a heater that is off to [RunPhase.running].
void runUp(FakeAsync async, FakeHeater heater) {
  accept(async, heater, const StartHeating());
  async.elapse(heater.timings.selfTest + heater.timings.igniting);
  expect(heater.state.phase, RunPhase.running);
}

/// Records the phase each time it changes.
List<RunPhase> recordPhases(FakeHeater heater) {
  final phases = <RunPhase>[];
  heater.states.map((s) => s.phase).distinct().listen(phases.add);
  return phases;
}

void main() {
  group('a new FakeHeater', () {
    test('is off, at rest, with the default capabilities', () {
      withHeater((async, heater) {
        expect(heater.capabilities, FakeHeater.defaultCapabilities);
        expect(
          heater.capabilities,
          const HeaterCapabilities(
            levelRange: LevelRange(1, 10),
            targetTemperatureRange: TemperatureRange(8, 32),
            ventilation: true,
            fanLevelRange: LevelRange(1, 10),
          ),
        );
        expect(heater.description.family, 'fake');
        expect(heater.description.displayName, isNotEmpty);
        expect(
          heater.state,
          const HeaterState(
            phase: RunPhase.off,
            heatingMode: HeatingMode.temperature,
            heatingLevel: 6,
            targetTemperature: 21,
            fanLevel: 5,
            cabinTemperature: 12,
            bodyTemperature: 12,
            supplyVoltage: 12.8,
          ),
        );
      });
    });

    test('takes its description, ambient, voltage and altitude', () {
      fakeAsync((async) {
        final heater = FakeHeater(
          description: const HeaterDescription(
            family: 'fake',
            displayName: 'Bus heater',
          ),
          ambientTemperature: -4,
          supplyVoltage: 24.6,
          altitude: 2140,
        );
        expect(heater.description.displayName, 'Bus heater');
        expect(heater.state.cabinTemperature, -4);
        expect(heater.state.bodyTemperature, -4);
        expect(heater.state.supplyVoltage, 24.6);
        expect(heater.state.altitude, 2140);
        heater.close();
      });
    });

    test('starts with setpoints inside narrower ranges', () {
      withHeater(
        (async, heater) {
          expect(heater.state.heatingMode, HeatingMode.level);
          expect(heater.state.heatingLevel, 3);
          expect(heater.state.targetTemperature, isNull);
          expect(heater.state.fanLevel, isNull);
        },
        capabilities: const HeaterCapabilities(
          levelRange: LevelRange(1, 3),
          ventilation: true,
        ),
      );
    });

    test('emits nothing while it sits at rest', () {
      withHeater((async, heater) {
        final seen = <HeaterState>[];
        heater.states.listen(seen.add);
        async.elapse(const Duration(hours: 1));
        expect(seen, isEmpty);
      });
    });

    test('has a demo preset of a few seconds and a realistic one', () {
      for (final phase in [
        FakeHeaterTimings.demo.selfTest,
        FakeHeaterTimings.demo.igniting,
        FakeHeaterTimings.demo.coolingDown,
      ]) {
        expect(phase, greaterThan(Duration.zero));
        expect(phase, lessThanOrEqualTo(const Duration(seconds: 10)));
      }
      expect(FakeHeaterTimings.realistic.selfTest, const Duration(minutes: 1));
      expect(FakeHeaterTimings.realistic.igniting, const Duration(minutes: 2));
      expect(
        FakeHeaterTimings.realistic.coolingDown,
        const Duration(minutes: 3),
      );
    });

    test('runs on the demo preset unless told otherwise', () {
      fakeAsync((async) {
        final heater = FakeHeater();
        expect(heater.timings, same(FakeHeaterTimings.demo));
        heater.close();
      });
    });

    test('refuses a tick of zero', () {
      expect(
        () => FakeHeater(
          timings: const FakeHeaterTimings(
            selfTest: oneSecond,
            igniting: oneSecond,
            coolingDown: oneSecond,
            tick: Duration.zero,
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('StartHeating', () {
    test('from off goes selfTest, igniting, running, each for its time', () {
      withHeater((async, heater) {
        final phases = recordPhases(heater);

        accept(async, heater, const StartHeating());
        expect(heater.state.phase, RunPhase.selfTest);

        async.elapse(timings.selfTest - oneSecond);
        expect(heater.state.phase, RunPhase.selfTest);
        async.elapse(oneSecond);
        expect(heater.state.phase, RunPhase.igniting);

        async.elapse(timings.igniting - oneSecond);
        expect(heater.state.phase, RunPhase.igniting);
        async.elapse(oneSecond);
        expect(heater.state.phase, RunPhase.running);

        // Running lasts until it is stopped.
        async.elapse(const Duration(hours: 2));
        expect(heater.state.phase, RunPhase.running);
        expect(phases, [
          RunPhase.selfTest,
          RunPhase.igniting,
          RunPhase.running,
        ]);
      });
    });

    test('changes nothing while already heating', () {
      withHeater((async, heater) {
        final phases = recordPhases(heater);
        accept(async, heater, const StartHeating());

        // Half way through the self test: the clock must not start again.
        async.elapse(const Duration(seconds: 4));
        accept(async, heater, const StartHeating());
        async.elapse(const Duration(seconds: 3));
        expect(heater.state.phase, RunPhase.igniting);

        accept(async, heater, const StartHeating());
        async.elapse(timings.igniting);
        expect(heater.state.phase, RunPhase.running);

        accept(async, heater, const StartHeating());
        async.elapse(const Duration(minutes: 5));
        expect(phases, [
          RunPhase.selfTest,
          RunPhase.igniting,
          RunPhase.running,
        ]);
      });
    });

    test('is rejected while cooling down', () {
      withHeater((async, heater) {
        runUp(async, heater);
        accept(async, heater, const StopHeater());
        expect(
          send(async, heater, const StartHeating()),
          isRejection(CommandRejection.notAllowedNow),
        );
        expect(heater.state.phase, RunPhase.coolingDown);
      });
    });

    test('is rejected while ventilating', () {
      withHeater((async, heater) {
        accept(async, heater, const StartVentilation());
        expect(
          send(async, heater, const StartHeating()),
          isRejection(CommandRejection.notAllowedNow),
        );
        expect(heater.state.phase, RunPhase.ventilating);
      });
    });

    test('is unsupported on a heater with no heating mode', () {
      withHeater((async, heater) {
        expect(
          send(async, heater, const StartHeating()),
          isRejection(CommandRejection.unsupported),
        );
        expect(heater.state.phase, RunPhase.off);
      }, capabilities: const HeaterCapabilities(ventilation: true));
    });
  });

  group('StopHeater', () {
    test('while running goes coolingDown, then off', () {
      withHeater((async, heater) {
        runUp(async, heater);
        final phases = recordPhases(heater);

        accept(async, heater, const StopHeater());
        expect(heater.state.phase, RunPhase.coolingDown);

        async.elapse(timings.coolingDown - oneSecond);
        expect(heater.state.phase, RunPhase.coolingDown);
        async.elapse(oneSecond);
        expect(heater.state.phase, RunPhase.off);

        async.elapse(const Duration(hours: 1));
        expect(phases, [RunPhase.coolingDown, RunPhase.off]);
      });
    });

    test('during the self test goes coolingDown, then off', () {
      withHeater((async, heater) {
        final phases = recordPhases(heater);
        accept(async, heater, const StartHeating());
        async.elapse(const Duration(seconds: 2));

        accept(async, heater, const StopHeater());
        expect(heater.state.phase, RunPhase.coolingDown);
        async.elapse(timings.coolingDown);
        expect(heater.state.phase, RunPhase.off);

        // The cancelled start must not carry on behind the stop.
        async.elapse(const Duration(hours: 1));
        expect(phases, [RunPhase.selfTest, RunPhase.coolingDown, RunPhase.off]);
      });
    });

    test('while igniting goes coolingDown, then off', () {
      withHeater((async, heater) {
        final phases = recordPhases(heater);
        accept(async, heater, const StartHeating());
        async.elapse(timings.selfTest + const Duration(seconds: 2));
        expect(heater.state.phase, RunPhase.igniting);

        accept(async, heater, const StopHeater());
        async.elapse(const Duration(hours: 1));
        expect(phases, [
          RunPhase.selfTest,
          RunPhase.igniting,
          RunPhase.coolingDown,
          RunPhase.off,
        ]);
      });
    });

    test('changes nothing when off, and does not restart the cool down', () {
      withHeater((async, heater) {
        final seen = <HeaterState>[];
        heater.states.listen(seen.add);
        accept(async, heater, const StopHeater());
        async.flushMicrotasks();
        expect(seen, isEmpty);
        expect(heater.state.phase, RunPhase.off);

        runUp(async, heater);
        accept(async, heater, const StopHeater());
        async.elapse(timings.coolingDown - oneSecond);
        accept(async, heater, const StopHeater());
        async.elapse(oneSecond);
        expect(heater.state.phase, RunPhase.off);
      });
    });
  });

  group('StartVentilation', () {
    test('from off goes ventilating and stays there', () {
      withHeater((async, heater) {
        final phases = recordPhases(heater);
        accept(async, heater, const StartVentilation());
        expect(heater.state.phase, RunPhase.ventilating);

        accept(async, heater, const StartVentilation());
        async.elapse(const Duration(hours: 1));
        expect(heater.state.phase, RunPhase.ventilating);
        expect(phases, [RunPhase.ventilating]);
      });
    });

    test('then stop goes straight to off', () {
      withHeater((async, heater) {
        accept(async, heater, const StartVentilation());
        async.elapse(const Duration(seconds: 30));
        final phases = recordPhases(heater);

        accept(async, heater, const StopHeater());
        expect(heater.state.phase, RunPhase.off);
        async.elapse(const Duration(hours: 1));
        expect(phases, [RunPhase.off]);
      });
    });

    test('is rejected while heating, in each heating phase', () {
      withHeater((async, heater) {
        accept(async, heater, const StartHeating());
        for (final phase in [
          RunPhase.selfTest,
          RunPhase.igniting,
          RunPhase.running,
        ]) {
          expect(heater.state.phase, phase);
          expect(
            send(async, heater, const StartVentilation()),
            isRejection(CommandRejection.notAllowedNow),
          );
          expect(heater.state.phase, phase);
          async.elapse(
            phase == RunPhase.selfTest ? timings.selfTest : timings.igniting,
          );
        }
        expect(heater.state.phase, RunPhase.running);
      });
    });

    test('is rejected while cooling down, and allowed again once off', () {
      withHeater((async, heater) {
        runUp(async, heater);
        accept(async, heater, const StopHeater());
        expect(
          send(async, heater, const StartVentilation()),
          isRejection(CommandRejection.notAllowedNow),
        );
        expect(heater.state.phase, RunPhase.coolingDown);

        async.elapse(timings.coolingDown);
        accept(async, heater, const StartVentilation());
        expect(heater.state.phase, RunPhase.ventilating);
      });
    });

    test('is unsupported on a heater without ventilation', () {
      withHeater((async, heater) {
        expect(
          send(async, heater, const StartVentilation()),
          isRejection(CommandRejection.unsupported),
        );
        expect(heater.state.phase, RunPhase.off);
      }, capabilities: const HeaterCapabilities(levelRange: LevelRange(1, 6)));
    });
  });

  group('settings', () {
    /// Brings a fresh heater to [phase] and runs [body] there.
    void inPhase(
      RunPhase phase,
      void Function(FakeAsync async, FakeHeater heater) body,
    ) {
      withHeater((async, heater) {
        switch (phase) {
          case RunPhase.off:
            break;
          case RunPhase.selfTest:
            accept(async, heater, const StartHeating());
          case RunPhase.igniting:
            accept(async, heater, const StartHeating());
            async.elapse(timings.selfTest);
          case RunPhase.running:
            runUp(async, heater);
          case RunPhase.coolingDown:
            runUp(async, heater);
            accept(async, heater, const StopHeater());
          case RunPhase.ventilating:
            accept(async, heater, const StartVentilation());
          case RunPhase.fault:
            heater.injectFault(flameOut);
          default:
            fail('FakeHeater never enters $phase');
        }
        expect(heater.state.phase, phase);
        body(async, heater);
        expect(heater.state.phase, phase);
      });
    }

    for (final phase in [
      RunPhase.off,
      RunPhase.selfTest,
      RunPhase.igniting,
      RunPhase.running,
      RunPhase.coolingDown,
      RunPhase.ventilating,
      RunPhase.fault,
    ]) {
      test('are stored while ${phase.name}', () {
        inPhase(phase, (async, heater) {
          accept(async, heater, const SetHeatingMode(HeatingMode.level));
          accept(async, heater, const SetHeatingLevel(9));
          accept(async, heater, const SetTargetTemperature(26.5));
          accept(async, heater, const SetFanLevel(2));
          expect(heater.state.heatingMode, HeatingMode.level);
          expect(heater.state.heatingLevel, 9);
          expect(heater.state.targetTemperature, 26.5);
          expect(heater.state.fanLevel, 2);

          accept(async, heater, const SetHeatingMode(HeatingMode.temperature));
          expect(heater.state.heatingMode, HeatingMode.temperature);
        });
      });
    }

    test('are emitted once each, and not at all when nothing changes', () {
      withHeater((async, heater) {
        final seen = <HeaterState>[];
        heater.states.listen(seen.add);

        accept(async, heater, const SetFanLevel(8));
        accept(async, heater, const SetFanLevel(8));
        accept(async, heater, const SetHeatingMode(HeatingMode.temperature));
        accept(async, heater, const SetHeatingLevel(2));

        expect(seen.map((s) => (s.fanLevel, s.heatingLevel)), [(8, 6), (8, 2)]);
        expect(seen.last, heater.state);
      });
    });

    test(
      'are rejected outside the heater\'s ranges, and leave it as it was',
      () {
        withHeater((async, heater) {
          final before = heater.state;
          for (final command in const [
            SetHeatingLevel(0),
            SetHeatingLevel(11),
            SetTargetTemperature(7.5),
            SetTargetTemperature(32.5),
            SetFanLevel(0),
            SetFanLevel(11),
          ]) {
            expect(
              send(async, heater, command),
              isRejection(CommandRejection.outOfRange),
              reason: '$command',
            );
          }
          expect(heater.state, before);
        });
      },
    );

    test('are rejected when the heater lacks the feature', () {
      withHeater((async, heater) {
        final before = heater.state;
        for (final command in const [
          SetHeatingMode(HeatingMode.temperature),
          SetTargetTemperature(21),
          SetFanLevel(3),
        ]) {
          expect(
            send(async, heater, command),
            isRejection(CommandRejection.unsupported),
            reason: '$command',
          );
        }
        expect(heater.state, before);
      }, capabilities: const HeaterCapabilities(levelRange: LevelRange(1, 6)));
    });
  });

  group('faults', () {
    test('injectFault goes to fault with the error, from off', () {
      withHeater((async, heater) {
        final seen = <HeaterState>[];
        heater.states.listen(seen.add);

        heater.injectFault(flameOut);
        async.flushMicrotasks();
        expect(heater.state.phase, RunPhase.fault);
        expect(heater.state.error, flameOut);
        expect(seen.single.phase, RunPhase.fault);
        expect(seen.single.error, flameOut);
      });
    });

    test('injectFault while starting cancels the rest of the start', () {
      withHeater((async, heater) {
        accept(async, heater, const StartHeating());
        async.elapse(const Duration(seconds: 3));
        heater.injectFault(flameOut);

        async.elapse(const Duration(hours: 1));
        expect(heater.state.phase, RunPhase.fault);
        expect(heater.state.error, flameOut);
      });
    });

    test('injectFault while cooling down cancels the cool down', () {
      withHeater((async, heater) {
        runUp(async, heater);
        accept(async, heater, const StopHeater());
        heater.injectFault(flameOut);

        async.elapse(const Duration(hours: 1));
        expect(heater.state.phase, RunPhase.fault);
      });
    });

    test('a second fault replaces the first', () {
      withHeater((async, heater) {
        const overheat = HeaterError(
          category: HeaterErrorCategory.overheat,
          rawCode: 3,
          displayCode: 'E03',
        );
        heater.injectFault(flameOut);
        heater.injectFault(overheat);
        expect(heater.state.phase, RunPhase.fault);
        expect(heater.state.error, overheat);
      });
    });

    test('starting heating again clears the fault and runs up', () {
      withHeater((async, heater) {
        runUp(async, heater);
        heater.injectFault(flameOut);
        final phases = recordPhases(heater);

        accept(async, heater, const StartHeating());
        expect(heater.state.phase, RunPhase.selfTest);
        expect(heater.state.error, isNull);

        async.elapse(timings.selfTest + timings.igniting);
        expect(heater.state.phase, RunPhase.running);
        expect(heater.state.error, isNull);
        expect(phases, [
          RunPhase.selfTest,
          RunPhase.igniting,
          RunPhase.running,
        ]);
      });
    });

    test('starting the fan clears the fault', () {
      withHeater((async, heater) {
        heater.injectFault(flameOut);
        accept(async, heater, const StartVentilation());
        expect(heater.state.phase, RunPhase.ventilating);
        expect(heater.state.error, isNull);
      });
    });

    test('stop leaves the fault in place', () {
      withHeater((async, heater) {
        heater.injectFault(flameOut);
        accept(async, heater, const StopHeater());
        async.elapse(const Duration(hours: 1));
        expect(heater.state.phase, RunPhase.fault);
        expect(heater.state.error, flameOut);
      });
    });
  });

  group('simulation', () {
    test('cabin climbs to the target in temperature mode and holds', () {
      withHeater((async, heater) {
        runUp(async, heater);
        final start = heater.state.cabinTemperature!;
        expect(start, 12);

        var last = start;
        for (var i = 0; i < 30; i++) {
          async.elapse(oneSecond);
          final now = heater.state.cabinTemperature!;
          expect(now, greaterThan(last));
          expect(now, lessThanOrEqualTo(21));
          last = now;
        }
        expect(last, 15);

        async.elapse(const Duration(minutes: 10));
        expect(heater.state.cabinTemperature, 21);
        async.elapse(const Duration(minutes: 10));
        expect(heater.state.cabinTemperature, 21);
      });
    });

    test('cabin follows a new target, down as well as up', () {
      withHeater((async, heater) {
        runUp(async, heater);
        async.elapse(const Duration(minutes: 10));
        expect(heater.state.cabinTemperature, 21);

        accept(async, heater, const SetTargetTemperature(17.5));
        async.elapse(const Duration(minutes: 10));
        expect(heater.state.cabinTemperature, 17.5);

        // The heater cannot cool the cabin below ambient.
        accept(async, heater, const SetTargetTemperature(8));
        async.elapse(const Duration(minutes: 10));
        expect(heater.state.cabinTemperature, 12);
      });
    });

    test('cabin settles higher at a higher level in level mode', () {
      double settledAt(int level) {
        late double cabin;
        withHeater((async, heater) {
          accept(async, heater, const SetHeatingMode(HeatingMode.level));
          accept(async, heater, SetHeatingLevel(level));
          runUp(async, heater);
          async.elapse(const Duration(seconds: 5));
          expect(heater.state.cabinTemperature, greaterThan(12));
          async.elapse(const Duration(minutes: 30));
          cabin = heater.state.cabinTemperature!;
        });
        return cabin;
      }

      expect(settledAt(1), 14);
      expect(settledAt(4), 20);
      expect(settledAt(10), 32);
    });

    test('cabin does not warm before the heater is running', () {
      withHeater((async, heater) {
        accept(async, heater, const StartHeating());
        async.elapse(timings.selfTest + timings.igniting - oneSecond);
        expect(heater.state.phase, RunPhase.igniting);
        expect(heater.state.cabinTemperature, 12);
      });
    });

    test('cabin drifts back to ambient after a stop', () {
      withHeater((async, heater) {
        runUp(async, heater);
        async.elapse(const Duration(minutes: 10));
        accept(async, heater, const StopHeater());

        async.elapse(const Duration(seconds: 10));
        expect(heater.state.cabinTemperature, 20);
        async.elapse(const Duration(minutes: 10));
        expect(heater.state.phase, RunPhase.off);
        expect(heater.state.cabinTemperature, 12);
      });
    });

    test('body warms a little while igniting and a lot while running', () {
      withHeater((async, heater) {
        accept(async, heater, const StartHeating());
        async.elapse(timings.selfTest);
        expect(heater.state.bodyTemperature, 12);

        async.elapse(timings.igniting);
        final igniting = heater.state.bodyTemperature!;
        expect(igniting, greaterThan(12));
        expect(igniting, lessThanOrEqualTo(60));

        async.elapse(const Duration(seconds: 10));
        expect(heater.state.bodyTemperature, greaterThan(igniting + 40));
        async.elapse(const Duration(minutes: 5));
        expect(heater.state.bodyTemperature, 160);
      });
    });

    test('body cools while cooling down, back to ambient', () {
      withHeater((async, heater) {
        runUp(async, heater);
        async.elapse(const Duration(minutes: 5));
        accept(async, heater, const StopHeater());

        var last = heater.state.bodyTemperature!;
        expect(last, 160);
        for (var i = 0; i < timings.coolingDown.inSeconds - 1; i++) {
          async.elapse(oneSecond);
          expect(heater.state.phase, RunPhase.coolingDown);
          expect(heater.state.bodyTemperature, lessThan(last));
          last = heater.state.bodyTemperature!;
        }

        async.elapse(const Duration(minutes: 5));
        expect(heater.state.bodyTemperature, 12);
      });
    });

    test(
      'supply voltage sags in selfTest, more while igniting, then recovers',
      () {
        withHeater((async, heater) {
          expect(heater.state.supplyVoltage, 12.8);

          accept(async, heater, const StartHeating());
          expect(heater.state.supplyVoltage, 12.5);
          async.elapse(timings.selfTest);
          expect(heater.state.supplyVoltage, 11.9);
          async.elapse(timings.igniting);
          expect(heater.state.supplyVoltage, 12.8);

          accept(async, heater, const StopHeater());
          expect(heater.state.supplyVoltage, 12.8);
        });
      },
    );

    test('two heaters given the same commands report the same states', () {
      List<HeaterState> run() {
        final seen = <HeaterState>[];
        withHeater((async, heater) {
          heater.states.listen(seen.add);
          runUp(async, heater);
          async.elapse(const Duration(seconds: 45));
          accept(async, heater, const SetHeatingMode(HeatingMode.level));
          async.elapse(const Duration(seconds: 45));
          accept(async, heater, const StopHeater());
          async.elapse(const Duration(minutes: 2));
        });
        return seen;
      }

      final first = run();
      expect(first, hasLength(greaterThan(100)));
      expect(run(), first);
    });

    test('never emits two equal states in a row', () {
      withHeater((async, heater) {
        final seen = <HeaterState>[heater.state];
        heater.states.listen(seen.add);
        runUp(async, heater);
        async.elapse(const Duration(minutes: 3));
        accept(async, heater, const StopHeater());
        async.elapse(const Duration(minutes: 3));

        expect(seen, hasLength(greaterThan(100)));
        for (var i = 1; i < seen.length; i++) {
          expect(seen[i], isNot(seen[i - 1]), reason: 'event $i');
        }
      });
    });
  });

  group('states', () {
    test('is a broadcast stream that every listener hears', () {
      withHeater((async, heater) {
        expect(heater.states.isBroadcast, isTrue);
        final first = <RunPhase>[];
        final second = <RunPhase>[];
        heater.states.listen((s) => first.add(s.phase));
        heater.states.listen((s) => second.add(s.phase));

        accept(async, heater, const StartVentilation());
        expect(first, [RunPhase.ventilating]);
        expect(second, [RunPhase.ventilating]);
      });
    });

    test('does not replay the current state to a new listener', () {
      withHeater((async, heater) {
        accept(async, heater, const StartVentilation());
        final seen = <HeaterState>[];
        heater.states.listen(seen.add);
        async.flushMicrotasks();
        expect(seen, isEmpty);
      });
    });
  });

  group('link', () {
    test('is connected in every phase and never changes', () {
      withHeater((async, heater) {
        final seen = <HeaterLink>[];
        heater.linkChanges.listen(seen.add);
        expect(heater.link, HeaterLink.connected);
        runUp(async, heater);
        heater.injectFault(flameOut);
        async.elapse(const Duration(minutes: 1));
        expect(heater.link, HeaterLink.connected);
        expect(seen, isEmpty);
      });
    });

    test('its stream ends when the heater is closed', () {
      fakeAsync((async) {
        final heater = FakeHeater(timings: timings);
        var done = false;
        heater.linkChanges.listen((_) {}, onDone: () => done = true);
        heater.close();
        async.flushMicrotasks();
        expect(done, isTrue);
        expect(heater.link, HeaterLink.connected);
      });
    });
  });

  group('close', () {
    test('ends the stream and stops every timer, mid start', () {
      fakeAsync((async) {
        final heater = FakeHeater(timings: timings);
        final seen = <HeaterState>[];
        var done = false;
        heater.states.listen(seen.add, onDone: () => done = true);

        heater.send(const StartHeating());
        async.elapse(const Duration(seconds: 2));
        expect(async.periodicTimerCount, 1);
        expect(async.nonPeriodicTimerCount, 1);
        expect(done, isFalse);

        var closed = false;
        heater.close().then((_) => closed = true);
        async.flushMicrotasks();
        expect(closed, isTrue);
        expect(done, isTrue);
        expect(async.pendingTimers, isEmpty);

        final before = seen.length;
        final last = heater.state;
        async.elapse(const Duration(hours: 1));
        expect(seen, hasLength(before));
        expect(heater.state, last);
        expect(heater.state.phase, RunPhase.selfTest);
      });
    });

    test('stops the cool down timer', () {
      fakeAsync((async) {
        final heater = FakeHeater(timings: timings);
        runUp(async, heater);
        accept(async, heater, const StopHeater());
        expect(async.nonPeriodicTimerCount, 1);

        heater.close();
        async.flushMicrotasks();
        expect(async.pendingTimers, isEmpty);
        async.elapse(const Duration(hours: 1));
        expect(heater.state.phase, RunPhase.coolingDown);
      });
    });

    test('can be called twice', () {
      fakeAsync((async) {
        final heater = FakeHeater(timings: timings);
        var closes = 0;
        heater.close().then((_) => closes++);
        heater.close().then((_) => closes++);
        async.flushMicrotasks();
        expect(closes, 2);
      });
    });

    test('makes send and injectFault a StateError', () {
      fakeAsync((async) {
        final heater = FakeHeater(timings: timings);
        heater.close();
        async.flushMicrotasks();

        expect(send(async, heater, const StartHeating()), isStateError);
        expect(() => heater.injectFault(flameOut), throwsStateError);
        expect(heater.state.phase, RunPhase.off);
        expect(async.pendingTimers, isEmpty);
      });
    });
  });
}
