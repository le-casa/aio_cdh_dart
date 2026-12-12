// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// Proves the captured Hcalory frames in `test/vectors/hcalory/` follow the
/// frame rules written down in `docs/protocols/hcalory.md`. This checks the
/// vectors themselves with no driver code, so a mistake in the driver cannot
/// hide a mistake here. The driver's own tests are in
/// `test/drivers/hcalory/`.
void main() {
  List<int> bytesOf(String hex) {
    expect(hex.length.isEven, isTrue, reason: 'odd hex length: $hex');
    return [
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
  }

  /// The frame rules: an 8-byte header whose last two bytes give the length
  /// of the rest, then data point id, type, a two-byte content size, the
  /// content, and the low byte of the sum of everything after the header.
  void expectWellFormed(List<int> frame, String label) {
    expect(frame.length, greaterThanOrEqualTo(13), reason: label);
    expect(frame[0], 0x00, reason: '$label: version');
    expect(frame[3], 0x01, reason: '$label: frame count');
    expect(frame[4], 0x00, reason: '$label: frame number');
    final rest = frame[6] << 8 | frame[7];
    expect(frame.length, 8 + rest, reason: '$label: length field');
    final contentSize = frame[10] << 8 | frame[11];
    expect(contentSize, frame.length - 13, reason: '$label: content size');
    final sum = frame
        .sublist(8, frame.length - 1)
        .fold<int>(0, (total, byte) => total + byte);
    expect(frame.last, sum & 0xFF, reason: '$label: checksum');
  }

  // Read while the groups are declared, so no `expect` in here.
  List<Map<String, dynamic>> framesIn(String name) {
    final file = File('test/vectors/hcalory/$name');
    final doc = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    if (doc['family'] != 'hcalory') {
      throw StateError('$name is not an Hcalory vector file');
    }
    return (doc['frames'] as List).cast<Map<String, dynamic>>();
  }

  group('Hcalory status vectors', () {
    final frames = framesIn('status_frames.json');

    test('there are between 15 and 40 of them', () {
      expect(frames.length, inInclusiveRange(15, 40));
    });

    test('both fault codes seen on the heater have a vector', () {
      final codes = {
        for (final entry in frames) ?(entry['decoded'] as Map)['faultCode'],
      };
      expect(codes, {8, 10});
    });

    test('every frame is a well-formed 43-byte status frame', () {
      for (final entry in frames) {
        final label = entry['label'] as String;
        final frame = bytesOf(entry['hex'] as String);
        expectWellFormed(frame, label);
        expect(frame.length, 43, reason: label);
        expect(frame[8], 0x03, reason: '$label: data point');
      }
    });

    test('the decoded kind and state match the bytes they come from', () {
      for (final entry in frames) {
        final label = entry['label'] as String;
        final frame = bytesOf(entry['hex'] as String);
        final decoded = entry['decoded'] as Map<String, dynamic>;
        expect(decoded['kind'], frame[1], reason: label);
        expect(
          int.parse(decoded['state'] as String, radix: 16),
          frame[20],
          reason: label,
        );
        expect(decoded['setValue'], frame[22], reason: label);
      }
    });

    test('a fault code is recorded for the fault frames and no others, and '
        'is byte 21', () {
      for (final entry in frames) {
        final label = entry['label'] as String;
        final frame = bytesOf(entry['hex'] as String);
        final decoded = entry['decoded'] as Map<String, dynamic>;
        if (frame[20] == 0xFF) {
          expect(decoded['faultCode'], frame[21], reason: label);
          expect(decoded['run'], 'fault', reason: label);
          expect(decoded['mode'], 'fault', reason: label);
        } else {
          expect(decoded.containsKey('faultCode'), isFalse, reason: label);
          expect(frame[20] & 0xF0, isNot(0xF0), reason: label);
        }
      }
    });

    test('every state seen on the heater has a vector', () {
      final states = {
        for (final entry in frames) (entry['decoded'] as Map)['state'],
      };
      expect(
        states,
        containsAll([
          '00', // off or standby
          '80', '81', '83', '87', // start-up
          '85', // heating
          '44', '45', '43', '41', // shut-down
          'C1', // fan only
          'FF', // fault
        ]),
      );
    });
  });

  group('Hcalory command vectors', () {
    final frames = framesIn('command_frames.json');

    test('every command and reply is well formed', () {
      for (final entry in frames) {
        final label = entry['label'] as String;
        final command = bytesOf(entry['hex'] as String);
        expectWellFormed(command, label);
        expect(command[1], 0x02, reason: '$label: kind');
        expect(
          int.parse(entry['dataPoint'] as String, radix: 16),
          command[8],
          reason: label,
        );

        final reply = entry['reply'] as Map<String, dynamic>?;
        if (reply == null) continue;
        final replyFrame = bytesOf(reply['hex'] as String);
        expectWellFormed(replyFrame, '$label (reply)');
        expect(replyFrame[1], 0x03, reason: '$label (reply): kind');
        expect(
          int.parse(reply['dataPoint'] as String, radix: 16),
          replyFrame[8],
          reason: '$label (reply)',
        );
      }
    });

    test('the on button, which only Le\'Fuego sent, has an example', () {
      final on = frames.singleWhere(
        (entry) => entry['label'] == 'Button 02: on',
      );
      expect(bytesOf(on['hex'] as String)[20], 0x02);
    });

    test('every data point the app sent has an example', () {
      final dataPoints = {for (final entry in frames) entry['dataPoint']};
      expect(
        dataPoints,
        containsAll(['04', '05', '06', '07', '09', '0A', '0B', '0C']),
      );
    });
  });
}
