// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import '../command.dart';
import 'heater_state.dart';

/// A range of whole-number levels, with both ends included.
final class LevelRange {
  /// Creates a range from [min] to [max], both included.
  const LevelRange(this.min, this.max)
    : assert(min <= max, 'min must not be above max');

  /// The lowest level.
  final int min;

  /// The highest level.
  final int max;

  /// Whether [level] is inside the range.
  bool contains(int level) => level >= min && level <= max;

  @override
  bool operator ==(Object other) =>
      other is LevelRange && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(LevelRange, min, max);

  @override
  String toString() => 'LevelRange($min, $max)';
}

/// A range of temperatures in degrees Celsius, with both ends included.
final class TemperatureRange {
  /// Creates a range from [min] to [max] degrees Celsius, both included.
  const TemperatureRange(this.min, this.max)
    : assert(min <= max, 'min must not be above max');

  /// The lowest temperature, in degrees Celsius.
  final double min;

  /// The highest temperature, in degrees Celsius.
  final double max;

  /// Whether [celsius] is inside the range.
  bool contains(double celsius) => celsius >= min && celsius <= max;

  @override
  bool operator ==(Object other) =>
      other is TemperatureRange && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(TemperatureRange, min, max);

  @override
  String toString() => 'TemperatureRange($min, $max)';
}

/// What one heater can do, so an app shows only what that heater supports.
///
/// Immutable, with value equality. A feature exists when its range is
/// given: a heater has [HeatingMode.level] when [levelRange] is not null
/// and [HeatingMode.temperature] when [targetTemperatureRange] is not null.
final class HeaterCapabilities {
  /// Creates a set of capabilities. With no arguments the heater can do
  /// nothing but stop.
  const HeaterCapabilities({
    this.levelRange,
    this.targetTemperatureRange,
    this.ventilation = false,
    this.fanLevelRange,
    this.restartHoldOff,
  }) : assert(
         ventilation || fanLevelRange == null,
         'A fan level needs ventilation',
       );

  /// The heating levels the heater accepts, or null when it has no
  /// [HeatingMode.level].
  final LevelRange? levelRange;

  /// The target temperatures the heater accepts, in degrees Celsius, or
  /// null when it has no [HeatingMode.temperature].
  final TemperatureRange? targetTemperatureRange;

  /// Whether the heater can run its fan with no heat.
  final bool ventilation;

  /// The fan levels the heater accepts while ventilating, or null when the
  /// fan speed cannot be set.
  final LevelRange? fanLevelRange;

  /// How long after a fault begins the heater is known to ignore a start,
  /// or null when that is not known for the heater's family.
  ///
  /// It is counted from the moment the fault begins, not from when a start
  /// is sent. A driver says in its own notes what its value rests on and
  /// how sure it is.
  ///
  /// This is information for an app, which can hold its start control
  /// until the time has passed, or explain a start the heater did not take
  /// up. Nothing in the library acts on it: [validate] does not look at it,
  /// and a driver sends a start whenever it is asked to. An app can only
  /// count the time for a fault it saw begin; when it connects to a heater
  /// that is already in a fault, when the fault began is not known.
  final Duration? restartHoldOff;

  /// The heating modes the heater has.
  Set<HeatingMode> get heatingModes => {
    if (levelRange != null) HeatingMode.level,
    if (targetTemperatureRange != null) HeatingMode.temperature,
  };

  /// Whether the fan speed can be set while ventilating.
  bool get hasFanLevel => fanLevelRange != null;

  /// Checks [command] against these capabilities and ranges.
  ///
  /// Returns normally when the heater can take the command. Throws a
  /// [CommandRejectedException] with [CommandRejection.unsupported] or
  /// [CommandRejection.outOfRange] when it cannot. The heater's current run
  /// phase is not looked at here.
  void validate(HeaterCommand command) {
    switch (command) {
      case StartHeating():
        if (levelRange == null && targetTemperatureRange == null) {
          throw _unsupported(command, 'This heater has no heating mode.');
        }
      case StopHeater():
        break;
      case StartVentilation():
        if (!ventilation) {
          throw _unsupported(command, 'This heater cannot run fan only.');
        }
      case SetHeatingMode(:final mode):
        if (!heatingModes.contains(mode)) {
          throw _unsupported(
            command,
            'This heater has no ${mode.name} heating mode.',
          );
        }
      case SetHeatingLevel(:final level):
        final range = levelRange;
        if (range == null) {
          throw _unsupported(command, 'This heater has no heating level.');
        }
        if (!range.contains(level)) {
          throw _outOfRange(
            command,
            'Heating level $level is outside ${range.min} to ${range.max}.',
          );
        }
      case SetTargetTemperature(:final celsius):
        final range = targetTemperatureRange;
        if (range == null) {
          throw _unsupported(command, 'This heater has no target temperature.');
        }
        if (!range.contains(celsius)) {
          throw _outOfRange(
            command,
            'Target $celsius °C is outside ${range.min} to ${range.max} °C.',
          );
        }
      case SetFanLevel(:final level):
        final range = fanLevelRange;
        if (range == null) {
          throw _unsupported(command, 'This heater has no fan level.');
        }
        if (!range.contains(level)) {
          throw _outOfRange(
            command,
            'Fan level $level is outside ${range.min} to ${range.max}.',
          );
        }
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HeaterCapabilities &&
          other.levelRange == levelRange &&
          other.targetTemperatureRange == targetTemperatureRange &&
          other.ventilation == ventilation &&
          other.fanLevelRange == fanLevelRange &&
          other.restartHoldOff == restartHoldOff;

  @override
  int get hashCode => Object.hash(
    levelRange,
    targetTemperatureRange,
    ventilation,
    fanLevelRange,
    restartHoldOff,
  );

  @override
  String toString() =>
      'HeaterCapabilities(levelRange: $levelRange, '
      'targetTemperatureRange: $targetTemperatureRange, '
      'ventilation: $ventilation, fanLevelRange: $fanLevelRange, '
      'restartHoldOff: $restartHoldOff)';
}

CommandRejectedException _unsupported(HeaterCommand command, String message) =>
    CommandRejectedException(command, CommandRejection.unsupported, message);

CommandRejectedException _outOfRange(HeaterCommand command, String message) =>
    CommandRejectedException(command, CommandRejection.outOfRange, message);
