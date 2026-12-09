// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'dart:typed_data';

/// The byte pipe to one connected heater.
///
/// This library has no Bluetooth plugin of its own. An app implements this
/// interface over whichever plugin it uses, for one heater it has already
/// connected to: [notifications] carries what the heater's notify
/// characteristic sends, and [write] writes to its command characteristic.
/// Finding the heater, connecting, choosing the characteristics and
/// disconnecting all stay in the app.
abstract interface class ByteTransport {
  /// The packets the heater sends, one event per notification, in the order
  /// they arrived.
  ///
  /// The stream closes, or ends with an error, when the connection is lost.
  Stream<Uint8List> get notifications;

  /// Writes [bytes] to the heater as one packet.
  ///
  /// With [withResponse] true the future completes when the heater has
  /// acknowledged the write; with false, when the packet has been handed to
  /// the Bluetooth stack. Which one a heater needs depends on its protocol
  /// family, so the caller always says.
  ///
  /// The future completes with an error when the write fails.
  Future<void> write(Uint8List bytes, {required bool withResponse});
}
