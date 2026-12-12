# aio_cdh_dart

A Dart library for talking to diesel air heaters over Bluetooth Low Energy:
one package that covers the protocol families the Chinese heater makers
use, behind a single model of what a heater is and can do.

It is the shared core of two apps in the Le'Casa family:

- **Le'Fuego**, a phone app for diesel heaters only, where the heater
  details get worked out;
- **Le'Casa**, the Bluetooth-first home dashboard, which will take the
  library for its heater card.

## Status

The shared core is in place and tested: the heater model, the commands,
the session an app holds for one heater, the byte-pipe interface an app
implements, and a simulated heater (`FakeHeater`) that needs no Bluetooth.

One protocol family has a driver: **Hcalory**, for the maker's own
Bluetooth module (service `0xBD39`). It is written from captures of one
24 V heater and tested against the real frames in `test/vectors/`.
Le'Fuego has run it against that heater since 2026-12-09.
`docs/protocols/hcalory.md` says what each part rests on; the short
version:

- Reading the heater's state, switching it on and off, changing mode, and
  setting a level or a target are built from captured frames. Switching
  on was captured on 2026-12-10, from off, and on 2026-12-11, from a
  fault.
- Starting fan only uses a button that is known from two open-source
  projects and has **not been confirmed on hardware**.
- The fan level is reported but cannot be set: how to set it is not known.
- Four faults have been seen on a heater, all on 2026-12-11, with two
  codes, and are read as they were captured. What each code means is
  taken from the maker's manual for another model. Code 8 is checked: the
  heater's controller showed E08, a flame-out. Code 10 came twice after a
  start that never lit, which is what the manual gives for E10; the
  controller's display was not checked for it.
- After a fault begins the heater ignores a start for a while: between 70
  and 135 seconds, as far as the captures show. The driver gives 135
  seconds as `capabilities.restartHoldOff` for an app to show, and does
  not hold a start back itself.

Detection covers the first of its three stages, the advertisement, for
that one family. The other families have notes in `docs/` and no code.

The name is short for "all-in-one Chinese diesel heater, Dart".

## Licence

GPL-3.0-or-later with the App Store exception in `LICENSE-EXCEPTION`, the
same terms as Le'Casa. Contributions are accepted under the same terms,
see `CONTRIBUTING.md`.

## What it will be

Pure Dart, with no Bluetooth plugin of its own. An app hands the library a
byte pipe (write bytes, receive notifications) from whichever BLE plugin
it uses, and the library does the rest:

- **Detection:** score an advertisement, then the GATT layout, then a
  read-only probe, to tell which family a heater speaks.
- **Drivers:** one per protocol family, each turning frames into the
  shared model and commands into frames.
- **Model:** run phase, mode, level or setpoint, cabin and heater-body
  temperature, supply voltage and one error object, plus a capability
  list so an app shows only what that heater supports.
- **Fake heaters:** a simulated heater per family, for tests and for the
  demo heater an app store reviewer needs.

Layout. `src/detect/` scores advertisements for Hcalory only so far, and
`src/drivers/` has the one family, `hcalory/`:

```
lib/
  aio_cdh_dart.dart     public API
  src/model/             heater state, capabilities, errors
  src/command.dart       what an app can ask a heater to do
  src/session.dart       what an app holds for one heater
  src/transport.dart     the byte pipe an app implements
  src/detect/            advertisement scoring; GATT and probe to come
  src/drivers/           one folder per protocol family
    hcalory/             frames, status, commands and the session
  src/sim/               fake heaters
test/
  vectors/               captured frames, one file per family
docs/
  protocols/             what is known about each family, and how well
  research/              the survey this plan came from
```

## Using the simulated heater

`FakeHeater` is a `HeaterSession`, the same interface a real heater has,
so screens built on it need no change when they are given a driver's
session.

```dart
import 'package:aio_cdh_dart/aio_cdh_dart.dart';

Future<void> main() async {
  final heater = FakeHeater();

  // Show only what this heater supports.
  final target = heater.capabilities.targetTemperatureRange;
  print('Target from ${target?.min} to ${target?.max} °C');

  // `state` is the current reading; `states` emits each change after it.
  print(heater.state.phase); // RunPhase.off
  final changes = heater.states.listen((state) {
    print('${state.phase.name}: cabin ${state.cabinTemperature} °C');
  });

  await heater.send(const SetTargetTemperature(22));
  await heater.send(const StartHeating()); // selfTest, igniting, running

  try {
    await heater.send(const StartVentilation());
  } on CommandRejectedException catch (e) {
    print(e.reason); // CommandRejection.notAllowedNow: it is heating
  }

  await Future<void>.delayed(const Duration(seconds: 10));
  await heater.send(const StopHeater()); // coolingDown, then off

  await changes.cancel();
  await heater.close(); // stops its timers
}
```

A phase lasts a few seconds by default. Pass
`timings: FakeHeaterTimings.realistic` for about one, two and three
minutes, or your own `FakeHeaterTimings`. `injectFault` puts the heater in
the fault phase with an error of your choosing; starting it again clears
the fault.

## Using the Hcalory driver

The app scans and connects with its own Bluetooth plugin, then hands the
library a `ByteTransport` for the connected heater. `HcalorySession` is a
`HeaterSession` like `FakeHeater`.

```dart
import 'package:aio_cdh_dart/aio_cdh_dart.dart';

/// Called by the app for each advertisement its scan finds.
bool looksLikeHcalory(List<String> serviceUuids, String? localName) =>
    scoreHcaloryAdvertisement(
      serviceUuids: serviceUuids,
      localName: localName,
    ) >
    0;

/// Called once the app has connected and wrapped the characteristics
/// `HcaloryGatt.notify` and `HcaloryGatt.write` of the service
/// `HcaloryGatt.service` in its own `ByteTransport`.
Future<void> useHeater(ByteTransport transport) async {
  // Signs in with the PIN and starts holding the link.
  final heater = HcalorySession(transport, pin: HcalorySession.defaultPin);

  heater.linkChanges.listen((link) {
    if (link == HeaterLink.lost) {
      print('Heater unreachable: ${heater.linkLoss}');
    }
  });
  heater.states.listen((state) {
    print('${state.phase.name}: cabin ${state.cabinTemperature} °C');
  });

  // The first change is either connected, with a first reading, or lost.
  // Only a stop can be sent before it.
  if (await heater.linkChanges.first != HeaterLink.connected) {
    await heater.close();
    return;
  }

  try {
    await heater.send(const SetTargetTemperature(22));
  } on CommandRejectedException catch (e) {
    print(e.message); // for example: it is in level mode, not temperature
  }

  await heater.send(const StopHeater()); // never held back
  await heater.close(); // stops its timers; disconnecting is the app's job
}
```

The session does not reconnect. When `link` is `HeaterLink.lost` it keeps
the last reading; open a new session over a new connection.

`heater.status` holds what the shared model has no field for: auto
start-stop, the unit the heater shows, plateau mode and the altitude
offset.

## Protocol families

From the survey in `docs/research/`. "Evidence" is how well each is known
today, which decides the order of work.

| Family | Seen in | Evidence |
| --- | --- | --- |
| Hcalory | Hcalory heaters | Captures of the project owner's heater, plus open-source implementations; driver in place |
| AA55 / AA66 (four frame variants) | AirHeaterBLE, `BYD-` modules, Vevor-style rebadges | Several open-source implementations |
| Sunster V2.1 (FEAA / CBFF) | Sunster | Open-source implementation; obfuscation keyed on the MAC address, an open problem on iOS |
| ABBA | AirHeaterPro, AirHeaterCC | Open-source documentation |
| HeatGenie | HeatGenie | Open-source implementation |
| Neo / Warm Drive | Sunster Neo | Thin |
| FDIK | FDIK modules | One author's notes |

Order of work: Hcalory came first, because there is a real heater to check
it against; then AA55/AA66, then the rest as hardware or captures turn up.

## Earlier attempt in Le'Casa

Le'Casa's repository has a first try at two of these families
(`lib/drivers/hcalory_protocol.dart`, `heater_protocol.dart`,
`heater_driver.dart` and `docs/heater.md`). Treat it as a first attempt
and a source of leads, not as finished or proven work: everything it
claims gets re-checked here against a heater or a captured frame before it
counts.

## Rules for this library

- A fact about a protocol is recorded with where it came from: a source
  file, a captured frame, or a named test on real hardware with its date.
- Every parser has a test with a real captured frame.
- Error codes are looked up per family. The same number means different
  faults in different families (see `docs/protocols/`).
- Temperatures are Celsius inside the library; conversion happens at the
  protocol edge and in the app.
- Third-party code and formats are listed with their licences before they
  are used.

## Building

Needs the Dart SDK. `dart pub get`, `dart analyze`, `dart test`.
