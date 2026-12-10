// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

/// The GATT layout of Hcalory's own Bluetooth module, for the app to build
/// its `ByteTransport` from.
///
/// Capture, direct and snoop, 2026-12-08: both saw one visible service
/// with these two characteristics. See "GATT" in
/// `docs/protocols/hcalory.md`.
abstract final class HcaloryGatt {
  /// The service, `0xBD39`.
  static const String service = '0000bd39-0000-1000-8000-00805f9b34fb';

  /// The characteristic to take notifications from, `0xBDF8`. Replies and
  /// status always arrive here.
  static const String notify = '0000bdf8-0000-1000-8000-00805f9b34fb';

  /// The characteristic to write commands to, `0xBDF8`: the same one the
  /// notifications come from.
  ///
  /// Capture, snoop: the maker's app wrote every one of its 19,130 frames
  /// here, as a write without response.
  static const String write = notify;

  /// Another characteristic that takes commands, `0xBDF7`.
  ///
  /// Capture, direct, 2026-12-08: the PIN and the clock message were
  /// written here and worked.
  static const String alternativeWrite = '0000bdf7-0000-1000-8000-00805f9b34fb';
}
