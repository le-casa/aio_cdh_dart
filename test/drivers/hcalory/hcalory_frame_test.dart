// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'dart:math';
import 'dart:typed_data';

import 'package:aio_cdh_dart/src/drivers/hcalory/hcalory_frame.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  HcaloryRejected rejected(String hex) {
    final result = HcaloryCodec.decode(bytesOf(hex));
    expect(result, isA<HcaloryRejected>(), reason: hex);
    return result as HcaloryRejected;
  }

  group('decoding the captured frames', () {
    test('every status frame decodes and encodes back to the same bytes', () {
      for (final entry in statusVectors) {
        final label = entry['label'] as String;
        final hex = entry['hex'] as String;
        final frame = frameOf(hex);
        expect(frame.kind, (entry['decoded'] as Map)['kind'], reason: label);
        expect(frame.dataPoint, HcaloryDataPoint.status, reason: label);
        expect(frame.isStatus, isTrue, reason: label);
        expect(frame.messageId, 0x00, reason: label);
        expect(frame.flag, 0x01, reason: label);
        expect(frame.dataPointType, 0x00, reason: label);
        expect(frame.content, hasLength(30), reason: label);
        expect(hexOf(frame.encode()), hex, reason: label);
      }
    });

    test('every command decodes to its data point and content', () {
      for (final entry in commandVectors) {
        final label = entry['label'] as String;
        final frame = frameOf(entry['hex'] as String);
        expect(frame.kind, HcaloryFrameKind.command, reason: label);
        expect(
          frame.dataPoint,
          int.parse(entry['dataPoint'] as String, radix: 16),
          reason: label,
        );
        expect(hexOf(frame.content), entry['content'], reason: label);
        expect(frame.isStatus, isFalse, reason: label);
      }
    });

    test('every reply decodes to its data point and content', () {
      var replies = 0;
      for (final entry in commandVectors) {
        final reply = entry['reply'] as Map<String, dynamic>?;
        if (reply == null) continue;
        replies++;
        final label = '${entry['label']} (reply)';
        final hex = reply['hex'] as String;
        final frame = frameOf(hex);
        expect(frame.kind, HcaloryFrameKind.reply, reason: label);
        expect(
          frame.dataPoint,
          int.parse(reply['dataPoint'] as String, radix: 16),
          reason: label,
        );
        expect(hexOf(frame.content), reply['content'], reason: label);
        expect(hexOf(frame.encode()), hex, reason: label);
      }
      expect(replies, greaterThan(5));
    });

    test('the timer commands are the only frames with flag 00', () {
      for (final entry in commandVectors) {
        final frame = frameOf(entry['hex'] as String);
        expect(
          frame.flag,
          frame.dataPoint == HcaloryDataPoint.timers ? 0x00 : 0x01,
          reason: entry['label'] as String,
        );
      }
    });
  });

  group('building frames', () {
    test('every captured command is rebuilt byte for byte from its data '
        'point and content', () {
      for (final entry in commandVectors) {
        final dataPoint = int.parse(entry['dataPoint'] as String, radix: 16);
        final frame = HcaloryFrame.command(
          dataPoint,
          bytesOf(entry['content'] as String),
          // Capture: byte 5 is 00 on the timer commands and on no others.
          flag: dataPoint == HcaloryDataPoint.timers ? 0x00 : 0x01,
        );
        expect(
          hexOf(frame.encode()),
          entry['hex'],
          reason: entry['label'] as String,
        );
      }
    });

    test('the documented example: set the target to 27 °C', () {
      final frame = HcaloryFrame.command(HcaloryDataPoint.targetTemperature, [
        0x1b,
        0x00,
      ]);
      expect(hexOf(frame.encode()), commandHex(setTarget27CVector));
      expect(hexOf(frame.encode()), '0002000100010007060000021b0023');
    });

    test('the message id goes in byte 2 and leaves the checksum alone', () {
      final captured = bytesOf(commandHex(buttonOffVector));
      final frame = HcaloryFrame.command(
        HcaloryDataPoint.button,
        bytesOf('000000000000000001'),
        messageId: 0x2a,
      );
      final expected = Uint8List.fromList(captured)..[2] = 0x2a;
      expect(frame.encode(), expected);
    });

    test('a frame with no content is the shortest frame', () {
      final frame = HcaloryFrame.command(0x14, const []);
      final bytes = frame.encode();
      expect(bytes, hasLength(HcaloryFrame.minLength));
      expect(frameOf(hexOf(bytes)), frame);
    });

    test('a field that is not a byte is an ArgumentError', () {
      expect(() => HcaloryFrame.command(0x100, const []), throwsArgumentError);
      expect(
        () => HcaloryFrame.command(0x04, const [256]),
        throwsArgumentError,
      );
      expect(() => HcaloryFrame.command(0x04, const [-1]), throwsArgumentError);
      expect(
        () => HcaloryFrame.command(0x04, const [], messageId: -1),
        throwsArgumentError,
      );
      expect(
        () => HcaloryFrame.command(0x04, Uint8List(0xFFFF)),
        throwsArgumentError,
      );
    });

    test('the content cannot be changed after the frame is made', () {
      final source = [0x01, 0x02];
      final frame = HcaloryFrame.command(0x04, source);
      source[0] = 0x7f;
      expect(frame.content, [0x01, 0x02]);
      expect(() => frame.content[0] = 0x7f, throwsUnsupportedError);
    });

    test('frames are equal by value', () {
      final a = frameOf(commandHex(buttonOffVector));
      final b = frameOf(commandHex(buttonOffVector));
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(frameOf(commandHex(buttonGearVector))));
      expect(a.toString(), contains('dataPoint: 04'));
    });
  });

  group('splitting a notification', () {
    // Capture, snoop, 2026-12-08 18:40:17: a status frame and a timer reply
    // came in one notification. The two halves here are real frames from
    // the vector files, joined the way that notification was.
    final status = statusHex(standbyAfterAutoStop);
    final timerReply = replyHex(timersReadVector);

    test('a status frame followed by a timer reply gives two frames', () {
      final results = HcaloryCodec.split(bytesOf(status + timerReply));
      expect(results, hasLength(2));
      final first = (results[0] as HcaloryAccepted).frame;
      final second = (results[1] as HcaloryAccepted).frame;
      expect(first, frameOf(status));
      expect(first.encode(), hasLength(43));
      expect(second, frameOf(timerReply));
      expect(second.encode(), hasLength(18));
      expect(second.dataPoint, HcaloryDataPoint.timers);
    });

    test('one frame gives one frame, and nothing gives nothing', () {
      expect(HcaloryCodec.split(bytesOf(status)), hasLength(1));
      expect(HcaloryCodec.split(Uint8List(0)), isEmpty);
    });

    test('three frames give three frames', () {
      final results = HcaloryCodec.split(
        bytesOf(timerReply + status + timerReply),
      );
      expect(results, everyElement(isA<HcaloryAccepted>()));
      expect(results, hasLength(3));
    });

    test('a frame with a bad checksum is reported and the next one read', () {
      final broken = bytesOf(status)..[22] ^= 0x01;
      final results = HcaloryCodec.split(
        Uint8List.fromList([...broken, ...bytesOf(timerReply)]),
      );
      expect(results, hasLength(2));
      final first = results[0] as HcaloryRejected;
      expect(first.error, HcaloryFrameError.badChecksum);
      expect(first.bytes, broken);
      expect((results[1] as HcaloryAccepted).frame, frameOf(timerReply));
    });

    test('a cut-off second frame is reported after the first', () {
      final results = HcaloryCodec.split(
        bytesOf(status + timerReply.substring(0, timerReply.length - 2)),
      );
      expect(results, hasLength(2));
      expect(results[0], isA<HcaloryAccepted>());
      final second = results[1] as HcaloryRejected;
      expect(second.error, HcaloryFrameError.truncated);
      expect(second.bytes, hasLength(17));
    });

    test('when a length cannot be trusted the rest is one rejection', () {
      final garbage = [0xde, 0xad, 0xbe, 0xef];
      final results = HcaloryCodec.split(
        Uint8List.fromList([...bytesOf(status), ...garbage]),
      );
      expect(results, hasLength(2));
      final second = results[1] as HcaloryRejected;
      expect(second.error, HcaloryFrameError.tooShort);
      expect(second.bytes, garbage);
    });
  });

  group('rejecting bytes that are not a frame', () {
    // Each case starts from a real captured frame and damages it.
    final real = statusHex(heating25C);

    test('fewer bytes than the shortest frame', () {
      expect(rejected('').error, HcaloryFrameError.tooShort);
      expect(rejected('00').error, HcaloryFrameError.tooShort);
      expect(rejected(real.substring(0, 24)).error, HcaloryFrameError.tooShort);
    });

    test('a frame cut short', () {
      final cut = rejected(real.substring(0, real.length - 2));
      expect(cut.error, HcaloryFrameError.truncated);
      expect(cut.bytes, hasLength(42));
    });

    test('bytes after the end of the frame', () {
      expect(rejected('${real}00').error, HcaloryFrameError.badLength);
    });

    test('a length too small to hold a data point', () {
      final bytes = bytesOf(real)
        ..[6] = 0x00
        ..[7] = 0x04;
      expect(rejected(hexOf(bytes)).error, HcaloryFrameError.badLength);
    });

    test('a content length that disagrees with the frame length', () {
      final bytes = bytesOf(real)..[11] = 0x1d;
      expect(rejected(hexOf(bytes)).error, HcaloryFrameError.badContentLength);
    });

    test('a wrong checksum', () {
      final lastByte = bytesOf(real)..[42] ^= 0xFF;
      expect(rejected(hexOf(lastByte)).error, HcaloryFrameError.badChecksum);
      final content = bytesOf(real)..[30] ^= 0x10;
      expect(rejected(hexOf(content)).error, HcaloryFrameError.badChecksum);
    });

    test('a header that is not 00 .. .. 01 00', () {
      for (final index in [0, 3, 4]) {
        final bytes = bytesOf(real)..[index] ^= 0x02;
        expect(
          rejected(hexOf(bytes)).error,
          HcaloryFrameError.badHeader,
          reason: 'byte $index',
        );
      }
    });

    test('the rejected bytes are handed back', () {
      final bytes = bytesOf(real)..[42] ^= 0xFF;
      expect(rejected(hexOf(bytes)).bytes, bytes);
      expect(rejected(hexOf(bytes)).toString(), contains('badChecksum'));
    });
  });

  group('arbitrary bytes', () {
    /// Whatever [bytes] are, decoding must not throw, and a frame that is
    /// accepted must encode back to exactly the bytes it came from.
    void expectSafe(Uint8List bytes) {
      final one = HcaloryCodec.decode(bytes);
      if (one is HcaloryAccepted) {
        expect(one.frame.encode(), bytes);
      }
      var offset = 0;
      for (final result in HcaloryCodec.split(bytes)) {
        switch (result) {
          case HcaloryAccepted(:final frame):
            final encoded = frame.encode();
            expect(encoded, bytes.sublist(offset, offset + encoded.length));
            offset += encoded.length;
          case HcaloryRejected(bytes: final rest):
            expect(rest, bytes.sublist(offset, offset + rest.length));
            offset += rest.length;
        }
      }
      expect(offset, bytes.length);
    }

    test('random bytes never throw', () {
      final random = Random(20261208);
      for (var i = 0; i < 20000; i++) {
        final bytes = Uint8List(random.nextInt(90));
        for (var j = 0; j < bytes.length; j++) {
          bytes[j] = random.nextInt(256);
        }
        expectSafe(bytes);
      }
    });

    test('random bytes behind a valid-looking header never throw', () {
      final random = Random(1208);
      for (var i = 0; i < 20000; i++) {
        final bytes = Uint8List(8 + random.nextInt(60));
        for (var j = 0; j < bytes.length; j++) {
          bytes[j] = random.nextInt(256);
        }
        bytes[0] = 0x00;
        bytes[3] = 0x01;
        bytes[4] = 0x00;
        bytes[6] = 0x00;
        bytes[7] = random.nextInt(70);
        expectSafe(bytes);
      }
    });

    test('damaged real frames never throw', () {
      final random = Random(1209);
      final real = [
        for (final entry in statusVectors) bytesOf(entry['hex'] as String),
        for (final entry in commandVectors) bytesOf(entry['hex'] as String),
      ];
      for (var i = 0; i < 20000; i++) {
        final a = real[random.nextInt(real.length)];
        final b = real[random.nextInt(real.length)];
        final joined = Uint8List.fromList([...a, ...b]);
        final flips = random.nextInt(3);
        for (var j = 0; j < flips; j++) {
          joined[random.nextInt(joined.length)] = random.nextInt(256);
        }
        final end = random.nextBool()
            ? joined.length
            : random.nextInt(joined.length + 1);
        expectSafe(Uint8List.sublistView(joined, 0, end));
      }
    });
  });
}
