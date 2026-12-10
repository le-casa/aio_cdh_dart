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

/// How a session stands with its heater.
enum HeaterLink {
  /// The session is opening: signing in to the heater, or waiting for its
  /// first status. [HeaterSession.state] is not a reading yet.
  connecting,

  /// The heater is answering and [HeaterSession.state] is current.
  connected,

  /// The heater has stopped answering or the connection is gone.
  /// [HeaterSession.state] keeps the last reading and no longer changes. A
  /// session does not reconnect: close it, and open a new one over a new
  /// connection.
  lost,
}

/// Thrown when a command cannot be sent because the session has no working
/// link to its heater.
final class HeaterLinkException implements Exception {
  /// Creates the exception.
  const HeaterLinkException(this.link, this.message);

  /// The link the session had when the command was refused.
  final HeaterLink link;

  /// A sentence for a developer. It is not meant to be shown to a user.
  final String message;

  @override
  String toString() => 'HeaterLinkException: $message';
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

  /// How the session stands with its heater right now.
  ///
  /// An app shows the heater as unreachable when this is
  /// [HeaterLink.lost], whatever [state] still says.
  HeaterLink get link;

  /// Every new [link], as it changes.
  ///
  /// A broadcast stream. It does not replay: a new listener reads [link]
  /// for the current value. It closes when the session is closed.
  Stream<HeaterLink> get linkChanges;

  /// The latest known state.
  ///
  /// It is a reading from the heater only once [link] has been
  /// [HeaterLink.connected].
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
  /// cannot take it in its current run phase. It completes with a
  /// [HeaterLinkException] when there is no working link to send it over.
  /// Sending on a closed session is a [StateError].
  Future<void> send(HeaterCommand command);

  /// Ends the session and releases what it holds.
  ///
  /// After this [states] is closed and nothing more is emitted. Calling it
  /// again does nothing.
  Future<void> close();
}
