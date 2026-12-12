// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'dart:typed_data';

import '../../model/heater_error.dart';
import '../../model/heater_state.dart';
import 'hcalory_errors.dart';
import 'hcalory_frame.dart';

/// The unit a heater shows and reports temperatures in (status byte 37).
///
/// Hardware and capture, 2026-12-08: `00` Celsius, `01` Fahrenheit, and the
/// owner confirmed the controller read Fahrenheit when the byte was `01`.
enum HcaloryTemperatureUnit {
  /// Degrees Celsius, byte value `00`.
  celsius(0x00),

  /// Degrees Fahrenheit, byte value `01`.
  fahrenheit(0x01);

  const HcaloryTemperatureUnit(this.code);

  /// The byte the heater uses for this unit, in a status frame and in a
  /// set-temperature command.
  final int code;
}

/// The unit a heater reports its altitude in (status byte 38).
///
/// Capture, app log, 2026-12-08: `00` metre, `01` foot.
enum HcaloryHeightUnit {
  /// Metres, byte value `00`.
  metres,

  /// Feet, byte value `01`.
  feet,
}

/// What the high bits of the state byte (status byte 20) say the heater is
/// doing.
enum HcaloryRun {
  /// No phase bit set and nothing running (`00`). Capture: seen when off
  /// and in standby after an auto stop.
  off,

  /// Bit 7 set alone (`80` to `87`). Capture: a start and the steady burn.
  heating,

  /// Bit 6 set alone (`41` to `45`). Capture: both shut-downs seen.
  shuttingDown,

  /// Bits 7 and 6 set (`c1`). Capture, direct, 2026-12-08.
  fanOnly,

  /// A high half of `f`: a fault. Hardware and capture, 2026-12-11: the
  /// byte was `ff` in every frame of a fault the heater's controller showed
  /// as E08, as JC-Conner/hcalory-ble says, and in every frame of the three
  /// faults that followed that day, two of them with code 10. No other
  /// value with a high half of `f` has been seen; reading those as a fault
  /// too rests on Spettacolo83/homeassistant-diesel-heater.
  fault,

  /// A value no capture and neither source accounts for.
  unknown,
}

/// The heater's mode (status byte 21).
enum HcaloryMode {
  /// `00`. Capture: off, shutting down, and standby after an auto stop.
  standby,

  /// `01`: a thermostat. Capture: followed every set-temperature command.
  temperature,

  /// `02`: a fixed level, which the maker calls a gear. Capture: followed
  /// every set-level command.
  gear,

  /// `03`: fan only. Capture, direct, 2026-12-08.
  fanOnly,

  /// The heater is in a fault and byte 21 does not name a mode.
  ///
  /// Capture, 2026-12-11: while the state byte was `ff`, byte 21 was `08`
  /// and the heater's controller showed E08, so in a fault the byte is read
  /// as the fault code, see [HcaloryStatus.faultCode]. Later that day it
  /// was `0a` in two faults that ended starts that never lit.
  ///
  /// Source only: a byte of `08` under any other state byte is given this
  /// value too. JC-Conner/hcalory-ble names `08` "ignition failed"; it has
  /// only been seen together with state `ff`.
  fault,

  /// Any other value.
  unknown,
}

/// One Hcalory status report (data point `03`), with every field the
/// captures account for.
///
/// Values are as the heater sent them: temperatures in [temperatureUnit],
/// altitude in [heightUnit]. [toHeaterState] gives the library's own model,
/// in Celsius and metres.
///
/// The layout is "Status frame" in `docs/protocols/hcalory.md`. Byte
/// numbers in the comments here count from the start of the 43-byte frame,
/// as that table does. Unless a field says otherwise it was read from the
/// captures of 2026-12-08 and 12-09 and the maker's app's own log. What a
/// fault looks like was read from the capture of 2026-12-11.
///
/// Two statuses are equal when their content bytes are, whether pushed or
/// sent as a reply.
final class HcaloryStatus {
  HcaloryStatus._(this._content, {required this.isReply});

  /// The number of content bytes in the one status layout this driver
  /// knows. With the header and checksum that is a 43-byte frame.
  static const int contentLength = 30;

  /// Reads a status frame, or returns null when [frame] is not one this
  /// driver knows: another data point, or a content length other than 30.
  ///
  /// The survey mentions a 39-byte status frame on other Hcalory modules;
  /// none has been captured, so only the 43-byte layout is read.
  static HcaloryStatus? tryParse(HcaloryFrame frame) {
    if (!frame.isStatus || frame.content.length != contentLength) return null;
    return HcaloryStatus._(
      frame.content,
      isReply: frame.kind == HcaloryFrameKind.reply,
    );
  }

  final Uint8List _content;

  /// Whether the heater sent this as the reply to a command (frame kind
  /// `03`) and not as a pushed report (kind `01`).
  ///
  /// Capture: button `00` and a set-temperature command are each answered
  /// with a status frame.
  final bool isReply;

  int _byte(int frameByte) => _content[frameByte - 12];

  int _word(int frameByte) => _byte(frameByte) << 8 | _byte(frameByte + 1);

  /// A sign byte followed by a two-byte magnitude. A sign byte of `01` is
  /// negative. No sign byte was ever set in a capture except the altitude
  /// offset's, so for temperatures this follows
  /// Spettacolo83/homeassistant-diesel-heater, and for altitude it is
  /// taken from the byte's place.
  int _signed(int signByte) =>
      _byte(signByte) == 0x01 ? -_word(signByte + 1) : _word(signByte + 1);

  /// The carbon monoxide reading in parts per million (bytes 12-13), or
  /// null when the heater has none.
  ///
  /// `ff ff` in every captured frame;
  /// Spettacolo83/homeassistant-diesel-heater treats that value as no
  /// reading.
  int? get carbonMonoxide => _word(12) == 0xFFFF ? null : _word(12);

  /// The carbon monoxide level at which the heater shuts down, in parts per
  /// million (bytes 14-15). 500 in every captured frame.
  int get carbonMonoxideLimit => _word(14);

  /// The state byte (byte 20) as sent.
  int get stateByte => _byte(20);

  /// What the high bits of [stateByte] say the heater is doing.
  HcaloryRun get run {
    final state = stateByte;
    if (state & 0xF0 == 0xF0) return HcaloryRun.fault;
    // Bits 3 to 5 were never set in a capture.
    if (state & 0x38 != 0) return HcaloryRun.unknown;
    return switch (state >> 6) {
      0 => state == 0 ? HcaloryRun.off : HcaloryRun.unknown,
      1 => HcaloryRun.shuttingDown,
      2 => HcaloryRun.heating,
      _ => HcaloryRun.fanOnly,
    };
  }

  /// Whether the fan is running (bit 0 of [stateByte]).
  ///
  /// False in a fault, as [glowPlug] and [fuelPump] are. The byte is then
  /// `ff`, with every bit set, and its low bits are not read as parts
  /// running: through the nine hours of the fault captured on 2026-12-11
  /// the body read 10 to 24 °C, which a lit glow plug and a running pump
  /// would not leave it at.
  bool get fan => _part(0x01);

  /// Whether the glow plug is on (bit 1 of [stateByte]). False in a fault,
  /// see [fan].
  bool get glowPlug => _part(0x02);

  /// Whether the fuel pump is running (bit 2 of [stateByte]). False in a
  /// fault, see [fan].
  bool get fuelPump => _part(0x04);

  bool _part(int bit) => run != HcaloryRun.fault && stateByte & bit != 0;

  /// The mode byte (byte 21) as sent.
  int get modeByte => _byte(21);

  /// The heater's mode.
  ///
  /// [HcaloryMode.fault] whenever [run] is a fault, whatever byte 21 holds:
  /// it then carries the fault code and not a mode (capture, 2026-12-11).
  HcaloryMode get mode {
    if (run == HcaloryRun.fault) return HcaloryMode.fault;
    return switch (modeByte) {
      0x00 => HcaloryMode.standby,
      0x01 => HcaloryMode.temperature,
      0x02 => HcaloryMode.gear,
      0x03 => HcaloryMode.fanOnly,
      // Source only, see [HcaloryMode.fault].
      0x08 => HcaloryMode.fault,
      _ => HcaloryMode.unknown,
    };
  }

  /// The fault code the heater reports, or null when it reports none.
  ///
  /// It is byte 21 while the state byte shows a fault. Hardware and
  /// capture, 2026-12-11: the byte was `08` in all 20,474 frames of two
  /// faults, the first of which the heater's controller showed as E08. It
  /// was `0a`, code 10, in all 333 frames of two more faults the same day,
  /// each at the end of a start that never lit, which is what the maker's
  /// manual gives for E-10; the controller's display was not checked for
  /// those. Two codes have been seen, so that the other faults put their
  /// number in the same byte is taken from these.
  ///
  /// Null when byte 21 is 0 in a fault: never seen, and 0 is not a code the
  /// controller is known to show. Null also when byte 21 is `08` under a
  /// state byte that shows no fault, which is source only and names no
  /// code.
  int? get faultCode =>
      run == HcaloryRun.fault && modeByte != 0 ? modeByte : null;

  /// Byte 22: the target in [HcaloryMode.temperature], in
  /// [temperatureUnit]; the level in [HcaloryMode.gear]; the fan level in
  /// [HcaloryMode.fanOnly].
  ///
  /// In [HcaloryMode.standby] it was 0 after the off button and the last
  /// target after an auto stop. In a fault it was 0 (capture, 2026-12-11:
  /// the level the heater had last run at was not kept), and it is not the
  /// fault code, which Spettacolo83/homeassistant-diesel-heater takes it to
  /// be: see [faultCode].
  int get setValue => _byte(22);

  /// Whether auto start-stop is on (byte 23): `01` on, `02` off. Null for
  /// any other value.
  bool? get autoStartStop => switch (_byte(23)) {
    0x01 => true,
    0x02 => false,
    _ => null,
  };

  /// The supply voltage in volts (bytes 24-25, in tenths).
  double get voltage => _word(24) / 10;

  /// The heater body's temperature in [temperatureUnit] (bytes 26-28, in
  /// tenths).
  double get bodyTemperature => _signed(26) / 10;

  /// The cabin temperature in [temperatureUnit] (bytes 29-31, in tenths).
  double get cabinTemperature => _signed(29) / 10;

  /// The altitude in [heightUnit] (bytes 32-34, in tenths).
  double get altitude => _signed(32) / 10;

  /// Whether plateau mode is on (byte 36).
  bool get plateauMode => _byte(36) == 0x01;

  /// The unit of the target and both temperatures (byte 37). Any value
  /// other than `01` is read as Celsius; only `00` and `01` were seen.
  HcaloryTemperatureUnit get temperatureUnit => _byte(37) == 0x01
      ? HcaloryTemperatureUnit.fahrenheit
      : HcaloryTemperatureUnit.celsius;

  /// The unit of [altitude] and [altitudeOffset] (byte 38). Any value
  /// other than `01` is read as metres; only `00` and `01` were seen.
  HcaloryHeightUnit get heightUnit =>
      _byte(38) == 0x01 ? HcaloryHeightUnit.feet : HcaloryHeightUnit.metres;

  /// The altitude offset in whole [heightUnit]s (bytes 39-41).
  int get altitudeOffset => _signed(39);

  /// The body temperature in degrees Celsius.
  double get bodyTemperatureCelsius => _celsius(bodyTemperature);

  /// The cabin temperature in degrees Celsius.
  double get cabinTemperatureCelsius => _celsius(cabinTemperature);

  /// The altitude in whole metres.
  int get altitudeMetres => switch (heightUnit) {
    HcaloryHeightUnit.metres => altitude.round(),
    HcaloryHeightUnit.feet => (altitude * 0.3048).round(),
  };

  /// The target temperature in degrees Celsius, or null when byte 22 does
  /// not hold one.
  ///
  /// It holds one in [HcaloryMode.temperature], and in
  /// [HcaloryMode.standby] when it is not 0: capture, 2026-12-08, the
  /// target was kept through an auto stop and in the standby after it, and
  /// was 0 after the off button. Null in a fault, where byte 22 was 0.
  double? get targetTemperatureCelsius => switch (mode) {
    HcaloryMode.temperature => _celsius(setValue.toDouble()),
    HcaloryMode.standby when setValue != 0 => _celsius(setValue.toDouble()),
    _ => null,
  };

  /// The fault the heater reports, or null when it reports none or gives
  /// no code for it.
  ///
  /// [faultCode] looked up in the Hcalory table, see [hcaloryError].
  /// Hardware and capture, 2026-12-11: code 8 was on the wire while the
  /// heater's controller showed E08. What kind of fault each code is comes
  /// from the maker's manual for another model, see [hcaloryError].
  HeaterError? get error => switch (faultCode) {
    final code? => hcaloryError(code),
    null => null,
  };

  /// Where the heater is in its run cycle, in the library's own terms.
  ///
  /// From the state byte, as the captures of 2026-12-08 showed a start and
  /// two shut-downs:
  ///
  /// - heating with the fuel pump off (`80`, `81`, `83`) is
  ///   [RunPhase.selfTest];
  /// - heating with the pump and the glow plug on (`87`) is
  ///   [RunPhase.igniting];
  /// - heating with the pump on and the glow plug off (`85`) is
  ///   [RunPhase.running];
  /// - shutting down (`44`, `45`, `43`, `41`) is [RunPhase.coolingDown];
  /// - fan only (`c1`) is [RunPhase.ventilating].
  ///
  /// With nothing running (`00`) the heater is in [RunPhase.standby] when
  /// auto start-stop is on and byte 22 still holds a target, and
  /// [RunPhase.off] otherwise. Those are the two differences seen between
  /// the standby after an auto stop and off after the off button (capture,
  /// 2026-12-08 and 12-09). Off with auto start-stop on has not been seen,
  /// so that case rests on the target being cleared as it was with auto
  /// start-stop off.
  ///
  /// A state byte with a high half of `f` is [RunPhase.fault]: hardware
  /// and capture, 2026-12-11, for `ff`, which the heater sent from the
  /// first frame of a connection and was still sending nine hours later;
  /// Spettacolo83/homeassistant-diesel-heater for any other value. Source
  /// only: so is a mode byte of `08` under any other state byte
  /// (JC-Conner/hcalory-ble, "ignition failed").
  RunPhase get phase {
    if (mode == HcaloryMode.fault) return RunPhase.fault;
    return switch (run) {
      HcaloryRun.heating =>
        !fuelPump
            ? RunPhase.selfTest
            : (glowPlug ? RunPhase.igniting : RunPhase.running),
      HcaloryRun.shuttingDown => RunPhase.coolingDown,
      HcaloryRun.fanOnly => RunPhase.ventilating,
      HcaloryRun.off =>
        autoStartStop == true && setValue != 0
            ? RunPhase.standby
            : RunPhase.off,
      HcaloryRun.fault => RunPhase.fault,
      HcaloryRun.unknown => RunPhase.unknown,
    };
  }

  /// This report as the library's own [HeaterState]: temperatures in
  /// Celsius, altitude in metres.
  ///
  /// [HeaterState.heatingMode] is set only while the mode byte names a
  /// heating mode; in standby and fan only the heater does not report it.
  /// [HeaterState.heatingLevel] is set only in gear mode: no byte reports
  /// the burn level in temperature mode (capture, 22,902 frames).
  /// [HeaterState.fanLevel] is set only in fan only.
  ///
  /// In a fault the mode, the level, the target and the fan level are all
  /// null: byte 21 holds the fault code and byte 22 was 0 (capture,
  /// 2026-12-11), so the frame does not say what the heater was set to.
  /// The temperatures, the voltage and the altitude are read as usual; in
  /// the captured fault the temperatures and the altitude kept moving as
  /// readings do.
  /// [HeaterState.error] carries the code. It is null in a fault when the
  /// frame gives no code, see [faultCode]; an app then has a fault to show
  /// and no number.
  HeaterState toHeaterState() {
    return HeaterState(
      phase: phase,
      rawPhase: stateByte,
      heatingMode: switch (mode) {
        HcaloryMode.temperature => HeatingMode.temperature,
        HcaloryMode.gear => HeatingMode.level,
        _ => null,
      },
      heatingLevel: mode == HcaloryMode.gear ? setValue : null,
      targetTemperature: targetTemperatureCelsius,
      fanLevel: mode == HcaloryMode.fanOnly ? setValue : null,
      cabinTemperature: cabinTemperatureCelsius,
      bodyTemperature: bodyTemperatureCelsius,
      supplyVoltage: voltage,
      altitude: altitudeMetres,
      carbonMonoxide: carbonMonoxide,
      error: error,
    );
  }

  /// [value] in degrees Celsius, to one decimal, converting when the
  /// heater reports in Fahrenheit.
  double _celsius(double value) => switch (temperatureUnit) {
    HcaloryTemperatureUnit.celsius => value,
    HcaloryTemperatureUnit.fahrenheit =>
      ((value - 32) * 5 / 9 * 10).round() / 10,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! HcaloryStatus) return false;
    for (var i = 0; i < contentLength; i++) {
      if (other._content[i] != _content[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_content);

  @override
  String toString() =>
      'HcaloryStatus(state: ${stateByte.toRadixString(16).padLeft(2, '0')}, '
      'mode: ${mode.name}, faultCode: $faultCode, setValue: $setValue, '
      'autoStartStop: $autoStartStop, voltage: $voltage, '
      'bodyTemperature: $bodyTemperature, '
      'cabinTemperature: $cabinTemperature, '
      'temperatureUnit: ${temperatureUnit.name}, altitude: $altitude, '
      'heightUnit: ${heightUnit.name}, plateauMode: $plateauMode, '
      'altitudeOffset: $altitudeOffset)';
}
