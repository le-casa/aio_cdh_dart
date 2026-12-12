// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'package:aio_cdh_dart/aio_cdh_dart.dart';
import 'package:aio_cdh_dart/src/drivers/hcalory/hcalory_commands.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

import 'support.dart';

/// The moment the captured clock message was built for: 18:40:15 on
/// Tuesday 2026-12-08.
final capturedClockTime = DateTime(2026, 12, 8, 18, 40, 15);

const oneSecond = Duration(seconds: 1);

final String pinFrame = commandHex(pinVector);
final String pinAccepted = replyHex(pinVector);
final String clockFrame = commandHex(clockVector);
final String buttonOn = commandHex(buttonOnVector);
final String buttonFanOnly = hexOf(
  HcaloryCommands.button(HcaloryButton.fanOnly).encode(),
);

/// A session on fake time with the test playing the heater.
final class Rig {
  Rig(this.async, {String pin = '0000', Object? writeError})
    : transport = FakeTransport()..writeError = writeError {
    session = HcalorySession(transport, pin: pin, now: () => capturedClockTime);
    session.states.listen(states.add, onDone: () => statesDone = true);
    session.linkChanges.listen(links.add, onDone: () => linksDone = true);
    session.statuses.listen(statuses.add, onDone: () => statusesDone = true);
    async.flushMicrotasks();
  }

  final FakeAsync async;
  final FakeTransport transport;
  late final HcalorySession session;
  final List<HeaterState> states = [];
  final List<HeaterLink> links = [];
  final List<HcaloryStatus> statuses = [];
  bool statesDone = false;
  bool linksDone = false;
  bool statusesDone = false;

  /// The frames written since the PIN, which is always the first.
  List<String> get sent => transport.writes.sublist(1);

  /// The heater sends one notification.
  void heaterSends(String hex) {
    transport.notify(hex);
    async.flushMicrotasks();
  }

  /// The heater accepts the PIN and pushes the captured status frame with
  /// this [label], as it does on connecting.
  void connect(String label) {
    heaterSends(pinAccepted);
    heaterSends(statusHex(label));
    expect(session.link, HeaterLink.connected);
  }

  /// Sends [command] and returns what the future completed with: null
  /// when it was taken, otherwise the error.
  Object? send(HeaterCommand command) {
    Object? error;
    var done = false;
    session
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

  /// Sends [command], expecting it to be rejected.
  CommandRejectedException rejected(HeaterCommand command) {
    final error = send(command);
    expect(error, isA<CommandRejectedException>(), reason: '$command');
    return error as CommandRejectedException;
  }
}

/// Runs [body] against a session on fake time, then closes the session and
/// checks that it left no timer behind.
void withSession(
  void Function(Rig rig) body, {
  String pin = '0000',
  Object? writeError,
}) {
  fakeAsync((async) {
    final rig = Rig(async, pin: pin, writeError: writeError);
    body(rig);
    rig.session.close();
    async.flushMicrotasks();
    expect(async.pendingTimers, isEmpty);
  });
}

void main() {
  group('opening', () {
    test('the first thing written is the captured PIN frame, without '
        'response', () {
      withSession((rig) {
        expect(rig.transport.writes, [pinFrame]);
        expect(rig.transport.withResponse, [false]);
      });
    });

    test('before the heater answers the link is connecting and the state '
        'is not a reading', () {
      withSession((rig) {
        expect(rig.session.link, HeaterLink.connecting);
        expect(rig.session.linkLoss, isNull);
        expect(rig.session.state, const HeaterState(phase: RunPhase.unknown));
        expect(rig.session.status, isNull);
        expect(rig.states, isEmpty);
        expect(rig.links, isEmpty);
      });
    });

    test('the PIN reply alone does not make the link connected', () {
      withSession((rig) {
        rig.heaterSends(pinAccepted);
        expect(rig.session.link, HeaterLink.connecting);
        expect(rig.session.linkLoss, isNull);
      });
    });

    test('the first status frame makes it connected, with a state', () {
      withSession((rig) {
        rig.heaterSends(pinAccepted);
        rig.heaterSends(statusHex(standbyAfterAutoStop));
        expect(rig.session.link, HeaterLink.connected);
        expect(rig.links, [HeaterLink.connected]);
        expect(rig.session.state.phase, RunPhase.standby);
        expect(rig.session.state.targetTemperature, 22);
        expect(rig.states, [rig.session.state]);
        expect(rig.session.status?.autoStartStop, isTrue);
      });
    });

    test('the session describes itself as an Hcalory heater', () {
      withSession((rig) {
        expect(rig.session.description.family, 'hcalory');
        expect(rig.session.capabilities, HcalorySession.heaterCapabilities);
      });
    });

    test('with no PIN given it signs in with the default, the PIN the '
        'captured heater takes', () {
      fakeAsync((async) {
        final transport = FakeTransport();
        final session = HcalorySession(transport);
        async.flushMicrotasks();
        expect(HcalorySession.defaultPin, '0000');
        expect(transport.writes, [pinFrame]);
        session.close();
        async.flushMicrotasks();
      });
    });

    test('the captured PIN reply says the PIN was accepted', () {
      withSession((rig) {
        expect(rig.session.pinAccepted, isFalse);
        rig.heaterSends(pinAccepted);
        expect(rig.session.pinAccepted, isTrue);
        rig.heaterSends(statusHex(heating25C));
        expect(rig.session.pinAccepted, isTrue);
      });
    });

    test('another PIN is sent digit by digit', () {
      withSession((rig) {
        expect(
          rig.transport.writes.single,
          hexOf(HcaloryCommands.pin('4071').encode()),
        );
      }, pin: '4071');
    });

    test('a PIN that is not four digits is refused before anything is '
        'written', () {
      fakeAsync((async) {
        final transport = FakeTransport();
        expect(
          () => HcalorySession(transport, pin: '12345'),
          throwsArgumentError,
        );
        async.flushMicrotasks();
        expect(transport.writes, isEmpty);
        expect(transport.hasListener, isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a duration that is not positive is refused', () {
      fakeAsync((async) {
        final transport = FakeTransport();
        expect(
          () => HcalorySession(transport, clockInterval: Duration.zero),
          throwsArgumentError,
        );
        expect(
          () => HcalorySession(transport, connectTimeout: Duration.zero),
          throwsArgumentError,
        );
        expect(
          () => HcalorySession(
            transport,
            statusTimeout: const Duration(seconds: -1),
          ),
          throwsArgumentError,
        );
        expect(transport.writes, isEmpty);
        expect(async.pendingTimers, isEmpty);
      });
    });
  });

  group('capabilities', () {
    test('are levels 1 to 10, targets 0 to 40 °C, fan only, no fan level, '
        'and a restart hold-off', () {
      const capabilities = HcalorySession.heaterCapabilities;
      expect(capabilities.levelRange, const LevelRange(1, 10));
      expect(
        capabilities.targetTemperatureRange,
        const TemperatureRange(0, 40),
      );
      expect(capabilities.ventilation, isTrue);
      expect(capabilities.fanLevelRange, isNull);
      expect(capabilities.hasFanLevel, isFalse);
      expect(capabilities.restartHoldOff, const Duration(seconds: 135));
    });

    test('the restart hold-off is the earliest start a capture saw '
        'accepted after a fault began', () {
      // Capture, 2026-12-11: button 02 was ignored 23.6 s, 30.4 s and
      // 69.8 s after the first fault frame, and taken 135.0 s and 150.7 s
      // after it.
      const holdOff = Duration(seconds: 135);
      expect(HcalorySession.heaterCapabilities.restartHoldOff, holdOff);
      expect(holdOff, greaterThan(const Duration(milliseconds: 69800)));
      expect(holdOff, lessThanOrEqualTo(const Duration(seconds: 135)));
    });
  });

  group('holding the link', () {
    test('the captured clock message goes out every 3 seconds', () {
      withSession((rig) {
        rig.connect(heating25C);
        rig.async.elapse(const Duration(milliseconds: 2999));
        expect(rig.sent, isEmpty);
        rig.async.elapse(const Duration(milliseconds: 1));
        expect(rig.sent, [clockFrame]);
        expect(rig.transport.withResponse, everyElement(isFalse));
        rig.async.elapse(const Duration(seconds: 3));
        expect(rig.sent, [clockFrame, clockFrame]);
      });
    });

    test('it keeps going for as long as status frames arrive', () {
      withSession((rig) {
        rig.connect(heating25C);
        for (var second = 0; second < 600; second++) {
          rig.async.elapse(oneSecond);
          rig.heaterSends(statusHex(heating25C));
        }
        expect(rig.sent, hasLength(200));
        expect(rig.sent, everyElement(clockFrame));
        expect(rig.session.link, HeaterLink.connected);
      });
    });

    test('the clock message carries the time when it is sent', () {
      fakeAsync((async) {
        final transport = FakeTransport();
        var now = DateTime(2026, 12, 13, 23, 59, 57); // a Sunday
        final session = HcalorySession(transport, now: () => now);
        async.elapse(const Duration(seconds: 3));
        now = DateTime(2026, 12, 14, 0, 0, 0); // Monday
        async.elapse(const Duration(seconds: 3));
        expect(transport.writes.sublist(1), [
          hexOf(
            HcaloryCommands.clock(DateTime(2026, 12, 13, 23, 59, 57)).encode(),
          ),
          hexOf(HcaloryCommands.clock(DateTime(2026, 12, 14)).encode()),
        ]);
        session.close();
        async.flushMicrotasks();
      });
    });

    test('the interval can be changed', () {
      fakeAsync((async) {
        final transport = FakeTransport();
        final session = HcalorySession(
          transport,
          clockInterval: const Duration(seconds: 5),
          now: () => capturedClockTime,
        );
        async.elapse(const Duration(seconds: 9));
        expect(transport.writes, [pinFrame, clockFrame]);
        session.close();
        async.flushMicrotasks();
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a clock message that fails to write does not end the session', () {
      withSession((rig) {
        rig.connect(heating25C);
        rig.transport.writeError = StateError('write failed');
        rig.async.elapse(const Duration(seconds: 3));
        expect(rig.sent, isEmpty);
        expect(rig.session.link, HeaterLink.connected);
        rig.transport.writeError = null;
        rig.async.elapse(const Duration(seconds: 3));
        expect(rig.sent, [clockFrame]);
      });
    });
  });

  group('status frames', () {
    test('each change is emitted once, in order', () {
      withSession((rig) {
        rig.connect(standbyAfterAutoStop);
        rig.heaterSends(statusHex('Start-up step 2 (81): fan'));
        rig.heaterSends(
          statusHex('Start-up step 4 (87): fan, glow plug and fuel pump'),
        );
        rig.heaterSends(statusHex(heating25C));
        expect(rig.states.map((s) => s.phase), [
          RunPhase.standby,
          RunPhase.selfTest,
          RunPhase.igniting,
          RunPhase.running,
        ]);
        expect(rig.session.state, rig.states.last);
        expect(rig.links, [HeaterLink.connected]);
      });
    });

    test('the same frame again emits nothing', () {
      withSession((rig) {
        rig.connect(heating25C);
        rig.heaterSends(statusHex(heating25C));
        rig.heaterSends(statusHex(heating25C));
        expect(rig.states, hasLength(1));
        expect(rig.statuses, hasLength(1));
      });
    });

    test('a status frame sent as a reply updates the state too', () {
      withSession((rig) {
        rig.connect(heating25C);
        // Capture: the heater answers a set-temperature command with a
        // status frame of kind 3 that already shows the new target.
        rig.heaterSends(replyHex(setTarget27CVector));
        expect(rig.session.state.targetTemperature, 27);
        expect(rig.session.status?.isReply, isTrue);
      });
    });

    test('Fahrenheit frames come out in Celsius', () {
      withSession((rig) {
        rig.connect(heating104F);
        expect(rig.session.state.targetTemperature, 40);
        expect(rig.session.state.cabinTemperature, 18.9);
        expect(
          rig.session.status?.temperatureUnit,
          HcaloryTemperatureUnit.fahrenheit,
        );
      });
    });

    test('two frames in one notification are both read', () {
      withSession((rig) {
        rig.heaterSends(pinAccepted);
        // Capture, 2026-12-08 18:40:17: a status frame and a timer reply
        // in one notification. Both halves are real frames.
        rig.heaterSends(
          statusHex(standbyAfterAutoStop) + replyHex(timersReadVector),
        );
        expect(rig.session.link, HeaterLink.connected);
        expect(rig.session.state.phase, RunPhase.standby);
        expect(rig.session.rejectedFrames, 0);

        rig.heaterSends(replyHex(timersReadVector) + statusHex(heating25C));
        expect(rig.session.state.phase, RunPhase.running);
      });
    });

    test('a change the shared model has no field for shows in statuses '
        'only', () {
      withSession((rig) {
        rig.connect(heatingOffsetFeet);
        // Capture: the same readings with plateau mode off and no offset.
        rig.heaterSends(statusHex(heatingPlateauOff));
        expect(rig.states, hasLength(1));
        expect(rig.statuses, hasLength(2));
        expect(rig.statuses.first.plateauMode, isTrue);
        expect(rig.statuses.first.altitudeOffset, 300);
        expect(rig.session.status?.plateauMode, isFalse);
        expect(rig.session.status?.altitudeOffset, 0);
      });
    });

    test('bytes that are not a frame are counted and change nothing', () {
      withSession((rig) {
        rig.connect(heating25C);
        final broken = bytesOf(statusHex(gearLevel10))..[22] = 0x03;
        rig.heaterSends(hexOf(broken));
        rig.heaterSends('deadbeef');
        rig.heaterSends('');
        expect(rig.session.rejectedFrames, 2);
        expect(rig.session.state.heatingMode, HeatingMode.temperature);
        expect(rig.states, hasLength(1));
        expect(rig.session.link, HeaterLink.connected);
      });
    });

    test('frames of other data points are ignored', () {
      withSession((rig) {
        rig.connect(heating25C);
        rig.heaterSends(replyHex(timersReadVector));
        rig.heaterSends(
          replyHex('Temperature unit query, heater in Fahrenheit'),
        );
        expect(rig.states, hasLength(1));
        expect(rig.session.rejectedFrames, 0);
        expect(rig.session.link, HeaterLink.connected);
      });
    });

    test('a status frame with no PIN reply still connects', () {
      withSession((rig) {
        rig.heaterSends(statusHex(heating25C));
        expect(rig.session.link, HeaterLink.connected);
        expect(rig.session.pinAccepted, isFalse);
      });
    });
  });

  group('a lost link', () {
    /// Checks that the session has given up: it says why, keeps its last
    /// reading, holds no timer and no longer listens.
    void expectLost(Rig rig, HcaloryLinkLoss why) {
      expect(rig.session.link, HeaterLink.lost);
      expect(rig.session.linkLoss, why);
      expect(rig.links.last, HeaterLink.lost);
      expect(rig.links.where((l) => l == HeaterLink.lost), hasLength(1));
      expect(rig.async.pendingTimers, isEmpty);
      expect(rig.transport.hasListener, isFalse);
      expect(rig.statesDone, isFalse);
      final written = rig.transport.writes.length;
      rig.async.elapse(const Duration(minutes: 1));
      expect(rig.transport.writes, hasLength(written));
    }

    test('no status frame within the connect timeout', () {
      withSession((rig) {
        rig.heaterSends(pinAccepted);
        rig.async.elapse(const Duration(milliseconds: 9999));
        expect(rig.session.link, HeaterLink.connecting);
        rig.async.elapse(const Duration(milliseconds: 1));
        expectLost(rig, HcaloryLinkLoss.noStatus);
        // The PIN was taken, so this silence is not about the PIN.
        expect(rig.session.pinAccepted, isTrue);
        expect(rig.session.state.phase, RunPhase.unknown);
        expect(rig.links, [HeaterLink.lost]);
      });
    });

    test('status frames stop', () {
      withSession((rig) {
        rig.connect(heating25C);
        final reading = rig.session.state;
        rig.async.elapse(const Duration(milliseconds: 9999));
        expect(rig.session.link, HeaterLink.connected);
        rig.async.elapse(const Duration(milliseconds: 1));
        expectLost(rig, HcaloryLinkLoss.statusStopped);
        expect(rig.session.state, reading);
        expect(rig.links, [HeaterLink.connected, HeaterLink.lost]);
      });
    });

    test('each status frame puts the silence timer back to the start', () {
      withSession((rig) {
        rig.connect(heating25C);
        // Capture: in temperature mode a frame was sometimes missed,
        // leaving 4 s between frames.
        for (var i = 0; i < 20; i++) {
          rig.async.elapse(const Duration(seconds: 4));
          rig.heaterSends(statusHex(heating25C));
        }
        expect(rig.session.link, HeaterLink.connected);
        rig.async.elapse(const Duration(seconds: 10));
        expectLost(rig, HcaloryLinkLoss.statusStopped);
      });
    });

    test('the connection drops', () {
      withSession((rig) {
        rig.connect(heating25C);
        rig.transport.drop();
        rig.async.flushMicrotasks();
        expectLost(rig, HcaloryLinkLoss.transportClosed);
        expect(rig.session.state.phase, RunPhase.running);
      });
    });

    test('the connection fails with an error', () {
      withSession((rig) {
        rig.connect(heating25C);
        rig.transport.fail(StateError('disconnected'));
        rig.async.flushMicrotasks();
        expectLost(rig, HcaloryLinkLoss.transportClosed);
      });
    });

    test('the connection drops before the heater ever answered', () {
      withSession((rig) {
        rig.transport.drop();
        rig.async.flushMicrotasks();
        expectLost(rig, HcaloryLinkLoss.transportClosed);
        // Nothing says whether the PIN was the reason.
        expect(rig.session.pinAccepted, isFalse);
        expect(rig.session.status, isNull);
      });
    });

    test('silence after the PIN, with no reply at all', () {
      withSession((rig) {
        rig.async.elapse(const Duration(seconds: 10));
        expectLost(rig, HcaloryLinkLoss.noStatus);
        expect(rig.session.pinAccepted, isFalse);
      });
    });

    test('the connection drops after the PIN was accepted, before the '
        'first status frame', () {
      withSession((rig) {
        rig.heaterSends(pinAccepted);
        rig.transport.drop();
        rig.async.flushMicrotasks();
        expectLost(rig, HcaloryLinkLoss.transportClosed);
        expect(rig.session.pinAccepted, isTrue);
      });
    });

    test('the PIN cannot be written', () {
      withSession((rig) {
        expectLost(rig, HcaloryLinkLoss.pinNotSent);
        expect(rig.transport.writes, isEmpty);
      }, writeError: StateError('not connected'));
    });

    test('the heater does not accept the PIN (source only, no capture)', () {
      withSession((rig) {
        // The captured reply to an accepted PIN ends in 01. No refusal has
        // been captured: this is that reply with its last content byte 00.
        rig.heaterSends(withByte(pinAccepted, {17: 0x00}));
        expectLost(rig, HcaloryLinkLoss.pinRefused);
        expect(rig.session.pinAccepted, isFalse);
      });
    });

    test('nothing can be sent once the link is lost, not even a stop', () {
      withSession((rig) {
        rig.connect(heating25C);
        rig.transport.drop();
        rig.async.flushMicrotasks();
        for (final command in const [
          StopHeater(),
          StartHeating(),
          SetTargetTemperature(20),
        ]) {
          final error = rig.send(command);
          expect(error, isA<HeaterLinkException>(), reason: '$command');
          expect((error as HeaterLinkException).link, HeaterLink.lost);
        }
        expect(rig.sent, isEmpty);
      });
    });

    test('frames that arrive after the link is lost are not read', () {
      withSession((rig) {
        rig.connect(heating25C);
        rig.async.elapse(const Duration(seconds: 10));
        expect(rig.session.link, HeaterLink.lost);
        rig.heaterSends(statusHex(gearLevel10));
        expect(rig.session.link, HeaterLink.lost);
        expect(rig.session.state.heatingMode, HeatingMode.temperature);
      });
    });
  });

  group('send', () {
    group('StopHeater', () {
      test('writes the captured off button in every phase', () {
        for (final label in [
          offAfterManualStop,
          standbyAfterAutoStop,
          'Start-up step 3 (83): fan and glow plug',
          heating25C,
          gearLevel5,
          shutDownManual,
          fanOnlyLevel10,
        ]) {
          withSession((rig) {
            rig.connect(label);
            expect(rig.send(const StopHeater()), isNull, reason: label);
            expect(rig.sent, [commandHex(buttonOffVector)], reason: label);
            expect(rig.transport.withResponse, everyElement(isFalse));
          });
        }
      });

      test('is written even before the heater has reported anything', () {
        withSession((rig) {
          expect(rig.session.link, HeaterLink.connecting);
          expect(rig.send(const StopHeater()), isNull);
          expect(rig.sent, [commandHex(buttonOffVector)]);
        });
      });
    });

    test('any other command waits for the first status frame', () {
      withSession((rig) {
        rig.heaterSends(pinAccepted);
        for (final command in const [
          StartHeating(),
          StartVentilation(),
          SetHeatingMode(HeatingMode.level),
          SetHeatingLevel(3),
          SetTargetTemperature(20),
        ]) {
          final error = rig.send(command);
          expect(error, isA<HeaterLinkException>(), reason: '$command');
          expect((error as HeaterLinkException).link, HeaterLink.connecting);
        }
        expect(rig.sent, isEmpty);
      });
    });

    group('SetTargetTemperature', () {
      test('in Celsius writes the captured 27 °C frame', () {
        withSession((rig) {
          rig.connect(heating25C);
          expect(rig.send(const SetTargetTemperature(27)), isNull);
          expect(rig.sent, [commandHex(setTarget27CVector)]);
        });
      });

      test('with the heater in Fahrenheit writes the captured 103 °F '
          'frame', () {
        withSession((rig) {
          rig.connect(heating104F);
          expect(
            rig.send(const SetTargetTemperature((103 - 32) * 5 / 9)),
            isNull,
          );
          expect(rig.sent, [commandHex(setTarget103FVector)]);
        });
      });

      test('follows the heater when it changes unit', () {
        withSession((rig) {
          rig.connect(heating25C);
          rig.heaterSends(statusHex(heating104F));
          expect(rig.send(const SetTargetTemperature(20)), isNull);
          rig.heaterSends(statusHex(heating25C));
          expect(rig.send(const SetTargetTemperature(20)), isNull);
          expect(rig.sent, [
            hexOf(
              HcaloryCommands.targetTemperature(
                20,
                unit: HcaloryTemperatureUnit.fahrenheit,
              ).encode(),
            ),
            hexOf(
              HcaloryCommands.targetTemperature(
                20,
                unit: HcaloryTemperatureUnit.celsius,
              ).encode(),
            ),
          ]);
          expect(bytesOf(rig.sent[0]).sublist(12, 14), [68, 0x01]);
          expect(bytesOf(rig.sent[1]).sublist(12, 14), [20, 0x00]);
        });
      });

      test('is taken during start-up, as the capture showed', () {
        withSession((rig) {
          rig.connect('Start-up step 3 (83): fan and glow plug');
          expect(rig.send(const SetTargetTemperature(23)), isNull);
          expect(rig.sent, hasLength(1));
        });
      });

      test('is not sent outside temperature mode', () {
        for (final label in [
          gearLevel5,
          offAfterManualStop,
          standbyAfterAutoStop,
          shutDownAuto,
          fanOnlyLevel10,
        ]) {
          withSession((rig) {
            rig.connect(label);
            final e = rig.rejected(const SetTargetTemperature(20));
            expect(e.reason, CommandRejection.notAllowedNow, reason: label);
            expect(rig.sent, isEmpty, reason: label);
          });
        }
      });

      test('outside 0 to 40 °C is out of range', () {
        withSession((rig) {
          rig.connect(heating25C);
          for (final celsius in [-1.0, 40.5, 104.0, double.nan]) {
            final e = rig.rejected(SetTargetTemperature(celsius));
            expect(e.reason, CommandRejection.outOfRange, reason: '$celsius');
          }
          expect(rig.send(const SetTargetTemperature(0)), isNull);
          expect(rig.send(const SetTargetTemperature(40)), isNull);
          expect(rig.sent, hasLength(2));
        });
      });
    });

    group('SetHeatingLevel', () {
      test('in gear mode writes the captured level 10 frame', () {
        withSession((rig) {
          rig.connect(gearLevel5);
          expect(rig.send(const SetHeatingLevel(10)), isNull);
          expect(rig.sent, [commandHex(setLevel10Vector)]);
        });
      });

      test('is not sent outside gear mode', () {
        for (final label in [
          heating25C,
          offAfterManualStop,
          standbyAfterAutoStop,
          shutDownManual,
          fanOnlyLevel10,
        ]) {
          withSession((rig) {
            rig.connect(label);
            final e = rig.rejected(const SetHeatingLevel(4));
            expect(e.reason, CommandRejection.notAllowedNow, reason: label);
            expect(rig.sent, isEmpty, reason: label);
          });
        }
      });

      test('outside 1 to 10 is out of range', () {
        withSession((rig) {
          rig.connect(gearLevel5);
          expect(
            rig.rejected(const SetHeatingLevel(0)).reason,
            CommandRejection.outOfRange,
          );
          expect(
            rig.rejected(const SetHeatingLevel(11)).reason,
            CommandRejection.outOfRange,
          );
          expect(rig.sent, isEmpty);
        });
      });
    });

    group('SetHeatingMode', () {
      test('from temperature to level writes the captured gear button', () {
        withSession((rig) {
          rig.connect(heating25C);
          expect(rig.send(const SetHeatingMode(HeatingMode.level)), isNull);
          expect(rig.sent, [commandHex(buttonGearVector)]);
        });
      });

      test('from level to temperature writes the captured temperature '
          'button', () {
        withSession((rig) {
          rig.connect(gearLevel10);
          expect(
            rig.send(const SetHeatingMode(HeatingMode.temperature)),
            isNull,
          );
          expect(rig.sent, [commandHex(buttonTemperatureVector)]);
        });
      });

      test('to the mode the heater is already in writes nothing', () {
        withSession((rig) {
          rig.connect(heating25C);
          expect(
            rig.send(const SetHeatingMode(HeatingMode.temperature)),
            isNull,
          );
          rig.heaterSends(statusHex(gearLevel5));
          expect(rig.send(const SetHeatingMode(HeatingMode.level)), isNull);
          expect(rig.sent, isEmpty);
        });
      });

      test('is not sent when the heater is in neither heating mode', () {
        for (final label in [
          offAfterManualStop,
          standbyAfterAutoStop,
          shutDownManual,
          fanOnlyLevel10,
        ]) {
          withSession((rig) {
            rig.connect(label);
            final e = rig.rejected(const SetHeatingMode(HeatingMode.level));
            expect(e.reason, CommandRejection.notAllowedNow, reason: label);
            expect(rig.sent, isEmpty, reason: label);
          });
        }
      });
    });

    group('StartHeating (button 02, captured)', () {
      test('writes button 02 when the heater is off or in standby', () {
        for (final label in [offAfterManualStop, standbyAfterAutoStop]) {
          withSession((rig) {
            rig.connect(label);
            expect(rig.send(const StartHeating()), isNull, reason: label);
            expect(rig.sent, [buttonOn], reason: label);
          });
        }
      });

      test('writes nothing while the heater is starting or running', () {
        for (final label in [
          'Start-up step 1 (80): nothing running yet, auto restart at '
              'cabin 18 C',
          'Start-up step 4 (87): fan, glow plug and fuel pump',
          heating25C,
          gearLevel5,
        ]) {
          withSession((rig) {
            rig.connect(label);
            expect(rig.send(const StartHeating()), isNull, reason: label);
            expect(rig.sent, isEmpty, reason: label);
          });
        }
      });

      test('is rejected while cooling down or in fan only', () {
        for (final label in [shutDownManual, shutDownAuto, fanOnlyLevel5F]) {
          withSession((rig) {
            rig.connect(label);
            final e = rig.rejected(const StartHeating());
            expect(e.reason, CommandRejection.notAllowedNow, reason: label);
            expect(rig.sent, isEmpty, reason: label);
          });
        }
      });
    });

    group('StartVentilation (button 08: source only, no capture)', () {
      test('writes button 08 when the heater is off or in standby', () {
        for (final label in [offAfterManualStop, standbyAfterAutoStop]) {
          withSession((rig) {
            rig.connect(label);
            expect(rig.send(const StartVentilation()), isNull, reason: label);
            expect(rig.sent, [buttonFanOnly], reason: label);
          });
        }
      });

      test('writes nothing while already in fan only', () {
        withSession((rig) {
          rig.connect(fanOnlyLevel10);
          expect(rig.send(const StartVentilation()), isNull);
          expect(rig.sent, isEmpty);
        });
      });

      test('is rejected while heating or cooling down', () {
        for (final label in [
          'Start-up step 2 (81): fan',
          heating25C,
          shutDownManual,
        ]) {
          withSession((rig) {
            rig.connect(label);
            final e = rig.rejected(const StartVentilation());
            expect(e.reason, CommandRejection.notAllowedNow, reason: label);
            expect(rig.sent, isEmpty, reason: label);
          });
        }
      });
    });

    group('in the captured fault (E08 on the controller, 2026-12-11)', () {
      test('the state is a fault with code 8, shown as E08', () {
        withSession((rig) {
          rig.connect(faultE08);
          expect(rig.session.state.phase, RunPhase.fault);
          expect(rig.session.state.error?.rawCode, 8);
          expect(rig.session.state.error?.displayCode, 'E08');
          expect(rig.states.single.error?.displayCode, 'E08');
        });
      });

      test('a fault that follows heating replaces the mode and level with '
          'the error', () {
        withSession((rig) {
          rig.connect(gearLevel1BeforeFault);
          expect(rig.session.state.heatingLevel, 1);
          rig.heaterSends(statusHex(faultE08));
          expect(rig.session.state.phase, RunPhase.fault);
          expect(rig.session.state.heatingMode, isNull);
          expect(rig.session.state.heatingLevel, isNull);
          expect(rig.session.state.error?.displayCode, 'E08');
        });
      });

      test('a mode, a level and a target are not sent', () {
        for (final command in const <HeaterCommand>[
          SetHeatingMode(HeatingMode.level),
          SetHeatingLevel(3),
          SetTargetTemperature(20),
        ]) {
          withSession((rig) {
            rig.connect(faultE08);
            final e = rig.rejected(command);
            expect(e.reason, CommandRejection.notAllowedNow);
            expect(rig.sent, isEmpty, reason: '$command');
          });
        }
      });

      test('stop writes the captured off button', () {
        withSession((rig) {
          rig.connect(faultE08);
          expect(rig.send(const StopHeater()), isNull);
          expect(rig.sent, [commandHex(buttonOffVector)]);
        });
      });

      test('a start writes its button (fan only is source only: what it '
          'does to a fault has not been seen)', () {
        withSession((rig) {
          rig.connect(faultE08);
          expect(rig.send(const StartHeating()), isNull);
          expect(rig.send(const StartVentilation()), isNull);
          expect(rig.sent, [buttonOn, buttonFanOnly]);
        });
      });

      test('a start is written at once and once, however short a time the '
          'fault has lasted', () {
        // The heater ignores the on button for a while after a fault
        // begins. That is for an app to show: the driver holds nothing
        // back and sends nothing again.
        withSession((rig) {
          rig.connect(heating25C);
          rig.heaterSends(statusHex(stopBeforeFaultE08));
          rig.heaterSends(statusHex(faultE08AsItBegan));
          expect(rig.session.state.phase, RunPhase.fault);
          expect(rig.send(const StartHeating()), isNull);
          expect(rig.sent, [buttonOn]);
          rig.async.elapse(HcalorySession.heaterCapabilities.restartHoldOff!);
          expect(rig.sent.where((frame) => frame == buttonOn), hasLength(1));
        });
      });

      test('the frames either side of a fault clearing go from a fault '
          'with code 10 to starting', () {
        // Capture, 2026-12-11 17:19: button 02 went out between the two.
        withSession((rig) {
          rig.connect(faultE10BeforeClearing);
          expect(rig.session.state.phase, RunPhase.fault);
          expect(rig.session.state.error?.displayCode, 'E10');
          rig.heaterSends(statusHex(startAfterFault));
          expect(rig.session.state.phase, RunPhase.selfTest);
          expect(rig.session.state.error, isNull);
          expect(rig.session.state.heatingMode, HeatingMode.temperature);
          expect(rig.session.state.targetTemperature, 25);
        });
      });
    });

    test('SetFanLevel is unsupported in every phase', () {
      for (final label in [heating25C, fanOnlyLevel5F, offAfterManualStop]) {
        withSession((rig) {
          rig.connect(label);
          final e = rig.rejected(const SetFanLevel(5));
          expect(e.reason, CommandRejection.unsupported, reason: label);
          expect(rig.sent, isEmpty, reason: label);
        });
      }
    });

    test('the heater reports its fan level even though it cannot be set', () {
      withSession((rig) {
        rig.connect(fanOnlyLevel5F);
        expect(rig.session.state.phase, RunPhase.ventilating);
        expect(rig.session.state.fanLevel, 5);
        rig.heaterSends(statusHex(fanOnlyLevel10));
        expect(rig.session.state.fanLevel, 10);
      });
    });

    test('a write that fails completes send with that error and keeps the '
        'link', () {
      withSession((rig) {
        rig.connect(heating25C);
        final failure = StateError('write failed');
        rig.transport.writeError = failure;
        expect(rig.send(const StopHeater()), same(failure));
        expect(rig.session.link, HeaterLink.connected);
        rig.transport.writeError = null;
        expect(rig.send(const StopHeater()), isNull);
        expect(rig.sent, [commandHex(buttonOffVector)]);
      });
    });
  });

  group('close', () {
    test('stops the timers and ends the streams', () {
      fakeAsync((async) {
        final rig = Rig(async);
        rig.connect(heating25C);
        expect(async.pendingTimers, hasLength(2));

        var closed = false;
        rig.session.close().then((_) => closed = true);
        async.flushMicrotasks();
        expect(closed, isTrue);
        expect(async.pendingTimers, isEmpty);
        expect(rig.statesDone, isTrue);
        expect(rig.linksDone, isTrue);
        expect(rig.statusesDone, isTrue);
        expect(rig.transport.hasListener, isFalse);

        async.elapse(const Duration(minutes: 1));
        expect(rig.sent, isEmpty);
      });
    });

    test('does not report the link as lost', () {
      fakeAsync((async) {
        final rig = Rig(async);
        rig.connect(heating25C);
        rig.session.close();
        async.flushMicrotasks();
        expect(rig.links, [HeaterLink.connected]);
        expect(rig.session.link, HeaterLink.connected);
        expect(rig.session.linkLoss, isNull);
        expect(rig.session.state.phase, RunPhase.running);
      });
    });

    test('a second close does nothing', () {
      fakeAsync((async) {
        final rig = Rig(async);
        var closes = 0;
        rig.session.close().then((_) => closes++);
        rig.session.close().then((_) => closes++);
        async.flushMicrotasks();
        expect(closes, 2);
      });
    });

    test('sending afterwards is a StateError', () {
      fakeAsync((async) {
        final rig = Rig(async);
        rig.connect(heating25C);
        rig.session.close();
        async.flushMicrotasks();
        expect(rig.send(const StopHeater()), isStateError);
        expect(rig.send(const SetTargetTemperature(20)), isStateError);
        expect(rig.sent, isEmpty);
      });
    });

    test('works after the link was lost', () {
      fakeAsync((async) {
        final rig = Rig(async);
        rig.connect(heating25C);
        rig.transport.drop();
        async.flushMicrotasks();
        var closed = false;
        rig.session.close().then((_) => closed = true);
        async.flushMicrotasks();
        expect(closed, isTrue);
        expect(rig.statesDone, isTrue);
        expect(rig.session.link, HeaterLink.lost);
      });
    });
  });
}
