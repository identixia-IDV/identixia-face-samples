// Creates the Android and iOS projects from the React Native template on first run and sets what this product needs:
// the application and bundle id, uncompressed native libraries on Android, iOS 16.4, camera and photo descriptions.
import { execSync } from "node:child_process";
import { cpSync, existsSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const APP_ID = "com.identixia.reactnative.recognition";
const COMPONENT = "IdentixiaRecognition";
const DISPLAY = "Recognition";
const PACKAGE = join(dirname(fileURLToPath(import.meta.url)), "../node_modules/@identixia/react-native-face-sdk");

const run = (command, cwd) => execSync(command, { stdio: "inherit", cwd });
const edit = (path, change) => {
  if (!existsSync(path)) return;
  const before = readFileSync(path, "utf8");
  const after = change(before);
  if (after !== before) writeFileSync(path, after);
};
const injectWindows = () => {
  if (!existsSync("windows")) return;
  const apps = readdirSync("windows", { withFileTypes: true }).filter((entry) =>
    entry.isDirectory() && !entry.name.endsWith(".Package") && !["x64", "x86", "ARM64"].includes(entry.name));
  if (!apps.length) return;
  const appDir = join("windows", apps[0].name);
  for (const name of ["IdentixiaFaceSdkModule.h", "IdentixiaFaceSdkModule.cpp"]) {
    cpSync(join(PACKAGE, "windows", name), join(appDir, name));
  }
  const vcx = readdirSync(appDir).find((name) => name.endsWith(".vcxproj"));
  if (!vcx) return;
  const vcxPath = join(appDir, vcx);
  let text = readFileSync(vcxPath, "utf8");
  if (!text.includes("IdentixiaFaceSdkModule.cpp")) {
    text = text.replace('<ClCompile Include="pch.cpp">', '<ClCompile Include="IdentixiaFaceSdkModule.cpp" />\n    <ClCompile Include="pch.cpp">');
  }
  if (!text.includes("IdentixiaFaceSdkModule.h")) {
    text = text.replace("<ClInclude Include=", '<ClInclude Include="IdentixiaFaceSdkModule.h" />\n    <ClInclude Include=');
  }
  if (!text.includes("<WindowsPackageType>")) {
    text = text.replace("<AppxPackage>false</AppxPackage>", "<AppxPackage>false</AppxPackage>\n    <WindowsPackageType>None</WindowsPackageType>\n    <WindowsAppSdkBootstrapInitialize>true</WindowsAppSdkBootstrapInitialize>");
  }
  const boot = "$(PkgMicrosoft_WindowsAppSDK)\\lib\\win10-x64\\Microsoft.WindowsAppRuntime.Bootstrap.lib";
  if (!text.includes("Microsoft.WindowsAppRuntime.Bootstrap.lib")) {
    text = text.replace("<AdditionalDependencies>shell32.lib;user32.lib;windowsapp.lib;", `<AdditionalDependencies>shell32.lib;user32.lib;windowsapp.lib;${boot};`);
  }
  writeFileSync(vcxPath, text);
  const filters = `${vcxPath}.filters`;
  if (!existsSync(filters)) return;
  let ftext = readFileSync(filters, "utf8");
  if (!ftext.includes("IdentixiaFaceSdkModule.cpp")) {
    ftext = ftext.replace("<ClCompile Include=", '<ClCompile Include="IdentixiaFaceSdkModule.cpp" />\n    <ClCompile Include=');
  }
  if (!ftext.includes("IdentixiaFaceSdkModule.h")) {
    ftext = ftext.replace("<ClInclude Include=", '<ClInclude Include="IdentixiaFaceSdkModule.h" />\n    <ClInclude Include=');
  }
  writeFileSync(filters, ftext);
};

if (!existsSync("android") || !existsSync("ios")) {
  rmSync(".template", { recursive: true, force: true });
  run(`npx @react-native-community/cli@15.0.1 init ${COMPONENT} --version 0.76.9 --skip-install --skip-git-init --install-pods false ` +
      `--package-name ${APP_ID} --title "${DISPLAY}" --directory .template`);
  for (const platform of ["android", "ios"]) {
    if (!existsSync(platform)) cpSync(`.template/${platform}`, platform, { recursive: true });
  }
  rmSync(".template", { recursive: true, force: true });
}

edit("android/app/build.gradle", (text) => {
  text = text.replace(/applicationId "[^"]*"/, `applicationId "${APP_ID}"`);
  return text.includes("useLegacyPackaging") ? text
    : text.replace(/android \{/, "android {\n    packagingOptions {\n        jniLibs {\n            useLegacyPackaging = true\n        }\n    }");
});
edit("android/app/src/main/res/values/strings.xml", (text) => text.replace(/<string name="app_name">[^<]*<\/string>/, `<string name="app_name">${DISPLAY}</string>`));
edit("android/app/src/main/AndroidManifest.xml", (text) => text.includes("android:screenOrientation")
  ? text : text.replace('android:name=".MainActivity"', 'android:name=".MainActivity"\n        android:screenOrientation="portrait"'));

edit("android/app/build.gradle", (text) => text.includes("identixia-models.gradle") ? text
  : `${text.trimEnd()}\n\napply from: "../../scripts/identixia-models.gradle"\n`);
// Copies the models into the app bundle on every build, before the app is signed.
const BUNDLE_MODELS = `
  script_phase :name => 'Bundle Identixia models',
               :execution_position => :any,
               :shell_path => '/bin/sh',
               :script => 'python3 "$PROJECT_DIR/../scripts/bundle_models.py" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/identixia/models"'
`;
const bundleModels = (text) => text.includes("Bundle Identixia models") ? text : text.replace(/^target '[^']+' do\n/m, (line) => line + BUNDLE_MODELS);
edit("ios/Podfile", (text) => bundleModels(text.replace(/platform :ios, [^\n]+/, "platform :ios, '16.4'")));
for (const pbxproj of [`ios/${COMPONENT}.xcodeproj/project.pbxproj`]) {
  edit(pbxproj, (text) => text
    .replace(/PRODUCT_BUNDLE_IDENTIFIER = "[^"]*";/g, `PRODUCT_BUNDLE_IDENTIFIER = "${APP_ID}";`)
    .replace(/ENABLE_USER_SCRIPT_SANDBOXING = YES;/g, "ENABLE_USER_SCRIPT_SANDBOXING = NO;")
    .replace(/IPHONEOS_DEPLOYMENT_TARGET = [\d.]+;/g, "IPHONEOS_DEPLOYMENT_TARGET = 16.4;"));
}
edit(`ios/${COMPONENT}/Info.plist`, (text) => {
  const add = {
    NSCameraUsageDescription: "The camera is used for live tracking and the active liveness check",
    NSPhotoLibraryUsageDescription: "Choose photos to evaluate the Identixia Face SDK",
  };
  text = text.replace(/(<key>CFBundleDisplayName<\/key>\s*<string>)[^<]*(<\/string>)/, `$1${DISPLAY}$2`);
  for (const [key, value] of Object.entries(add)) {
    if (!text.includes(`<key>${key}</key>`)) text = text.replace(/<\/dict>\s*<\/plist>\s*$/, `\t<key>${key}</key>\n\t<string>${value}</string>\n</dict>\n</plist>\n`);
  }
  return text;
});

if (process.platform === "darwin") {
  try {
    run("pod install", "ios");
  } catch {
    console.warn("pod install failed; run it in ios/ once CocoaPods is available.");
  }
}

if (process.platform === "win32" && !existsSync("windows")) {
  try {
    run("npx react-native init-windows --template cpp-app --overwrite");
  } catch {
    console.warn("init-windows failed; run it once react-native-windows is installed.");
  }
}
injectWindows();
