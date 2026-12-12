// aio_cdh_dart - Dart library for diesel air heaters over Bluetooth.
// Copyright (C) 2026 the aio_cdh_dart authors.
// SPDX-License-Identifier: GPL-3.0-or-later WITH App-Store-Exception

import 'dart:async';
import 'dart:typed_data';

import '../../command.dart';
import '../../model/heater_capabilities.dart';
import '../../model/heater_state.dart';
import '../../session.dart';
import '../../transport.dart';
import 'hcalory_commands.dart';
import 'hcalory_frame.dart';
import 'hcalory_status.dart';

/// Why an [HcalorySession] lost its link.
enum HcaloryLinkLoss {
  /// The PIN frame could not be written.
  pinNotSent,

  /// The heater answered the PIN with something other than "accepted".
  ///
  /// Source only: Spettacolo83/homeassistant-diesel-heater reads the last
  /// byte of the reply as 1 for accepted. The captures show that byte as
  /// `01` for an accepted PIN; a refused PIN has not been tried.
  pinRefused,

  /// No status frame came within [HcalorySession.connectTimeout] of
  /// opening the session.
  noStatus,

  /// Status frames stopped for [HcalorySession.statusTimeout].
  statusStopped,

  /// The transport's notification stream closed or failed, which is how a
  /// [ByteTransport] reports a lost connection.
  transportClosed,
}

/// A session with one Hcalory heater, over a [ByteTransport] the app has
/// already connected.
///
/// For the heater's own Bluetooth module with service `0xBD39`, as
/// captured from one 24 V heater in December 2026. See
/// `docs/protocols/hcalory.md`; other Hcalory modules may differ.
///
/// From the moment it is created the session:
///
/// - sends the PIN, without which the heater drops the link after about
///   3.5 s (capture, direct, 2026-12-08);
/// - sends the clock message every [clockInterval], which holds the link:
///   with the PIN alone the heater dropped it after about 6 s (capture,
///   direct, 2026-12-08);
/// - reads the status frames the heater pushes into [state] and [states].
///
/// Every frame is written without response, as the maker's app wrote all
/// 19,130 of its frames (capture, snoop).
///
/// What it does with each command:
///
/// - [StopHeater] is always sent (button `01`, capture), in any phase and
///   even before the first status frame. A stop is never held back.
/// - [StartHeating] sends button `02` (capture, 2026-12-10 and 12-11: it
///   started the heater from off once and from a fault three times). It
///   changes nothing while the heater is already starting or running, and
///   is rejected while it is cooling down or running fan only. In a fault
///   it is always sent, at once: the heater ignores it for a while after
///   the fault begins, see [heaterCapabilities], and the session does not
///   wait that time out or send it again.
/// - [StartVentilation] sends button `08`, which is known from sources
///   only and **not confirmed on hardware**. It changes nothing while
///   already in fan only, and is rejected while heating or cooling down.
/// - [SetHeatingMode] (buttons `06` and `07`, capture) is sent only while
///   the heater is in temperature or gear mode, where the capture showed
///   it working. It changes nothing when the heater is already in that
///   mode.
/// - [SetTargetTemperature] (data point `06`, capture) is sent only in
///   temperature mode, in the unit the heater is in, converting to
///   Fahrenheit when needed.
/// - [SetHeatingLevel] (data point `07`, capture) is sent only in gear
///   mode.
/// - [SetFanLevel] is not supported: how the fan level is set over
///   Bluetooth is not known, so [capabilities] has no fan level range.
///
/// A setting is rejected with [CommandRejection.notAllowedNow] outside the
/// mode in which a capture showed the heater taking it, since what the
/// frame does elsewhere is not known.
///
/// [send] completes when the frame has been written. The heater's answer
/// shows in [states]: after 0.1 to 0.2 s for a target, which the heater
/// answers with a status frame, and after 0.3 to 2.5 s otherwise.
///
/// The session never reconnects. When [link] becomes [HeaterLink.lost],
/// [linkLoss] says why, the timers stop and [state] keeps the last reading.
/// It holds timers and a subscription from the moment it is created, so
/// call [close] when done with it. Closing does not disconnect: the
/// connection belongs to the app.
final class HcalorySession implements HeaterSession {
  /// Opens a session over [transport] and starts signing in.
  ///
  /// [pin] is the heater's four-digit PIN, [defaultPin] unless given.
  /// [now] gives the time the clock message carries, the device's local
  /// time by default. The timers are plain [Timer]s, so a test can run
  /// them with `package:fake_async`.
  ///
  /// Throws an [ArgumentError] when [pin] is not four digits or a duration
  /// is not positive.
  HcalorySession(
    ByteTransport transport, {
    String pin = defaultPin,
    this.description = const HeaterDescription(
      family: 'hcalory',
      displayName: 'Hcalory heater',
    ),
    this._now = DateTime.now,
    this.clockInterval = const Duration(seconds: 3),
    this.connectTimeout = const Duration(seconds: 10),
    this.statusTimeout = const Duration(seconds: 10),
  }) : _transport = transport {
    _checkPositive(clockInterval, 'clockInterval');
    _checkPositive(connectTimeout, 'connectTimeout');
    _checkPositive(statusTimeout, 'statusTimeout');
    final pinFrame = HcaloryCommands.pin(pin);

    _subscription = transport.notifications.listen(
      _onNotification,
      onError: (Object _) => _lose(HcaloryLinkLoss.transportClosed),
      onDone: () => _lose(HcaloryLinkLoss.transportClosed),
    );
    _write(pinFrame)
        .then((_) {}, onError: (Object _) => _lose(HcaloryLinkLoss.pinNotSent));
    _clockTimer = Timer.periodic(clockInterval, (_) => _sendClock());
    _watchdog = Timer(connectTimeout, () => _lose(HcaloryLinkLoss.noStatus));
  }

  /// The PIN to try before asking for one: `0000`.
  ///
  /// Capture, direct and snoop, 2026-12-08: the one heater captured takes
  /// it, and it is the only PIN that has been sent to a heater. That every
  /// heater of this family arrives with the same PIN has not been checked,
  /// and no source says so: Spettacolo83/homeassistant-diesel-heater builds
  /// its PIN frame with 1234 unless told otherwise. So it is a first try,
  /// not a promise: when it is not taken, ask the owner.
  static const String defaultPin = '0000';

  /// What this driver can ask an Hcalory heater to do.
  ///
  /// - Heating levels 1 to 10 (capture).
  /// - Targets from 0 to 40 °C, which the heater also takes as 32 to
  ///   104 °F (capture).
  /// - Fan only, by a button known from sources only and not confirmed on
  ///   hardware.
  /// - No fan level range: the heater reports its fan level in fan only,
  ///   but how to set it over Bluetooth is not known.
  /// - A restart hold-off of 135 seconds, see below.
  ///
  /// **The restart hold-off.** After a fault begins the heater ignores the
  /// on button for a while. What that rests on is five presses of button
  /// `02` on one heater, in three faults, on 2026-12-11 (capture), each
  /// timed from the first status frame with state `ff`:
  ///
  /// - sent 23.6 s, 30.4 s and 69.8 s after it, the button was ignored: no
  ///   reply, and the state stayed `ff`;
  /// - sent 135.0 s and 150.7 s after it, the button was taken: the state
  ///   went from `ff` to `80` or `81` within 1.2 to 2.5 s.
  ///
  /// So the real wait ends somewhere between 70 and 135 s after the fault
  /// begins, and 135 s is not the wait itself but the earliest a start is
  /// known to have been accepted. It follows the time since the fault
  /// began, not the body temperature: a press at 69.8 s was ignored and one
  /// at 135.0 s taken with the body at 28 °C both times. Both fault codes
  /// seen are covered, 8 by the first two refusals and the later
  /// acceptance, 10 by the others.
  ///
  /// The status frames carry no marker for it: across the 20,807 fault
  /// frames captured, nothing but the code, the readings and the checksum
  /// changes, so a frame does not say whether a start would be taken. A
  /// session that connects to a heater already in a fault cannot know when
  /// the fault began, and so cannot know how much of the wait is left.
  ///
  /// The driver does not act on it. [send] writes a start as soon as it is
  /// asked to, in a fault as anywhere else, and never holds one back or
  /// sends one again. The value is for an app to show.
  static const HeaterCapabilities heaterCapabilities = HeaterCapabilities(
    levelRange: LevelRange(HcaloryCommands.minLevel, HcaloryCommands.maxLevel),
    targetTemperatureRange: TemperatureRange(0, 40),
    ventilation: true,
    restartHoldOff: Duration(seconds: 135),
  );

  @override
  final HeaterDescription description;

  /// How often the clock message is sent.
  ///
  /// Capture: the maker's app sends it every 3 s and held one connection
  /// for 15 h 51 min; every 5 s also held a link for the two minutes
  /// tried. The default is the maker's 3 s.
  final Duration clockInterval;

  /// How long to wait for the first status frame before giving the link up
  /// as [HcaloryLinkLoss.noStatus].
  ///
  /// Capture: the PIN reply came 125 to 150 ms after the PIN and the first
  /// status frame 0.3 to 0.5 s after that.
  final Duration connectTimeout;

  /// How long status frames may stay away before the link is given up as
  /// [HcaloryLinkLoss.statusStopped].
  ///
  /// Capture: the heater pushes one every 1 to 2 s, and in temperature
  /// mode one was sometimes missed, leaving a gap of 4 s.
  final Duration statusTimeout;

  final ByteTransport _transport;
  final DateTime Function() _now;
  final StreamController<HeaterState> _states =
      StreamController<HeaterState>.broadcast();
  final StreamController<HeaterLink> _links =
      StreamController<HeaterLink>.broadcast();
  final StreamController<HcaloryStatus> _statuses =
      StreamController<HcaloryStatus>.broadcast();
  StreamSubscription<Uint8List>? _subscription;
  Timer? _clockTimer;
  Timer? _watchdog;
  HeaterState _state = const HeaterState(phase: RunPhase.unknown);
  HcaloryStatus? _status;
  HeaterLink _link = HeaterLink.connecting;
  HcaloryLinkLoss? _linkLoss;
  bool _pinAccepted = false;
  int _rejectedFrames = 0;
  Future<void>? _closing;

  @override
  HeaterCapabilities get capabilities => heaterCapabilities;

  @override
  HeaterLink get link => _link;

  @override
  Stream<HeaterLink> get linkChanges => _links.stream;

  /// Why the link was lost, or null while [link] is not [HeaterLink.lost].
  HcaloryLinkLoss? get linkLoss => _linkLoss;

  /// Whether the heater has answered the PIN with "accepted": a reply whose
  /// last content byte is `01`.
  ///
  /// Capture, direct and snoop, 2026-12-08: that reply came 125 to 150 ms
  /// after the PIN `0000`, each time it was sent.
  ///
  /// It tells a link that was lost over the PIN from one that was lost for
  /// another reason, as far as that can be told:
  ///
  /// - true, and the link is lost: the PIN was not the reason.
  /// - [linkLoss] is [HcaloryLinkLoss.pinRefused]: the heater answered the
  ///   PIN with something else. Source only, see there.
  /// - false, and the link was lost as [HcaloryLinkLoss.transportClosed] or
  ///   [HcaloryLinkLoss.noStatus] before the first status frame: not known.
  ///   A heater that ignores a wrong PIN may drop the link as the capture
  ///   showed it drop one with no PIN at all, after about 3.5 s, and a
  ///   heater that went out of range while signing in looks the same from
  ///   here. What a heater does with a wrong PIN has not been captured.
  ///
  /// It stays false on a link that came up without the reply being seen.
  bool get pinAccepted => _pinAccepted;

  /// The latest known state.
  ///
  /// Until the first status frame arrives it is a state with
  /// [RunPhase.unknown] and nothing else; [link] is then
  /// [HeaterLink.connecting].
  @override
  HeaterState get state => _state;

  @override
  Stream<HeaterState> get states => _states.stream;

  /// The latest status frame, with what [HeaterState] has no field for:
  /// auto start-stop, the unit the heater shows, plateau mode, the altitude
  /// offset and which of fan, glow plug and fuel pump are running. Null
  /// until the first one arrives.
  HcaloryStatus? get status => _status;

  /// Every new [status], as it changes.
  ///
  /// A broadcast stream that does not replay and never emits two equal
  /// statuses in a row. It closes when the session is closed.
  Stream<HcaloryStatus> get statuses => _statuses.stream;

  /// How many frames from the heater failed the length or checksum rules
  /// and were dropped.
  int get rejectedFrames => _rejectedFrames;

  @override
  Future<void> send(HeaterCommand command) async {
    if (_closing != null) throw StateError('This HcalorySession is closed.');
    capabilities.validate(command);
    if (_link == HeaterLink.lost) {
      throw const HeaterLinkException(
        HeaterLink.lost,
        'The link to the heater is lost.',
      );
    }
    if (command is StopHeater) {
      await _write(HcaloryCommands.button(HcaloryButton.off));
      return;
    }
    final status = _status;
    if (status == null) {
      throw const HeaterLinkException(
        HeaterLink.connecting,
        'The heater has not reported its state yet.',
      );
    }
    if (!_wanted(command, status)) return;
    await _write(
      HcaloryCommands.forCommand(command, unit: status.temperatureUnit),
    );
  }

  @override
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _stop();
    await Future.wait<void>([
      _states.close(),
      _links.close(),
      _statuses.close(),
    ]);
  }

  /// Whether [command] should be written, given the heater's latest
  /// [status]. False when the heater is already where the command would
  /// put it. Throws a [CommandRejectedException] when the command is not
  /// one to send in the heater's current phase or mode.
  bool _wanted(HeaterCommand command, HcaloryStatus status) {
    final phase = status.phase;
    final mode = status.mode;
    CommandRejectedException notNow(String message) => CommandRejectedException(
      command,
      CommandRejection.notAllowedNow,
      message,
    );

    switch (command) {
      case StartHeating():
        switch (phase) {
          case RunPhase.selfTest || RunPhase.igniting || RunPhase.running:
            return false;
          case RunPhase.coolingDown || RunPhase.ventilating:
            throw notNow('Cannot start heating while ${phase.name}.');
          case RunPhase.off ||
              RunPhase.standby ||
              RunPhase.priming ||
              RunPhase.fault ||
              RunPhase.unknown:
            return true;
        }
      case StartVentilation():
        switch (phase) {
          case RunPhase.ventilating:
            return false;
          case RunPhase.selfTest ||
              RunPhase.igniting ||
              RunPhase.running ||
              RunPhase.coolingDown:
            throw notNow('Cannot start the fan while ${phase.name}.');
          case RunPhase.off ||
              RunPhase.standby ||
              RunPhase.priming ||
              RunPhase.fault ||
              RunPhase.unknown:
            return true;
        }
      case SetHeatingMode(mode: final wanted):
        final current = switch (mode) {
          HcaloryMode.temperature => HeatingMode.temperature,
          HcaloryMode.gear => HeatingMode.level,
          _ => null,
        };
        if (current == null) {
          throw notNow(
            'The mode buttons were only seen to work while the heater is in '
            'temperature or gear mode; it is in ${mode.name}.',
          );
        }
        return current != wanted;
      case SetHeatingLevel():
        if (mode != HcaloryMode.gear) {
          throw notNow(
            'A level was only seen to be taken in gear mode; the heater is '
            'in ${mode.name}.',
          );
        }
        return true;
      case SetTargetTemperature():
        if (mode != HcaloryMode.temperature) {
          throw notNow(
            'A target was only seen to be taken in temperature mode; the '
            'heater is in ${mode.name}.',
          );
        }
        return true;
      case StopHeater() || SetFanLevel():
        return true;
    }
  }

  void _onNotification(Uint8List bytes) {
    for (final decoded in HcaloryCodec.split(bytes)) {
      if (_closing != null || _link == HeaterLink.lost) return;
      switch (decoded) {
        case HcaloryRejected():
          _rejectedFrames++;
        case HcaloryAccepted(:final frame):
          _onFrame(frame);
      }
    }
  }

  void _onFrame(HcaloryFrame frame) {
    if (frame.kind == HcaloryFrameKind.command) return;
    if (frame.dataPoint == HcaloryDataPoint.pin) {
      // The reply repeats the five content bytes sent and adds one: 01 when
      // the PIN was accepted.
      final content = frame.content;
      if (content.length == 6 && content[5] == 0x01) {
        _pinAccepted = true;
      } else {
        _lose(HcaloryLinkLoss.pinRefused);
      }
      return;
    }
    final status = HcaloryStatus.tryParse(frame);
    if (status != null) _onStatus(status);
  }

  void _onStatus(HcaloryStatus status) {
    _watchdog?.cancel();
    _watchdog = Timer(
      statusTimeout,
      () => _lose(HcaloryLinkLoss.statusStopped),
    );
    if (status != _status) {
      _status = status;
      _statuses.add(status);
    }
    final next = status.toHeaterState();
    if (next != _state) {
      _state = next;
      _states.add(next);
    }
    if (_link == HeaterLink.connecting) {
      _link = HeaterLink.connected;
      _links.add(_link);
    }
  }

  void _sendClock() {
    // A failed clock write is not taken as a lost link by itself. If the
    // connection is gone the transport's stream ends or the status frames
    // stop, and either of those is.
    _write(HcaloryCommands.clock(_now())).then((_) {}, onError: (Object _) {});
  }

  Future<void> _write(HcaloryFrame frame) =>
      Future.sync(() => _transport.write(frame.encode(), withResponse: false));

  void _lose(HcaloryLinkLoss reason) {
    if (_closing != null || _link == HeaterLink.lost) return;
    _stop();
    _linkLoss = reason;
    _link = HeaterLink.lost;
    _links.add(_link);
  }

  /// Stops the timers and stops listening to the transport.
  void _stop() {
    _clockTimer?.cancel();
    _clockTimer = null;
    _watchdog?.cancel();
    _watchdog = null;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  static void _checkPositive(Duration value, String name) {
    if (value <= Duration.zero) {
      throw ArgumentError.value(value, name, 'Must be > 0');
    }
  }
}
