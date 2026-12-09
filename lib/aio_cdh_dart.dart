// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

/// Talks to diesel air heaters over Bluetooth Low Energy.
///
/// So far this holds the shared model ([HeaterState], [HeaterError],
/// [HeaterCapabilities]), the commands ([HeaterCommand]), the session an app
/// holds for one heater ([HeaterSession]), the byte pipe an app implements
/// ([ByteTransport]) and a simulated heater ([FakeHeater]). No real protocol
/// is implemented yet; see `docs/protocols/` for what is known about each
/// protocol family.
library;

export 'src/command.dart';
export 'src/model/heater_capabilities.dart';
export 'src/model/heater_error.dart';
export 'src/model/heater_state.dart';
export 'src/session.dart';
export 'src/sim/fake_heater.dart';
export 'src/transport.dart';
