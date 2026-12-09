// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'model/heater_state.dart';

/// Something an app asks a heater to do.
///
/// The hierarchy is sealed, so a `switch` over a command is checked for
/// completeness. Commands are immutable and have value equality.
sealed class HeaterCommand {
  const HeaterCommand();
}

/// Start heating, in whichever [HeatingMode] the heater is set to.
final class StartHeating extends HeaterCommand {
  /// Creates the command.
  const StartHeating();

  @override
  bool operator ==(Object other) => other is StartHeating;

  @override
  int get hashCode => (StartHeating).hashCode;

  @override
  String toString() => 'StartHeating()';
}

/// Stop whatever the heater is doing, heating or fan only.
final class StopHeater extends HeaterCommand {
  /// Creates the command.
  const StopHeater();

  @override
  bool operator ==(Object other) => other is StopHeater;

  @override
  int get hashCode => (StopHeater).hashCode;

  @override
  String toString() => 'StopHeater()';
}

/// Run the fan only, with no heat ([RunPhase.ventilating]).
final class StartVentilation extends HeaterCommand {
  /// Creates the command.
  const StartVentilation();

  @override
  bool operator ==(Object other) => other is StartVentilation;

  @override
  int get hashCode => (StartVentilation).hashCode;

  @override
  String toString() => 'StartVentilation()';
}

/// Choose how the heater decides how hard to burn.
final class SetHeatingMode extends HeaterCommand {
  /// Creates the command.
  const SetHeatingMode(this.mode);

  /// The mode to switch to.
  final HeatingMode mode;

  @override
  bool operator ==(Object other) =>
      other is SetHeatingMode && other.mode == mode;

  @override
  int get hashCode => Object.hash(SetHeatingMode, mode);

  @override
  String toString() => 'SetHeatingMode($mode)';
}

/// Set the power level used in [HeatingMode.level].
final class SetHeatingLevel extends HeaterCommand {
  /// Creates the command.
  const SetHeatingLevel(this.level);

  /// The level to set.
  final int level;

  @override
  bool operator ==(Object other) =>
      other is SetHeatingLevel && other.level == level;

  @override
  int get hashCode => Object.hash(SetHeatingLevel, level);

  @override
  String toString() => 'SetHeatingLevel($level)';
}

/// Set the temperature the thermostat works towards in
/// [HeatingMode.temperature].
final class SetTargetTemperature extends HeaterCommand {
  /// Creates the command. [celsius] is in degrees Celsius.
  const SetTargetTemperature(this.celsius);

  /// The target, in degrees Celsius.
  final double celsius;

  @override
  bool operator ==(Object other) =>
      other is SetTargetTemperature && other.celsius == celsius;

  @override
  int get hashCode => Object.hash(SetTargetTemperature, celsius);

  @override
  String toString() => 'SetTargetTemperature($celsius)';
}

/// Set the fan level used while [RunPhase.ventilating].
final class SetFanLevel extends HeaterCommand {
  /// Creates the command.
  const SetFanLevel(this.level);

  /// The level to set.
  final int level;

  @override
  bool operator ==(Object other) =>
      other is SetFanLevel && other.level == level;

  @override
  int get hashCode => Object.hash(SetFanLevel, level);

  @override
  String toString() => 'SetFanLevel($level)';
}

/// Why a heater did not take a command.
enum CommandRejection {
  /// The heater has no such feature, for example fan only on a heater
  /// without ventilation.
  unsupported,

  /// The value is outside the range the heater accepts.
  outOfRange,

  /// The heater supports the command but not in its current run phase.
  notAllowedNow,
}

/// Thrown when a heater does not take a command.
final class CommandRejectedException implements Exception {
  /// Creates the exception.
  const CommandRejectedException(this.command, this.reason, this.message);

  /// The command that was rejected.
  final HeaterCommand command;

  /// Why it was rejected.
  final CommandRejection reason;

  /// A sentence for a developer. It is not meant to be shown to a user.
  final String message;

  @override
  String toString() => 'CommandRejectedException: $command: $message';
}
