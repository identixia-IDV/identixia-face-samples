// Creates the Android and iOS projects on first run and sets what this product needs in them:
// SDK level 24 and uncompressed native libraries on Android; iOS 16.4, camera and photo descriptions on iOS.
//
//   node scripts/configure.mjs          add missing platforms, configure them, cap sync
//   node scripts/configure.mjs --web    only refresh web assets that come from node_modules
import { execSync } from "node:child_process";
import { cpSync, existsSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const run = (command) => execSync(command, { stdio: "inherit" });
const edit = (path, change) => {
  if (!existsSync(path)) return;
  const before = readFileSync(path, "utf8");
  const after = change(before);
  if (after !== before) writeFileSync(path, after);
};

// Ionic products load Ionic's web components from www/ionic.
// Keep the runtime files: the ESM loader, its lazy chunks, ionicons SVGs, and ionic.bundle.css.
// Source maps and unused CSS variants are development-only and are not shipped.
function stripMaps(dir) {
  if (!existsSync(dir)) return;
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) stripMaps(path);
    else if (name.endsWith(".map")) rmSync(path);
  }
}
if (existsSync("node_modules/@ionic/core/dist/ionic")) {
  rmSync("www/ionic", { recursive: true, force: true });
  cpSync("node_modules/@ionic/core/dist/ionic", "www/ionic/ionic", { recursive: true });
  cpSync("node_modules/@ionic/core/css/ionic.bundle.css", "www/ionic/css/ionic.bundle.css");
  stripMaps("www/ionic");
}
if (process.argv.includes("--web")) process.exit(0);

for (const platform of ["android", "ios"]) {
  if (!existsSync(platform)) {
    try {
      run(`npx cap add ${platform}`);
    } catch (error) {
      // cap add runs pod install before this script raises the iOS deployment target.
      if (platform !== "ios" || !existsSync("ios/App/Podfile")) throw error;
    }
  }
}

edit("android/variables.gradle", (text) => text.replace(/minSdkVersion = \d+/, "minSdkVersion = 24"));
edit("android/app/build.gradle", (text) => text.includes("useLegacyPackaging") ? text
  : text.replace(/android \{/, "android {\n    packagingOptions {\n        jniLibs {\n            useLegacyPackaging = true\n        }\n    }"));
edit("android/app/src/main/AndroidManifest.xml", (text) => text.includes('android:screenOrientation')
  ? text : text.replace('android:name=".MainActivity"', 'android:name=".MainActivity"\n            android:screenOrientation="portrait"'));

edit("android/app/build.gradle", (text) => text.includes("identixia-models.gradle") ? text
  : `${text.trimEnd()}\n\napply from: "../../scripts/identixia-models.gradle"\n`);
// Copies the models into the app bundle on every build, before the app is signed.
const BUNDLE_MODELS = `
  script_phase :name => 'Bundle Identixia models',
               :execution_position => :any,
               :shell_path => '/bin/sh',
               :script => 'python3 "$PROJECT_DIR/../../scripts/bundle_models.py" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/identixia/models"'
`;
const bundleModels = (text) => text.includes("Bundle Identixia models") ? text : text.replace(/^target '[^']+' do\n/m, (line) => line + BUNDLE_MODELS);
edit("ios/App/Podfile", (text) => bundleModels(text.replace(/platform :ios, '[\d.]+'/, "platform :ios, '16.4'")));
edit("ios/App/App.xcodeproj/project.pbxproj", (text) => text
  .replace(/ENABLE_USER_SCRIPT_SANDBOXING = YES;/g, "ENABLE_USER_SCRIPT_SANDBOXING = NO;")
  .replace(/IPHONEOS_DEPLOYMENT_TARGET = [\d.]+;/g, "IPHONEOS_DEPLOYMENT_TARGET = 16.4;"));
edit("ios/App/App/Info.plist", (text) => {
  const add = {
    NSCameraUsageDescription: "The camera is used for live tracking and the active liveness check",
    NSPhotoLibraryUsageDescription: "Choose photos to evaluate the Identixia Face SDK",
  };
  for (const [key, value] of Object.entries(add)) {
    if (!text.includes(`<key>${key}</key>`)) text = text.replace(/<\/dict>\s*<\/plist>\s*$/, `\t<key>${key}</key>\n\t<string>${value}</string>\n</dict>\n</plist>\n`);
  }
  return text;
});

run("npx cap sync");
