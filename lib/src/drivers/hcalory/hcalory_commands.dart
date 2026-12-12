// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import '../../command.dart';
import '../../model/heater_state.dart';
import 'hcalory_frame.dart';
import 'hcalory_status.dart';

/// The button codes of data point `04`.
///
/// Each says whether it was seen in a capture or is known only from a
/// source. See "`04` button" and "From the open-source projects" in
/// `docs/protocols/hcalory.md`.
enum HcaloryButton {
  /// `00`: nothing changes and the heater replies with a status frame.
  ///
  /// Capture, snoop, 2026-12-08 18:40:14: the maker's app sent it twice on
  /// connecting.
  hello(0x00),

  /// `01`: off.
  ///
  /// Capture, snoop, 2026-12-09 08:01:33: the state byte went to `44`
  /// 0.33 s later.
  off(0x01),

  /// `02`: on.
  ///
  /// Capture, snoop of Le'Fuego. 2026-12-10 16:08:35: sent with the heater
  /// off, the state byte went to `80` 0.33 s later. 2026-12-11: sent in a
  /// fault it cleared the fault and started the heater, three times of
  /// three, the state going from `ff` to `80` or `81`; sent within 70 s of
  /// the fault beginning it was ignored, three times of three. Named by
  /// Spettacolo83/homeassistant-diesel-heater and JC-Conner/hcalory-ble.
  on(0x02),

  /// `05`: toggle auto start-stop.
  ///
  /// Capture, snoop, 2026-12-08: status byte 23 flipped on each of three
  /// presses in temperature mode. One press in gear mode changed nothing.
  autoStartStop(0x05),

  /// `06`: temperature mode.
  ///
  /// Capture, snoop, 2026-12-08 19:06:34: the mode byte went `02` to `01`.
  temperatureMode(0x06),

  /// `07`: gear (level) mode.
  ///
  /// Capture, snoop, 2026-12-08 19:00:25: the mode byte went `01` to `02`.
  gearMode(0x07),

  /// `08`: fan only.
  ///
  /// Source only, not confirmed on hardware: named by
  /// JC-Conner/hcalory-ble; Spettacolo83/homeassistant-diesel-heater lists
  /// it as unverified. How fan only is entered and left over Bluetooth has
  /// not been captured.
  fanOnly(0x08),

  /// `09`: toggle plateau mode.
  ///
  /// Capture, snoop, 2026-12-08: status byte 36 flipped on each of two
  /// presses.
  plateauMode(0x09),

  /// `0A`: show and report temperatures in Celsius.
  ///
  /// Capture, snoop, 2026-12-08 18:56:03.
  celsius(0x0A),

  /// `0B`: show and report temperatures in Fahrenheit.
  ///
  /// Capture, snoop, 2026-12-08 18:51:35.
  fahrenheit(0x0B),

  /// `0C`: report altitude in metres.
  ///
  /// Capture, snoop, 2026-12-08 19:06:57.
  metres(0x0C),

  /// `0D`: report altitude in feet.
  ///
  /// Capture, snoop, 2026-12-08 18:55:56.
  feet(0x0D);

  const HcaloryButton(this.code);

  /// The byte sent for this button.
  final int code;
}

/// Builds the frames a phone sends to an Hcalory heater.
///
/// Every builder says whether its frame was seen in a capture or is known
/// only from a source. [messageId] is byte 2 of the frame; the maker's app
/// sent `00` every time, which is the default.
abstract final class HcaloryCommands {
  /// The lowest and highest target, in the heater's own two units.
  ///
  /// Capture, snoop and app log, 2026-12-08: targets from 0 to 40 in
  /// Celsius and 32 to 104 in Fahrenheit were seen, which are the same
  /// range.
  static const int minCelsius = 0;

  /// See [minCelsius].
  static const int maxCelsius = 40;

  /// See [minCelsius].
  static const int minFahrenheit = 32;

  /// See [minCelsius].
  static const int maxFahrenheit = 104;

  /// The lowest heating level.
  ///
  /// Capture, snoop and direct, 2026-12-08: levels 1 to 10.
  static const int minLevel = 1;

  /// The highest heating level. See [minLevel].
  static const int maxLevel = 10;

  /// The PIN frame, data point `0C`: `01`, then one byte per digit.
  ///
  /// Capture, direct and snoop, 2026-12-08, for the PIN `0000`, which is
  /// the only one ever sent to a heater. That each digit of another PIN
  /// goes in its own byte is from
  /// Spettacolo83/homeassistant-diesel-heater and is not confirmed on
  /// hardware.
  ///
  /// Throws an [ArgumentError] unless [pin] is exactly four digits.
  static HcaloryFrame pin(String pin, {int messageId = 0x00}) {
    if (!RegExp(r'^[0-9]{4}$').hasMatch(pin)) {
      throw ArgumentError.value(pin, 'pin', 'Must be exactly four digits');
    }
    return HcaloryFrame.command(HcaloryDataPoint.pin, [
      0x01,
      for (final digit in pin.codeUnits) digit - 0x30,
    ], messageId: messageId);
  }

  /// The clock message, data point `0A`: hour, minute, second, weekday,
  /// then `00`. Sending it regularly holds the link.
  ///
  /// Capture, snoop and direct, 2026-12-08 and 12-09: the maker's app
  /// filled it with its local time of day, with `02` on a Tuesday and `03`
  /// on a Wednesday. That the other days follow, Monday `01` to Sunday
  /// `07`, is from Spettacolo83/homeassistant-diesel-heater and is not
  /// confirmed on hardware.
  ///
  /// [time] is used as it is, with no change of time zone.
  static HcaloryFrame clock(DateTime time, {int messageId = 0x00}) =>
      HcaloryFrame.command(HcaloryDataPoint.clock, [
        time.hour,
        time.minute,
        time.second,
        time.weekday,
        0x00,
      ], messageId: messageId);

  /// A button press, data point `04`: eight `00` bytes, then the code.
  ///
  /// Capture, snoop, 2026-12-08 and 12-09, for the frame and for every
  /// code except [HcaloryButton.on] and [HcaloryButton.fanOnly], which are
  /// known only from sources. Each [HcaloryButton] says which it is.
  static HcaloryFrame button(HcaloryButton button, {int messageId = 0x00}) =>
      HcaloryFrame.command(HcaloryDataPoint.button, [
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, //
        button.code,
      ], messageId: messageId);

  /// Set the target temperature, data point `06`: the value in whole
  /// degrees, then the unit it is in.
  ///
  /// Capture, snoop, 2026-12-08: 48 of these, in both units, each answered
  /// with a status frame showing the new target. The maker's app always
  /// sent the unit the heater was in, so pass the heater's own [unit].
  ///
  /// [celsius] is converted when [unit] is Fahrenheit, and rounded to a
  /// whole degree either way, since the heater takes whole degrees.
  ///
  /// Throws a [RangeError] when the result is outside what the heater was
  /// seen to take: 0 to 40 °C, or 32 to 104 °F.
  static HcaloryFrame targetTemperature(
    double celsius, {
    required HcaloryTemperatureUnit unit,
    int messageId = 0x00,
  }) {
    if (!celsius.isFinite) {
      throw RangeError.value(celsius, 'celsius', 'Must be a finite number');
    }
    final (value, min, max) = switch (unit) {
      HcaloryTemperatureUnit.celsius => (
        celsius.round(),
        minCelsius,
        maxCelsius,
      ),
      HcaloryTemperatureUnit.fahrenheit => (
        (celsius * 9 / 5 + 32).round(),
        minFahrenheit,
        maxFahrenheit,
      ),
    };
    RangeError.checkValueInInterval(value, min, max, 'celsius');
    return HcaloryFrame.command(HcaloryDataPoint.targetTemperature, [
      value,
      unit.code,
    ], messageId: messageId);
  }

  /// Set the heating level, data point `07`: one byte, 1 to 10.
  ///
  /// Capture, snoop, 2026-12-08: seven of these, all sent in gear mode;
  /// the level showed in a pushed status frame 0.3 to 0.5 s later. What it
  /// does in another mode has not been captured. JC-Conner/hcalory-ble
  /// uses the same data point to set a target, so it is not safe to send
  /// outside gear mode.
  ///
  /// Throws a [RangeError] when [level] is outside 1 to 10.
  static HcaloryFrame level(int level, {int messageId = 0x00}) {
    RangeError.checkValueInInterval(level, minLevel, maxLevel, 'level');
    return HcaloryFrame.command(HcaloryDataPoint.level, [
      level,
    ], messageId: messageId);
  }

  /// The frame for a [HeaterCommand].
  ///
  /// | Command | Frame | Checked how |
  /// | --- | --- | --- |
  /// | [StartHeating] | button `02` | capture, from off and from a fault |
  /// | [StopHeater] | button `01` | capture |
  /// | [StartVentilation] | button `08` | source only, not confirmed on hardware |
  /// | [SetHeatingMode] | button `06` or `07` | capture |
  /// | [SetHeatingLevel] | data point `07` | capture, in gear mode |
  /// | [SetTargetTemperature] | data point `06` | capture, in temperature mode |
  ///
  /// [unit] is the unit the heater is in, from its latest status frame; it
  /// matters only for [SetTargetTemperature].
  ///
  /// There is no frame for [SetFanLevel]: how the fan level is set over
  /// Bluetooth has not been captured and no source says. It is rejected
  /// with [CommandRejection.unsupported], as is a value outside the
  /// heater's range with [CommandRejection.outOfRange].
  static HcaloryFrame forCommand(
    HeaterCommand command, {
    required HcaloryTemperatureUnit unit,
    int messageId = 0x00,
  }) {
    try {
      return switch (command) {
        StartHeating() => button(HcaloryButton.on, messageId: messageId),
        StopHeater() => button(HcaloryButton.off, messageId: messageId),
        StartVentilation() => button(
          HcaloryButton.fanOnly,
          messageId: messageId,
        ),
        SetHeatingMode(:final mode) => button(switch (mode) {
          HeatingMode.temperature => HcaloryButton.temperatureMode,
          HeatingMode.level => HcaloryButton.gearMode,
        }, messageId: messageId),
        SetHeatingLevel(level: final value) => level(
          value,
          messageId: messageId,
        ),
        SetTargetTemperature(:final celsius) => targetTemperature(
          celsius,
          unit: unit,
          messageId: messageId,
        ),
        SetFanLevel() => throw CommandRejectedException(
          command,
          CommandRejection.unsupported,
          'How an Hcalory heater takes a fan level is not known.',
        ),
      };
    } on RangeError catch (e) {
      throw CommandRejectedException(
        command,
        CommandRejection.outOfRange,
        e.toString(),
      );
    }
  }
}
