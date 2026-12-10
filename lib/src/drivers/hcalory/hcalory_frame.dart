// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'dart:typed_data';

/// The values of a frame's kind byte (byte 1).
///
/// Capture: all 51,442 frames of the snoop log used one of these three. See
/// "Frame layout" in `docs/protocols/hcalory.md`.
abstract final class HcaloryFrameKind {
  /// A status frame the heater pushes without being asked.
  static const int pushed = 0x01;

  /// A command, from the phone to the heater.
  static const int command = 0x02;

  /// The heater's reply to a command.
  static const int reply = 0x03;
}

/// The data point ids (byte 8) this driver knows.
///
/// Capture: each was seen in the snoop log, 2026-12-08. See "Commands" in
/// `docs/protocols/hcalory.md`.
abstract final class HcaloryDataPoint {
  /// The status report.
  static const int status = 0x03;

  /// A button press.
  static const int button = 0x04;

  /// The timer list.
  static const int timers = 0x05;

  /// The target temperature.
  static const int targetTemperature = 0x06;

  /// The heating level ("gear").
  static const int level = 0x07;

  /// The altitude offset.
  static const int altitudeOffset = 0x09;

  /// The clock message that holds the link.
  static const int clock = 0x0A;

  /// The temperature unit query.
  static const int unitQuery = 0x0B;

  /// The PIN.
  static const int pin = 0x0C;
}

/// One Hcalory frame: the header fields that vary, a data point id and its
/// content.
///
/// Layout, from the captures (all 51,442 frames of the snoop log fit it):
///
/// | Byte | Field |
/// | --- | --- |
/// | 0 | always `00` |
/// | 1 | [kind] |
/// | 2 | [messageId], always `00` in the captures |
/// | 3 | always `01` (frame count) |
/// | 4 | always `00` (frame number) |
/// | 5 | [flag]: `01`, except `00` on the timer commands the app sends |
/// | 6-7 | number of bytes after the header, big-endian |
/// | 8 | [dataPoint] |
/// | 9 | [dataPointType], always `00` in the captures |
/// | 10-11 | number of content bytes, big-endian |
/// | 12.. | [content] |
/// | last | low byte of the sum of bytes 8 up to the byte before it |
///
/// Immutable, with value equality.
final class HcaloryFrame {
  /// Creates a frame. Every field but [content] is one byte.
  ///
  /// Throws an [ArgumentError] when a field does not fit in a byte or the
  /// content is too long for the length field.
  HcaloryFrame({
    required this.kind,
    required this.dataPoint,
    required List<int> content,
    this.messageId = 0x00,
    this.flag = 0x01,
    this.dataPointType = 0x00,
  }) : content = Uint8List.fromList(content).asUnmodifiableView() {
    _checkByte(kind, 'kind');
    _checkByte(dataPoint, 'dataPoint');
    _checkByte(messageId, 'messageId');
    _checkByte(flag, 'flag');
    _checkByte(dataPointType, 'dataPointType');
    for (final byte in content) {
      _checkByte(byte, 'content');
    }
    if (content.length > _maxContent) {
      throw ArgumentError.value(
        content.length,
        'content',
        'At most $_maxContent bytes fit in a frame',
      );
    }
  }

  /// Creates a command frame (kind `02`), the only kind a phone sends.
  HcaloryFrame.command(
    int dataPoint,
    List<int> content, {
    int messageId = 0x00,
    int flag = 0x01,
  }) : this(
         kind: HcaloryFrameKind.command,
         dataPoint: dataPoint,
         content: content,
         messageId: messageId,
         flag: flag,
       );

  /// The bytes before the content: an 8-byte header, then the data point
  /// id, its type and a two-byte content length.
  static const int _prefix = 12;

  /// The bytes of the data point that are not content: id, type, two length
  /// bytes and the checksum.
  static const int _overhead = 5;

  static const int _maxContent = 0xFFFF - _overhead;

  /// The shortest possible frame: one with no content.
  static const int minLength = _prefix + 1;

  /// Which way the frame goes, one of [HcaloryFrameKind].
  final int kind;

  /// The message id, byte 2. `00` in every captured frame.
  final int messageId;

  /// Byte 5. `01` on every captured frame except the timer commands the
  /// maker's app sends, which have `00`.
  final int flag;

  /// Which command or report this is, one of [HcaloryDataPoint].
  final int dataPoint;

  /// Byte 9. `00` in every captured frame.
  final int dataPointType;

  /// The content. It cannot be modified.
  final Uint8List content;

  /// Whether this is a status report, pushed or sent as a reply.
  bool get isStatus => dataPoint == HcaloryDataPoint.status;

  /// The frame as the bytes that go on the wire.
  Uint8List encode() {
    final bytes = Uint8List(_prefix + content.length + 1);
    final rest = content.length + _overhead;
    bytes[0] = 0x00;
    bytes[1] = kind;
    bytes[2] = messageId;
    bytes[3] = 0x01;
    bytes[4] = 0x00;
    bytes[5] = flag;
    bytes[6] = rest >> 8;
    bytes[7] = rest & 0xFF;
    bytes[8] = dataPoint;
    bytes[9] = dataPointType;
    bytes[10] = content.length >> 8;
    bytes[11] = content.length & 0xFF;
    bytes.setRange(_prefix, _prefix + content.length, content);
    bytes[bytes.length - 1] = _checksum(bytes, 0, bytes.length);
    return bytes;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HcaloryFrame &&
          other.kind == kind &&
          other.messageId == messageId &&
          other.flag == flag &&
          other.dataPoint == dataPoint &&
          other.dataPointType == dataPointType &&
          _sameBytes(other.content, content);

  @override
  int get hashCode => Object.hash(
    kind,
    messageId,
    flag,
    dataPoint,
    dataPointType,
    Object.hashAll(content),
  );

  @override
  String toString() =>
      'HcaloryFrame(kind: ${_hex(kind)}, dataPoint: ${_hex(dataPoint)}, '
      'content: ${content.map(_hex).join(' ')})';

  static void _checkByte(int value, String name) {
    if (value < 0 || value > 0xFF) {
      throw ArgumentError.value(value, name, 'Must be one byte');
    }
  }
}

/// Why some bytes were not accepted as an Hcalory frame.
enum HcaloryFrameError {
  /// Fewer bytes than the shortest frame has.
  tooShort,

  /// Bytes 0, 3 or 4 are not the `00`, `01`, `00` every captured frame has.
  badHeader,

  /// The length in bytes 6-7 is too small to hold a data point, or does not
  /// match the number of bytes given.
  badLength,

  /// The length in bytes 6-7 asks for more bytes than there are.
  truncated,

  /// The content length in bytes 10-11 disagrees with the length in bytes
  /// 6-7.
  badContentLength,

  /// The last byte is not the low byte of the sum of bytes 8 onwards.
  badChecksum,
}

/// What decoding some bytes gave: a frame, or the reason there is none.
sealed class HcaloryDecoded {
  const HcaloryDecoded();
}

/// A frame that passed the length and checksum rules.
final class HcaloryAccepted extends HcaloryDecoded {
  /// Creates the result.
  const HcaloryAccepted(this.frame);

  /// The frame.
  final HcaloryFrame frame;

  @override
  String toString() => 'HcaloryAccepted($frame)';
}

/// Bytes that are not a valid frame.
final class HcaloryRejected extends HcaloryDecoded {
  /// Creates the result.
  const HcaloryRejected(this.error, this.bytes);

  /// What was wrong.
  final HcaloryFrameError error;

  /// The bytes that were rejected.
  final Uint8List bytes;

  @override
  String toString() =>
      'HcaloryRejected(${error.name}, ${bytes.map(_hex).join(' ')})';
}

/// Turns bytes from the heater into frames.
///
/// Nothing here throws, whatever the bytes are: bytes that are not a frame
/// come back as an [HcaloryRejected] with the reason.
abstract final class HcaloryCodec {
  /// Decodes [bytes] as exactly one frame.
  static HcaloryDecoded decode(Uint8List bytes) {
    final (result, length) = _decodeAt(bytes, 0);
    if (result is HcaloryAccepted && length != bytes.length) {
      return HcaloryRejected(HcaloryFrameError.badLength, bytes);
    }
    return result;
  }

  /// Splits one notification into the frames it carries.
  ///
  /// Capture: a notification can carry two frames, for example a 43-byte
  /// status frame followed at once by an 18-byte timer reply (snoop,
  /// 2026-12-08 18:40:17, three times in the night). Frames are told apart
  /// by the length in bytes 6-7.
  ///
  /// A frame with a bad checksum or content length is reported and the
  /// frames after it are still read, since its length is known. When the
  /// length itself cannot be trusted the rest of the notification is
  /// reported as one rejection. An empty notification gives an empty list.
  static List<HcaloryDecoded> split(Uint8List notification) {
    final results = <HcaloryDecoded>[];
    var offset = 0;
    while (offset < notification.length) {
      final (result, length) = _decodeAt(notification, offset);
      results.add(result);
      if (length == 0) break;
      offset += length;
    }
    return results;
  }

  /// Decodes the frame that starts at [offset], and says how many bytes it
  /// took: 0 when the frame's end is not known, so nothing after it can be
  /// read.
  static (HcaloryDecoded, int) _decodeAt(Uint8List bytes, int offset) {
    final available = bytes.length - offset;
    HcaloryRejected reject(HcaloryFrameError error, [int? length]) =>
        HcaloryRejected(
          error,
          Uint8List.sublistView(bytes, offset, offset + (length ?? available)),
        );

    if (available < HcaloryFrame.minLength) {
      return (reject(HcaloryFrameError.tooShort), 0);
    }
    if (bytes[offset] != 0x00 ||
        bytes[offset + 3] != 0x01 ||
        bytes[offset + 4] != 0x00) {
      return (reject(HcaloryFrameError.badHeader), 0);
    }
    final rest = bytes[offset + 6] << 8 | bytes[offset + 7];
    if (rest < HcaloryFrame._overhead) {
      return (reject(HcaloryFrameError.badLength), 0);
    }
    final length = 8 + rest;
    if (length > available) {
      return (reject(HcaloryFrameError.truncated), 0);
    }
    final contentLength = bytes[offset + 10] << 8 | bytes[offset + 11];
    if (contentLength != rest - HcaloryFrame._overhead) {
      return (reject(HcaloryFrameError.badContentLength, length), length);
    }
    final end = offset + length;
    if (bytes[end - 1] != _checksum(bytes, offset, end)) {
      return (reject(HcaloryFrameError.badChecksum, length), length);
    }
    final frame = HcaloryFrame(
      kind: bytes[offset + 1],
      messageId: bytes[offset + 2],
      flag: bytes[offset + 5],
      dataPoint: bytes[offset + 8],
      dataPointType: bytes[offset + 9],
      content: Uint8List.sublistView(
        bytes,
        offset + HcaloryFrame._prefix,
        end - 1,
      ),
    );
    return (HcaloryAccepted(frame), length);
  }
}

/// The checksum of the frame that occupies [start] to [end] of [bytes]: the
/// low byte of the sum of its bytes from 8 up to the one before the last.
int _checksum(Uint8List bytes, int start, int end) {
  var sum = 0;
  for (var i = start + 8; i < end - 1; i++) {
    sum += bytes[i];
  }
  return sum & 0xFF;
}

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _hex(int byte) => byte.toRadixString(16).padLeft(2, '0');
