"use strict";

const fs = require("fs");
const path = require("path");
const koffi = require("koffi");

const Bytes = koffi.struct("ix_face_bytes", { ptr: "void *", len: "size_t" });
const Part = koffi.struct("ix_face_part", { name: Bytes, data: Bytes });
const Request = koffi.struct("ix_face_request", {
  struct_size: "uint32",
  json: Bytes,
  parts: "ix_face_part *",
  part_count: "size_t",
});

// Pass an existing Windows short name to the 2.0.4 native file loader.
function sdkPath(filename) {
  if (process.platform !== "win32" || /^[\x00-\x7f]+$/.test(filename)) return filename;
  const shortName = koffi.load("kernel32.dll").func("uint32_t __stdcall GetShortPathNameW(const char16_t *path, void *output, uint32_t size)");
  const output = Buffer.alloc(32768 * 2);
  const length = shortName(filename, output, 32768);
  return length > 0 && length < 32768 ? output.toString("utf16le", 0, length * 2) : filename;
}

function hostPlatform() {
  if (process.platform === "darwin") return "macos";
  if (process.platform === "win32") return "windows";
  if (process.platform === "linux") return "linux";
  throw new Error("unsupported desktop platform");
}

function libraryName() {
  if (process.platform === "darwin") return "libidentixia_face.dylib";
  if (process.platform === "win32") return "identixia_face.dll";
  return "libidentixia_face.so";
}

function runtimeRoot(appRoot) {
  return path.join(appRoot, "desktop", hostPlatform());
}

function loadLibrary(appRoot) {
  const root = runtimeRoot(appRoot);
  const library = path.join(root, "lib", libraryName());
  if (!fs.existsSync(library)) throw new Error("The desktop SDK library is missing: " + library);
  if (process.platform === "win32") {
    process.env.PATH = path.dirname(library) + path.delimiter + (process.env.PATH || "");
  }
  const lib = koffi.load(library);
  return {
    root,
    library,
    abi: lib.func("uint32 ix_face_abi_version()"),
    create: lib.func("int ix_face_create(ix_face_request *config, _Out_ void **ctx, _Out_ void **result)"),
    execute: lib.func("int ix_face_execute(void *ctx, ix_face_request *request, _Out_ void **result)"),
    resultJson: lib.func("ix_face_bytes ix_face_result_json(void *result)"),
    release: lib.func("void ix_face_result_release(void *result)"),
    destroy: lib.func("void ix_face_destroy(void *ctx)"),
    activate: lib.func("int ix_face_activate(const char *license)"),
  };
}

function bytesOf(text) {
  const buf = Buffer.from(text, "utf8");
  return { buf, value: { ptr: buf, len: buf.length } };
}

function readResult(sdk, result) {
  if (!result) return "";
  try {
    const json = sdk.resultJson(result);
    if (!json || !json.ptr || !json.len) return "";
    return Buffer.from(koffi.decode(json.ptr, "uint8", Number(json.len))).toString("utf8");
  } finally {
    sdk.release(result);
  }
}

function makeRequest(json, parts) {
  const held = [];
  const encoded = bytesOf(json);
  held.push(encoded.buf);
  const request = {
    struct_size: koffi.sizeof(Request),
    json: encoded.value,
    parts: null,
    part_count: 0,
  };
  const names = Object.keys(parts || {});
  if (names.length) {
    const list = names.map((name) => {
      const raw = Buffer.from(parts[name], "base64");
      const nameBytes = bytesOf(name);
      held.push(nameBytes.buf, raw);
      return { name: nameBytes.value, data: { ptr: raw, len: raw.length } };
    });
    held.push(list);
    request.parts = list;
    request.part_count = list.length;
  }
  return { request, held };
}

class DesktopSdk {
  constructor(appRoot) {
    this.appRoot = appRoot;
    this.sdk = loadLibrary(appRoot);
    this.contexts = new Map();
    this.ctx = null;
  }

  setup() {
    const root = this.sdk.root;
    const models = path.join(root, "models");
    const grant = path.join(root, "grant.json");
    if (!fs.existsSync(path.join(models, "catalog.ixm"))) {
      throw new Error("The desktop app has no Identixia models.");
    }
    if (!fs.existsSync(grant)) throw new Error("The desktop app has no grant.json.");
    const data = path.join(require("os").homedir(), ".identixia", path.basename(this.appRoot));
    fs.mkdirSync(data, { recursive: true });
    const grantPath = path.join(data, "grant.json");
    fs.copyFileSync(grant, grantPath);
    return { modelRoot: sdkPath(models), grantPath: sdkPath(grantPath), platform: hostPlatform(), license: fs.readFileSync(path.join(root, "license.txt"), "utf8").trim() };
  }

  activate(license) {
    const status = this.sdk.activate(String(license || ""));
    if (status !== 0) throw new Error("The license was not accepted (status " + status + ").");
    return 0;
  }

  open(config) {
    if ((this.sdk.abi() >>> 16) !== 1) throw new Error("The SDK ABI major version is not 1.");
    let pipeline = "default";
    try { pipeline = JSON.parse(config).pipeline || pipeline; } catch {}
    if (this.contexts.has(pipeline)) {
      this.ctx = this.contexts.get(pipeline);
      return null;
    }
    const call = makeRequest(config, null);
    const ctxOut = [null];
    const resultOut = [null];
    const status = this.sdk.create(call.request, ctxOut, resultOut);
    const reason = readResult(this.sdk, resultOut[0]);
    if (status !== 0 || !ctxOut[0]) throw new Error("The SDK could not open (status " + status + ")." + (reason ? " " + reason : ""));
    this.contexts.set(pipeline, ctxOut[0]);
    this.ctx = ctxOut[0];
    return null;
  }

  execute(request, parts) {
    if (!this.ctx) throw new Error("The SDK is not open.");
    const call = makeRequest(request, parts || {});
    const resultOut = [null];
    this.sdk.execute(this.ctx, call.request, resultOut);
    if (!resultOut[0]) throw new Error("The SDK returned no result.");
    return readResult(this.sdk, resultOut[0]);
  }

  call(method, args) {
    const input = args || {};
    if (method === "setup") return this.setup();
    if (method === "activate") return this.activate(input.license);
    if (method === "open") return this.open(input.config || "{}");
    if (method === "execute") return this.execute(input.request || "{}", input.parts || {});
    throw new Error("Unknown method " + method + ".");
  }
}

module.exports = { DesktopSdk, hostPlatform, runtimeRoot };
