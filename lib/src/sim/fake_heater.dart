// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'dart:async';

import '../command.dart';
import '../model/heater_capabilities.dart';
import '../model/heater_error.dart';
import '../model/heater_state.dart';
import '../session.dart';

/// How long a [FakeHeater] spends in each timed phase, and how often its
/// simulation steps.
final class FakeHeaterTimings {
  /// Creates a set of timings.
  const FakeHeaterTimings({
    required this.selfTest,
    required this.igniting,
    required this.coolingDown,
    this.tick = const Duration(seconds: 1),
  });

  /// A few seconds per phase, so a demo gets to every phase quickly.
  static const FakeHeaterTimings demo = FakeHeaterTimings(
    selfTest: Duration(seconds: 3),
    igniting: Duration(seconds: 4),
    coolingDown: Duration(seconds: 5),
  );

  /// About what a real heater takes: one, two and three minutes.
  static const FakeHeaterTimings realistic = FakeHeaterTimings(
    selfTest: Duration(minutes: 1),
    igniting: Duration(minutes: 2),
    coolingDown: Duration(minutes: 3),
  );

  /// Time in [RunPhase.selfTest] before [RunPhase.igniting].
  final Duration selfTest;

  /// Time in [RunPhase.igniting] before [RunPhase.running].
  final Duration igniting;

  /// Time in [RunPhase.coolingDown] before [RunPhase.off].
  final Duration coolingDown;

  /// The interval between simulation steps. The temperatures move by a
  /// fixed amount per step, so a shorter tick makes them move faster.
  final Duration tick;
}

/// A simulated heater with no Bluetooth behind it.
///
/// It is for tests, for building an app's screens before a real driver
/// exists, and for the demo heater an app store reviewer uses.
///
/// What it does with each command:
///
/// - [StartHeating] from [RunPhase.off] or [RunPhase.fault] goes through
///   [RunPhase.selfTest] and [RunPhase.igniting] to [RunPhase.running]. It
///   changes nothing while already heating, and is rejected while cooling
///   down or ventilating.
/// - [StopHeater] while heating goes through [RunPhase.coolingDown] to
///   [RunPhase.off]. From [RunPhase.ventilating] it goes straight to
///   [RunPhase.off]. In any other phase it changes nothing.
/// - [StartVentilation] from [RunPhase.off] or [RunPhase.fault] goes to
///   [RunPhase.ventilating]. It is rejected while heating or cooling down.
/// - [SetHeatingMode], [SetHeatingLevel], [SetTargetTemperature] and
///   [SetFanLevel] are stored in any phase.
///
/// Between commands a simple, deterministic simulation moves the readings
/// once per [FakeHeaterTimings.tick]: the cabin warms while running and
/// drifts back to ambient otherwise, the body heats while burning and cools
/// afterwards, and the supply voltage sags while the heater starts.
///
/// It holds timers from the moment it is created, so call [close] when done
/// with it.
final class FakeHeater implements HeaterSession {
  /// Creates a simulated heater that is off.
  ///
  /// [ambientTemperature] is where the cabin and the heater body start and
  /// what they drift back to, in degrees Celsius. [supplyVoltage] is the
  /// voltage at rest. [altitude], in metres, is reported unchanged.
  FakeHeater({
    this.description = const HeaterDescription(
      family: 'fake',
      displayName: 'Demo heater',
    ),
    this.capabilities = defaultCapabilities,
    this.timings = FakeHeaterTimings.demo,
    double ambientTemperature = 12,
    double supplyVoltage = 12.8,
    int? altitude,
  }) : _ambient = ambientTemperature,
       _restVoltage = supplyVoltage {
    if (timings.tick <= Duration.zero) {
      throw ArgumentError.value(timings.tick, 'timings.tick', 'Must be > 0');
    }
    final level = capabilities.levelRange;
    final target = capabilities.targetTemperatureRange;
    final fan = capabilities.fanLevelRange;
    _state = HeaterState(
      phase: RunPhase.off,
      heatingMode: target != null
          ? HeatingMode.temperature
          : (level != null ? HeatingMode.level : null),
      heatingLevel: level == null ? null : 6.clamp(level.min, level.max),
      targetTemperature: target == null
          ? null
          : 21.0.clamp(target.min, target.max),
      fanLevel: fan == null ? null : 5.clamp(fan.min, fan.max),
      cabinTemperature: ambientTemperature,
      bodyTemperature: ambientTemperature,
      supplyVoltage: supplyVoltage,
      altitude: altitude,
    );
    _ticker = Timer.periodic(timings.tick, (_) => _tick());
  }

  /// What a [FakeHeater] can do unless told otherwise: both heating modes,
  /// level 1 to 10, target 8 to 32 °C, and fan only with fan level 1 to 10.
  static const HeaterCapabilities defaultCapabilities = HeaterCapabilities(
    levelRange: LevelRange(1, 10),
    targetTemperatureRange: TemperatureRange(8, 32),
    ventilation: true,
    fanLevelRange: LevelRange(1, 10),
  );

  // The simulation's constants. Temperatures in degrees Celsius, steps per
  // tick, voltages in volts.
  static const double _cabinStep = 0.1;
  static const double _cabinRisePerLevel = 2;
  static const double _bodyIgniting = 60;
  static const double _bodyIgnitingStep = 2;
  static const double _bodyRunning = 160;
  static const double _bodyStep = 5;
  static const double _selfTestSag = 0.3;
  static const double _ignitingSag = 0.9;

  @override
  final HeaterDescription description;

  @override
  final HeaterCapabilities capabilities;

  /// The phase durations and tick interval this heater runs on.
  final FakeHeaterTimings timings;

  final double _ambient;
  final double _restVoltage;
  final StreamController<HeaterState> _controller =
      StreamController<HeaterState>.broadcast();
  final StreamController<HeaterLink> _linkController =
      StreamController<HeaterLink>.broadcast();
  late HeaterState _state;
  late final Timer _ticker;
  Timer? _phaseTimer;
  bool _closed = false;

  /// Always [HeaterLink.connected]: a simulated heater has no link to
  /// lose.
  @override
  HeaterLink get link => HeaterLink.connected;

  /// Never emits, since [link] never changes. It closes with the heater.
  @override
  Stream<HeaterLink> get linkChanges => _linkController.stream;

  @override
  HeaterState get state => _state;

  @override
  Stream<HeaterState> get states => _controller.stream;

  @override
  Future<void> send(HeaterCommand command) async {
    _checkOpen();
    capabilities.validate(command);
    switch (command) {
      case StartHeating():
        _startHeating(command);
      case StopHeater():
        _stop();
      case StartVentilation():
        _startVentilation(command);
      case SetHeatingMode(:final mode):
        _update(_state.copyWith(heatingMode: mode));
      case SetHeatingLevel(:final level):
        _update(_state.copyWith(heatingLevel: level));
      case SetTargetTemperature(:final celsius):
        _update(_state.copyWith(targetTemperature: celsius));
      case SetFanLevel(:final level):
        _update(_state.copyWith(fanLevel: level));
    }
  }

  /// Puts the heater in [RunPhase.fault] with [error], from any phase.
  ///
  /// It stays there until [StartHeating] or [StartVentilation] is sent,
  /// which clears the error.
  void injectFault(HeaterError error) {
    _checkOpen();
    _enter(RunPhase.fault, error: error);
  }

  @override
  Future<void> close() {
    _closed = true;
    _ticker.cancel();
    _phaseTimer?.cancel();
    _phaseTimer = null;
    return Future.wait<void>([_controller.close(), _linkController.close()])
        .then((_) {});
  }

  void _checkOpen() {
    if (_closed) throw StateError('This FakeHeater is closed.');
  }

  void _startHeating(StartHeating command) {
    switch (_state.phase) {
      case RunPhase.selfTest || RunPhase.igniting || RunPhase.running:
        return;
      case RunPhase.coolingDown || RunPhase.ventilating:
        throw CommandRejectedException(
          command,
          CommandRejection.notAllowedNow,
          'Cannot start heating while ${_state.phase.name}.',
        );
      case RunPhase.off ||
          RunPhase.standby ||
          RunPhase.priming ||
          RunPhase.fault ||
          RunPhase.unknown:
        _enter(RunPhase.selfTest);
    }
  }

  void _stop() {
    switch (_state.phase) {
      case RunPhase.selfTest || RunPhase.igniting || RunPhase.running:
        _enter(RunPhase.coolingDown);
      case RunPhase.ventilating:
        _enter(RunPhase.off);
      case RunPhase.off ||
          RunPhase.standby ||
          RunPhase.coolingDown ||
          RunPhase.priming ||
          RunPhase.fault ||
          RunPhase.unknown:
        return;
    }
  }

  void _startVentilation(StartVentilation command) {
    switch (_state.phase) {
      case RunPhase.ventilating:
        return;
      case RunPhase.selfTest ||
          RunPhase.igniting ||
          RunPhase.running ||
          RunPhase.coolingDown:
        throw CommandRejectedException(
          command,
          CommandRejection.notAllowedNow,
          'Cannot start the fan while ${_state.phase.name}.',
        );
      case RunPhase.off ||
          RunPhase.standby ||
          RunPhase.priming ||
          RunPhase.fault ||
          RunPhase.unknown:
        _enter(RunPhase.ventilating);
    }
  }

  /// Moves to [phase], replacing any phase timer, and clears the error
  /// unless one is given.
  void _enter(RunPhase phase, {HeaterError? error}) {
    _phaseTimer?.cancel();
    _phaseTimer = switch (phase) {
      RunPhase.selfTest => Timer(
        timings.selfTest,
        () => _enter(RunPhase.igniting),
      ),
      RunPhase.igniting => Timer(
        timings.igniting,
        () => _enter(RunPhase.running),
      ),
      RunPhase.coolingDown => Timer(
        timings.coolingDown,
        () => _enter(RunPhase.off),
      ),
      _ => null,
    };
    final sag = switch (phase) {
      RunPhase.selfTest => _selfTestSag,
      RunPhase.igniting => _ignitingSag,
      _ => 0.0,
    };
    _update(
      _state.copyWith(
        phase: phase,
        error: error,
        supplyVoltage: _oneDecimal(_restVoltage - sag),
      ),
    );
  }

  /// One step of the simulation.
  void _tick() {
    final s = _state;
    final running = s.phase == RunPhase.running;

    var cabinGoal = _ambient;
    if (running) {
      final target = s.targetTemperature;
      final level = s.heatingLevel;
      if (s.heatingMode == HeatingMode.temperature && target != null) {
        // A heater cannot cool the cabin below ambient.
        cabinGoal = target > _ambient ? target : _ambient;
      } else if (s.heatingMode == HeatingMode.level && level != null) {
        cabinGoal = _ambient + _cabinRisePerLevel * level;
      }
    }

    final (bodyGoal, bodyStep) = switch (s.phase) {
      RunPhase.igniting => (_bodyIgniting, _bodyIgnitingStep),
      RunPhase.running => (_bodyRunning, _bodyStep),
      _ => (_ambient, _bodyStep),
    };

    _update(
      s.copyWith(
        cabinTemperature: _approach(s.cabinTemperature!, cabinGoal, _cabinStep),
        bodyTemperature: _approach(s.bodyTemperature!, bodyGoal, bodyStep),
      ),
    );
  }

  /// Stores [next] and emits it, unless nothing changed.
  void _update(HeaterState next) {
    if (_closed || next == _state) return;
    _state = next;
    _controller.add(next);
  }

  /// Moves [value] one [step] towards [goal], landing exactly on it.
  static double _approach(double value, double goal, double step) {
    if ((goal - value).abs() <= step) return goal;
    return _oneDecimal(value + (goal > value ? step : -step));
  }

  static double _oneDecimal(double value) => (value * 10).round() / 10;
}
