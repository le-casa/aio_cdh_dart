// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'command.dart';
import 'model/heater_capabilities.dart';
import 'model/heater_state.dart';

/// Which heater a session talks to.
///
/// Immutable, with value equality.
final class HeaterDescription {
  /// Creates a description.
  const HeaterDescription({required this.family, required this.displayName});

  /// The name of the protocol family the heater speaks.
  final String family;

  /// A name for the heater that an app can show.
  final String displayName;

  @override
  bool operator ==(Object other) =>
      other is HeaterDescription &&
      other.family == family &&
      other.displayName == displayName;

  @override
  int get hashCode => Object.hash(family, displayName);

  @override
  String toString() =>
      'HeaterDescription(family: $family, displayName: $displayName)';
}

/// What an app holds for one heater.
///
/// It is the same interface whichever protocol family the heater speaks,
/// and for a simulated heater.
abstract interface class HeaterSession {
  /// Which heater this is.
  HeaterDescription get description;

  /// What this heater can do. It does not change during a session.
  HeaterCapabilities get capabilities;

  /// The latest known state.
  HeaterState get state;

  /// Every new [state], as it changes.
  ///
  /// A broadcast stream. It does not replay: a new listener reads [state]
  /// for the current value and gets later changes from here. It never emits
  /// two equal states in a row, and it closes when the session is closed.
  Stream<HeaterState> get states;

  /// Asks the heater to carry out [command].
  ///
  /// The future completes when the heater has taken the command, not when
  /// the heater has finished acting on it: follow [states] for that.
  ///
  /// It completes with a [CommandRejectedException] when the heater's
  /// [capabilities] or ranges do not allow the command, or when the heater
  /// cannot take it in its current run phase. Sending on a closed session
  /// is a [StateError].
  Future<void> send(HeaterCommand command);

  /// Ends the session and releases what it holds.
  ///
  /// After this [states] is closed and nothing more is emitted. Calling it
  /// again does nothing.
  Future<void> close();
}
