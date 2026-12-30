"use strict";
const fs = require("fs");
const path = require("path");
const express = require("express");
const root = path.resolve(__dirname, "../..");
const config = JSON.parse(fs.readFileSync(path.join(root, "project.json"), "utf8"));
const { load } = require("@identixia/facesdk-native");
const sdk = load({ sdkRoot: path.join(root, "sdk") });
const crypto = require("crypto");
const { LivenessService, binding, readSection, OPERATIONS: livenessOperations } = require(path.join(root, "liveness-server.js"));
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
const grantPath = configured("license", "grant", path.join(root, "grant.json"));
const licensePath = configured("license", "key", path.join(root, "license.txt"));
const settings = readSection(path.join(root, "config.yaml"), "server");
const token = process.env.FACE_TOKEN || settings.token || "";
const host = process.env.HOST || settings.host || "127.0.0.1";
const port = Number(process.env.PORT || settings.port || 9470);
const contexts = new Map();
const licenseOperations = ["getMachineCode", "getLicenseStatus", "activateLicense"];
function context(product) {
  if (!contexts.has(product)) {
    const first = contexts.size === 0;
    contexts.set(product, sdk.open({ pipeline: product, modelRoot, licenseRef: grantPath, threads: 2, device: "cpu" }));
    if (first) {
      try { sdk.activate(fs.readFileSync(licensePath, "utf8").trim()); }
      catch { console.log("license.txt was not accepted on this machine. Activate a license from the License tab."); }
    }
  }
  return contexts.get(product);
}
const app = express();
app.disable("x-powered-by");
app.use((_, response, next) => {
  response.set({ "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff", "X-Frame-Options": "DENY",
    "Referrer-Policy": "no-referrer", "Permissions-Policy": "camera=(self), microphone=(), geolocation=()" });
  next();
});
app.use(express.json({ limit: "32mb" }));
const assets = {
  "/": ["index.html", "text/html"],
  "/config": ["project.json", "application/json"],
  "/active.js": ["active.js", "text/javascript"],
  "/liveness-client.js": ["liveness-client.js", "text/javascript"],
  "/theme.css": ["theme/identixia.css", "text/css"],
  "/logo.png": ["theme/logo.png", "image/png"],
  "/logo-white.png": ["theme/logo-white.png", "image/png"],
  "/favicon.png": ["theme/favicon.png", "image/png"]
};
for (const [route, [file, mime]] of Object.entries(assets)) {
  app.get(route, (_, response) => response.type(mime).sendFile(path.join(root, file)));
}
function collect(node, parts, preferred) {
  if (!node || typeof node !== "object") return;
  if (typeof node.base64 === "string") {
    const count = Object.keys(parts).length;
    const name = preferred || (count === 0 ? "photo" : count === 1 ? "portrait" : "frame" + count);
    parts[name] = Buffer.from(node.base64, "base64");
    for (const key of Object.keys(node)) delete node[key];
    node.part = name;
  } else {
    for (const [key, value] of Object.entries(node)) {
      if (key === "frames" && Array.isArray(value)) value.forEach((frame, index) => collect(frame, parts, "frame" + (index + 1)));
      else collect(value, parts, key === "probe" ? "photo" : key === "reference" ? "portrait" : preferred);
    }
  }
}
function run(product, request, parts) {
  return sdk.execute(context(product), request, parts);
}
const liveness = config.operations.some((operation) => livenessOperations.has(operation))
  ? new LivenessService(run, config, path.join(root, "config.yaml")) : null;
function authorized(header) {
  if (!token) return true;
  const given = crypto.createHash("sha256").update(String(header || "")).digest();
  return crypto.timingSafeEqual(given, crypto.createHash("sha256").update("Bearer " + token).digest());
}
function pipeline(operation, request) {
  if (["detectPresentationAttack", "detectDeepfake", "assessLiveness"].includes(operation))
    return request.input?.media?.frames ? "face.liveness.temporal.v1" : "face.liveness.v1";
  if (["runWorkflow", "validateWorkflow"].includes(operation)) return "face.onboard.method3.v1";
  if (["compareFaces", "verifyFace", "extractFaceTemplate", "searchFaces", "identifyFace", "enrollFace", "listEnrollments", "removeEnrollment"].includes(operation) || operation.includes("Gallery"))
    return "face.identity.method3.v1";
  return "face.analyze.v1";
}
app.post(["/execute", "/api/face/execute", "/api/face/v1/*route"], (request, response) => {
  if (!authorized(request.headers.authorization)) return response.status(401).json({ error: "Unauthorized" });
  try {
    const body = request.body;
    if (livenessOperations.has(body.operation)) {
      if (!liveness || !config.operations.includes(body.operation)) return response.status(400).json({ error: "Operation is outside this product" });
      return response.json(liveness.handle(body, binding(request.socket.remoteAddress, request.headers["user-agent"], request.headers.authorization)));
    }
    if (licenseOperations.includes(body.operation)) {
      const ctx = contexts.values().next().value || context(pipeline(config.operations[0], {}));
      const result = sdk.execute(ctx, body, {});
      if (body.operation === "activateLicense" && result.metadata?.status === 0)
        fs.writeFileSync(licensePath, String(body.license || "").trim() + "\n");
      return response.json(result);
    }
    if (!config.operations.includes(body.operation)) return response.status(400).json({ error: "Operation is outside this product" });
    const parts = {};
    collect(body, parts);
    response.json(sdk.execute(context(pipeline(body.operation, body)), body, parts));
  } catch (error) { response.status(400).json({ error: error.message }); }
});
if (!["127.0.0.1", "localhost", "::1"].includes(host) && !token)
  console.log("Serving the network without a token: every device that reaches this port can run requests. Set server.token or FACE_TOKEN.");
const server = app.listen(port, host, () => console.log(`Identixia ${config.feature} at http://${host}:${port}`));
process.on("SIGINT", () => server.close(() => {
  for (const context of contexts.values()) sdk.close(context);
  process.exit(0);
}));
