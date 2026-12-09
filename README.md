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

No real protocol is implemented yet. There is no detection and no driver,
so the library cannot talk to an actual heater, and nothing uses the
byte-pipe interface so far. The research and the protocol notes are in
`docs/`.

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

Layout. `src/detect/`, `src/drivers/` and `test/vectors/` are planned and
do not exist yet:

```
lib/
  aio_cdh_dart.dart     public API
  src/model/             heater state, capabilities, errors
  src/command.dart       what an app can ask a heater to do
  src/session.dart       what an app holds for one heater
  src/transport.dart     the byte pipe an app implements
  src/detect/            advertisement, GATT and probe scoring
  src/drivers/           one folder per protocol family
  src/sim/               fake heaters
test/
  vectors/               captured frames, one file per family
docs/
  protocols/             what is known about each family, and how well
  research/              the survey this plan came from
```

## Using the simulated heater

`FakeHeater` is a `HeaterSession`, the same interface a real heater will
have, so screens built on it need no change when a driver arrives.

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

## Protocol families

From the survey in `docs/research/`. "Evidence" is how well each is known
today, which decides the order of work.

| Family | Seen in | Evidence |
| --- | --- | --- |
| Hcalory | Hcalory heaters | Open-source implementations; the project owner has one to test on |
| AA55 / AA66 (four frame variants) | AirHeaterBLE, `BYD-` modules, Vevor-style rebadges | Several open-source implementations |
| Sunster V2.1 (FEAA / CBFF) | Sunster | Open-source implementation; obfuscation keyed on the MAC address, an open problem on iOS |
| ABBA | AirHeaterPro, AirHeaterCC | Open-source documentation |
| HeatGenie | HeatGenie | Open-source implementation |
| Neo / Warm Drive | Sunster Neo | Thin |
| FDIK | FDIK modules | One author's notes |

Proposed order: Hcalory first, because there is a real heater to check it
against, then AA55/AA66, then the rest as hardware or captures turn up.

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
