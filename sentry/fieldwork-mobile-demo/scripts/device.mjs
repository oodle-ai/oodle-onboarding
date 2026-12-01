// Local build and run helpers for the Flutter app. See docs/INSTALL.md.
//
// The app reads its settings from --dart-define-from-file. This script
// writes build/app-config.json with the APP_* values of .env only, so a
// server key in .env never enters the app.
import { spawn, spawnSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import {
  access,
  copyFile,
  mkdir,
  readFile,
  rename,
  rm,
  writeFile,
} from "node:fs/promises";
import { networkInterfaces } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline/promises";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import { parse as parseEnv } from "dotenv";

const root = fileURLToPath(new URL("../", import.meta.url));
const appDir = join(root, "app");
const envPath = join(root, ".env");
const configPath = join(root, "build", "app-config.json");
const commands = {
  setup: "Install dependencies and write the LAN API address to .env",
  api: "Start the API on the LAN for physical phones",
  config: "Write build/app-config.json for a manual flutter run",
  "run-ios-sim": "Run the app on an iOS simulator",
  "run-android-emu": "Run the app on an Android emulator",
  android: "Build the release APK for phones",
  ios: "Build the release app for iPhone (no install)",
  "install-ios": "Build, install and open the app on a connected iPhone",
  "prepare-ios": "Open the Xcode workspace to select a signing team",
};
let values = {};

function runTool(executable, args, { cwd = root, quiet = false, env } = {}) {
  const result = spawnSync(executable, args, {
    cwd,
    env: { ...process.env, ...values, ...env },
    stdio: quiet ? "ignore" : "inherit",
  });
  if (!quiet && result.error) throw result.error;
  if (!quiet && result.status !== 0)
    throw new Error(`The command failed (${result.status ?? result.signal}).`);
  return result.status;
}

function output(executable, args) {
  const result = spawnSync(executable, args, {
    encoding: "utf8",
    env: { ...process.env, ...values },
  });
  return result.status === 0 ? result.stdout : "";
}

const flutter = (args, options) =>
  runTool("flutter", args, { cwd: appDir, ...options });

async function loadEnv({ required = true } = {}) {
  let text = "";
  try {
    text = await readFile(envPath, "utf8");
  } catch (error) {
    if (error.code !== "ENOENT") throw error;
    if (required)
      throw new Error("No .env file. Run cp .env.example .env or npm run setup:device.");
  }
  values = parseEnv(text);
  // Machine-specific values, such as JAVA_HOME, go in .env.local.
  const local = await readFile(join(root, ".env.local"), "utf8").catch(
    (error) => {
      if (error.code === "ENOENT") return "";
      throw error;
    },
  );
  Object.assign(values, parseEnv(local));
}

function lanAddress() {
  return Object.values(networkInterfaces())
    .flat()
    .find(
      (item) =>
        item &&
        item.family === "IPv4" &&
        !item.internal &&
        /^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/.test(item.address),
    )?.address;
}

/** An API address that a phone can reach: no loopback, no credentials. */
function phoneApiUrl(value) {
  let url;
  try {
    url = new URL(value);
  } catch {
    throw new Error("Set APP_API_URL in .env. Run npm run setup:device.");
  }
  if (
    !["http:", "https:"].includes(url.protocol) ||
    url.username ||
    url.password ||
    url.search ||
    url.hash ||
    /^(127\.|localhost$)|\.localhost$/.test(url.hostname) ||
    ["0.0.0.0", "[::1]", "[::]"].includes(url.hostname)
  )
    throw new Error(
      "Use an HTTP or HTTPS API address that the phone can reach. Do not use localhost or URL credentials.",
    );
  return url.href.replace(/\/$/, "");
}

const apiPort = () => values.PORT || "4310";

async function checkApi(url, { fatal }) {
  const healthy = await fetch(`${url}/health`, {
    signal: AbortSignal.timeout(5000),
  })
    .then(async (r) => r.ok && (await r.json()).demo === true)
    .catch(() => false);
  if (healthy) return;
  const message = `The demo API at ${url} did not answer /health.`;
  if (fatal)
    throw new Error(`${message} Start npm run api:device first.`);
  console.warn(`${message} Start it with npm run api (or make up).`);
}

/** Writes the APP_* values, with [overrides], to build/app-config.json. */
async function writeAppConfig(overrides = {}) {
  const config = {};
  for (const [key, value] of Object.entries({ ...values, ...overrides }))
    if (key.startsWith("APP_") && value !== "") config[key] = value;
  await mkdir(join(root, "build"), { recursive: true });
  await writeFile(configPath, `${JSON.stringify(config, null, 2)}\n`, {
    mode: 0o600,
  });
  const provider = config.APP_TELEMETRY_PROVIDER || "both";
  const missing = [];
  if (["sentry", "both"].includes(provider) && !config.APP_SENTRY_DSN)
    missing.push("APP_SENTRY_DSN");
  if (
    ["oodle", "both"].includes(provider) &&
    !(
      config.APP_OODLE_INSTANCE_ID &&
      config.APP_OODLE_RUM_API_KEY &&
      config.APP_OODLE_RUM_ENDPOINT
    )
  )
    missing.push("APP_OODLE_*");
  console.log(
    `App config: ${configPath} (provider ${provider}, API ${config.APP_API_URL})`,
  );
  if (missing.length)
    console.warn(
      `Telemetry values missing: ${missing.join(", ")}. The app runs, but that SDK stays off.`,
    );
  return configPath;
}

const defineArg = () => `--dart-define-from-file=${configPath}`;

async function setup() {
  runTool("npm", ["ci"]);
  flutter(["pub", "get"]);
  let text;
  try {
    text = await readFile(envPath, "utf8");
  } catch (error) {
    if (error.code !== "ENOENT") throw error;
    text = await readFile(join(root, ".env.example"), "utf8");
  }
  const current = parseEnv(text);
  const address = lanAddress();
  const suggested =
    current.APP_API_URL && !/localhost|127\.0\.0\.1/.test(current.APP_API_URL)
      ? current.APP_API_URL
      : address
        ? `http://${address}:${current.PORT || "4310"}`
        : "";
  const prompt = createInterface({
    input: process.stdin,
    output: process.stdout,
  });
  let api;
  try {
    api = phoneApiUrl(
      (await prompt.question(`API URL for phones [${suggested}]: `)).trim() ||
        suggested,
    );
  } finally {
    prompt.close();
  }
  const changes = {
    APP_API_URL: api,
    HOST: "0.0.0.0",
    PORT: new URL(api).port || current.PORT || "4310",
    SESSION_SECRET: current.SESSION_SECRET || randomBytes(32).toString("hex"),
  };
  for (const [key, value] of Object.entries(changes)) {
    const line = `${key}=${JSON.stringify(value)}`;
    const pattern = new RegExp(
      `^[ \\t]*(?:export[ \\t]+)?${key}[ \\t]*=.*$`,
      "gm",
    );
    text = pattern.test(text)
      ? text.replace(pattern, () => line)
      : `${text.trimEnd()}\n${line}\n`;
  }
  await writeFile(`${envPath}.tmp`, text, { mode: 0o600 });
  await rename(`${envPath}.tmp`, envPath);
  console.log(
    "Setup complete. Run npm run api:device and keep it open. Then run a build command in another terminal.",
  );
}

/** Streams `flutter run`, so the developer keeps hot reload and the log. */
function flutterRun(device, extra) {
  return new Promise((resolve, reject) => {
    const child = spawn(
      "flutter",
      ["run", "-d", device, defineArg(), ...extra],
      { cwd: appDir, stdio: "inherit", env: { ...process.env, ...values } },
    );
    child.on("error", reject);
    child.on("exit", (code) =>
      code === 0
        ? resolve()
        : reject(new Error(`flutter run stopped (${code}).`)),
    );
  });
}

function flutterDevices() {
  try {
    return JSON.parse(output("flutter", ["devices", "--machine"]) || "[]");
  } catch {
    return [];
  }
}

async function waitForDevice(test, label) {
  for (let i = 0; i < 60; i++) {
    const device = flutterDevices().find(test);
    if (device) return device;
    await new Promise((r) => setTimeout(r, 3000));
  }
  throw new Error(`No ${label} started. Start one from Android Studio or Xcode.`);
}

async function iosSimulator() {
  if (process.platform !== "darwin")
    throw new Error("The iOS simulator requires macOS and Xcode.");
  const booted = flutterDevices().find(
    (d) => d.targetPlatform === "ios" && d.emulator,
  );
  if (booted) return booted.id;
  const list = JSON.parse(
    output("xcrun", ["simctl", "list", "devices", "available", "-j"]) ||
      '{"devices":{}}',
  );
  const phone = Object.entries(list.devices)
    .filter(([runtime]) => runtime.includes("iOS"))
    .flatMap(([, devices]) => devices)
    .find((d) => d.name.startsWith("iPhone"));
  if (!phone)
    throw new Error("No iPhone simulator is installed. Add one in Xcode.");
  console.log(`Starting ${phone.name}…`);
  runTool("xcrun", ["simctl", "boot", phone.udid], { quiet: true });
  runTool("open", ["-a", "Simulator"], { quiet: true });
  return (
    await waitForDevice(
      (d) => d.targetPlatform === "ios" && d.emulator,
      "iOS simulator",
    )
  ).id;
}

async function androidEmulator() {
  const running = flutterDevices().find(
    (d) => d.targetPlatform?.startsWith("android") && d.emulator,
  );
  if (running) return running.id;
  const avd = output("flutter", ["emulators"])
    .split("\n")
    .map((line) => line.split("•").map((part) => part.trim()))
    .find((parts) => parts.length >= 4 && /android/i.test(parts.at(-1)))?.[0];
  if (!avd)
    throw new Error(
      "No Android emulator is set up. Create one in Android Studio (Device Manager).",
    );
  console.log(`Starting the ${avd} emulator…`);
  flutter(["emulators", "--launch", avd]);
  return (
    await waitForDevice(
      (d) => d.targetPlatform?.startsWith("android") && d.emulator,
      "Android emulator",
    )
  ).id;
}

function iosPhone(selector) {
  const result = spawnSync(
    "xcrun",
    ["devicectl", "list", "devices", "--quiet", "--json-output", "-"],
    { encoding: "utf8" },
  );
  let devices;
  try {
    devices = JSON.parse(result.stdout).result.devices;
  } catch {
    throw new Error(
      "Xcode could not list devices. Open Xcode once to finish its setup.",
    );
  }
  const phones = devices
    .filter(
      (item) =>
        item.hardwareProperties?.platform === "iOS" &&
        item.hardwareProperties?.reality === "physical" &&
        item.hardwareProperties?.udid,
    )
    .map((item) => ({
      name: item.deviceProperties?.name || item.hardwareProperties.udid,
      udid: item.hardwareProperties.udid,
      identifier: item.identifier,
      paired: item.connectionProperties?.pairingState === "paired",
      available: item.connectionProperties?.tunnelState !== "unavailable",
    }));
  const names = (items) => items.map((item) => item.name).join(", ");
  const matches = selector
    ? phones.filter(
        (item) =>
          [item.udid, item.identifier].includes(selector) ||
          item.name.toLowerCase() === selector.toLowerCase(),
      )
    : phones.filter((item) => item.available);
  if (selector && matches.length === 0)
    throw new Error(
      `No iPhone matches "${selector}". Known iPhones: ${names(phones) || "none"}.`,
    );
  if (matches.length === 0)
    throw new Error(
      "Connect and trust an iPhone, then retry. Enable Developer Mode if iOS requests it.",
    );
  if (matches.length > 1)
    throw new Error(
      `More than one iPhone is available: ${names(matches)}. Use npm run install:ios -- --device "NAME".`,
    );
  if (!matches[0].paired)
    throw new Error(
      `Unlock ${matches[0].name} and trust this computer, then retry.`,
    );
  return matches[0];
}

/**
 * Signing values for Xcode, from .env. They go to an ignored xcconfig
 * file, so a team ID or bundle ID never changes a tracked file.
 */
async function writeSigning() {
  const lines = ["// Written by scripts/device.mjs from .env. Do not commit."];
  if (values.IOS_APPLE_TEAM_ID)
    lines.push(`DEVELOPMENT_TEAM = ${values.IOS_APPLE_TEAM_ID}`);
  if (values.IOS_BUNDLE_ID)
    lines.push(`FIELDWORK_BUNDLE_ID = ${values.IOS_BUNDLE_ID}`);
  await writeFile(
    join(appDir, "ios/Flutter/Signing.xcconfig"),
    `${lines.join("\n")}\n`,
  );
}

async function hasTeam() {
  if (values.IOS_APPLE_TEAM_ID) return true;
  const project = await readFile(
    join(appDir, "ios/Runner.xcodeproj/project.pbxproj"),
    "utf8",
  );
  return /DEVELOPMENT_TEAM = "?[A-Z0-9]{10}"?;/.test(project);
}

async function buildIos(device) {
  if (process.platform !== "darwin")
    throw new Error("iPhone builds require macOS and Xcode.");
  await writeSigning();
  // Writes Generated.xcconfig with the dart defines, then xcodebuild
  // signs and builds. xcodebuild can register the phone for the team.
  flutter(["build", "ios", "--release", "--config-only", defineArg()]);
  if (!(await hasTeam()))
    throw new Error(
      "Select a signing team. Run npm run prepare:ios and choose your team in Xcode, or set IOS_APPLE_TEAM_ID in .env.",
    );
  console.log(
    `Building for ${device ? device.name : "iPhone"}. This can take several minutes.`,
  );
  runTool(
    "xcodebuild",
    [
      "-workspace",
      "ios/Runner.xcworkspace",
      "-scheme",
      "Runner",
      "-configuration",
      "Release",
      "-destination",
      device ? `id=${device.udid}` : "generic/platform=iOS",
      "-derivedDataPath",
      "build/ios-device",
      "-allowProvisioningUpdates",
      ...(device ? ["-allowProvisioningDeviceRegistration"] : []),
      "-quiet",
      "build",
    ],
    { cwd: appDir },
  );
  const artifact = join(root, "artifacts/fieldwork-one.app");
  await rm(artifact, { recursive: true, force: true });
  await mkdir(join(root, "artifacts"), { recursive: true });
  // ditto keeps the signature metadata of the bundle.
  runTool("ditto", [
    join(appDir, "build/ios-device/Build/Products/Release-iphoneos/Runner.app"),
    artifact,
  ]);
  return artifact;
}

async function main() {
  const command = process.argv[2];
  const { values: flags, positionals } = parseArgs({
    args: process.argv.slice(3),
    options: {
      device: { type: "string" },
      release: { type: "boolean" },
      autopilot: { type: "boolean" },
    },
    allowPositionals: true,
  });
  if (!commands[command])
    throw new Error(
      `Choose a command:\n${Object.entries(commands)
        .map(([name, text]) => `  ${name.padEnd(16)} ${text}`)
        .join("\n")}`,
    );
  if (runTool("flutter", ["--version"], { quiet: true }) !== 0 && command !== "api")
    throw new Error("Install Flutter 3.38 or later. See docs/BUILDING.md.");
  if (command === "setup") return setup();
  await loadEnv({
    required: !command.startsWith("run-") && command !== "config",
  });

  if (command === "api") {
    const api = phoneApiUrl(values.APP_API_URL);
    console.log(`Open ${api}/health from the phone to check connectivity.`);
    return runTool(process.execPath, [
      join(root, "node_modules/tsx/dist/cli.mjs"),
      "server/index.ts",
    ], { env: { HOST: "0.0.0.0" } });
  }

  // Simulators reach the computer through loopback addresses, so they
  // ignore APP_API_URL. Start the API with npm run api or make up.
  // --autopilot walks through the demo journey at start (lib/autopilot.dart).
  const autopilot = flags.autopilot ? { APP_DEMO_AUTOPILOT: "true" } : {};
  if (command === "run-ios-sim") {
    const api = `http://localhost:${apiPort()}`;
    await checkApi(api, { fatal: false });
    await writeAppConfig({ APP_API_URL: api, ...autopilot });
    return flutterRun(await iosSimulator(), positionals);
  }
  if (command === "run-android-emu") {
    await checkApi(`http://localhost:${apiPort()}`, { fatal: false });
    await writeAppConfig({
      APP_API_URL: `http://10.0.2.2:${apiPort()}`,
      ...autopilot,
    });
    return flutterRun(await androidEmulator(), [
      ...(flags.release ? ["--release"] : []),
      ...positionals,
    ]);
  }
  if (command === "config") {
    await writeAppConfig();
    console.log(`Run: cd app && flutter run ${defineArg()}`);
    return;
  }

  const api = phoneApiUrl(values.APP_API_URL);
  if (command !== "prepare-ios") await checkApi(api, { fatal: true });
  await writeAppConfig();

  if (command === "android") {
    flutter(["build", "apk", "--release", defineArg()]);
    const artifact = join(root, "artifacts/fieldwork-one.apk");
    await mkdir(join(root, "artifacts"), { recursive: true });
    await copyFile(
      join(appDir, "build/app/outputs/flutter-apk/app-release.apk"),
      artifact,
    );
    console.log(
      `Demo APK: ${artifact}\nShare over Wi-Fi: npm run serve:android\nInstall over USB: adb install -r artifacts/fieldwork-one.apk`,
    );
    return;
  }
  if (command === "prepare-ios") {
    await writeSigning();
    flutter(["build", "ios", "--release", "--config-only", defineArg()]);
    runTool("open", [join(appDir, "ios/Runner.xcworkspace")]);
    console.log(
      "In Xcode, select the Runner target, then Signing & Capabilities. Select your team. Connect and trust the iPhone, then run npm run install:ios.",
    );
    return;
  }
  // Select the phone before the build. Automatic signing registers this
  // phone, and a slow build must not fail at the install step.
  const device = command === "install-ios" ? iosPhone(flags.device) : undefined;
  const artifact = await buildIos(device);
  if (!device) {
    console.log(
      `Demo app: ${artifact}\nInstall on a connected iPhone: npm run install:ios`,
    );
    return;
  }
  runTool("xcrun", [
    "devicectl",
    "device",
    "install",
    "app",
    "--device",
    device.udid,
    artifact,
  ]);
  const bundleId = output("plutil", [
    "-extract",
    "CFBundleIdentifier",
    "raw",
    "-o",
    "-",
    join(artifact, "Info.plist"),
  ]).trim();
  const launched =
    bundleId &&
    runTool(
      "xcrun",
      ["devicectl", "device", "process", "launch", "--device", device.udid, bundleId],
      { quiet: true },
    ) === 0;
  console.log(
    launched
      ? `Installed and opened Fieldwork One on ${device.name}.`
      : `Installed Fieldwork One on ${device.name}. Unlock the iPhone and open the app.`,
  );
}

await access(appDir);
main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
