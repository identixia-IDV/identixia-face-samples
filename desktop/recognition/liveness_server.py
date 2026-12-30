"""Server-verified active liveness for web and remote clients.

The browser or app only streams camera frames. The server draws the challenges, measures every frame
itself, runs the state machine, checks the passive liveness of frames it chooses, and signs the verdict.
Nothing the client reports about the face is trusted.

Operations, sent to POST /execute like every other operation:

    startLivenessChallenge   {}                                          -> sessionId, frameToken, guide
    submitLivenessFrame      {input: {sessionId, frameToken, frame: {base64}}} -> prompt, progress, next frameToken
    finishLivenessChallenge  {input: {sessionId}, options: {returnSelfie}}   -> verdict, signed result token
    verifyLivenessResult     {input: {token}, options: {consume}}             -> valid, claims

Defenses: unguessable session ids bound to the caller; a frame token that changes with every frame, so frames
are accepted only in order and only once; server-side clocks for every time limit; frame size, dimension, and
rate limits; rejection of repeated frames; a fixed frame size per session; randomized challenge order and
direction revealed one at a time; a neutral face before each action; one face, kept inside the oval, with no
jumps; passive liveness on the start, end, and a randomly chosen challenge frame; deepfake and same-face
checks when the product has those models; and an HMAC-signed, expiring, optionally single-use result.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import math
import os
import secrets
import struct
import threading
import time
from dataclasses import dataclass, field, fields as dataclass_fields
from pathlib import Path

KINDS = ["turn", "look", "circle", "blink", "smile", "mouth"]
MOVEMENTS = {"turn", "look", "circle"}
OPERATIONS = {"startLivenessChallenge", "submitLivenessFrame", "finishLivenessChallenge", "verifyLivenessResult"}
TOKEN_PREFIX = "ixl1"

PROMPTS = {
    "no_face": "Place your face inside the oval",
    "multiple_faces": "Only one person should be in view",
    "move_closer": "Move closer",
    "move_back": "Move a little farther away",
    "center": "Center your face in the oval",
    "keep_in_oval": "Keep your face inside the oval",
    "look_straight": "Look straight at the screen",
    "hold_still": "Hold still",
    "relax": "Relax your face and look straight ahead",
    "turn-left": "Slowly turn your head to the left",
    "turn-right": "Slowly turn your head to the right",
    "look-up": "Slowly look up",
    "look-down": "Slowly look down",
    "circle-clockwise": "Slowly move your head in a circle",
    "circle-counterclockwise": "Slowly move your head in a circle",
    "blink": "Blink your eyes",
    "smile": "Smile",
    "mouth": "Open your mouth",
    "checking": "Verifying…",
    "failed": "The check could not be completed",
}


class LivenessError(ValueError):
    """A request the service rejects. `code` is stable; `retryable` tells the client whether to send again."""

    def __init__(self, code: str, message: str, retryable: bool = False):
        super().__init__(message)
        self.code = code
        self.retryable = retryable


@dataclass
class Policy:
    """The active liveness policy. config.yaml sets it under `liveness:`; clients cannot change it."""
    threshold: float = 0.5
    actions: int = 3
    challenges: list = field(default_factory=lambda: list(KINDS))
    turnDegrees: float = 22.0
    lookDegrees: float = 14.0
    circleDegrees: float = 12.0
    frontalDegrees: float = 12.0
    positionTimeoutSeconds: float = 20.0
    actionTimeoutSeconds: float = 8.0
    sameFaceThreshold: float = 0.7
    # Expression thresholds. Eye openness is 1 minus the SDK's eyesClosed; mouth openness is the inner lip gap
    # over the mouth width. Blinks and open mouths are also measured against the person's own neutral face.
    eyesClosed: float = 0.4
    eyesOpen: float = 0.6
    blinkDrop: float = 0.3
    smile: float = 0.7
    smileNeutral: float = 0.4
    mouthOpen: float = 0.35
    mouthClosed: float = 0.3
    mouthRise: float = 0.12
    holdReadings: int = 2
    outsideToleranceSeconds: float = 1.5
    minFaceFill: float = 0.55
    maxFaceFill: float = 1.05
    # Session security.
    sessionSeconds: float = 120.0
    maxFrames: int = 900
    minFrameIntervalMs: float = 60.0
    maxFrameBytes: int = 2 * 1024 * 1024
    minFrameSide: int = 240
    maxFrameSide: int = 1920
    minReactionMs: float = 250.0
    maxRepeatedFrames: int = 10
    maxSessions: int = 256
    resultTtlSeconds: float = 600.0
    deepfakeThreshold: float = 0.5

    @classmethod
    def from_config(cls, path: Path) -> "Policy":
        values = read_section(path, "liveness")
        policy = cls()
        for item in dataclass_fields(cls):
            if item.name not in values:
                continue
            value = values[item.name]
            current = getattr(policy, item.name)
            try:
                if isinstance(current, list):
                    chosen = [kind for kind in (value if isinstance(value, list) else [value]) if kind in KINDS]
                    if chosen:
                        setattr(policy, item.name, chosen)
                elif isinstance(current, int) and not isinstance(current, bool):
                    setattr(policy, item.name, int(float(value)))
                else:
                    setattr(policy, item.name, float(value))
            except (TypeError, ValueError):
                raise SystemExit(f"config.yaml liveness.{item.name} must be a number") from None
        policy.actions = max(1, min(policy.actions, 6))
        return policy

    def public(self) -> dict:
        return {"actions": self.actions, "challenges": self.challenges, "threshold": self.threshold,
                "turnDegrees": self.turnDegrees, "lookDegrees": self.lookDegrees, "circleDegrees": self.circleDegrees,
                "frontalDegrees": self.frontalDegrees, "positionTimeoutSeconds": self.positionTimeoutSeconds,
                "actionTimeoutSeconds": self.actionTimeoutSeconds, "sameFaceThreshold": self.sameFaceThreshold}


def read_section(path: Path, section: str) -> dict:
    """The flat `key: value` and `key: [a, b]` entries of one top-level section of a config.yaml."""
    if not path.is_file():
        return {}
    values, current = {}, None
    for raw in path.read_text().splitlines():
        line = raw.split(" #", 1)[0].rstrip()
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line.startswith(" "):
            current = line.split(":", 1)[0].strip()
            continue
        if current != section or ":" not in line:
            continue
        key, value = (part.strip() for part in line.split(":", 1))
        value = value.strip("\"'")
        if value.startswith("[") and value.endswith("]"):
            values[key] = [item.strip().strip("\"'") for item in value[1:-1].split(",") if item.strip()]
        else:
            values[key] = value
    return values


def image_size(data: bytes) -> tuple[str, int, int]:
    """The format, width, and height of a JPEG or PNG, read from its header."""
    if data[:8] == b"\x89PNG\r\n\x1a\n" and len(data) >= 24 and data[12:16] == b"IHDR":
        width, height = struct.unpack(">II", data[16:24])
        return "png", width, height
    if data[:2] == b"\xff\xd8":
        index = 2
        while index + 9 < len(data):
            if data[index] != 0xFF:
                index += 1
                continue
            marker = data[index + 1]
            if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7 or marker == 0xFF:
                index += 1 if marker == 0xFF else 2
                continue
            length = struct.unpack(">H", data[index + 2:index + 4])[0]
            if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                height, width = struct.unpack(">HH", data[index + 5:index + 9])
                return "jpeg", width, height
            index += 2 + length
    raise LivenessError("invalid_frame", "A frame must be a JPEG or PNG image")


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def unb64url(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


@dataclass
class Signals:
    box: dict
    yaw: float | None = None
    pitch: float | None = None
    eyes: float | None = None
    smile: float | None = None
    mouth: float | None = None


def signals_of(result: dict) -> list[Signals]:
    faces = []
    for face in (result or {}).get("faces") or []:
        box = face.get("boundingBox")
        if not box:
            continue
        pose = face.get("headPose") or (face.get("quality") or {}).get("angles") or {}
        closed = (face.get("quality") or {}).get("eyesClosed") or {}
        closed_values = [v for v in (closed.get("left"), closed.get("right")) if isinstance(v, (int, float))]
        smile = ((face.get("attributes") or {}).get("smile") or {}).get("score")
        faces.append(Signals(
            box=box,
            yaw=pose.get("yaw") if isinstance(pose.get("yaw"), (int, float)) else None,
            pitch=pose.get("pitch") if isinstance(pose.get("pitch"), (int, float)) else 0.0,
            eyes=1 - sum(closed_values) / len(closed_values) if closed_values else None,
            smile=smile if isinstance(smile, (int, float)) else None,
            mouth=mouth_openness(face),
        ))
    return faces


def mouth_openness(face: dict) -> float | None:
    """The inner lip gap over the mouth width, from the server.29 or mobile.29 points 22 to 26."""
    points = ((face.get("landmarks") or {}).get("points")) or []
    if len(points) < 27:
        return None
    left, right, upper, lower = points[22], points[23], points[25], points[26]
    width = math.hypot(right["x"] - left["x"], right["y"] - left["y"])
    if width < 1:
        return None
    return math.hypot(lower["x"] - upper["x"], lower["y"] - upper["y"]) / width


class Session:
    """One server-side active liveness session."""

    def __init__(self, policy: Policy, capabilities: set[str], binding: str):
        self.policy = policy
        self.id = secrets.token_urlsafe(24)
        self.binding = binding
        self.frame_token = secrets.token_urlsafe(24)
        self.created = time.monotonic()
        self.created_wall = time.time()
        self.challenges = self.plan(capabilities)
        self.phase = "positioning"
        self.index = 0
        self.armed = False
        self.prompt = "no_face"
        self.failure: str | None = None
        self.action_progress = 0.0
        self.outside = False
        self.held = 0
        self.phase_started = self.created
        self.armed_at = 0.0
        self.outside_since: float | None = None
        self.last_center: tuple[float, float] | None = None
        self.last_frame_at = 0.0
        self.frames = 0
        self.repeats = 0
        self.hashes: set[bytes] = set()
        self.size: tuple[int, int] | None = None
        self.guide: dict | None = None
        self.start_frame: tuple[bytes, float] | None = None
        self.end_frame: tuple[bytes, float] | None = None
        self.spot_index = secrets.randbelow(len(self.challenges))
        self.spot_frame: bytes | None = None
        self.baseline: dict[str, float] = {}
        self.circle: list[int] = []
        self.peak = 0.0
        self.results: list[dict] = []
        self.trace: list[dict] = []
        self.face: dict | None = None
        self.lock = threading.Lock()

    # Challenge plan --------------------------------------------------------------------------------------------

    def plan(self, capabilities: set[str]) -> list[str]:
        policy = self.policy
        kinds = [kind for kind in KINDS if kind in policy.challenges and kind in capabilities] or ["turn"]
        movement = [kind for kind in kinds if kind in MOVEMENTS]
        expression = [kind for kind in kinds if kind not in MOVEMENTS]
        drawn: list[str] = []
        if policy.actions >= 2 and movement and expression:
            drawn += [secrets.choice(movement), secrets.choice(expression)]
        while len(drawn) < policy.actions:
            options = [kind for kind in kinds if kind not in drawn] or kinds
            drawn.append(secrets.choice(options))
        for i in range(len(drawn) - 1, 0, -1):
            j = secrets.randbelow(i + 1)
            drawn[i], drawn[j] = drawn[j], drawn[i]
        for i in range(1, len(drawn)):
            if drawn[i] == drawn[i - 1]:
                j = next((k for k, kind in enumerate(drawn) if kind != drawn[i] and (k == 0 or drawn[k - 1] != drawn[i])), None)
                if j is not None:
                    drawn[i], drawn[j] = drawn[j], drawn[i]
        left, up = secrets.randbelow(2) == 0, secrets.randbelow(2) == 0
        plan = []
        for kind in drawn:
            if kind == "turn":
                plan.append("turn-left" if left else "turn-right")
                left = not left
            elif kind == "look":
                plan.append("look-up" if up else "look-down")
                up = not up
            elif kind == "circle":
                plan.append("circle-clockwise" if secrets.randbelow(2) else "circle-counterclockwise")
            else:
                plan.append(kind)
        return plan

    @property
    def challenge(self) -> str | None:
        return self.challenges[self.index] if self.phase == "challenge" else None

    @property
    def needs(self) -> set[str]:
        challenge = self.challenge
        if challenge is None or not self.armed and challenge.split("-")[0] in MOVEMENTS:
            return {"pose"}
        kind = challenge.split("-")[0]
        return {"pose", {"blink": "eyes", "smile": "smile", "mouth": "mouth"}.get(kind, "pose")}

    @property
    def progress(self) -> float:
        steps = len(self.challenges) + 1
        if self.phase == "positioning":
            return 0.0
        if self.phase == "challenge":
            return (self.index + self.action_progress) / steps
        if self.phase == "final":
            return len(self.challenges) / steps
        return 1.0

    # Frames ----------------------------------------------------------------------------------------------------

    def accept(self, data: bytes, now: float) -> tuple[int, int]:
        """Checks a frame before any analysis; raises for frames that must not be measured."""
        policy = self.policy
        if self.frames >= policy.maxFrames:
            self.fail("The session received too many frames.")
            raise LivenessError("session_closed", self.failure)
        if self.last_frame_at and (now - self.last_frame_at) * 1000 < policy.minFrameIntervalMs:
            raise LivenessError("rate_limited", "Frames are arriving too fast; wait for each response before sending the next frame.", retryable=True)
        if len(data) > policy.maxFrameBytes:
            raise LivenessError("invalid_frame", f"A frame must be at most {policy.maxFrameBytes // 1024} KB")
        _, width, height = image_size(data)
        if min(width, height) < policy.minFrameSide or max(width, height) > policy.maxFrameSide:
            raise LivenessError("invalid_frame", f"Frame sides must be between {policy.minFrameSide} and {policy.maxFrameSide} pixels")
        if self.size is None:
            self.size = (width, height)
            self.guide = oval_guide(width, height)
        elif self.size != (width, height):
            self.fail("The camera changed during the session.")
            raise LivenessError("session_closed", self.failure)
        digest = hashlib.sha256(data).digest()
        if digest in self.hashes:
            # A stalled camera repeats a frame now and then; a stream of repeats is a replayed or injected feed.
            self.repeats += 1
            if self.repeats >= policy.maxRepeatedFrames:
                self.fail("The camera kept sending the same frame.")
                raise LivenessError("session_closed", self.failure)
            raise LivenessError("duplicate_frame", "This frame was already sent; send the next camera frame.", retryable=True)
        self.hashes.add(digest)
        self.frames += 1
        self.last_frame_at = now
        return width, height

    def update(self, faces: list[Signals], frame: bytes, now: float) -> None:
        policy = self.policy
        if self.failure or self.phase in ("checking", "finished"):
            return
        self.face = None
        elapsed = now - self.phase_started
        challenge = self.challenge
        limit = policy.actionTimeoutSeconds * (1.6 if challenge and challenge.startswith("circle") else 1.0)
        if self.phase == "positioning" and elapsed > policy.positionTimeoutSeconds:
            return self.fail("Could not find a steady face inside the oval in time.")
        if self.phase != "positioning" and elapsed > limit:
            return self.fail("The challenge was not completed in time.")
        if len(faces) != 1:
            self.held = 0
            if self.phase != "positioning" and len(faces) > 1:
                return self.fail("A second face appeared during the challenge.")
            if self.phase != "positioning":
                return self.away(now)
            self.prompt = "no_face" if not faces else "multiple_faces"
            return
        face = faces[0]
        width, height = self.size
        guide = self.guide
        center = ((face.box["x"] + face.box["width"] / 2) / width, (face.box["y"] + face.box["height"] / 2) / height)
        offset = math.hypot((center[0] - guide["centerX"]) / guide["radiusX"], (center[1] - guide["centerY"]) / guide["radiusY"])
        fill = face.box["width"] / width / (2 * guide["radiusX"])
        self.face = {"box": {"x": round(face.box["x"] / width, 4), "y": round(face.box["y"] / height, 4),
                             "width": round(face.box["width"] / width, 4), "height": round(face.box["height"] / height, 4)},
                     "inOval": offset <= 0.6}
        if self.last_center and self.phase != "positioning" and math.dist(center, self.last_center) > 0.25:
            return self.fail("The face moved too fast or was replaced during the challenge.")
        self.last_center = center
        reading = {"t": round((now - self.created) * 1000), "phase": self.phase_name, "offset": round(offset, 2), "fill": round(fill, 2)}
        for key in ("yaw", "pitch", "eyes", "smile", "mouth"):
            value = getattr(face, key)
            if value is not None:
                reading[key] = round(value, 2)
        self.trace.append(reading)
        del self.trace[:-300]

        if self.phase == "positioning":
            if face.yaw is None:
                self.held, self.prompt = 0, "hold_still"
                return
            if fill < policy.minFaceFill:
                self.prompt = "move_closer"
            elif fill > policy.maxFaceFill:
                self.prompt = "move_back"
            elif offset > 0.3:
                self.prompt = "center"
            elif not self.frontal(face):
                self.prompt = "look_straight"
            else:
                self.prompt = "hold_still"
            if self.prompt != "hold_still":
                self.held = 0
                return
            self.keep_frontal(frame, face, start=True)
            self.held += 1
            if self.held >= policy.holdReadings + 1:
                self.begin(0, now)
            return

        if offset > 0.6 or fill < policy.minFaceFill * 0.7 or fill > policy.maxFaceFill * 1.25:
            return self.away(now)
        self.outside, self.outside_since = False, None
        if self.phase == "challenge":
            self.step(face, frame, now)
        elif self.phase == "final":
            if self.frontal(face):
                self.keep_frontal(frame, face, start=False)
                self.held += 1
                self.prompt = "hold_still"
                if self.held >= policy.holdReadings:
                    self.advance("checking", now)
                    self.prompt = "checking"
            else:
                self.held, self.prompt = 0, "look_straight"

    def step(self, face: Signals, frame: bytes, now: float) -> None:
        policy, challenge = self.policy, self.challenge
        kind = challenge.split("-")[0]
        if not self.armed:
            if self.neutral(kind, face):
                self.armed, self.held, self.armed_at = True, 0, now
                self.baseline = {"eyes": face.eyes, "mouth": face.mouth}
                self.prompt = challenge
            else:
                self.held, self.prompt = 0, "relax"
            return
        self.prompt = challenge
        done = False
        if kind == "turn" and face.yaw is not None:
            degrees = face.yaw if challenge == "turn-left" else -face.yaw
            self.action_progress = clamp(degrees / policy.turnDegrees)
            self.peak = max(self.peak, degrees)
            done = self.hold(degrees >= policy.turnDegrees and abs(face.pitch or 0) < policy.turnDegrees)
        elif kind == "look" and face.yaw is not None:
            degrees = (face.pitch or 0) if challenge == "look-up" else -(face.pitch or 0)
            self.action_progress = clamp(degrees / policy.lookDegrees)
            self.peak = max(self.peak, degrees)
            done = self.hold(degrees >= policy.lookDegrees and abs(face.yaw) < policy.turnDegrees)
        elif kind == "circle" and face.yaw is not None:
            done = self.circle_step(challenge == "circle-clockwise", face)
        elif kind == "blink" and face.eyes is not None:
            base = self.baseline.get("eyes") or policy.eyesOpen
            if face.eyes <= policy.eyesClosed or base - face.eyes >= policy.blinkDrop:
                self.peak = max(self.peak, 1 - face.eyes)
                self.action_progress = 0.6
            done = self.action_progress >= 0.6 and face.eyes >= min(policy.eyesOpen, base - 0.1)
        elif kind == "smile" and face.smile is not None:
            self.action_progress = clamp(face.smile / policy.smile)
            self.peak = max(self.peak, face.smile)
            done = self.hold(face.smile >= policy.smile)
        elif kind == "mouth" and face.mouth is not None:
            target = max(policy.mouthOpen, (self.baseline.get("mouth") or 0) + policy.mouthRise)
            self.action_progress = clamp(face.mouth / target)
            self.peak = max(self.peak, face.mouth)
            done = self.hold(face.mouth >= target)
        if not done:
            return
        reaction = (now - self.armed_at) * 1000
        if reaction < policy.minReactionMs:
            return self.fail("The response came faster than a person can react.")
        if self.index == self.spot_index:
            self.spot_frame = frame
        self.results.append({"challenge": challenge, "durationMs": round((now - self.phase_started) * 1000), "peak": round(self.peak, 2)})
        if self.index + 1 < len(self.challenges):
            self.begin(self.index + 1, now)
        else:
            self.advance("final", now)
            self.prompt = "look_straight"

    def neutral(self, kind: str, face: Signals) -> bool:
        policy = self.policy
        if kind in MOVEMENTS:
            return self.frontal(face)
        if kind == "blink":
            return (face.eyes or 0) >= policy.eyesOpen
        if kind == "smile":
            return face.smile is not None and face.smile < policy.smileNeutral
        return face.mouth is not None and face.mouth < policy.mouthClosed

    def frontal(self, face: Signals) -> bool:
        degrees = self.policy.frontalDegrees
        return face.yaw is not None and abs(face.yaw) < degrees and abs(face.pitch or 0) < degrees * 1.6

    def circle_step(self, clockwise: bool, face: Signals) -> bool:
        t, yaw, pitch = self.policy.circleDegrees, face.yaw, face.pitch or 0
        if yaw >= t and abs(pitch) < t * 1.5:
            sector = 0
        elif pitch >= t * 0.8 and abs(yaw) < t * 1.8:
            sector = 1
        elif yaw <= -t and abs(pitch) < t * 1.5:
            sector = 2
        elif pitch <= -t * 0.8 and abs(yaw) < t * 1.8:
            sector = 3
        else:
            return False
        step = 1 if clockwise else 3
        last = self.circle[-1] if self.circle else None
        if last is None:
            self.circle.append(sector)
        elif sector == (last + step) % 4:
            self.circle.append(sector)
        elif sector != last:
            self.circle = [sector]
        self.action_progress = max(0, len(self.circle) - 1) / 3
        return len(self.circle) >= 4

    def hold(self, condition: bool) -> bool:
        self.held = self.held + 1 if condition else 0
        return self.held >= self.policy.holdReadings

    def away(self, now: float) -> None:
        if self.outside_since is None:
            self.outside_since = now
        self.outside, self.held, self.prompt = True, 0, "keep_in_oval"
        if now - self.outside_since > self.policy.outsideToleranceSeconds:
            self.fail("The face left the oval during the challenge.")

    def begin(self, index: int, now: float) -> None:
        self.index, self.armed, self.circle, self.peak, self.action_progress = index, False, [], 0.0, 0.0
        self.advance("challenge", now)
        self.prompt = "relax"

    def advance(self, phase: str, now: float) -> None:
        self.phase, self.held, self.phase_started = phase, 0, now

    def keep_frontal(self, frame: bytes, face: Signals, start: bool) -> None:
        yaw = abs(face.yaw or 0)
        slot = self.start_frame if start else self.end_frame
        if slot is None or yaw < slot[1]:
            if start:
                self.start_frame = (frame, yaw)
            else:
                self.end_frame = (frame, yaw)

    def fail(self, reason: str) -> None:
        if self.failure is None:
            self.failure = reason
        self.phase, self.prompt = "finished", "failed"

    @property
    def phase_name(self) -> str:
        if self.phase == "challenge":
            return f"{self.index + 1}-{self.challenge}" + ("" if self.armed else "-neutral")
        return self.phase

    def state(self) -> dict:
        challenge = self.challenge
        return {
            "sessionId": self.id,
            "frameToken": self.frame_token if self.phase not in ("checking", "finished") else None,
            "phase": self.phase,
            "prompt": {"code": self.prompt, "text": PROMPTS.get(self.prompt, "")},
            "challenge": None if challenge is None else {"index": self.index, "count": len(self.challenges), "id": challenge,
                                                         "kind": challenge.split("-")[0], "armed": self.armed},
            "completed": len(self.results),
            "count": len(self.challenges),
            "progress": round(self.progress, 3),
            "actionProgress": round(self.action_progress, 3),
            "outside": self.outside,
            "guide": self.guide,
            "face": self.face,
            "failure": self.failure,
            "readyToFinish": self.phase in ("checking", "finished"),
            "expiresInSeconds": max(0, round(self.policy.sessionSeconds - (time.monotonic() - self.created))),
        }


def oval_guide(width: int, height: int) -> dict:
    """The oval in frame shares: the same face-shaped guide used by the native apps."""
    oval_height = min(height * 0.72, width * 0.82 / 0.75)
    oval_width = oval_height * 0.75
    return {"centerX": 0.5, "centerY": round((height * 0.08 + oval_height / 2) / height, 4), "radiusX": round(oval_width / 2 / width, 4), "radiusY": round(oval_height / 2 / height, 4)}


def clamp(value: float) -> float:
    return max(0.0, min(1.0, value))


class LivenessService:
    """Runs sessions for one product. `run(pipeline, request, parts)` executes an SDK request."""

    ANALYZE, LIVENESS, IDENTITY = "face.analyze.v1", "face.liveness.v1", "face.identity.method3.v1"

    def __init__(self, run, project: dict, config_path: Path):
        self.run = run
        self.policy = Policy.from_config(config_path)
        models = " ".join(project.get("modelFiles", []))
        self.capabilities = {"turn", "look", "circle"}
        if "quality-s5" in models:
            self.capabilities.add("blink")
        if "attributes-s7" in models:
            self.capabilities.add("smile")
        if "landmarks/" in models:
            self.capabilities.add("mouth")
        self.deepfake = "deepfake/" in models
        self.same_face = "recognition/" in models
        self.secret = self.load_secret(config_path)
        self.sessions: dict[str, Session] = {}
        self.consumed: dict[str, float] = {}
        self.lock = threading.Lock()

    @staticmethod
    def load_secret(config_path: Path) -> bytes:
        value = os.environ.get("IDENTIXIA_LIVENESS_SECRET") or read_section(config_path, "liveness").get("secret", "")
        if value:
            if len(value) < 32:
                raise SystemExit("The liveness signing secret must be at least 32 characters")
            return value.encode()
        return secrets.token_bytes(32)

    def handle(self, request: dict, binding: str) -> dict:
        operation = request.get("operation")
        try:
            if operation == "startLivenessChallenge":
                result = self.start(binding)
            elif operation == "submitLivenessFrame":
                result = self.submit(request.get("input") or {}, binding)
            elif operation == "finishLivenessChallenge":
                result = self.finish(request.get("input") or {}, request.get("options") or {}, binding)
            else:
                result = self.verify(request.get("input") or {}, request.get("options") or {})
            return {"schema": "ix.face/1", "operation": operation, "metadata": {"status": 0, "state": "completed"}, "result": result, "error": None}
        except LivenessError as error:
            return {"schema": "ix.face/1", "operation": operation, "metadata": {"status": -1, "state": "error"}, "result": None,
                    "error": {"code": error.code, "message": str(error), "retryable": error.retryable}}

    # Operations ------------------------------------------------------------------------------------------------

    def start(self, binding: str) -> dict:
        with self.lock:
            self.expire()
            if len(self.sessions) >= self.policy.maxSessions:
                raise LivenessError("busy", "Too many liveness sessions are running; try again shortly.", retryable=True)
            session = Session(self.policy, self.capabilities, binding)
            self.sessions[session.id] = session
        state = session.state()
        state["guide"] = oval_guide(640, 480)
        state["frame"] = {"format": "jpeg", "minSide": self.policy.minFrameSide, "maxSide": self.policy.maxFrameSide,
                          "maxBytes": self.policy.maxFrameBytes, "minIntervalMs": self.policy.minFrameIntervalMs,
                          "recommendedWidth": 640}
        state["policy"] = self.policy.public()
        return state

    def submit(self, data: dict, binding: str) -> dict:
        session = self.session(data.get("sessionId"), binding)
        frame = data.get("frame") or {}
        encoded = frame.get("base64") if isinstance(frame, dict) else None
        if not isinstance(encoded, str) or not encoded:
            raise LivenessError("invalid_frame", "input.frame.base64 must hold a JPEG or PNG frame")
        if len(encoded) > self.policy.maxFrameBytes * 4 // 3 + 4:
            raise LivenessError("invalid_frame", f"A frame must be at most {self.policy.maxFrameBytes // 1024} KB")
        try:
            image = base64.b64decode(encoded, validate=True)
        except ValueError:
            raise LivenessError("invalid_frame", "input.frame.base64 is not valid base64") from None
        if not session.lock.acquire(blocking=False):
            raise LivenessError("rate_limited", "Wait for each response before sending the next frame.", retryable=True)
        try:
            if not hmac.compare_digest(str(data.get("frameToken") or ""), session.frame_token):
                session.fail("A frame arrived out of order or was replayed.")
                raise LivenessError("session_closed", session.failure)
            if session.phase in ("checking", "finished"):
                raise LivenessError("session_closed", session.failure or "Every challenge is done; finish the session.")
            now = time.monotonic()
            if now - session.created > self.policy.sessionSeconds:
                session.fail("The session expired.")
                raise LivenessError("session_closed", session.failure)
            session.accept(image, now)
            session.update(self.measure(image, session.needs), image, now)
            session.frame_token = secrets.token_urlsafe(24)
            return session.state()
        finally:
            session.lock.release()

    def finish(self, data: dict, options: dict, binding: str) -> dict:
        session = self.session(data.get("sessionId"), binding)
        with session.lock:
            with self.lock:
                self.sessions.pop(session.id, None)
            if options.get("cancel"):
                session.fail(str(options.get("reason") or "Cancelled by the user.")[:200])
            elif session.phase not in ("checking", "finished"):
                session.fail("The session was finished before every challenge was done.")
            checks: dict = {}
            scores: list[float] = []
            if session.failure is None:
                frames = [frame for frame in (session.start_frame and session.start_frame[0], session.spot_frame,
                                              session.end_frame and session.end_frame[0]) if frame]
                for index, frame in enumerate(frames):
                    response = self.run(self.LIVENESS, {"operation": "detectPresentationAttack", "input": {"media": {"image": {"part": "photo"}}},
                                                         "options": {"policy": "liveness.passive.v1", "faceSelection": "largest"}}, {"photo": frame})
                    score = score_of(response)
                    if score is None:
                        session.fail("The passive liveness check could not measure a frame.")
                        break
                    scores.append(score)
                checks["passive"] = {"frames": len(frames), "scores": [round(s, 4) for s in scores], "threshold": self.policy.threshold}
                if session.failure is None and self.deepfake and session.end_frame:
                    response = self.run(self.LIVENESS, {"operation": "detectDeepfake", "input": {"media": {"image": {"part": "photo"}}},
                                                         "options": {"captureSource": "camera"}},
                                        {"photo": session.end_frame[0]})
                    score = score_of(response)
                    checks["deepfake"] = {"score": None if score is None else round(score, 4), "threshold": self.policy.deepfakeThreshold}
                if session.failure is None and self.same_face and session.start_frame and session.end_frame:
                    response = self.run(self.IDENTITY, {"operation": "compareFaces", "input": {"probe": {"image": {"part": "photo"}},
                                                                                                 "reference": {"image": {"part": "portrait"}}}},
                                        {"photo": session.start_frame[0], "portrait": session.end_frame[0]})
                    similarity = ((response.get("result") or {}).get("similarityScore") or {}).get("value")
                    checks["sameFace"] = {"similarity": similarity, "threshold": self.policy.sameFaceThreshold}
                    if not isinstance(similarity, (int, float)) or similarity < self.policy.sameFaceThreshold:
                        session.fail("The face at the end of the challenge is not the face at the start.")
            passive = checks.get("passive", {}).get("scores", [])
            deepfake = checks.get("deepfake", {}).get("score")
            spoof = session.failure is None and (not passive or min(passive) < self.policy.threshold
                                                  or deepfake is not None and deepfake > self.policy.deepfakeThreshold)
            status = "failed" if session.failure else "spoof" if spoof else "live"
            reason = session.failure or ("The passive liveness check found signs of a presentation attack." if spoof
                                         else "Every challenge and the passive liveness check passed.")
            score = round(min(scores), 4) if scores else None
            issued = int(time.time())
            claims = {"v": 1, "iss": "identixia", "typ": "liveness", "sid": session.id, "status": status, "live": status == "live",
                      "score": score, "challenges": session.challenges, "completed": len(session.results),
                      "iat": issued, "exp": issued + int(self.policy.resultTtlSeconds)}
            result = {"sessionId": session.id, "status": status, "live": status == "live", "reason": reason, "score": score,
                      "token": self.sign(claims), "expiresAt": claims["exp"], "checks": checks,
                      "report": {"durationMs": round((time.monotonic() - session.created) * 1000), "challenges": session.challenges,
                                 "completed": session.results, "frames": session.frames, "policy": self.policy.public(),
                                 "trace": session.trace[-120:]}}
            if options.get("returnSelfie") and status == "live" and session.end_frame:
                result["selfie"] = {"base64": base64.b64encode(session.end_frame[0]).decode(), "format": image_size(session.end_frame[0])[0]}
            return result

    def verify(self, data: dict, options: dict) -> dict:
        token = data.get("token")
        if not isinstance(token, str):
            raise LivenessError("argument", "input.token must be a liveness result token")
        parts = token.split(".")
        if len(parts) != 3 or parts[0] != TOKEN_PREFIX:
            return {"valid": False, "reason": "malformed"}
        try:
            signature = unb64url(parts[2])
            claims = json.loads(unb64url(parts[1]))
        except ValueError:
            return {"valid": False, "reason": "malformed"}
        expected = hmac.new(self.secret, f"{parts[0]}.{parts[1]}".encode(), hashlib.sha256).digest()
        if not hmac.compare_digest(signature, expected):
            return {"valid": False, "reason": "signature"}
        if claims.get("exp", 0) < time.time():
            return {"valid": False, "reason": "expired", "claims": claims}
        with self.lock:
            now = time.time()
            for sid in [sid for sid, until in self.consumed.items() if until < now]:
                del self.consumed[sid]
            if claims["sid"] in self.consumed:
                return {"valid": False, "reason": "consumed", "claims": claims}
            if options.get("consume"):
                self.consumed[claims["sid"]] = claims["exp"]
        return {"valid": True, "claims": claims}

    # Helpers ---------------------------------------------------------------------------------------------------

    def session(self, session_id, binding: str) -> Session:
        if not isinstance(session_id, str):
            raise LivenessError("argument", "input.sessionId is required")
        with self.lock:
            self.expire()
            session = self.sessions.get(session_id)
        if session is None or not hmac.compare_digest(session.binding, binding):
            raise LivenessError("session_not_found", "The liveness session does not exist or has expired")
        return session

    def expire(self) -> None:
        now = time.monotonic()
        for sid in [sid for sid, s in self.sessions.items() if now - s.created > self.policy.sessionSeconds + 30]:
            del self.sessions[sid]

    def measure(self, image: bytes, needs: set[str]) -> list[Signals]:
        fields = ["faces.boundingBox", "faces.headPose"]
        if "eyes" in needs:
            fields.append("faces.quality.eyesClosed")
        if "smile" in needs:
            fields.append("faces.attributes.smile")
        if "mouth" in needs:
            fields.append("faces.landmarks")
        response = self.run(self.ANALYZE, {"operation": "analyzeFaces", "input": {"media": {"image": {"part": "photo"}}},
                                           "options": {"maxFaces": 3}, "fields": fields}, {"photo": image})
        if response.get("error"):
            code = (response["error"] or {}).get("code", "")
            if code in ("no_face", "face_not_found"):
                return []
            raise LivenessError("analysis_failed", (response["error"] or {}).get("message", "The frame could not be analyzed"), retryable=True)
        return signals_of(response.get("result") or {})

    def sign(self, claims: dict) -> str:
        body = b64url(json.dumps(claims, separators=(",", ":"), sort_keys=True).encode())
        signature = hmac.new(self.secret, f"{TOKEN_PREFIX}.{body}".encode(), hashlib.sha256).digest()
        return f"{TOKEN_PREFIX}.{body}.{b64url(signature)}"


def score_of(response: dict) -> float | None:
    result = response.get("result") or {}
    score = result.get("score")
    if isinstance(score, dict):
        score = score.get("value")
    return float(score) if isinstance(score, (int, float)) else None
