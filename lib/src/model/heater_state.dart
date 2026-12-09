// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'heater_error.dart';

/// Where a heater is in its run cycle.
///
/// The set is deliberately coarse: each protocol family has its own, finer
/// list, and a driver maps that list onto this one. The value the heater
/// actually sent is kept beside it in [HeaterState.rawPhase].
enum RunPhase {
  /// Not running and not about to.
  off,

  /// Powered and waiting, for example a thermostat holding the heater idle
  /// until the cabin cools.
  standby,

  /// Checking itself before lighting: fan, glow plug and sensors.
  selfTest,

  /// Glow plug on and fuel flowing, with no stable flame yet.
  igniting,

  /// Burning and giving heat.
  running,

  /// Flame out, fan still running to cool the heater body.
  coolingDown,

  /// Fan only: moving air with no heat.
  ventilating,

  /// Running the fuel pump alone to fill the fuel line.
  priming,

  /// Stopped by a fault. [HeaterState.error] says which.
  fault,

  /// The heater reported a phase this library does not know.
  unknown,
}

/// How the heater decides how hard to burn while it is heating.
///
/// Fan only is not a heating mode. It is the run phase
/// [RunPhase.ventilating], with its own [HeaterState.fanLevel].
enum HeatingMode {
  /// A fixed power level, [HeaterState.heatingLevel].
  level,

  /// A thermostat that works towards [HeaterState.targetTemperature].
  temperature,
}

const Object _unset = Object();

/// One reading of everything a heater reports about itself.
///
/// Immutable, with value equality. Only [phase] is always present; every
/// other field is null when the heater does not report it. All temperatures
/// are in degrees Celsius.
abstract final class HeaterState {
  /// Creates a state. Only [phase] is required.
  const factory HeaterState({
    required RunPhase phase,
    int? rawPhase,
    HeatingMode? heatingMode,
    int? heatingLevel,
    double? targetTemperature,
    int? fanLevel,
    double? cabinTemperature,
    double? bodyTemperature,
    double? supplyVoltage,
    int? altitude,
    int? carbonMonoxide,
    HeaterError? error,
  }) = _HeaterState;

  const HeaterState._({
    required this.phase,
    this.rawPhase,
    this.heatingMode,
    this.heatingLevel,
    this.targetTemperature,
    this.fanLevel,
    this.cabinTemperature,
    this.bodyTemperature,
    this.supplyVoltage,
    this.altitude,
    this.carbonMonoxide,
    this.error,
  });

  /// Where the heater is in its run cycle.
  final RunPhase phase;

  /// The phase value as the heater sent it, before it was mapped to [phase].
  final int? rawPhase;

  /// The heating mode the heater is set to, in any phase.
  final HeatingMode? heatingMode;

  /// The power level used in [HeatingMode.level].
  final int? heatingLevel;

  /// The temperature the thermostat works towards in
  /// [HeatingMode.temperature], in degrees Celsius.
  final double? targetTemperature;

  /// The fan level used while [RunPhase.ventilating]. It is separate from
  /// [heatingLevel] and does not depend on [heatingMode].
  final int? fanLevel;

  /// The air temperature the heater measures in the cabin, in degrees
  /// Celsius.
  final double? cabinTemperature;

  /// The temperature of the heater body (its case), in degrees Celsius.
  final double? bodyTemperature;

  /// The supply voltage at the heater, in volts.
  final double? supplyVoltage;

  /// The altitude the heater reports, in metres.
  final int? altitude;

  /// The carbon monoxide reading, in parts per million.
  final int? carbonMonoxide;

  /// The fault the heater reports, or null when it reports none.
  final HeaterError? error;

  /// Returns a copy with the given fields replaced.
  ///
  /// A field that is left out keeps its value. Passing null sets the field
  /// to null, so `copyWith(error: null)` clears the error.
  HeaterState copyWith({
    RunPhase phase,
    int? rawPhase,
    HeatingMode? heatingMode,
    int? heatingLevel,
    double? targetTemperature,
    int? fanLevel,
    double? cabinTemperature,
    double? bodyTemperature,
    double? supplyVoltage,
    int? altitude,
    int? carbonMonoxide,
    HeaterError? error,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HeaterState &&
          other.phase == phase &&
          other.rawPhase == rawPhase &&
          other.heatingMode == heatingMode &&
          other.heatingLevel == heatingLevel &&
          other.targetTemperature == targetTemperature &&
          other.fanLevel == fanLevel &&
          other.cabinTemperature == cabinTemperature &&
          other.bodyTemperature == bodyTemperature &&
          other.supplyVoltage == supplyVoltage &&
          other.altitude == altitude &&
          other.carbonMonoxide == carbonMonoxide &&
          other.error == error;

  @override
  int get hashCode => Object.hash(
    phase,
    rawPhase,
    heatingMode,
    heatingLevel,
    targetTemperature,
    fanLevel,
    cabinTemperature,
    bodyTemperature,
    supplyVoltage,
    altitude,
    carbonMonoxide,
    error,
  );

  @override
  String toString() =>
      'HeaterState(phase: $phase, rawPhase: $rawPhase, '
      'heatingMode: $heatingMode, heatingLevel: $heatingLevel, '
      'targetTemperature: $targetTemperature, fanLevel: $fanLevel, '
      'cabinTemperature: $cabinTemperature, '
      'bodyTemperature: $bodyTemperature, supplyVoltage: $supplyVoltage, '
      'altitude: $altitude, carbonMonoxide: $carbonMonoxide, error: $error)';
}

/// The only implementation of [HeaterState].
///
/// It exists so that [HeaterState.copyWith] can keep typed parameters in
/// the public signature while telling "left out" apart from "set to null".
final class _HeaterState extends HeaterState {
  const _HeaterState({
    required super.phase,
    super.rawPhase,
    super.heatingMode,
    super.heatingLevel,
    super.targetTemperature,
    super.fanLevel,
    super.cabinTemperature,
    super.bodyTemperature,
    super.supplyVoltage,
    super.altitude,
    super.carbonMonoxide,
    super.error,
  }) : super._();

  @override
  HeaterState copyWith({
    Object? phase = _unset,
    Object? rawPhase = _unset,
    Object? heatingMode = _unset,
    Object? heatingLevel = _unset,
    Object? targetTemperature = _unset,
    Object? fanLevel = _unset,
    Object? cabinTemperature = _unset,
    Object? bodyTemperature = _unset,
    Object? supplyVoltage = _unset,
    Object? altitude = _unset,
    Object? carbonMonoxide = _unset,
    Object? error = _unset,
  }) {
    T pick<T>(Object? given, T current) =>
        identical(given, _unset) ? current : given as T;
    return _HeaterState(
      phase: pick(phase, this.phase),
      rawPhase: pick(rawPhase, this.rawPhase),
      heatingMode: pick(heatingMode, this.heatingMode),
      heatingLevel: pick(heatingLevel, this.heatingLevel),
      targetTemperature: pick(targetTemperature, this.targetTemperature),
      fanLevel: pick(fanLevel, this.fanLevel),
      cabinTemperature: pick(cabinTemperature, this.cabinTemperature),
      bodyTemperature: pick(bodyTemperature, this.bodyTemperature),
      supplyVoltage: pick(supplyVoltage, this.supplyVoltage),
      altitude: pick(altitude, this.altitude),
      carbonMonoxide: pick(carbonMonoxide, this.carbonMonoxide),
      error: pick(error, this.error),
    );
  }
}
