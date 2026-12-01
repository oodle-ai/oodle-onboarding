# Local build reference

Use [INSTALL.md](INSTALL.md) for the short phone install. This page has the toolchains, the simulator commands, signing and troubleshooting. All builds are local Flutter, Gradle and Xcode builds.

## Toolchains

| Platform | Install once                                                       | Check                                     |
| -------- | ------------------------------------------------------------------ | ----------------------------------------- |
| All      | Node 22.20.0 and npm; Flutter 3.38 or later (stable)               | `node --version`, `flutter --version`     |
| Android  | Android Studio, an Android SDK, command-line tools, an emulator    | `flutter doctor` shows Android toolchain  |
| iOS      | Full Xcode with an iOS simulator runtime                           | `flutter doctor` shows Xcode              |

Accept the Android SDK licenses with `flutter doctor --android-licenses`. Flutter uses the JDK of Android Studio. To use another JDK, run `flutter config --jdk-dir=PATH`, or put `JAVA_HOME` in the ignored `.env.local` file. The helpers load `.env.local` after `.env`.

The app needs Android 7.0 (API 24) or later and iOS 15.0 or later (the Oodle SDK minimums). The iOS project uses Swift Package Manager for its plugins. A build needs several GB of free disk space for Xcode or Gradle caches.

## How settings reach the app

The app reads its settings at build time with `--dart-define-from-file`. Each helper writes `build/app-config.json` with the `APP_*` values of `.env`, then passes that file to Flutter. Other values stay out of the build. To run Flutter yourself (for example from an IDE):

```sh
npm run config:app   # or: node scripts/device.mjs config
cd app && flutter run --dart-define-from-file=../build/app-config.json
```

## API addresses

| Target                           | API address                         | Set by                         |
| -------------------------------- | ----------------------------------- | ------------------------------ |
| iOS simulator                    | `http://localhost:4310`             | `npm run run:ios-sim`          |
| Android emulator                 | `http://10.0.2.2:4310`              | `npm run run:android-emu`      |
| Physical phone on the same Wi-Fi | `http://YOUR_COMPUTER_LAN_IP:4310`  | `APP_API_URL` (`setup:device`) |
| Shared hosted demo               | Your HTTPS API URL                  | `APP_API_URL`                  |

The simulator commands ignore `APP_API_URL`, so one `.env` works for simulators and phones. `npm run api` binds to `127.0.0.1`, which simulators and emulators can reach. `npm run api:device` binds to all interfaces for phones. For the Compose stack, set `API_BIND_HOST=0.0.0.0` and run `make up` instead. Do not run two APIs on port 4310.

Dart's HTTP client does not use App Transport Security or the Android cleartext policy, so a LAN `http://` address works on both platforms. Use HTTPS for any API outside a trusted LAN. On iOS, the app asks for local network access the first time it calls a LAN address. Allow it.

## Simulators and emulators

Start the API (`npm run api`), then:

```sh
npm run run:ios-sim        # boots an iPhone simulator if none is running
npm run run:android-emu    # starts the first Android emulator if none is running
npm run run:android-emu -- --release   # a release build on the emulator
```

Add `-- --autopilot` to walk through the demo journey at start (`lib/autopilot.dart`): the tabs, an inspection, clock-in, a delivery with the sample photo, a message, the request scenarios and both error scenarios. Each step prints `AUTOPILOT ...` to the log, and the run ends with `AUTOPILOT done`. Start the API with a new data file first, because the autopilot completes FW-1042 as Ava.

To check the uploads without real accounts, point the `APP_SENTRY_DSN`, `APP_OODLE_RUM_ENDPOINT`, `SENTRY_DSN` and `OODLE_OTLP_ENDPOINT` values at a local HTTP server that records requests (for example `http://key@localhost:4399/1` for a DSN). On the Android emulator, run `adb reverse tcp:4399 tcp:4399` so that `localhost` reaches the computer.

These commands run `flutter run`, so hot reload (`r`) and the app log work. A debug build has no ANR watchdog in the Oodle SDK. Use a release build on an emulator or phone to test ANRs and the performance numbers. iOS simulators run debug builds only. The simulator has no camera: use the sample evidence photo or the photo library.

## Android APK and the QR server

`npm run build:android` checks the API, writes the app config and runs `flutter build apk --release`. It copies the APK to `artifacts/fieldwork-one.apk`. The local debug key signs the APK, so it installs directly. Use your own signing config for any other distribution. Do not commit keystores.

`npm run install:android` builds the APK and then starts the QR server. `npm run serve:android` shares the last APK without a build.

The server uses port 4311. It selects a LAN IPv4 address, with a preference for the API host in `.env`. If it selects the wrong interface, use `npm run serve:android -- --host YOUR_LAN_IP --port 4311`. Allow incoming connections if the firewall asks. Guest networks can block device-to-device traffic.

The server exposes only the install page, the QR image and the APK. It makes the QR code locally, uploads nothing and does not serve the project directory, because that directory holds `.env`.

## iPhone signing

`npm run prepare:ios` writes the app config and the Flutter Xcode settings, then opens `app/ios/Runner.xcworkspace`. Sign in to your Apple account in Xcode, select the **Runner** target, enable automatic signing and choose your team.

`npm run install:ios` selects the connected iPhone first, then builds the Release configuration for it with `xcodebuild -allowProvisioningUpdates -allowProvisioningDeviceRegistration`. Automatic signing registers the phone with the team. The command installs and opens the app with `devicectl`. It copies the app to `artifacts/fieldwork-one.app`.

`npm run build:ios` builds for a generic iPhone without an install. Install the result on a phone in the provisioning profile with `xcrun devicectl device install app --device NAME artifacts/fieldwork-one.app`.

`IOS_APPLE_TEAM_ID` and `IOS_BUNDLE_ID` in `.env` go to `app/ios/Flutter/Signing.xcconfig`, which Git ignores. A team that you select in Xcode is kept in the project. A free Personal Team can sign for its own devices; the app expires after seven days.

## Sentry debug symbols (optional)

The demo builds are not obfuscated, so Sentry shows Dart stack traces without symbol upload. For native crash symbols on iOS, upload the dSYMs with the Sentry CLI or the `sentry_dart_plugin`. Keep the Sentry auth token out of `.env` values that start with `APP_`.

## Troubleshooting

| Symptom                                    | Check                                                                         |
| ------------------------------------------ | ----------------------------------------------------------------------------- |
| API health check fails                     | Start the API, confirm the LAN address, open `/health` from the phone         |
| The app shows "Connecting to your workspace" | The API address is wrong or the API is stopped. Pull down to retry          |
| "values missing" in Demo & observability   | Set the `APP_*` values in `.env`, then rebuild                                |
| No iPhone found                            | Connect, unlock and trust the iPhone; run `xcrun devicectl list devices`      |
| No signing team                            | Run `npm run prepare:ios` and select your team, or set `IOS_APPLE_TEAM_ID`    |
| "No space left on device" during a build   | Free disk space. Xcode DerivedData and Gradle caches can be removed           |
| The QR page does not open on the phone     | Same Wi-Fi on both devices; not a guest network; allow the firewall prompt    |
| No backend spans                           | Set `SENTRY_DSN` or `OODLE_*` for the API; the API log shows `traces: ...`    |
