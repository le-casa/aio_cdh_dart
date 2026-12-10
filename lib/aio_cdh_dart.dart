// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

/// Talks to diesel air heaters over Bluetooth Low Energy.
///
/// The shared part is the model ([HeaterState], [HeaterError],
/// [HeaterCapabilities]), the commands ([HeaterCommand]), the session an
/// app holds for one heater ([HeaterSession]), the byte pipe an app
/// implements ([ByteTransport]) and a simulated heater ([FakeHeater]).
///
/// One protocol family has a driver so far, Hcalory: [HcalorySession] is a
/// [HeaterSession] over a [ByteTransport], [scoreHcaloryAdvertisement]
/// tells whether an advertisement looks like one, and [HcaloryGatt] names
/// the service and characteristics to connect. [HcaloryStatus] and
/// [HcaloryCodec] read its frames, for an app that wants more than the
/// shared model holds. See `docs/protocols/` for what is known about each
/// protocol family.
library;

export 'src/command.dart';
export 'src/detect/hcalory_detect.dart';
export 'src/drivers/hcalory/hcalory_frame.dart';
export 'src/drivers/hcalory/hcalory_gatt.dart';
export 'src/drivers/hcalory/hcalory_session.dart';
export 'src/drivers/hcalory/hcalory_status.dart';
export 'src/model/heater_capabilities.dart';
export 'src/model/heater_error.dart';
export 'src/model/heater_state.dart';
export 'src/session.dart';
export 'src/sim/fake_heater.dart';
export 'src/transport.dart';
