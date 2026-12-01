# Install on a phone

Build on your computer. No build service, store listing or account setup is required for Android. iPhone needs an Apple ID in Xcode for signing.

**Install once:** Node 22.20.0 and Flutter 3.38 or later. For Android, Android Studio and its SDK. For iPhone, a Mac with Xcode. Run `flutter doctor` to check. See [toolchains](BUILDING.md#toolchains).

## 1. Prepare

From the repository root:

```sh
cd sentry/fieldwork-mobile-demo
nvm use
npm run setup:device
```

Confirm the suggested LAN address of your computer. The script installs the Node and Flutter dependencies and writes `.env`. It keeps the values that are already there.

Add the Sentry DSN and the Oodle RUM values to the same `.env` file. See [TELEMETRY.md](TELEMETRY.md#app-configuration). They are optional for running the sample.

## 2. Start the API

```sh
npm run api:device
```

Keep this terminal open. Put the phone on the same Wi-Fi. Open the printed `/health` URL on the phone. You should see `"status":"ok"`.

## 3. Build and install

### Android: scan a QR code

In another terminal:

```sh
npm run install:android
```

The command builds a release APK, then starts the QR install server. It stops if the build fails.

1. Scan the QR code in the terminal with the phone camera.
2. Tap **Download APK** and open the file.
3. Allow installs from that browser if Android asks, then tap **Install**.

Keep both devices on the same Wi-Fi. Press **Ctrl+C** after the install to stop sharing. To share the last APK again without a build, run `npm run serve:android`. Testers who get the QR code need no toolchain.

To install over USB instead: `adb install -r artifacts/fieldwork-one.apk`.

### iPhone

Connect the iPhone with a cable and trust the computer. Prepare the Xcode workspace once:

```sh
npm run prepare:ios
```

In Xcode, select the **Runner** target, then **Signing & Capabilities**. Enable automatic signing and select your team. You can also put the team ID in `IOS_APPLE_TEAM_ID` in `.env`. If your team cannot register the bundle ID `ai.oodle.demo.fieldworkOne`, set a new one in `IOS_BUNDLE_ID`.

```sh
npm run install:ios
```

The command builds a release app for the connected iPhone, then installs and opens it. If more than one iPhone is available, add `-- --device "NAME"`. Enable Developer Mode on the iPhone if iOS asks.

To install over Wi-Fi without a cable, pair the iPhone over USB once. In Xcode, open **Window → Devices and Simulators**, select the iPhone and enable **Connect via network**. Then unlock the iPhone and run `npm run install:ios`.

There is no QR installer for iPhone. An over-the-air iOS install needs an ad hoc or enterprise profile and an HTTPS server with a trusted certificate. A free Personal Team can install on its own devices, but the app expires after seven days.

## After the install

Keep the API running while you use the app. Rebuild after a change to `.env` or to the API address. For simulators, signing details and troubleshooting, see [BUILDING.md](BUILDING.md).
