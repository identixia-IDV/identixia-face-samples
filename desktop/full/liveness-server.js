"use strict";
/*
 * Server-verified active liveness for Node.js products. It behaves exactly like liveness_server.py: the client
 * only streams camera frames; the server draws the challenges, measures every frame, runs the state machine,
 * checks the passive liveness of frames it chooses, and signs the verdict.
 *
 *   startLivenessChallenge   {}                                          -> sessionId, frameToken, guide
 *   submitLivenessFrame      {input: {sessionId, frameToken, frame: {base64}}} -> prompt, progress, next frameToken
 *   finishLivenessChallenge  {input: {sessionId}, options: {returnSelfie}}   -> verdict, signed result token
 *   verifyLivenessResult     {input: {token}, options: {consume}}             -> valid, claims
 */
const crypto = require("crypto");
const fs = require("fs");

const KINDS = ["turn", "look", "circle", "blink", "smile", "mouth"];
const MOVEMENTS = new Set(["turn", "look", "circle"]);
const OPERATIONS = new Set(["startLivenessChallenge", "submitLivenessFrame", "finishLivenessChallenge", "verifyLivenessResult"]);
const TOKEN_PREFIX = "ixl1";
const ANALYZE = "face.analyze.v1", LIVENESS = "face.liveness.v1", IDENTITY = "face.identity.method3.v1";

const PROMPTS = {
  no_face: "Place your face inside the oval",
  multiple_faces: "Only one person should be in view",
  move_closer: "Move closer",
  move_back: "Move a little farther away",
  center: "Center your face in the oval",
  keep_in_oval: "Keep your face inside the oval",
  look_straight: "Look straight at the screen",
  hold_still: "Hold still",
  relax: "Relax your face and look straight ahead",
  "turn-left": "Slowly turn your head to the left",
  "turn-right": "Slowly turn your head to the right",
  "look-up": "Slowly look up",
  "look-down": "Slowly look down",
  "circle-clockwise": "Slowly move your head in a circle",
  "circle-counterclockwise": "Slowly move your head in a circle",
  blink: "Blink your eyes",
  smile: "Smile",
  mouth: "Open your mouth",
  checking: "Verifying…",
  failed: "The check could not be completed",
};

class LivenessError extends Error {
  constructor(code, message, retryable = false) {
    super(message);
    this.code = code;
    this.retryable = retryable;
  }
}

const DEFAULTS = {
  threshold: 0.5, actions: 3, challenges: KINDS.slice(), turnDegrees: 22, lookDegrees: 14, circleDegrees: 12,
  frontalDegrees: 12, positionTimeoutSeconds: 20, actionTimeoutSeconds: 8, sameFaceThreshold: 0.7,
  eyesClosed: 0.4, eyesOpen: 0.6, blinkDrop: 0.3, smile: 0.7, smileNeutral: 0.4, mouthOpen: 0.35, mouthClosed: 0.3,
  mouthRise: 0.12, holdReadings: 2, outsideToleranceSeconds: 1.5, minFaceFill: 0.55, maxFaceFill: 1.05,
  sessionSeconds: 120, maxFrames: 900, minFrameIntervalMs: 60, maxFrameBytes: 2 * 1024 * 1024, minFrameSide: 240,
  maxFrameSide: 1920, minReactionMs: 250, maxRepeatedFrames: 10, maxSessions: 256, resultTtlSeconds: 600,
  deepfakeThreshold: 0.5,
};
const INTEGERS = new Set(["actions", "holdReadings", "maxFrames", "maxFrameBytes", "minFrameSide", "maxFrameSide", "maxRepeatedFrames", "maxSessions"]);

/** The flat `key: value` and `key: [a, b]` entries of one top-level section of a config.yaml. */
function readSection(file, section) {
  let text;
  try { text = fs.readFileSync(file, "utf8"); } catch { return {}; }
  const values = {};
  let current = null;
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.split(" #")[0].trimEnd();
    if (!line.trim() || line.trimStart().startsWith("#")) continue;
    if (!line.startsWith(" ")) { current = line.split(":")[0].trim(); continue; }
    const at = line.indexOf(":");
    if (current !== section || at < 0) continue;
    const key = line.slice(0, at).trim();
    const value = line.slice(at + 1).trim().replace(/^["']+|["']+$/g, "");
    values[key] = value.startsWith("[") && value.endsWith("]")
      ? value.slice(1, -1).split(",").map((item) => item.trim().replace(/^["']+|["']+$/g, "")).filter(Boolean)
      : value;
  }
  return values;
}

/** The active liveness policy. config.yaml sets it under `liveness:`; clients cannot change it. */
function policyFrom(file) {
  const values = readSection(file, "liveness");
  const policy = { ...DEFAULTS, challenges: DEFAULTS.challenges.slice() };
  for (const name of Object.keys(DEFAULTS)) {
    if (!(name in values)) continue;
    const value = values[name];
    if (name === "challenges") {
      const chosen = (Array.isArray(value) ? value : [value]).filter((kind) => KINDS.includes(kind));
      if (chosen.length) policy.challenges = chosen;
      continue;
    }
    const number = Number(value);
    if (typeof value !== "string" || value === "" || !Number.isFinite(number)) throw new Error(`config.yaml liveness.${name} must be a number`);
    policy[name] = INTEGERS.has(name) ? Math.trunc(number) : number;
  }
  policy.actions = Math.max(1, Math.min(policy.actions, 6));
  return policy;
}

function publicPolicy(p) {
  return { actions: p.actions, challenges: p.challenges, threshold: p.threshold, turnDegrees: p.turnDegrees, lookDegrees: p.lookDegrees,
    circleDegrees: p.circleDegrees, frontalDegrees: p.frontalDegrees, positionTimeoutSeconds: p.positionTimeoutSeconds,
    actionTimeoutSeconds: p.actionTimeoutSeconds, sameFaceThreshold: p.sameFaceThreshold };
}

/** The format, width, and height of a JPEG or PNG, read from its header. */
function imageSize(data) {
  if (data.length >= 24 && data.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) && data.toString("latin1", 12, 16) === "IHDR")
    return ["png", data.readUInt32BE(16), data.readUInt32BE(20)];
  if (data[0] === 0xff && data[1] === 0xd8) {
    let index = 2;
    while (index + 9 < data.length) {
      if (data[index] !== 0xff) { index += 1; continue; }
      const marker = data[index + 1];
      if (marker === 0xd8 || marker === 0x01 || (marker >= 0xd0 && marker <= 0xd7) || marker === 0xff) {
        index += marker === 0xff ? 1 : 2;
        continue;
      }
      const length = data.readUInt16BE(index + 2);
      if ([0xc0, 0xc1, 0xc2, 0xc3, 0xc5, 0xc6, 0xc7, 0xc9, 0xca, 0xcb, 0xcd, 0xce, 0xcf].includes(marker))
        return ["jpeg", data.readUInt16BE(index + 7), data.readUInt16BE(index + 5)];
      index += 2 + length;
    }
  }
  throw new LivenessError("invalid_frame", "A frame must be a JPEG or PNG image");
}

const b64url = (data) => Buffer.from(data).toString("base64url");
const token = () => crypto.randomBytes(24).toString("base64url");
const randomBelow = (n) => crypto.randomInt(n);
const choice = (items) => items[randomBelow(items.length)];
const clamp = (value) => Math.max(0, Math.min(1, value));
const round = (value, digits) => { const f = 10 ** digits; return Math.round(value * f) / f; };
const num = (value) => (typeof value === "number" && Number.isFinite(value) ? value : null);
const safeEqual = (a, b) => {
  const x = Buffer.from(String(a)), y = Buffer.from(String(b));
  return x.length === y.length && crypto.timingSafeEqual(x, y);
};

function signalsOf(result) {
  const faces = [];
  for (const face of (result && result.faces) || []) {
    const box = face.boundingBox;
    if (!box) continue;
    const pose = face.headPose || (face.quality && face.quality.angles) || {};
    const closed = (face.quality && face.quality.eyesClosed) || {};
    const closedValues = [closed.left, closed.right].filter((v) => num(v) !== null);
    const smile = num(((face.attributes || {}).smile || {}).score);
    faces.push({
      box,
      yaw: num(pose.yaw),
      pitch: num(pose.pitch) ?? 0,
      eyes: closedValues.length ? 1 - closedValues.reduce((a, b) => a + b, 0) / closedValues.length : null,
      smile,
      mouth: mouthOpenness(face),
    });
  }
  return faces;
}

/** The inner lip gap over the mouth width, from the server.29 or mobile.29 points 22 to 26. */
function mouthOpenness(face) {
  const points = (face.landmarks && face.landmarks.points) || [];
  if (points.length < 27) return null;
  const [left, right, upper, lower] = [points[22], points[23], points[25], points[26]];
  const width = Math.hypot(right.x - left.x, right.y - left.y);
  if (width < 1) return null;
  return Math.hypot(lower.x - upper.x, lower.y - upper.y) / width;
}

/** The oval in frame shares: the same face-shaped guide used by the native apps. */
function ovalGuide(width, height) {
  const ovalHeight = Math.min(height * 0.72, width * 0.82 / 0.75);
  const ovalWidth = ovalHeight * 0.75;
  return { centerX: 0.5, centerY: round((height * 0.08 + ovalHeight / 2) / height, 4), radiusX: round(ovalWidth / 2 / width, 4), radiusY: round(ovalHeight / 2 / height, 4) };
}

const monotonic = () => Number(process.hrtime.bigint()) / 1e9;

/** One server-side active liveness session. */
class Session {
  constructor(policy, capabilities, binding) {
    this.policy = policy;
    this.id = token();
    this.binding = binding;
    this.frameToken = token();
    this.created = monotonic();
    this.challenges = this.plan(capabilities);
    this.phase = "positioning";
    this.index = 0;
    this.armed = false;
    this.prompt = "no_face";
    this.failure = null;
    this.actionProgress = 0;
    this.outside = false;
    this.held = 0;
    this.phaseStarted = this.created;
    this.armedAt = 0;
    this.outsideSince = null;
    this.lastCenter = null;
    this.lastFrameAt = 0;
    this.frames = 0;
    this.repeats = 0;
    this.hashes = new Set();
    this.size = null;
    this.guide = null;
    this.startFrame = null;
    this.endFrame = null;
    this.spotIndex = randomBelow(this.challenges.length);
    this.spotFrame = null;
    this.baseline = {};
    this.circle = [];
    this.peak = 0;
    this.results = [];
    this.trace = [];
    this.face = null;
    this.busy = false;
  }

  plan(capabilities) {
    const policy = this.policy;
    let kinds = KINDS.filter((kind) => policy.challenges.includes(kind) && capabilities.has(kind));
    if (!kinds.length) kinds = ["turn"];
    const movement = kinds.filter((kind) => MOVEMENTS.has(kind));
    const expression = kinds.filter((kind) => !MOVEMENTS.has(kind));
    const drawn = [];
    if (policy.actions >= 2 && movement.length && expression.length) drawn.push(choice(movement), choice(expression));
    while (drawn.length < policy.actions) {
      const options = kinds.filter((kind) => !drawn.includes(kind));
      drawn.push(choice(options.length ? options : kinds));
    }
    for (let i = drawn.length - 1; i > 0; i--) {
      const j = randomBelow(i + 1);
      [drawn[i], drawn[j]] = [drawn[j], drawn[i]];
    }
    for (let i = 1; i < drawn.length; i++) {
      if (drawn[i] !== drawn[i - 1]) continue;
      const j = drawn.findIndex((kind, k) => kind !== drawn[i] && (k === 0 || drawn[k - 1] !== drawn[i]));
      if (j >= 0) [drawn[i], drawn[j]] = [drawn[j], drawn[i]];
    }
    let left = randomBelow(2) === 0, up = randomBelow(2) === 0;
    return drawn.map((kind) => {
      if (kind === "turn") { const id = left ? "turn-left" : "turn-right"; left = !left; return id; }
      if (kind === "look") { const id = up ? "look-up" : "look-down"; up = !up; return id; }
      if (kind === "circle") return randomBelow(2) ? "circle-clockwise" : "circle-counterclockwise";
      return kind;
    });
  }

  get challenge() { return this.phase === "challenge" ? this.challenges[this.index] : null; }

  get needs() {
    const challenge = this.challenge;
    if (challenge === null || (!this.armed && MOVEMENTS.has(challenge.split("-")[0]))) return new Set(["pose"]);
    const kind = challenge.split("-")[0];
    return new Set(["pose", { blink: "eyes", smile: "smile", mouth: "mouth" }[kind] || "pose"]);
  }

  get progress() {
    const steps = this.challenges.length + 1;
    if (this.phase === "positioning") return 0;
    if (this.phase === "challenge") return (this.index + this.actionProgress) / steps;
    if (this.phase === "final") return this.challenges.length / steps;
    return 1;
  }

  /** Checks a frame before any analysis; throws for frames that must not be measured. */
  accept(data, now) {
    const policy = this.policy;
    if (this.frames >= policy.maxFrames) {
      this.fail("The session received too many frames.");
      throw new LivenessError("session_closed", this.failure);
    }
    if (this.lastFrameAt && (now - this.lastFrameAt) * 1000 < policy.minFrameIntervalMs)
      throw new LivenessError("rate_limited", "Frames are arriving too fast; wait for each response before sending the next frame.", true);
    if (data.length > policy.maxFrameBytes) throw new LivenessError("invalid_frame", `A frame must be at most ${Math.floor(policy.maxFrameBytes / 1024)} KB`);
    const [, width, height] = imageSize(data);
    if (Math.min(width, height) < policy.minFrameSide || Math.max(width, height) > policy.maxFrameSide)
      throw new LivenessError("invalid_frame", `Frame sides must be between ${policy.minFrameSide} and ${policy.maxFrameSide} pixels`);
    if (this.size === null) {
      this.size = [width, height];
      this.guide = ovalGuide(width, height);
    } else if (this.size[0] !== width || this.size[1] !== height) {
      this.fail("The camera changed during the session.");
      throw new LivenessError("session_closed", this.failure);
    }
    const digest = crypto.createHash("sha256").update(data).digest("hex");
    if (this.hashes.has(digest)) {
      // A stalled camera repeats a frame now and then; a stream of repeats is a replayed or injected feed.
      this.repeats += 1;
      if (this.repeats >= policy.maxRepeatedFrames) {
        this.fail("The camera kept sending the same frame.");
        throw new LivenessError("session_closed", this.failure);
      }
      throw new LivenessError("duplicate_frame", "This frame was already sent; send the next camera frame.", true);
    }
    this.hashes.add(digest);
    this.frames += 1;
    this.lastFrameAt = now;
  }

  update(faces, frame, now) {
    const policy = this.policy;
    if (this.failure || this.phase === "checking" || this.phase === "finished") return;
    this.face = null;
    const elapsed = now - this.phaseStarted;
    const challenge = this.challenge;
    const limit = policy.actionTimeoutSeconds * (challenge && challenge.startsWith("circle") ? 1.6 : 1);
    if (this.phase === "positioning" && elapsed > policy.positionTimeoutSeconds) return this.fail("Could not find a steady face inside the oval in time.");
    if (this.phase !== "positioning" && elapsed > limit) return this.fail("The challenge was not completed in time.");
    if (faces.length !== 1) {
      this.held = 0;
      if (this.phase !== "positioning" && faces.length > 1) return this.fail("A second face appeared during the challenge.");
      if (this.phase !== "positioning") return this.away(now);
      this.prompt = faces.length ? "multiple_faces" : "no_face";
      return;
    }
    const face = faces[0];
    const [width, height] = this.size;
    const guide = this.guide;
    const center = [(face.box.x + face.box.width / 2) / width, (face.box.y + face.box.height / 2) / height];
    const offset = Math.hypot((center[0] - guide.centerX) / guide.radiusX, (center[1] - guide.centerY) / guide.radiusY);
    const fill = face.box.width / width / (2 * guide.radiusX);
    this.face = {
      box: { x: round(face.box.x / width, 4), y: round(face.box.y / height, 4), width: round(face.box.width / width, 4), height: round(face.box.height / height, 4) },
      inOval: offset <= 0.6,
    };
    if (this.lastCenter && this.phase !== "positioning" && Math.hypot(center[0] - this.lastCenter[0], center[1] - this.lastCenter[1]) > 0.25)
      return this.fail("The face moved too fast or was replaced during the challenge.");
    this.lastCenter = center;
    const reading = { t: Math.round((now - this.created) * 1000), phase: this.phaseName, offset: round(offset, 2), fill: round(fill, 2) };
    for (const key of ["yaw", "pitch", "eyes", "smile", "mouth"]) if (face[key] !== null) reading[key] = round(face[key], 2);
    this.trace.push(reading);
    if (this.trace.length > 300) this.trace.splice(0, this.trace.length - 300);

    if (this.phase === "positioning") {
      if (face.yaw === null) { this.held = 0; this.prompt = "hold_still"; return; }
      if (fill < policy.minFaceFill) this.prompt = "move_closer";
      else if (fill > policy.maxFaceFill) this.prompt = "move_back";
      else if (offset > 0.3) this.prompt = "center";
      else if (!this.frontal(face)) this.prompt = "look_straight";
      else this.prompt = "hold_still";
      if (this.prompt !== "hold_still") { this.held = 0; return; }
      this.keepFrontal(frame, face, true);
      this.held += 1;
      if (this.held >= policy.holdReadings + 1) this.begin(0, now);
      return;
    }
    if (offset > 0.6 || fill < policy.minFaceFill * 0.7 || fill > policy.maxFaceFill * 1.25) return this.away(now);
    this.outside = false;
    this.outsideSince = null;
    if (this.phase === "challenge") this.step(face, frame, now);
    else if (this.phase === "final") {
      if (this.frontal(face)) {
        this.keepFrontal(frame, face, false);
        this.held += 1;
        this.prompt = "hold_still";
        if (this.held >= policy.holdReadings) { this.advance("checking", now); this.prompt = "checking"; }
      } else { this.held = 0; this.prompt = "look_straight"; }
    }
  }

  step(face, frame, now) {
    const policy = this.policy, challenge = this.challenge;
    const kind = challenge.split("-")[0];
    if (!this.armed) {
      if (this.neutral(kind, face)) {
        this.armed = true; this.held = 0; this.armedAt = now;
        this.baseline = { eyes: face.eyes, mouth: face.mouth };
        this.prompt = challenge;
      } else { this.held = 0; this.prompt = "relax"; }
      return;
    }
    this.prompt = challenge;
    let done = false;
    if (kind === "turn" && face.yaw !== null) {
      const degrees = challenge === "turn-left" ? face.yaw : -face.yaw;
      this.actionProgress = clamp(degrees / policy.turnDegrees);
      this.peak = Math.max(this.peak, degrees);
      done = this.hold(degrees >= policy.turnDegrees && Math.abs(face.pitch || 0) < policy.turnDegrees);
    } else if (kind === "look" && face.yaw !== null) {
      const degrees = challenge === "look-up" ? (face.pitch || 0) : -(face.pitch || 0);
      this.actionProgress = clamp(degrees / policy.lookDegrees);
      this.peak = Math.max(this.peak, degrees);
      done = this.hold(degrees >= policy.lookDegrees && Math.abs(face.yaw) < policy.turnDegrees);
    } else if (kind === "circle" && face.yaw !== null) {
      done = this.circleStep(challenge === "circle-clockwise", face);
    } else if (kind === "blink" && face.eyes !== null) {
      const base = this.baseline.eyes || policy.eyesOpen;
      if (face.eyes <= policy.eyesClosed || base - face.eyes >= policy.blinkDrop) {
        this.peak = Math.max(this.peak, 1 - face.eyes);
        this.actionProgress = 0.6;
      }
      done = this.actionProgress >= 0.6 && face.eyes >= Math.min(policy.eyesOpen, base - 0.1);
    } else if (kind === "smile" && face.smile !== null) {
      this.actionProgress = clamp(face.smile / policy.smile);
      this.peak = Math.max(this.peak, face.smile);
      done = this.hold(face.smile >= policy.smile);
    } else if (kind === "mouth" && face.mouth !== null) {
      const target = Math.max(policy.mouthOpen, (this.baseline.mouth || 0) + policy.mouthRise);
      this.actionProgress = clamp(face.mouth / target);
      this.peak = Math.max(this.peak, face.mouth);
      done = this.hold(face.mouth >= target);
    }
    if (!done) return;
    if ((now - this.armedAt) * 1000 < policy.minReactionMs) return this.fail("The response came faster than a person can react.");
    if (this.index === this.spotIndex) this.spotFrame = frame;
    this.results.push({ challenge, durationMs: Math.round((now - this.phaseStarted) * 1000), peak: round(this.peak, 2) });
    if (this.index + 1 < this.challenges.length) this.begin(this.index + 1, now);
    else { this.advance("final", now); this.prompt = "look_straight"; }
  }

  neutral(kind, face) {
    const policy = this.policy;
    if (MOVEMENTS.has(kind)) return this.frontal(face);
    if (kind === "blink") return (face.eyes || 0) >= policy.eyesOpen;
    if (kind === "smile") return face.smile !== null && face.smile < policy.smileNeutral;
    return face.mouth !== null && face.mouth < policy.mouthClosed;
  }

  frontal(face) {
    const degrees = this.policy.frontalDegrees;
    return face.yaw !== null && Math.abs(face.yaw) < degrees && Math.abs(face.pitch || 0) < degrees * 1.6;
  }

  circleStep(clockwise, face) {
    const t = this.policy.circleDegrees, yaw = face.yaw, pitch = face.pitch || 0;
    let sector;
    if (yaw >= t && Math.abs(pitch) < t * 1.5) sector = 0;
    else if (pitch >= t * 0.8 && Math.abs(yaw) < t * 1.8) sector = 1;
    else if (yaw <= -t && Math.abs(pitch) < t * 1.5) sector = 2;
    else if (pitch <= -t * 0.8 && Math.abs(yaw) < t * 1.8) sector = 3;
    else return false;
    const stepBy = clockwise ? 1 : 3;
    const last = this.circle.length ? this.circle[this.circle.length - 1] : null;
    if (last === null || sector === (last + stepBy) % 4) this.circle.push(sector);
    else if (sector !== last) this.circle = [sector];
    this.actionProgress = Math.max(0, this.circle.length - 1) / 3;
    return this.circle.length >= 4;
  }

  hold(condition) {
    this.held = condition ? this.held + 1 : 0;
    return this.held >= this.policy.holdReadings;
  }

  away(now) {
    if (this.outsideSince === null) this.outsideSince = now;
    this.outside = true; this.held = 0; this.prompt = "keep_in_oval";
    if (now - this.outsideSince > this.policy.outsideToleranceSeconds) this.fail("The face left the oval during the challenge.");
  }

  begin(index, now) {
    this.index = index; this.armed = false; this.circle = []; this.peak = 0; this.actionProgress = 0;
    this.advance("challenge", now);
    this.prompt = "relax";
  }

  advance(phase, now) { this.phase = phase; this.held = 0; this.phaseStarted = now; }

  keepFrontal(frame, face, start) {
    const yaw = Math.abs(face.yaw || 0);
    const slot = start ? this.startFrame : this.endFrame;
    if (slot === null || yaw < slot[1]) {
      if (start) this.startFrame = [frame, yaw];
      else this.endFrame = [frame, yaw];
    }
  }

  fail(reason) {
    if (this.failure === null) this.failure = reason;
    this.phase = "finished";
    this.prompt = "failed";
  }

  get phaseName() {
    if (this.phase === "challenge") return `${this.index + 1}-${this.challenge}` + (this.armed ? "" : "-neutral");
    return this.phase;
  }

  state() {
    const challenge = this.challenge;
    const closed = this.phase === "checking" || this.phase === "finished";
    return {
      sessionId: this.id,
      frameToken: closed ? null : this.frameToken,
      phase: this.phase,
      prompt: { code: this.prompt, text: PROMPTS[this.prompt] || "" },
      challenge: challenge === null ? null : { index: this.index, count: this.challenges.length, id: challenge, kind: challenge.split("-")[0], armed: this.armed },
      completed: this.results.length,
      count: this.challenges.length,
      progress: round(this.progress, 3),
      actionProgress: round(this.actionProgress, 3),
      outside: this.outside,
      guide: this.guide,
      face: this.face,
      failure: this.failure,
      readyToFinish: closed,
      expiresInSeconds: Math.max(0, Math.round(this.policy.sessionSeconds - (monotonic() - this.created))),
    };
  }
}

function scoreOf(response) {
  let score = ((response && response.result) || {}).score;
  if (score && typeof score === "object") score = score.value;
  return num(score);
}

/** JSON with sorted keys and no spaces, the same bytes Python's json.dumps(sort_keys=True) writes for these claims. */
function canonical(value) {
  if (Array.isArray(value)) return "[" + value.map(canonical).join(",") + "]";
  if (value && typeof value === "object") return "{" + Object.keys(value).sort().map((key) => JSON.stringify(key) + ":" + canonical(value[key])).join(",") + "}";
  return JSON.stringify(value);
}

/** Runs sessions for one product. `run(pipeline, request, parts)` executes an SDK request synchronously. */
class LivenessService {
  constructor(run, project, configPath) {
    this.run = run;
    this.policy = policyFrom(configPath);
    const models = (project.modelFiles || []).join(" ");
    this.capabilities = new Set(["turn", "look", "circle"]);
    if (models.includes("quality-s5")) this.capabilities.add("blink");
    if (models.includes("attributes-s7")) this.capabilities.add("smile");
    if (models.includes("landmarks/")) this.capabilities.add("mouth");
    this.deepfake = models.includes("deepfake/");
    this.sameFace = models.includes("recognition/");
    const configured = process.env.IDENTIXIA_LIVENESS_SECRET || readSection(configPath, "liveness").secret || "";
    if (configured && configured.length < 32) throw new Error("The liveness signing secret must be at least 32 characters");
    this.secret = configured ? Buffer.from(configured) : crypto.randomBytes(32);
    this.sessions = new Map();
    this.consumed = new Map();
  }

  static handles(operation) { return OPERATIONS.has(operation); }

  licenseStatus() {
    try {
      return this.run("face.analyze.v1", { schema: "ix.face/1", operation: "getLicenseStatus", input: {} }, {}) || {};
    } catch {
      return {};
    }
  }

  allowedCapabilities() {
    const status = this.licenseStatus().result || {};
    const features = new Set(status.permissions?.features || []);
    const operations = new Set(status.permissions?.operations || []);
    const caps = new Set(this.capabilities);
    if (status.active) {
      if (!features.has("quality") && !operations.has("assessFaceQuality")) caps.delete("blink");
      if (!features.has("smile")) caps.delete("smile");
      if (!operations.has("getFaceLandmarks")) caps.delete("mouth");
      if (!operations.has("estimateHeadPose")) {
        caps.delete("turn");
        caps.delete("look");
        caps.delete("circle");
      }
    }
    return caps;
  }

  /** `binding` identifies the caller (for example a hash of address, user agent, and credentials). */
  handle(request, binding) {
    const operation = request.operation;
    try {
      const status = this.licenseStatus().result || {};
      if (!status.active) throw new LivenessError("not_licensed", "license is not active");
      const allowed = status.permissions?.operations || [];
      if (allowed.length && !allowed.includes(operation)) throw new LivenessError("license", "this operation is not licensed");
      let result;
      if (operation === "startLivenessChallenge") result = this.start(binding);
      else if (operation === "submitLivenessFrame") result = this.submit(request.input || {}, binding);
      else if (operation === "finishLivenessChallenge") result = this.finish(request.input || {}, request.options || {}, binding);
      else result = this.verify(request.input || {}, request.options || {});
      return { schema: "ix.face/1", operation, metadata: { status: 0, state: "completed" }, result, error: null };
    } catch (error) {
      if (!(error instanceof LivenessError)) throw error;
      return { schema: "ix.face/1", operation, metadata: { status: -1, state: "error" }, result: null,
        error: { code: error.code, message: error.message, retryable: error.retryable } };
    }
  }

  start(binding) {
    this.expire();
    if (this.sessions.size >= this.policy.maxSessions) throw new LivenessError("busy", "Too many liveness sessions are running; try again shortly.", true);
    const session = new Session(this.policy, this.allowedCapabilities(), binding);
    this.sessions.set(session.id, session);
    const state = session.state();
    state.guide = ovalGuide(640, 480);
    state.frame = { format: "jpeg", minSide: this.policy.minFrameSide, maxSide: this.policy.maxFrameSide, maxBytes: this.policy.maxFrameBytes,
      minIntervalMs: this.policy.minFrameIntervalMs, recommendedWidth: 640 };
    state.policy = publicPolicy(this.policy);
    return state;
  }

  submit(data, binding) {
    const session = this.session(data.sessionId, binding);
    const frame = data.frame || {};
    const encoded = typeof frame === "object" ? frame.base64 : null;
    if (typeof encoded !== "string" || !encoded) throw new LivenessError("invalid_frame", "input.frame.base64 must hold a JPEG or PNG frame");
    if (encoded.length > Math.floor(this.policy.maxFrameBytes * 4 / 3) + 4)
      throw new LivenessError("invalid_frame", `A frame must be at most ${Math.floor(this.policy.maxFrameBytes / 1024)} KB`);
    if (encoded.length % 4 !== 0 || !/^[A-Za-z0-9+/]*={0,2}$/.test(encoded)) throw new LivenessError("invalid_frame", "input.frame.base64 is not valid base64");
    const image = Buffer.from(encoded, "base64");
    if (session.busy) throw new LivenessError("rate_limited", "Wait for each response before sending the next frame.", true);
    session.busy = true;
    try {
      if (!safeEqual(data.frameToken || "", session.frameToken)) {
        session.fail("A frame arrived out of order or was replayed.");
        throw new LivenessError("session_closed", session.failure);
      }
      if (session.phase === "checking" || session.phase === "finished")
        throw new LivenessError("session_closed", session.failure || "Every challenge is done; finish the session.");
      const now = monotonic();
      if (now - session.created > this.policy.sessionSeconds) {
        session.fail("The session expired.");
        throw new LivenessError("session_closed", session.failure);
      }
      session.accept(image, now);
      session.update(this.measure(image, session.needs), image, now);
      session.frameToken = token();
      return session.state();
    } finally {
      session.busy = false;
    }
  }

  finish(data, options, binding) {
    const session = this.session(data.sessionId, binding);
    if (session.busy) throw new LivenessError("rate_limited", "Wait for the last frame's response before finishing.", true);
    this.sessions.delete(session.id);
    if (options.cancel) session.fail(String(options.reason || "Cancelled by the user.").slice(0, 200));
    else if (session.phase !== "checking" && session.phase !== "finished") session.fail("The session was finished before every challenge was done.");
    const checks = {};
    const scores = [];
    if (session.failure === null) {
      const frames = [session.startFrame && session.startFrame[0], session.spotFrame, session.endFrame && session.endFrame[0]].filter(Boolean);
      for (const frame of frames) {
        const score = scoreOf(this.run(LIVENESS, { operation: "detectPresentationAttack", input: { media: { image: { part: "photo" } } },
          options: { policy: "liveness.passive.v1", faceSelection: "largest" } }, { photo: frame }));
        if (score === null) { session.fail("The passive liveness check could not measure a frame."); break; }
        scores.push(score);
      }
      checks.passive = { frames: frames.length, scores: scores.map((s) => round(s, 4)), threshold: this.policy.threshold };
      if (session.failure === null && this.deepfake && session.endFrame) {
        const score = scoreOf(this.run(LIVENESS, { operation: "detectDeepfake", input: { media: { image: { part: "photo" } } }, options: { captureSource: "camera" } },
          { photo: session.endFrame[0] }));
        checks.deepfake = { score: score === null ? null : round(score, 4), threshold: this.policy.deepfakeThreshold };
      }
      if (session.failure === null && this.sameFace && session.startFrame && session.endFrame) {
        const response = this.run(IDENTITY, { operation: "compareFaces", input: { probe: { image: { part: "photo" } }, reference: { image: { part: "portrait" } } } },
          { photo: session.startFrame[0], portrait: session.endFrame[0] });
        const similarity = num((((response && response.result) || {}).similarityScore || {}).value);
        checks.sameFace = { similarity, threshold: this.policy.sameFaceThreshold };
        if (similarity === null || similarity < this.policy.sameFaceThreshold) session.fail("The face at the end of the challenge is not the face at the start.");
      }
    }
    const passive = (checks.passive && checks.passive.scores) || [];
    const deepfake = checks.deepfake ? checks.deepfake.score : null;
    const spoof = session.failure === null && (!passive.length || Math.min(...passive) < this.policy.threshold
      || (deepfake !== null && deepfake > this.policy.deepfakeThreshold));
    const status = session.failure ? "failed" : spoof ? "spoof" : "live";
    const reason = session.failure || (spoof ? "The passive liveness check found signs of a presentation attack." : "Every challenge and the passive liveness check passed.");
    const score = scores.length ? round(Math.min(...scores), 4) : null;
    const issued = Math.floor(Date.now() / 1000);
    const claims = { v: 1, iss: "identixia", typ: "liveness", sid: session.id, status, live: status === "live", score,
      challenges: session.challenges, completed: session.results.length, iat: issued, exp: issued + Math.trunc(this.policy.resultTtlSeconds) };
    const result = { sessionId: session.id, status, live: status === "live", reason, score, token: this.sign(claims), expiresAt: claims.exp, checks,
      report: { durationMs: Math.round((monotonic() - session.created) * 1000), challenges: session.challenges, completed: session.results,
        frames: session.frames, policy: publicPolicy(this.policy), trace: session.trace.slice(-120) } };
    if (options.returnSelfie && status === "live" && session.endFrame)
      result.selfie = { base64: session.endFrame[0].toString("base64"), format: imageSize(session.endFrame[0])[0] };
    return result;
  }

  verify(data, options) {
    const value = data.token;
    if (typeof value !== "string") throw new LivenessError("argument", "input.token must be a liveness result token");
    const parts = value.split(".");
    if (parts.length !== 3 || parts[0] !== TOKEN_PREFIX || !/^[A-Za-z0-9_-]+$/.test(parts[1]) || !/^[A-Za-z0-9_-]+$/.test(parts[2]))
      return { valid: false, reason: "malformed" };
    const expected = crypto.createHmac("sha256", this.secret).update(`${parts[0]}.${parts[1]}`).digest();
    const signature = Buffer.from(parts[2], "base64url");
    if (signature.length !== expected.length || !crypto.timingSafeEqual(signature, expected)) return { valid: false, reason: "signature" };
    let claims;
    try { claims = JSON.parse(Buffer.from(parts[1], "base64url").toString("utf8")); } catch { return { valid: false, reason: "malformed" }; }
    const now = Date.now() / 1000;
    if ((claims.exp || 0) < now) return { valid: false, reason: "expired", claims };
    for (const [sid, until] of this.consumed) if (until < now) this.consumed.delete(sid);
    if (this.consumed.has(claims.sid)) return { valid: false, reason: "consumed", claims };
    if (options.consume) this.consumed.set(claims.sid, claims.exp);
    return { valid: true, claims };
  }

  session(sessionId, binding) {
    if (typeof sessionId !== "string") throw new LivenessError("argument", "input.sessionId is required");
    this.expire();
    const session = this.sessions.get(sessionId);
    if (!session || !safeEqual(session.binding, binding)) throw new LivenessError("session_not_found", "The liveness session does not exist or has expired");
    return session;
  }

  expire() {
    const now = monotonic();
    for (const [sid, session] of this.sessions) if (now - session.created > this.policy.sessionSeconds + 30) this.sessions.delete(sid);
  }

  measure(image, needs) {
    const fields = ["faces.boundingBox", "faces.headPose"];
    if (needs.has("eyes")) fields.push("faces.quality.eyesClosed");
    if (needs.has("smile")) fields.push("faces.attributes.smile");
    if (needs.has("mouth")) fields.push("faces.landmarks");
    const response = this.run(ANALYZE, { operation: "analyzeFaces", input: { media: { image: { part: "photo" } } }, options: { maxFaces: 3 }, fields }, { photo: image });
    if (response.error) {
      const code = response.error.code || "";
      if (code === "no_face" || code === "face_not_found") return [];
      throw new LivenessError("analysis_failed", response.error.message || "The frame could not be analyzed", true);
    }
    return signalsOf(response.result || {});
  }

  sign(claims) {
    const body = b64url(canonical(claims));
    const signature = crypto.createHmac("sha256", this.secret).update(`${TOKEN_PREFIX}.${body}`).digest();
    return `${TOKEN_PREFIX}.${body}.${b64url(signature)}`;
  }
}

/** A stable identifier of the caller a session is bound to. */
function binding(address, userAgent, authorization) {
  return crypto.createHash("sha256").update(`${address || ""}|${userAgent || ""}|${authorization || ""}`).digest("hex");
}

module.exports = { LivenessService, LivenessError, Session, binding, ovalGuide, signalsOf, imageSize, readSection, OPERATIONS };
