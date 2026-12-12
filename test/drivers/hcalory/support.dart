// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aio_cdh_dart/aio_cdh_dart.dart';

/// The bytes written as lower-case hex with no spaces.
Uint8List bytesOf(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

/// [bytes] as lower-case hex with no spaces, the way the vector files
/// write a frame.
String hexOf(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// The frames in one of the files in `test/vectors/hcalory/`. Every frame
/// there is real: captured from a heater, byte for byte.
List<Map<String, dynamic>> vectorFrames(String name) {
  final file = File('test/vectors/hcalory/$name');
  final doc = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  return (doc['frames'] as List).cast<Map<String, dynamic>>();
}

final List<Map<String, dynamic>> statusVectors = vectorFrames(
  'status_frames.json',
);

final List<Map<String, dynamic>> commandVectors = vectorFrames(
  'command_frames.json',
);

Map<String, dynamic> _labelled(
  List<Map<String, dynamic>> frames,
  String label,
) => frames.singleWhere(
  (entry) => entry['label'] == label,
  orElse: () => throw StateError('No vector labelled "$label"'),
);

/// The hex of the captured status frame with exactly this [label].
String statusHex(String label) =>
    _labelled(statusVectors, label)['hex'] as String;

/// The hex of the captured command frame with exactly this [label].
String commandHex(String label) =>
    _labelled(commandVectors, label)['hex'] as String;

/// The hex of the heater's captured reply to the command with exactly this
/// [label].
String replyHex(String label) =>
    (_labelled(commandVectors, label)['reply'] as Map)['hex'] as String;

/// Decodes [hex] as one frame, failing when it is not one.
HcaloryFrame frameOf(String hex) => switch (HcaloryCodec.decode(bytesOf(hex))) {
  HcaloryAccepted(:final frame) => frame,
  final HcaloryRejected rejected => throw StateError('$rejected'),
};

/// [hex] with the byte at [index] replaced and the checksum put right, for
/// the cases no capture covers. A test that uses it says so.
String withByte(String hex, Map<int, int> changes) {
  final bytes = bytesOf(hex);
  changes.forEach((index, value) => bytes[index] = value);
  var sum = 0;
  for (var i = 8; i < bytes.length - 1; i++) {
    sum += bytes[i];
  }
  bytes[bytes.length - 1] = sum & 0xFF;
  return hexOf(bytes);
}

// Labels of the captured frames the tests name.
const offAfterManualStop =
    'Off after a manual stop: setpoint byte 0, auto start-stop off';
const standbyAfterAutoStop =
    'Standby after an auto stop: mode 0, setpoint 22 kept, auto start-stop on';
const heating25C = 'Heating, temperature mode, setpoint 25 C';
const heating104F = 'Heating, temperature mode, Fahrenheit: setpoint 104 F';
const heatingFeet = 'Heating, temperature mode, height in feet';
const heatingOffsetFeet = 'Heating, temperature mode, altitude offset +300 ft';
const heatingPlateauOff = 'Heating, temperature mode, plateau mode off';
const heatingOffsetMetres = 'Heating, temperature mode, altitude offset -900 m';
const gearLevel5 = 'Heating, gear mode, level 5';
const gearLevel10 = 'Heating, gear mode, level 10';
const shutDownManual =
    'Shut-down step 1 (44) after the off button: fuel pump only, '
    'setpoint byte 0';
const shutDownAuto =
    'Shut-down step 1 (44) of an auto stop: setpoint 22 kept, '
    'auto start-stop on';
const fanOnlyLevel5F = 'Fan only (C1), mode 3, fan level 5, Fahrenheit';
const fanOnlyLevel10 = 'Fan only (C1), mode 3, fan level 10';
const gearLevel1BeforeFault =
    'Heating, gear mode, level 1: the last frame captured before the fault';
const faultE08 =
    'Fault (FF), byte 21 is 08, while the controller showed E08: first '
    'frame captured, body at 10 C';
const faultE08NineHoursOn =
    'Fault (FF), byte 21 is 08: the same fault nine hours later, last '
    'frame captured';

const stopBeforeFaultE08 =
    'Shut-down step 2 (45) with mode 0 and no stop sent: the one frame '
    'between heating and the fault E08';
const faultE08AsItBegan =
    'Fault (FF), byte 21 is 08: first frame of a fault seen to begin, a '
    'second after 45, body at 64 C';
const faultE10 =
    'Fault (FF), byte 21 is 0A (code 10): first frame, straight after '
    'start-up step 4 (87) in a start that never lit';
const faultE10BeforeClearing =
    'Fault (FF), byte 21 is 0A: last frame before the fault cleared, '
    'button 02 sent 0.8 s later';
const startAfterFault =
    'Start-up step 1 (80) straight after a fault: first frame after the '
    'fault cleared, 1.2 s after button 02';

const pinVector = 'PIN 0000';
const clockVector = 'Clock: 18:40:15, Tuesday';
const buttonOffVector = 'Button 01: off';
const buttonOnVector = 'Button 02: on';
const buttonTemperatureVector = 'Button 06: temperature mode';
const buttonGearVector = 'Button 07: gear mode';
const setTarget27CVector = 'Set target temperature 27 C';
const setTarget103FVector = 'Set target temperature 103 F';
const setLevel10Vector = 'Set gear level 10';
const timersReadVector = 'Timers: read, heater has none';

/// A [ByteTransport] with no Bluetooth behind it: the test plays the
/// heater.
final class FakeTransport implements ByteTransport {
  final StreamController<Uint8List> _incoming = StreamController<Uint8List>();

  /// Every packet written, as hex, in order.
  final List<String> writes = [];

  /// The `withResponse` each packet in [writes] was written with.
  final List<bool> withResponse = [];

  /// When set, every write fails with it.
  Object? writeError;

  /// Whether the session is listening for notifications.
  bool get hasListener => _incoming.hasListener;

  @override
  Stream<Uint8List> get notifications => _incoming.stream;

  @override
  Future<void> write(Uint8List bytes, {required bool withResponse}) async {
    final error = writeError;
    if (error != null) throw error;
    writes.add(hexOf(bytes));
    this.withResponse.add(withResponse);
  }

  /// The heater sends one notification.
  void notify(String hex) => _incoming.add(bytesOf(hex));

  /// The connection drops.
  void drop() => unawaited(_incoming.close());

  /// The connection fails with an error.
  void fail(Object error) => _incoming.addError(error);
}
