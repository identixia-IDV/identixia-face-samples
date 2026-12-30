package com.identixia.evaluation;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.SerializationFeature;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.locks.ReentrantLock;

/**
 * Server-verified active liveness for Java products. It behaves exactly like liveness_server.py: the client only
 * streams camera frames; the server draws the challenges, measures every frame, runs the state machine, checks the
 * passive liveness of frames it chooses, and signs the verdict.
 *
 * <pre>
 * startLivenessChallenge   {}                                          -> sessionId, frameToken, guide
 * submitLivenessFrame      {input: {sessionId, frameToken, frame: {base64}}} -> prompt, progress, next frameToken
 * finishLivenessChallenge  {input: {sessionId}, options: {returnSelfie}}   -> verdict, signed result token
 * verifyLivenessResult     {input: {token}, options: {consume}}             -> valid, claims
 * </pre>
 */
public final class LivenessService {
    public static final Set<String> OPERATIONS = Set.of("startLivenessChallenge", "submitLivenessFrame", "finishLivenessChallenge", "verifyLivenessResult");
    static final List<String> KINDS = List.of("turn", "look", "circle", "blink", "smile", "mouth");
    static final Set<String> MOVEMENTS = Set.of("turn", "look", "circle");
    static final String TOKEN_PREFIX = "ixl1";
    static final Map<String, String> PROMPTS = Map.ofEntries(
            Map.entry("no_face", "Place your face inside the oval"),
            Map.entry("multiple_faces", "Only one person should be in view"),
            Map.entry("move_closer", "Move closer"),
            Map.entry("move_back", "Move a little farther away"),
            Map.entry("center", "Center your face in the oval"),
            Map.entry("keep_in_oval", "Keep your face inside the oval"),
            Map.entry("look_straight", "Look straight at the screen"),
            Map.entry("hold_still", "Hold still"),
            Map.entry("relax", "Relax your face and look straight ahead"),
            Map.entry("turn-left", "Slowly turn your head to the left"),
            Map.entry("turn-right", "Slowly turn your head to the right"),
            Map.entry("look-up", "Slowly look up"),
            Map.entry("look-down", "Slowly look down"),
            Map.entry("circle-clockwise", "Slowly move your head in a circle"),
            Map.entry("circle-counterclockwise", "Slowly move your head in a circle"),
            Map.entry("blink", "Blink your eyes"),
            Map.entry("smile", "Smile"),
            Map.entry("mouth", "Open your mouth"),
            Map.entry("checking", "Verifying…"),
            Map.entry("failed", "The check could not be completed"));

    private static final ObjectMapper JSON = new ObjectMapper().configure(SerializationFeature.ORDER_MAP_ENTRIES_BY_KEYS, true);
    private static final SecureRandom RANDOM = new SecureRandom();
    private static final Base64.Encoder URL = Base64.getUrlEncoder().withoutPadding();

    /** Executes one SDK request and returns the parsed response. */
    @FunctionalInterface
    public interface Runner {
        JsonNode run(String pipeline, ObjectNode request, Map<String, byte[]> parts);
    }

    /** A request the service rejects. {@code code} is stable; {@code retryable} tells the client whether to send again. */
    public static final class LivenessException extends RuntimeException {
        final String code;
        final boolean retryable;

        LivenessException(String code, String message, boolean retryable) {
            super(message);
            this.code = code;
            this.retryable = retryable;
        }

        LivenessException(String code, String message) { this(code, message, false); }
    }

    /** The active liveness policy. config.yaml sets it under {@code liveness:}; clients cannot change it. */
    public static final class Policy {
        public double threshold = 0.5, turnDegrees = 22, lookDegrees = 14, circleDegrees = 12, frontalDegrees = 12;
        public double positionTimeoutSeconds = 20, actionTimeoutSeconds = 8, sameFaceThreshold = 0.7;
        public double eyesClosed = 0.4, eyesOpen = 0.6, blinkDrop = 0.3, smile = 0.7, smileNeutral = 0.4;
        public double mouthOpen = 0.35, mouthClosed = 0.3, mouthRise = 0.12, outsideToleranceSeconds = 1.5;
        public double minFaceFill = 0.55, maxFaceFill = 1.05, sessionSeconds = 120, minFrameIntervalMs = 60, minReactionMs = 250;
        public double resultTtlSeconds = 600, deepfakeThreshold = 0.5;
        public int actions = 3, holdReadings = 2, maxFrames = 900, maxFrameBytes = 2 * 1024 * 1024, minFrameSide = 240, maxFrameSide = 1920;
        public int maxRepeatedFrames = 10, maxSessions = 256;
        public List<String> challenges = new ArrayList<>(KINDS);

        static Policy from(Path config) {
            Policy policy = new Policy();
            for (Map.Entry<String, Object> entry : readSection(config, "liveness").entrySet()) {
                String name = entry.getKey();
                Object value = entry.getValue();
                if (name.equals("challenges")) {
                    List<String> chosen = new ArrayList<>();
                    for (String kind : value instanceof List<?> list ? list.stream().map(String::valueOf).toList() : List.of(String.valueOf(value)))
                        if (KINDS.contains(kind)) chosen.add(kind);
                    if (!chosen.isEmpty()) policy.challenges = chosen;
                    continue;
                }
                java.lang.reflect.Field field;
                try { field = Policy.class.getField(name); } catch (NoSuchFieldException e) { continue; }
                if (field.getType() != double.class && field.getType() != int.class) continue;
                double number;
                try { number = Double.parseDouble(String.valueOf(value)); } catch (NumberFormatException e) { number = Double.NaN; }
                if (!Double.isFinite(number)) throw new IllegalStateException("config.yaml liveness." + name + " must be a number");
                try {
                    if (field.getType() == int.class) field.setInt(policy, (int) number); else field.setDouble(policy, number);
                } catch (IllegalAccessException e) { throw new IllegalStateException(e); }
            }
            policy.actions = Math.max(1, Math.min(policy.actions, 6));
            return policy;
        }

        ObjectNode publicView() {
            ObjectNode node = JSON.createObjectNode();
            node.put("actions", actions);
            node.set("challenges", JSON.valueToTree(challenges));
            node.put("threshold", threshold).put("turnDegrees", turnDegrees).put("lookDegrees", lookDegrees).put("circleDegrees", circleDegrees)
                    .put("frontalDegrees", frontalDegrees).put("positionTimeoutSeconds", positionTimeoutSeconds)
                    .put("actionTimeoutSeconds", actionTimeoutSeconds).put("sameFaceThreshold", sameFaceThreshold);
            return node;
        }
    }

    /** The flat {@code key: value} and {@code key: [a, b]} entries of one top-level section of a config.yaml. */
    static Map<String, Object> readSection(Path config, String section) {
        Map<String, Object> values = new LinkedHashMap<>();
        List<String> lines;
        try { lines = Files.readAllLines(config); } catch (Exception e) { return values; }
        String current = null;
        for (String raw : lines) {
            String line = raw.split(" #", 2)[0].stripTrailing();
            if (line.isBlank() || line.strip().startsWith("#")) continue;
            if (!line.startsWith(" ")) { current = line.split(":", 2)[0].strip(); continue; }
            int at = line.indexOf(':');
            if (!section.equals(current) || at < 0) continue;
            String key = line.substring(0, at).strip();
            String value = line.substring(at + 1).strip().replaceAll("^[\"']+|[\"']+$", "");
            if (value.startsWith("[") && value.endsWith("]")) {
                List<String> items = new ArrayList<>();
                for (String item : value.substring(1, value.length() - 1).split(",")) {
                    item = item.strip().replaceAll("^[\"']+|[\"']+$", "");
                    if (!item.isEmpty()) items.add(item);
                }
                values.put(key, items);
            } else values.put(key, value);
        }
        return values;
    }

    /** The format, width, and height of a JPEG or PNG, read from its header. */
    static Object[] imageSize(byte[] data) {
        if (data.length >= 24 && (data[0] & 0xFF) == 0x89 && data[1] == 'P' && data[2] == 'N' && data[3] == 'G' && data[4] == '\r' && data[5] == '\n'
                && data[6] == 0x1A && data[7] == '\n' && data[12] == 'I' && data[13] == 'H' && data[14] == 'D' && data[15] == 'R')
            return new Object[]{"png", u32(data, 16), u32(data, 20)};
        if (data.length > 2 && (data[0] & 0xFF) == 0xFF && (data[1] & 0xFF) == 0xD8) {
            int index = 2;
            while (index + 9 < data.length) {
                if ((data[index] & 0xFF) != 0xFF) { index++; continue; }
                int marker = data[index + 1] & 0xFF;
                if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) || marker == 0xFF) {
                    index += marker == 0xFF ? 1 : 2;
                    continue;
                }
                int length = u16(data, index + 2);
                if (Set.of(0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF).contains(marker))
                    return new Object[]{"jpeg", u16(data, index + 7), u16(data, index + 5)};
                index += 2 + length;
            }
        }
        throw new LivenessException("invalid_frame", "A frame must be a JPEG or PNG image");
    }

    private static int u16(byte[] d, int i) { return ((d[i] & 0xFF) << 8) | (d[i + 1] & 0xFF); }

    private static int u32(byte[] d, int i) { return (int) (((long) (d[i] & 0xFF) << 24) | ((d[i + 1] & 0xFF) << 16) | ((d[i + 2] & 0xFF) << 8) | (d[i + 3] & 0xFF)); }

    static String token() {
        byte[] data = new byte[24];
        RANDOM.nextBytes(data);
        return URL.encodeToString(data);
    }

    static double clamp(double value) { return Math.max(0, Math.min(1, value)); }

    static double round(double value, int digits) {
        double factor = Math.pow(10, digits);
        return Math.round(value * factor) / factor;
    }

    static boolean safeEquals(String a, String b) {
        return MessageDigest.isEqual(a.getBytes(StandardCharsets.UTF_8), b.getBytes(StandardCharsets.UTF_8));
    }

    static Double number(JsonNode node) { return node != null && node.isNumber() ? node.asDouble() : null; }

    /** What one frame shows about one face. */
    record Signals(double x, double y, double width, double height, Double yaw, double pitch, Double eyes, Double smile, Double mouth) { }

    static List<Signals> signalsOf(JsonNode result) {
        List<Signals> faces = new ArrayList<>();
        for (JsonNode face : result.path("faces")) {
            JsonNode box = face.get("boundingBox");
            if (box == null || !box.isObject()) continue;
            JsonNode pose = face.has("headPose") ? face.get("headPose") : face.path("quality").path("angles");
            JsonNode closed = face.path("quality").path("eyesClosed");
            double sum = 0;
            int count = 0;
            for (String side : List.of("left", "right")) {
                Double value = number(closed.get(side));
                if (value != null) { sum += value; count++; }
            }
            Double pitch = number(pose.get("pitch"));
            faces.add(new Signals(box.path("x").asDouble(), box.path("y").asDouble(), box.path("width").asDouble(), box.path("height").asDouble(),
                    number(pose.get("yaw")), pitch == null ? 0 : pitch, count > 0 ? 1 - sum / count : null,
                    number(face.path("attributes").path("smile").get("score")), mouthOpenness(face)));
        }
        return faces;
    }

    /** The inner lip gap over the mouth width, from the server.29 or mobile.29 points 22 to 26. */
    static Double mouthOpenness(JsonNode face) {
        JsonNode points = face.path("landmarks").path("points");
        if (!points.isArray() || points.size() < 27) return null;
        JsonNode left = points.get(22), right = points.get(23), upper = points.get(25), lower = points.get(26);
        double width = Math.hypot(right.path("x").asDouble() - left.path("x").asDouble(), right.path("y").asDouble() - left.path("y").asDouble());
        if (width < 1) return null;
        return Math.hypot(lower.path("x").asDouble() - upper.path("x").asDouble(), lower.path("y").asDouble() - upper.path("y").asDouble()) / width;
    }

    /** The oval in frame shares: the same face-shaped guide used by the native apps. */
    static ObjectNode ovalGuide(int width, int height) {
        double ovalHeight = Math.min(height * 0.72, width * 0.82 / 0.75);
        double ovalWidth = ovalHeight * 0.75;
        return JSON.createObjectNode().put("centerX", 0.5).put("centerY", round((height * 0.08 + ovalHeight / 2) / height, 4))
                .put("radiusX", round(ovalWidth / 2 / width, 4)).put("radiusY", round(ovalHeight / 2 / height, 4));
    }

    static double monotonic() { return System.nanoTime() / 1e9; }

    static String kindOf(String challenge) { return challenge.split("-", 2)[0]; }

    /** One server-side active liveness session. */
    static final class Session {
        final Policy policy;
        final String id = token(), binding;
        String frameToken = token();
        final double created = monotonic();
        final List<String> challenges;
        String phase = "positioning", prompt = "no_face", failure;
        int index, held, frames, repeats, width, height;
        boolean armed, outside;
        double actionProgress, phaseStarted = created, armedAt, lastFrameAt, peak;
        Double outsideSince, baselineEyes, baselineMouth;
        double[] lastCenter;
        final Set<String> hashes = new HashSet<>();
        ObjectNode guide, face;
        byte[] startFrame, endFrame, spotFrame;
        double startYaw, endYaw;
        final int spotIndex;
        List<Integer> circle = new ArrayList<>();
        final List<ObjectNode> results = new ArrayList<>();
        final Deque<ObjectNode> trace = new ArrayDeque<>();
        final ReentrantLock lock = new ReentrantLock();

        Session(Policy policy, Set<String> capabilities, String binding) {
            this.policy = policy;
            this.binding = binding;
            this.challenges = plan(capabilities);
            this.spotIndex = RANDOM.nextInt(challenges.size());
        }

        private static <T> T choice(List<T> items) { return items.get(RANDOM.nextInt(items.size())); }

        List<String> plan(Set<String> capabilities) {
            List<String> kinds = new ArrayList<>(KINDS.stream().filter(k -> policy.challenges.contains(k) && capabilities.contains(k)).toList());
            if (kinds.isEmpty()) kinds.add("turn");
            List<String> movement = kinds.stream().filter(MOVEMENTS::contains).toList();
            List<String> expression = kinds.stream().filter(k -> !MOVEMENTS.contains(k)).toList();
            List<String> drawn = new ArrayList<>();
            if (policy.actions >= 2 && !movement.isEmpty() && !expression.isEmpty()) { drawn.add(choice(movement)); drawn.add(choice(expression)); }
            while (drawn.size() < policy.actions) {
                List<String> options = kinds.stream().filter(k -> !drawn.contains(k)).toList();
                drawn.add(choice(options.isEmpty() ? kinds : options));
            }
            for (int i = drawn.size() - 1; i > 0; i--) Collections.swap(drawn, i, RANDOM.nextInt(i + 1));
            for (int i = 1; i < drawn.size(); i++) {
                if (!drawn.get(i).equals(drawn.get(i - 1))) continue;
                for (int k = 0; k < drawn.size(); k++) {
                    if (!drawn.get(k).equals(drawn.get(i)) && (k == 0 || !drawn.get(k - 1).equals(drawn.get(i)))) { Collections.swap(drawn, i, k); break; }
                }
            }
            boolean left = RANDOM.nextBoolean(), up = RANDOM.nextBoolean();
            List<String> plan = new ArrayList<>();
            for (String kind : drawn) {
                switch (kind) {
                    case "turn" -> { plan.add(left ? "turn-left" : "turn-right"); left = !left; }
                    case "look" -> { plan.add(up ? "look-up" : "look-down"); up = !up; }
                    case "circle" -> plan.add(RANDOM.nextBoolean() ? "circle-clockwise" : "circle-counterclockwise");
                    default -> plan.add(kind);
                }
            }
            return plan;
        }

        String challenge() { return phase.equals("challenge") ? challenges.get(index) : null; }

        boolean closed() { return phase.equals("checking") || phase.equals("finished"); }

        Set<String> needs() {
            String challenge = challenge();
            if (challenge == null || (!armed && MOVEMENTS.contains(kindOf(challenge)))) return Set.of("pose");
            return switch (kindOf(challenge)) {
                case "blink" -> Set.of("pose", "eyes");
                case "smile" -> Set.of("pose", "smile");
                case "mouth" -> Set.of("pose", "mouth");
                default -> Set.of("pose");
            };
        }

        double progress() {
            double steps = challenges.size() + 1;
            return switch (phase) {
                case "positioning" -> 0;
                case "challenge" -> (index + actionProgress) / steps;
                case "final" -> challenges.size() / steps;
                default -> 1;
            };
        }

        /** Checks a frame before any analysis; throws for frames that must not be measured. */
        void accept(byte[] data, double now) throws Exception {
            if (frames >= policy.maxFrames) { fail("The session received too many frames."); throw new LivenessException("session_closed", failure); }
            if (lastFrameAt > 0 && (now - lastFrameAt) * 1000 < policy.minFrameIntervalMs)
                throw new LivenessException("rate_limited", "Frames are arriving too fast; wait for each response before sending the next frame.", true);
            if (data.length > policy.maxFrameBytes) throw new LivenessException("invalid_frame", "A frame must be at most " + policy.maxFrameBytes / 1024 + " KB");
            Object[] size = imageSize(data);
            int w = (int) size[1], h = (int) size[2];
            if (Math.min(w, h) < policy.minFrameSide || Math.max(w, h) > policy.maxFrameSide)
                throw new LivenessException("invalid_frame", "Frame sides must be between " + policy.minFrameSide + " and " + policy.maxFrameSide + " pixels");
            if (guide == null) { width = w; height = h; guide = ovalGuide(w, h); }
            else if (width != w || height != h) { fail("The camera changed during the session."); throw new LivenessException("session_closed", failure); }
            String digest = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(data));
            if (hashes.contains(digest)) {
                // A stalled camera repeats a frame now and then; a stream of repeats is a replayed or injected feed.
                repeats++;
                if (repeats >= policy.maxRepeatedFrames) { fail("The camera kept sending the same frame."); throw new LivenessException("session_closed", failure); }
                throw new LivenessException("duplicate_frame", "This frame was already sent; send the next camera frame.", true);
            }
            hashes.add(digest);
            frames++;
            lastFrameAt = now;
        }

        void update(List<Signals> faces, byte[] frame, double now) {
            if (failure != null || closed()) return;
            face = null;
            double elapsed = now - phaseStarted;
            String challenge = challenge();
            double limit = policy.actionTimeoutSeconds * (challenge != null && challenge.startsWith("circle") ? 1.6 : 1);
            if (phase.equals("positioning") && elapsed > policy.positionTimeoutSeconds) { fail("Could not find a steady face inside the oval in time."); return; }
            if (!phase.equals("positioning") && elapsed > limit) { fail("The challenge was not completed in time."); return; }
            if (faces.size() != 1) {
                held = 0;
                if (!phase.equals("positioning") && faces.size() > 1) { fail("A second face appeared during the challenge."); return; }
                if (!phase.equals("positioning")) { away(now); return; }
                prompt = faces.isEmpty() ? "no_face" : "multiple_faces";
                return;
            }
            Signals f = faces.get(0);
            double cx = (f.x() + f.width() / 2) / width, cy = (f.y() + f.height() / 2) / height;
            double gx = guide.get("centerX").asDouble(), gy = guide.get("centerY").asDouble(), rx = guide.get("radiusX").asDouble(), ry = guide.get("radiusY").asDouble();
            double offset = Math.hypot((cx - gx) / rx, (cy - gy) / ry);
            double fill = f.width() / width / (2 * rx);
            face = JSON.createObjectNode();
            face.putObject("box").put("x", round(f.x() / width, 4)).put("y", round(f.y() / height, 4))
                    .put("width", round(f.width() / width, 4)).put("height", round(f.height() / height, 4));
            face.put("inOval", offset <= 0.6);
            if (lastCenter != null && !phase.equals("positioning") && Math.hypot(cx - lastCenter[0], cy - lastCenter[1]) > 0.25) {
                fail("The face moved too fast or was replaced during the challenge.");
                return;
            }
            lastCenter = new double[]{cx, cy};
            ObjectNode reading = JSON.createObjectNode().put("t", Math.round((now - created) * 1000)).put("phase", phaseName())
                    .put("offset", round(offset, 2)).put("fill", round(fill, 2));
            if (f.yaw() != null) reading.put("yaw", round(f.yaw(), 2));
            reading.put("pitch", round(f.pitch(), 2));
            if (f.eyes() != null) reading.put("eyes", round(f.eyes(), 2));
            if (f.smile() != null) reading.put("smile", round(f.smile(), 2));
            if (f.mouth() != null) reading.put("mouth", round(f.mouth(), 2));
            trace.addLast(reading);
            while (trace.size() > 300) trace.removeFirst();

            if (phase.equals("positioning")) {
                if (f.yaw() == null) { held = 0; prompt = "hold_still"; return; }
                if (fill < policy.minFaceFill) prompt = "move_closer";
                else if (fill > policy.maxFaceFill) prompt = "move_back";
                else if (offset > 0.3) prompt = "center";
                else if (!frontal(f)) prompt = "look_straight";
                else prompt = "hold_still";
                if (!prompt.equals("hold_still")) { held = 0; return; }
                keepFrontal(frame, f, true);
                held++;
                if (held >= policy.holdReadings + 1) begin(0, now);
                return;
            }
            if (offset > 0.6 || fill < policy.minFaceFill * 0.7 || fill > policy.maxFaceFill * 1.25) { away(now); return; }
            outside = false;
            outsideSince = null;
            if (phase.equals("challenge")) step(f, frame, now);
            else if (phase.equals("final")) {
                if (frontal(f)) {
                    keepFrontal(frame, f, false);
                    held++;
                    prompt = "hold_still";
                    if (held >= policy.holdReadings) { advance("checking", now); prompt = "checking"; }
                } else { held = 0; prompt = "look_straight"; }
            }
        }

        void step(Signals f, byte[] frame, double now) {
            String challenge = challenge(), kind = kindOf(challenge);
            if (!armed) {
                if (neutral(kind, f)) { armed = true; held = 0; armedAt = now; baselineEyes = f.eyes(); baselineMouth = f.mouth(); prompt = challenge; }
                else { held = 0; prompt = "relax"; }
                return;
            }
            prompt = challenge;
            boolean done = false;
            if (kind.equals("turn") && f.yaw() != null) {
                double degrees = challenge.equals("turn-left") ? f.yaw() : -f.yaw();
                actionProgress = clamp(degrees / policy.turnDegrees);
                peak = Math.max(peak, degrees);
                done = hold(degrees >= policy.turnDegrees && Math.abs(f.pitch()) < policy.turnDegrees);
            } else if (kind.equals("look") && f.yaw() != null) {
                double degrees = challenge.equals("look-up") ? f.pitch() : -f.pitch();
                actionProgress = clamp(degrees / policy.lookDegrees);
                peak = Math.max(peak, degrees);
                done = hold(degrees >= policy.lookDegrees && Math.abs(f.yaw()) < policy.turnDegrees);
            } else if (kind.equals("circle") && f.yaw() != null) {
                done = circleStep(challenge.equals("circle-clockwise"), f);
            } else if (kind.equals("blink") && f.eyes() != null) {
                double base = baselineEyes != null && baselineEyes != 0 ? baselineEyes : policy.eyesOpen;
                if (f.eyes() <= policy.eyesClosed || base - f.eyes() >= policy.blinkDrop) { peak = Math.max(peak, 1 - f.eyes()); actionProgress = 0.6; }
                done = actionProgress >= 0.6 && f.eyes() >= Math.min(policy.eyesOpen, base - 0.1);
            } else if (kind.equals("smile") && f.smile() != null) {
                actionProgress = clamp(f.smile() / policy.smile);
                peak = Math.max(peak, f.smile());
                done = hold(f.smile() >= policy.smile);
            } else if (kind.equals("mouth") && f.mouth() != null) {
                double target = Math.max(policy.mouthOpen, (baselineMouth == null ? 0 : baselineMouth) + policy.mouthRise);
                actionProgress = clamp(f.mouth() / target);
                peak = Math.max(peak, f.mouth());
                done = hold(f.mouth() >= target);
            }
            if (!done) return;
            if ((now - armedAt) * 1000 < policy.minReactionMs) { fail("The response came faster than a person can react."); return; }
            if (index == spotIndex) spotFrame = frame;
            results.add(JSON.createObjectNode().put("challenge", challenge).put("durationMs", Math.round((now - phaseStarted) * 1000)).put("peak", round(peak, 2)));
            if (index + 1 < challenges.size()) begin(index + 1, now);
            else { advance("final", now); prompt = "look_straight"; }
        }

        boolean neutral(String kind, Signals f) {
            if (MOVEMENTS.contains(kind)) return frontal(f);
            return switch (kind) {
                case "blink" -> f.eyes() != null && f.eyes() >= policy.eyesOpen;
                case "smile" -> f.smile() != null && f.smile() < policy.smileNeutral;
                default -> f.mouth() != null && f.mouth() < policy.mouthClosed;
            };
        }

        boolean frontal(Signals f) {
            double degrees = policy.frontalDegrees;
            return f.yaw() != null && Math.abs(f.yaw()) < degrees && Math.abs(f.pitch()) < degrees * 1.6;
        }

        boolean circleStep(boolean clockwise, Signals f) {
            double t = policy.circleDegrees, yaw = f.yaw(), pitch = f.pitch();
            int sector;
            if (yaw >= t && Math.abs(pitch) < t * 1.5) sector = 0;
            else if (pitch >= t * 0.8 && Math.abs(yaw) < t * 1.8) sector = 1;
            else if (yaw <= -t && Math.abs(pitch) < t * 1.5) sector = 2;
            else if (pitch <= -t * 0.8 && Math.abs(yaw) < t * 1.8) sector = 3;
            else return false;
            int step = clockwise ? 1 : 3;
            Integer last = circle.isEmpty() ? null : circle.get(circle.size() - 1);
            if (last == null || sector == (last + step) % 4) circle.add(sector);
            else if (sector != last) circle = new ArrayList<>(List.of(sector));
            actionProgress = Math.max(0, circle.size() - 1) / 3.0;
            return circle.size() >= 4;
        }

        boolean hold(boolean condition) {
            held = condition ? held + 1 : 0;
            return held >= policy.holdReadings;
        }

        void away(double now) {
            if (outsideSince == null) outsideSince = now;
            outside = true;
            held = 0;
            prompt = "keep_in_oval";
            if (now - outsideSince > policy.outsideToleranceSeconds) fail("The face left the oval during the challenge.");
        }

        void begin(int next, double now) {
            index = next;
            armed = false;
            circle = new ArrayList<>();
            peak = 0;
            actionProgress = 0;
            advance("challenge", now);
            prompt = "relax";
        }

        void advance(String next, double now) { phase = next; held = 0; phaseStarted = now; }

        void keepFrontal(byte[] frame, Signals f, boolean start) {
            double yaw = Math.abs(f.yaw() == null ? 0 : f.yaw());
            if (start && (startFrame == null || yaw < startYaw)) { startFrame = frame; startYaw = yaw; }
            if (!start && (endFrame == null || yaw < endYaw)) { endFrame = frame; endYaw = yaw; }
        }

        void fail(String reason) {
            if (failure == null) failure = reason;
            phase = "finished";
            prompt = "failed";
        }

        String phaseName() {
            if (phase.equals("challenge")) return (index + 1) + "-" + challenge() + (armed ? "" : "-neutral");
            return phase;
        }

        ObjectNode state() {
            String challenge = challenge();
            ObjectNode node = JSON.createObjectNode();
            node.put("sessionId", id);
            if (closed()) node.putNull("frameToken"); else node.put("frameToken", frameToken);
            node.put("phase", phase);
            node.putObject("prompt").put("code", prompt).put("text", PROMPTS.getOrDefault(prompt, ""));
            if (challenge == null) node.putNull("challenge");
            else node.putObject("challenge").put("index", index).put("count", challenges.size()).put("id", challenge).put("kind", kindOf(challenge)).put("armed", armed);
            node.put("completed", results.size()).put("count", challenges.size()).put("progress", round(progress(), 3))
                    .put("actionProgress", round(actionProgress, 3)).put("outside", outside);
            node.set("guide", guide);
            node.set("face", face);
            if (failure == null) node.putNull("failure"); else node.put("failure", failure);
            node.put("readyToFinish", closed());
            node.put("expiresInSeconds", Math.max(0, Math.round(policy.sessionSeconds - (monotonic() - created))));
            return node;
        }
    }

    private final Runner run;
    public final Policy policy;
    private final Set<String> capabilities = new HashSet<>(Set.of("turn", "look", "circle"));
    private final boolean deepfake, sameFace;
    private final byte[] secret;
    private final Map<String, Session> sessions = new ConcurrentHashMap<>();
    private final Map<String, Double> consumed = new HashMap<>();

    /** Reads the policy and signing secret from config.yaml; the product's model files decide the challenges offered. */
    public LivenessService(Runner run, List<String> modelFiles, Path config) {
        this.run = run;
        this.policy = Policy.from(config);
        String models = String.join(" ", modelFiles);
        if (models.contains("quality-s5")) capabilities.add("blink");
        if (models.contains("attributes-s7")) capabilities.add("smile");
        if (models.contains("landmarks/")) capabilities.add("mouth");
        deepfake = models.contains("deepfake/");
        sameFace = models.contains("recognition/");
        String configured = System.getenv("IDENTIXIA_LIVENESS_SECRET");
        if (configured == null || configured.isEmpty()) configured = String.valueOf(readSection(config, "liveness").getOrDefault("secret", ""));
        if (!configured.isEmpty()) {
            if (configured.length() < 32) throw new IllegalStateException("The liveness signing secret must be at least 32 characters");
            secret = configured.getBytes(StandardCharsets.UTF_8);
        } else {
            secret = new byte[32];
            RANDOM.nextBytes(secret);
        }
    }

    /** A stable identifier of the caller a session is bound to. */
    public static String binding(String address, String userAgent, String authorization) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest((Objects.toString(address, "") + "|" + Objects.toString(userAgent, "") + "|"
                    + Objects.toString(authorization, "")).getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(digest);
        } catch (Exception e) { throw new IllegalStateException(e); }
    }

    /** Answers one liveness request; {@code binding} identifies the caller. */
    public ObjectNode handle(JsonNode request, String binding) {
        String operation = request.path("operation").asText();
        JsonNode input = request.path("input"), options = request.path("options");
        ObjectNode reply = JSON.createObjectNode().put("schema", "ix.face/1").put("operation", operation);
        try {
            ObjectNode result = switch (operation) {
                case "startLivenessChallenge" -> start(binding);
                case "submitLivenessFrame" -> submit(input, binding);
                case "finishLivenessChallenge" -> finish(input, options, binding);
                default -> verify(input, options);
            };
            reply.putObject("metadata").put("status", 0).put("state", "completed");
            reply.set("result", result);
            reply.putNull("error");
        } catch (LivenessException error) {
            reply.putObject("metadata").put("status", -1).put("state", "error");
            reply.putNull("result");
            reply.putObject("error").put("code", error.code).put("message", error.getMessage()).put("retryable", error.retryable);
        } catch (Exception error) {
            reply.putObject("metadata").put("status", -1).put("state", "error");
            reply.putNull("result");
            reply.putObject("error").put("code", "internal").put("message", Objects.toString(error.getMessage(), "Liveness failure")).put("retryable", false);
        }
        return reply;
    }

    private synchronized ObjectNode start(String binding) {
        expire();
        if (sessions.size() >= policy.maxSessions) throw new LivenessException("busy", "Too many liveness sessions are running; try again shortly.", true);
        Session session = new Session(policy, capabilities, binding);
        sessions.put(session.id, session);
        ObjectNode state = session.state();
        state.set("guide", ovalGuide(640, 480));
        state.putObject("frame").put("format", "jpeg").put("minSide", policy.minFrameSide).put("maxSide", policy.maxFrameSide)
                .put("maxBytes", policy.maxFrameBytes).put("minIntervalMs", policy.minFrameIntervalMs).put("recommendedWidth", 640);
        state.set("policy", policy.publicView());
        return state;
    }

    private ObjectNode submit(JsonNode data, String binding) throws Exception {
        Session session = session(data.get("sessionId"), binding);
        JsonNode encodedNode = data.path("frame").get("base64");
        String encoded = encodedNode != null && encodedNode.isTextual() ? encodedNode.asText() : "";
        if (encoded.isEmpty()) throw new LivenessException("invalid_frame", "input.frame.base64 must hold a JPEG or PNG frame");
        if (encoded.length() > policy.maxFrameBytes * 4L / 3 + 4) throw new LivenessException("invalid_frame", "A frame must be at most " + policy.maxFrameBytes / 1024 + " KB");
        byte[] image;
        try {
            if (encoded.length() % 4 != 0) throw new IllegalArgumentException();
            image = Base64.getDecoder().decode(encoded);
        } catch (IllegalArgumentException e) { throw new LivenessException("invalid_frame", "input.frame.base64 is not valid base64"); }
        if (!session.lock.tryLock()) throw new LivenessException("rate_limited", "Wait for each response before sending the next frame.", true);
        try {
            if (!safeEquals(data.path("frameToken").asText(""), session.frameToken)) {
                session.fail("A frame arrived out of order or was replayed.");
                throw new LivenessException("session_closed", session.failure);
            }
            if (session.closed()) throw new LivenessException("session_closed", session.failure != null ? session.failure : "Every challenge is done; finish the session.");
            double now = monotonic();
            if (now - session.created > policy.sessionSeconds) { session.fail("The session expired."); throw new LivenessException("session_closed", session.failure); }
            session.accept(image, now);
            session.update(measure(image, session.needs()), image, now);
            session.frameToken = token();
            return session.state();
        } finally {
            session.lock.unlock();
        }
    }

    private static ObjectNode imageInput() {
        ObjectNode input = JSON.createObjectNode();
        input.putObject("media").putObject("image").put("part", "photo");
        return input;
    }

    private static Double scoreOf(JsonNode response) {
        JsonNode score = response.path("result").path("score");
        if (score.isObject()) score = score.path("value");
        return score.isNumber() ? score.asDouble() : null;
    }

    private ObjectNode finish(JsonNode data, JsonNode options, String binding) throws Exception {
        Session session = session(data.get("sessionId"), binding);
        session.lock.lock();
        try {
            sessions.remove(session.id);
            if (options.path("cancel").asBoolean(false)) {
                String reason = options.path("reason").asText("");
                if (reason.isEmpty()) reason = "Cancelled by the user.";
                session.fail(reason.length() > 200 ? reason.substring(0, 200) : reason);
            } else if (!session.closed()) session.fail("The session was finished before every challenge was done.");
            ObjectNode checks = JSON.createObjectNode();
            List<Double> scores = new ArrayList<>(), passive = new ArrayList<>();
            Double deepfakeScore = null;
            if (session.failure == null) {
                List<byte[]> frames = new ArrayList<>();
                for (byte[] frame : new byte[][]{session.startFrame, session.spotFrame, session.endFrame}) if (frame != null) frames.add(frame);
                for (byte[] frame : frames) {
                    ObjectNode request = JSON.createObjectNode().put("operation", "detectPresentationAttack");
                    request.set("input", imageInput());
                    request.putObject("options").put("policy", "liveness.passive.v1").put("faceSelection", "largest");
                    Double score = scoreOf(run.run("face.liveness.v1", request, Map.of("photo", frame)));
                    if (score == null) { session.fail("The passive liveness check could not measure a frame."); break; }
                    passive.add(round(score, 4));
                    scores.add(score);
                }
                ObjectNode entry = checks.putObject("passive").put("frames", frames.size());
                entry.set("scores", JSON.valueToTree(passive));
                entry.put("threshold", policy.threshold);
                if (session.failure == null && deepfake && session.endFrame != null) {
                    ObjectNode request = JSON.createObjectNode().put("operation", "detectDeepfake");
                    request.set("input", imageInput());
                    request.putObject("options").put("captureSource", "camera");
                    Double score = scoreOf(run.run("face.liveness.v1", request, Map.of("photo", session.endFrame)));
                    ObjectNode check = checks.putObject("deepfake");
                    if (score == null) check.putNull("score"); else { deepfakeScore = round(score, 4); check.put("score", deepfakeScore); }
                    check.put("threshold", policy.deepfakeThreshold);
                }
                if (session.failure == null && sameFace && session.startFrame != null && session.endFrame != null) {
                    ObjectNode request = JSON.createObjectNode().put("operation", "compareFaces");
                    ObjectNode input = request.putObject("input");
                    input.putObject("probe").putObject("image").put("part", "photo");
                    input.putObject("reference").putObject("image").put("part", "portrait");
                    JsonNode response = run.run("face.identity.method3.v1", request, Map.of("photo", session.startFrame, "portrait", session.endFrame));
                    Double similarity = number(response.path("result").path("similarityScore").get("value"));
                    ObjectNode check = checks.putObject("sameFace");
                    if (similarity == null) check.putNull("similarity"); else check.put("similarity", similarity);
                    check.put("threshold", policy.sameFaceThreshold);
                    if (similarity == null || similarity < policy.sameFaceThreshold) session.fail("The face at the end of the challenge is not the face at the start.");
                }
            }
            boolean spoof = session.failure == null && (passive.isEmpty() || Collections.min(passive) < policy.threshold
                    || (deepfakeScore != null && deepfakeScore > policy.deepfakeThreshold));
            String status = session.failure != null ? "failed" : spoof ? "spoof" : "live";
            String reason = session.failure != null ? session.failure
                    : spoof ? "The passive liveness check found signs of a presentation attack." : "Every challenge and the passive liveness check passed.";
            Double score = scores.isEmpty() ? null : round(Collections.min(scores), 4);
            long issued = System.currentTimeMillis() / 1000;
            Map<String, Object> claims = new TreeMap<>();
            claims.put("v", 1);
            claims.put("iss", "identixia");
            claims.put("typ", "liveness");
            claims.put("sid", session.id);
            claims.put("status", status);
            claims.put("live", status.equals("live"));
            claims.put("score", score);
            claims.put("challenges", session.challenges);
            claims.put("completed", session.results.size());
            claims.put("iat", issued);
            claims.put("exp", issued + (long) policy.resultTtlSeconds);
            ObjectNode result = JSON.createObjectNode().put("sessionId", session.id).put("status", status).put("live", status.equals("live")).put("reason", reason);
            if (score == null) result.putNull("score"); else result.put("score", score);
            result.put("token", sign(claims)).put("expiresAt", (long) claims.get("exp"));
            result.set("checks", checks);
            ObjectNode report = result.putObject("report").put("durationMs", Math.round((monotonic() - session.created) * 1000));
            report.set("challenges", JSON.valueToTree(session.challenges));
            ArrayNode completed = report.putArray("completed");
            session.results.forEach(completed::add);
            report.put("frames", session.frames);
            report.set("policy", policy.publicView());
            ArrayNode trace = report.putArray("trace");
            List<ObjectNode> readings = new ArrayList<>(session.trace);
            readings.subList(Math.max(0, readings.size() - 120), readings.size()).forEach(trace::add);
            if (options.path("returnSelfie").asBoolean(false) && status.equals("live") && session.endFrame != null)
                result.putObject("selfie").put("base64", Base64.getEncoder().encodeToString(session.endFrame)).put("format", (String) imageSize(session.endFrame)[0]);
            return result;
        } finally {
            session.lock.unlock();
        }
    }

    private ObjectNode verify(JsonNode data, JsonNode options) throws Exception {
        JsonNode value = data.get("token");
        if (value == null || !value.isTextual()) throw new LivenessException("argument", "input.token must be a liveness result token");
        String[] parts = value.asText().split("\\.", -1);
        ObjectNode result = JSON.createObjectNode();
        if (parts.length != 3 || !parts[0].equals(TOKEN_PREFIX)) return result.put("valid", false).put("reason", "malformed");
        byte[] signature, body;
        try {
            signature = Base64.getUrlDecoder().decode(parts[2]);
            body = Base64.getUrlDecoder().decode(parts[1]);
        } catch (IllegalArgumentException e) { return result.put("valid", false).put("reason", "malformed"); }
        if (!MessageDigest.isEqual(signature, hmac(parts[0] + "." + parts[1]))) return result.put("valid", false).put("reason", "signature");
        JsonNode claims;
        try { claims = JSON.readTree(body); } catch (Exception e) { return result.put("valid", false).put("reason", "malformed"); }
        double now = System.currentTimeMillis() / 1000.0;
        if (claims.path("exp").asDouble(0) < now) { result.put("valid", false).put("reason", "expired"); result.set("claims", claims); return result; }
        synchronized (consumed) {
            consumed.values().removeIf(until -> until < now);
            String sid = claims.path("sid").asText();
            if (consumed.containsKey(sid)) { result.put("valid", false).put("reason", "consumed"); result.set("claims", claims); return result; }
            if (options.path("consume").asBoolean(false)) consumed.put(sid, claims.path("exp").asDouble());
        }
        result.put("valid", true);
        result.set("claims", claims);
        return result;
    }

    private synchronized Session session(JsonNode id, String binding) {
        if (id == null || !id.isTextual()) throw new LivenessException("argument", "input.sessionId is required");
        expire();
        Session session = sessions.get(id.asText());
        if (session == null || !safeEquals(session.binding, binding))
            throw new LivenessException("session_not_found", "The liveness session does not exist or has expired");
        return session;
    }

    private void expire() {
        double now = monotonic();
        sessions.values().removeIf(session -> now - session.created > policy.sessionSeconds + 30);
    }

    private List<Signals> measure(byte[] image, Set<String> needs) {
        ObjectNode request = JSON.createObjectNode().put("operation", "analyzeFaces");
        request.set("input", imageInput());
        request.putObject("options").put("maxFaces", 3);
        ArrayNode fields = request.putArray("fields").add("faces.boundingBox").add("faces.headPose");
        if (needs.contains("eyes")) fields.add("faces.quality.eyesClosed");
        if (needs.contains("smile")) fields.add("faces.attributes.smile");
        if (needs.contains("mouth")) fields.add("faces.landmarks");
        JsonNode response = run.run("face.analyze.v1", request, Map.of("photo", image));
        JsonNode error = response.path("error");
        if (error.isObject()) {
            String code = error.path("code").asText("");
            if (code.equals("no_face") || code.equals("face_not_found")) return List.of();
            throw new LivenessException("analysis_failed", error.path("message").asText("The frame could not be analyzed"), true);
        }
        return signalsOf(response.path("result"));
    }

    private byte[] hmac(String text) throws Exception {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(secret, "HmacSHA256"));
        return mac.doFinal(text.getBytes(StandardCharsets.UTF_8));
    }

    private String sign(Map<String, Object> claims) throws Exception {
        String body = URL.encodeToString(JSON.writeValueAsBytes(claims));
        return TOKEN_PREFIX + "." + body + "." + URL.encodeToString(hmac(TOKEN_PREFIX + "." + body));
    }
}
