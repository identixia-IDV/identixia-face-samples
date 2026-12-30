"use strict";
const fs=require("fs"),path=require("path");
const root=path.resolve(__dirname,"../..");
if(process.argv.length<4)throw Error("Usage: node run.js pipeline request.json [photo=path portrait=path]");
const sdk=require("@identixia/facesdk-native").load({sdkRoot:path.join(root,"sdk")});
// models.path, license.key, and license.grant from config.yaml, relative to the product folder.
function configured(section, key, fallback) {
  let current = null;
  try {
    for (const raw of fs.readFileSync(path.join(root, "config.yaml"), "utf8").split(/\r?\n/)) {
      const line = raw.split(" #")[0].trimEnd();
      if (!line.trim() || line.trim().startsWith("#")) continue;
      if (!line.startsWith(" ")) { current = line.split(":")[0].trim(); continue; }
      const at = line.indexOf(":");
      if (current === section && at > 0 && line.slice(0, at).trim() === key) {
        const value = line.slice(at + 1).trim().replace(/^["']|["']$/g, "");
        if (value) return path.resolve(root, value.replace(/^~(?=\/|$)/, require("os").homedir()));
      }
    }
  } catch {}
  return fallback;
}
const modelRoot = configured("models", "path", path.join(root, "sdk/models"));
let grantPath = configured("license", "grant", path.join(root, "grant.json"));
let licensePath = configured("license", "key", path.join(root, "license.txt"));
if (process.platform === "win32") {
  if (fs.existsSync(path.join(root, "license.windows.txt"))) licensePath = path.join(root, "license.windows.txt");
  if (fs.existsSync(path.join(root, "grant.windows.json"))) grantPath = path.join(root, "grant.windows.json");
} else if (process.platform === "linux") {
  if (fs.existsSync(path.join(root, "license.linux.txt"))) licensePath = path.join(root, "license.linux.txt");
  if (fs.existsSync(path.join(root, "grant.linux.json"))) grantPath = path.join(root, "grant.linux.json");
}
const context=sdk.open({pipeline:process.argv[2],modelRoot,licenseRef:grantPath});
try{
 sdk.activate(fs.readFileSync(licensePath,"utf8").trim());
 const request=JSON.parse(fs.readFileSync(process.argv[3],"utf8")),parts={};
 for(const argument of process.argv.slice(4)){
  const equal=argument.indexOf("=");
  if(equal<1)throw Error("Image parts require name=path");
  parts[argument.slice(0,equal)]=fs.readFileSync(argument.slice(equal+1));
 }
 const result=sdk.execute(context,request,parts);
 console.log(JSON.stringify(result));
 if(result.metadata?.status<0)process.exitCode=1;
}finally{sdk.close(context)}
