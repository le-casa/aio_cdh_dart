// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

/// What kind of fault a heater reports, the same across protocol families.
///
/// Each family numbers its faults differently, so a driver maps its own
/// codes onto these. There is no shared table from code to category.
enum HeaterErrorCategory {
  /// Supply voltage too low.
  voltageLow,

  /// Supply voltage too high.
  voltageHigh,

  /// Supply voltage out of range, where the code does not say which way.
  voltage,

  /// Glow plug or its wiring.
  glowPlug,

  /// Fuel pump or its wiring.
  fuelPump,

  /// The heater got too hot.
  overheat,

  /// Fan motor.
  fan,

  /// The controller lost contact with the heater.
  communication,

  /// The flame went out, which includes running out of fuel.
  flameOut,

  /// A temperature sensor.
  sensor,

  /// The heater did not light.
  ignitionFailure,

  /// Carbon monoxide alarm.
  carbonMonoxide,

  /// A code the driver has no category for.
  unknown,
}

/// A fault reported by a heater.
///
/// Immutable, with value equality. It carries the code in three forms so an
/// app can show what the heater's own display shows and still react to the
/// kind of fault.
final class HeaterError {
  /// Creates an error.
  const HeaterError({
    required this.category,
    required this.rawCode,
    required this.displayCode,
    this.vendorLabel,
  });

  /// The kind of fault, normalised across protocol families.
  final HeaterErrorCategory category;

  /// The code as the heater sent it.
  final int rawCode;

  /// The code as the heater's own display shows it, for example `E08`.
  final String displayCode;

  /// The maker's own wording for this fault, when the driver knows it.
  final String? vendorLabel;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HeaterError &&
          other.category == category &&
          other.rawCode == rawCode &&
          other.displayCode == displayCode &&
          other.vendorLabel == vendorLabel;

  @override
  int get hashCode => Object.hash(category, rawCode, displayCode, vendorLabel);

  @override
  String toString() =>
      'HeaterError(category: $category, rawCode: $rawCode, '
      'displayCode: $displayCode, vendorLabel: $vendorLabel)';
}
