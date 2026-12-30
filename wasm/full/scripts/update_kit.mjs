// Copies @identixia/face-kit from node_modules into identixia/face-kit, which index.html loads. `npm install` runs it.
import { cpSync, existsSync, renameSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const source = join(root, "node_modules/@identixia/face-kit");
const target = join(root, "identixia/face-kit");
if (!existsSync(join(source, "wasm/simd/identixia_face.wasm"))) throw new Error("@identixia/face-kit is not installed; run npm install");
const incoming = target + ".incoming";
rmSync(incoming, { recursive: true, force: true });
cpSync(source, incoming, { recursive: true });
rmSync(target, { recursive: true, force: true });
renameSync(incoming, target);
console.log("identixia/face-kit is up to date");
