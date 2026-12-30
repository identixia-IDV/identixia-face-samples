// Server-verified active liveness for .NET products. It behaves exactly like liveness_server.py: the client only
// streams camera frames; the server draws the challenges, measures every frame, runs the state machine, checks the
// passive liveness of frames it chooses, and signs the verdict.
//
//   startLivenessChallenge   {}                                          -> sessionId, frameToken, guide
//   submitLivenessFrame      {input: {sessionId, frameToken, frame: {base64}}} -> prompt, progress, next frameToken
//   finishLivenessChallenge  {input: {sessionId}, options: {returnSelfie}}   -> verdict, signed result token
//   verifyLivenessResult     {input: {token}, options: {consume}}             -> valid, claims
using System.Collections.Concurrent;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Identixia.Evaluation;

/// <summary>A request the service rejects. Code is stable; Retryable tells the client whether to send again.</summary>
public sealed class LivenessException(string code, string message, bool retryable = false) : Exception(message)
{
    public string Code { get; } = code;
    public bool Retryable { get; } = retryable;
}

/// <summary>The active liveness policy. config.yaml sets it under <c>liveness:</c>; clients cannot change it.</summary>
public sealed class LivenessPolicy
{
    public double Threshold = 0.5, TurnDegrees = 22, LookDegrees = 14, CircleDegrees = 12, FrontalDegrees = 12;
    public double PositionTimeoutSeconds = 20, ActionTimeoutSeconds = 8, SameFaceThreshold = 0.7;
    public double EyesClosed = 0.4, EyesOpen = 0.6, BlinkDrop = 0.3, Smile = 0.7, SmileNeutral = 0.4;
    public double MouthOpen = 0.35, MouthClosed = 0.3, MouthRise = 0.12, OutsideToleranceSeconds = 1.5;
    public double MinFaceFill = 0.55, MaxFaceFill = 1.05, SessionSeconds = 120, MinFrameIntervalMs = 60, MinReactionMs = 250;
    public double ResultTtlSeconds = 600, DeepfakeThreshold = 0.5;
    public int Actions = 3, HoldReadings = 2, MaxFrames = 900, MaxFrameBytes = 2 * 1024 * 1024, MinFrameSide = 240, MaxFrameSide = 1920;
    public int MaxRepeatedFrames = 10, MaxSessions = 256;
    public List<string> Challenges = [.. LivenessService.Kinds];

    public static LivenessPolicy From(string config)
    {
        var policy = new LivenessPolicy();
        foreach (var (name, value) in LivenessService.ReadSection(config, "liveness"))
        {
            if (name == "challenges")
            {
                var list = value as List<string> ?? [value.ToString() ?? ""];
                var chosen = list.Where(LivenessService.Kinds.Contains).ToList();
                if (chosen.Count > 0) policy.Challenges = chosen;
                continue;
            }
            var field = typeof(LivenessPolicy).GetField(char.ToUpperInvariant(name[0]) + name[1..]);
            if (field == null || (field.FieldType != typeof(double) && field.FieldType != typeof(int))) continue;
            if (!double.TryParse(value as string, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var number) || !double.IsFinite(number))
                throw new InvalidOperationException($"config.yaml liveness.{name} must be a number");
            field.SetValue(policy, field.FieldType == typeof(int) ? (object)(int)number : number);
        }
        policy.Actions = Math.Max(1, Math.Min(policy.Actions, 6));
        return policy;
    }

    public JsonObject Public() => new()
    {
        ["actions"] = Actions, ["challenges"] = new JsonArray([.. Challenges.Select(c => (JsonNode)c)]), ["threshold"] = Threshold,
        ["turnDegrees"] = TurnDegrees, ["lookDegrees"] = LookDegrees, ["circleDegrees"] = CircleDegrees, ["frontalDegrees"] = FrontalDegrees,
        ["positionTimeoutSeconds"] = PositionTimeoutSeconds, ["actionTimeoutSeconds"] = ActionTimeoutSeconds, ["sameFaceThreshold"] = SameFaceThreshold,
    };
}

/// <summary>What one frame shows about one face.</summary>
public sealed record LivenessSignals(double X, double Y, double Width, double Height, double? Yaw, double Pitch, double? Eyes, double? Smile, double? Mouth);

/// <summary>One server-side active liveness session.</summary>
public sealed class LivenessSession
{
    internal readonly LivenessPolicy Policy;
    internal readonly string Id = LivenessService.Token(), Binding;
    internal string FrameToken = LivenessService.Token();
    internal readonly double Created = LivenessService.Monotonic();
    internal readonly List<string> Challenges;
    internal string Phase = "positioning", Prompt = "no_face";
    internal string? Failure;
    internal int Index, Held, Frames, Repeats, Width, Height;
    internal bool Armed, Outside;
    internal double ActionProgress, PhaseStarted, ArmedAt, LastFrameAt, Peak, StartYaw, EndYaw;
    internal double? OutsideSince, BaselineEyes, BaselineMouth;
    internal (double X, double Y)? LastCenter;
    internal readonly HashSet<string> Hashes = [];
    internal JsonObject? Guide, Face;
    internal byte[]? StartFrame, EndFrame, SpotFrame;
    internal readonly int SpotIndex;
    internal List<int> Circle = [];
    internal readonly List<JsonObject> Results = [];
    internal readonly LinkedList<JsonObject> Trace = new();
    internal readonly SemaphoreSlim Gate = new(1, 1);

    internal LivenessSession(LivenessPolicy policy, ISet<string> capabilities, string binding)
    {
        Policy = policy;
        Binding = binding;
        PhaseStarted = Created;
        Challenges = Plan(capabilities);
        SpotIndex = RandomNumberGenerator.GetInt32(Challenges.Count);
    }

    static T Choice<T>(IList<T> items) => items[RandomNumberGenerator.GetInt32(items.Count)];

    List<string> Plan(ISet<string> capabilities)
    {
        var kinds = LivenessService.Kinds.Where(k => Policy.Challenges.Contains(k) && capabilities.Contains(k)).ToList();
        if (kinds.Count == 0) kinds.Add("turn");
        var movement = kinds.Where(LivenessService.Movements.Contains).ToList();
        var expression = kinds.Where(k => !LivenessService.Movements.Contains(k)).ToList();
        var drawn = new List<string>();
        if (Policy.Actions >= 2 && movement.Count > 0 && expression.Count > 0) { drawn.Add(Choice(movement)); drawn.Add(Choice(expression)); }
        while (drawn.Count < Policy.Actions)
        {
            var options = kinds.Where(k => !drawn.Contains(k)).ToList();
            drawn.Add(Choice(options.Count > 0 ? options : kinds));
        }
        for (var i = drawn.Count - 1; i > 0; i--)
        {
            var j = RandomNumberGenerator.GetInt32(i + 1);
            (drawn[i], drawn[j]) = (drawn[j], drawn[i]);
        }
        for (var i = 1; i < drawn.Count; i++)
        {
            if (drawn[i] != drawn[i - 1]) continue;
            for (var k = 0; k < drawn.Count; k++)
                if (drawn[k] != drawn[i] && (k == 0 || drawn[k - 1] != drawn[i])) { (drawn[i], drawn[k]) = (drawn[k], drawn[i]); break; }
        }
        bool left = RandomNumberGenerator.GetInt32(2) == 0, up = RandomNumberGenerator.GetInt32(2) == 0;
        var plan = new List<string>();
        foreach (var kind in drawn)
        {
            switch (kind)
            {
                case "turn": plan.Add(left ? "turn-left" : "turn-right"); left = !left; break;
                case "look": plan.Add(up ? "look-up" : "look-down"); up = !up; break;
                case "circle": plan.Add(RandomNumberGenerator.GetInt32(2) == 1 ? "circle-clockwise" : "circle-counterclockwise"); break;
                default: plan.Add(kind); break;
            }
        }
        return plan;
    }

    internal string? Challenge => Phase == "challenge" ? Challenges[Index] : null;
    internal bool Closed => Phase is "checking" or "finished";

    internal ISet<string> Needs
    {
        get
        {
            var challenge = Challenge;
            if (challenge == null || (!Armed && LivenessService.Movements.Contains(LivenessService.KindOf(challenge)))) return new HashSet<string> { "pose" };
            return LivenessService.KindOf(challenge) switch
            {
                "blink" => new HashSet<string> { "pose", "eyes" },
                "smile" => new HashSet<string> { "pose", "smile" },
                "mouth" => new HashSet<string> { "pose", "mouth" },
                _ => new HashSet<string> { "pose" },
            };
        }
    }

    double Progress
    {
        get
        {
            double steps = Challenges.Count + 1;
            return Phase switch
            {
                "positioning" => 0,
                "challenge" => (Index + ActionProgress) / steps,
                "final" => Challenges.Count / steps,
                _ => 1,
            };
        }
    }

    /// <summary>Checks a frame before any analysis; throws for frames that must not be measured.</summary>
    internal void Accept(byte[] data, double now)
    {
        if (Frames >= Policy.MaxFrames) { Fail("The session received too many frames."); throw new LivenessException("session_closed", Failure!); }
        if (LastFrameAt > 0 && (now - LastFrameAt) * 1000 < Policy.MinFrameIntervalMs)
            throw new LivenessException("rate_limited", "Frames are arriving too fast; wait for each response before sending the next frame.", true);
        if (data.Length > Policy.MaxFrameBytes) throw new LivenessException("invalid_frame", $"A frame must be at most {Policy.MaxFrameBytes / 1024} KB");
        var (_, w, h) = LivenessService.ImageSize(data);
        if (Math.Min(w, h) < Policy.MinFrameSide || Math.Max(w, h) > Policy.MaxFrameSide)
            throw new LivenessException("invalid_frame", $"Frame sides must be between {Policy.MinFrameSide} and {Policy.MaxFrameSide} pixels");
        if (Guide == null) { Width = w; Height = h; Guide = LivenessService.OvalGuide(w, h); }
        else if (Width != w || Height != h) { Fail("The camera changed during the session."); throw new LivenessException("session_closed", Failure!); }
        var digest = Convert.ToHexString(SHA256.HashData(data));
        if (Hashes.Contains(digest))
        {
            // A stalled camera repeats a frame now and then; a stream of repeats is a replayed or injected feed.
            Repeats++;
            if (Repeats >= Policy.MaxRepeatedFrames) { Fail("The camera kept sending the same frame."); throw new LivenessException("session_closed", Failure!); }
            throw new LivenessException("duplicate_frame", "This frame was already sent; send the next camera frame.", true);
        }
        Hashes.Add(digest);
        Frames++;
        LastFrameAt = now;
    }

    internal void Update(List<LivenessSignals> faces, byte[] frame, double now)
    {
        if (Failure != null || Closed) return;
        Face = null;
        var elapsed = now - PhaseStarted;
        var challenge = Challenge;
        var limit = Policy.ActionTimeoutSeconds * (challenge != null && challenge.StartsWith("circle") ? 1.6 : 1);
        if (Phase == "positioning" && elapsed > Policy.PositionTimeoutSeconds) { Fail("Could not find a steady face inside the oval in time."); return; }
        if (Phase != "positioning" && elapsed > limit) { Fail("The challenge was not completed in time."); return; }
        if (faces.Count != 1)
        {
            Held = 0;
            if (Phase != "positioning" && faces.Count > 1) { Fail("A second face appeared during the challenge."); return; }
            if (Phase != "positioning") { Away(now); return; }
            Prompt = faces.Count == 0 ? "no_face" : "multiple_faces";
            return;
        }
        var f = faces[0];
        var guide = Guide!;
        double gx = (double)guide["centerX"]!, gy = (double)guide["centerY"]!, rx = (double)guide["radiusX"]!, ry = (double)guide["radiusY"]!;
        double cx = (f.X + f.Width / 2) / Width, cy = (f.Y + f.Height / 2) / Height;
        var offset = Math.Sqrt(Math.Pow((cx - gx) / rx, 2) + Math.Pow((cy - gy) / ry, 2));
        var fill = f.Width / Width / (2 * rx);
        Face = new JsonObject
        {
            ["box"] = new JsonObject { ["x"] = LivenessService.Round(f.X / Width, 4), ["y"] = LivenessService.Round(f.Y / Height, 4),
                ["width"] = LivenessService.Round(f.Width / Width, 4), ["height"] = LivenessService.Round(f.Height / Height, 4) },
            ["inOval"] = offset <= 0.6,
        };
        if (LastCenter is { } last && Phase != "positioning" && Math.Sqrt(Math.Pow(cx - last.X, 2) + Math.Pow(cy - last.Y, 2)) > 0.25)
        {
            Fail("The face moved too fast or was replaced during the challenge.");
            return;
        }
        LastCenter = (cx, cy);
        var reading = new JsonObject
        {
            ["t"] = Math.Round((now - Created) * 1000), ["phase"] = PhaseName, ["offset"] = LivenessService.Round(offset, 2), ["fill"] = LivenessService.Round(fill, 2),
        };
        if (f.Yaw is { } yawValue) reading["yaw"] = LivenessService.Round(yawValue, 2);
        reading["pitch"] = LivenessService.Round(f.Pitch, 2);
        if (f.Eyes is { } eyes) reading["eyes"] = LivenessService.Round(eyes, 2);
        if (f.Smile is { } smile) reading["smile"] = LivenessService.Round(smile, 2);
        if (f.Mouth is { } mouth) reading["mouth"] = LivenessService.Round(mouth, 2);
        Trace.AddLast(reading);
        while (Trace.Count > 300) Trace.RemoveFirst();

        if (Phase == "positioning")
        {
            if (f.Yaw == null) { Held = 0; Prompt = "hold_still"; return; }
            Prompt = fill < Policy.MinFaceFill ? "move_closer" : fill > Policy.MaxFaceFill ? "move_back" : offset > 0.3 ? "center"
                : !Frontal(f) ? "look_straight" : "hold_still";
            if (Prompt != "hold_still") { Held = 0; return; }
            KeepFrontal(frame, f, true);
            Held++;
            if (Held >= Policy.HoldReadings + 1) Begin(0, now);
            return;
        }
        if (offset > 0.6 || fill < Policy.MinFaceFill * 0.7 || fill > Policy.MaxFaceFill * 1.25) { Away(now); return; }
        Outside = false;
        OutsideSince = null;
        if (Phase == "challenge") Step(f, frame, now);
        else if (Phase == "final")
        {
            if (Frontal(f))
            {
                KeepFrontal(frame, f, false);
                Held++;
                Prompt = "hold_still";
                if (Held >= Policy.HoldReadings) { Advance("checking", now); Prompt = "checking"; }
            }
            else { Held = 0; Prompt = "look_straight"; }
        }
    }

    void Step(LivenessSignals f, byte[] frame, double now)
    {
        var challenge = Challenge!;
        var kind = LivenessService.KindOf(challenge);
        if (!Armed)
        {
            if (Neutral(kind, f)) { Armed = true; Held = 0; ArmedAt = now; BaselineEyes = f.Eyes; BaselineMouth = f.Mouth; Prompt = challenge; }
            else { Held = 0; Prompt = "relax"; }
            return;
        }
        Prompt = challenge;
        var done = false;
        if (kind == "turn" && f.Yaw is { } yaw)
        {
            var degrees = challenge == "turn-left" ? yaw : -yaw;
            ActionProgress = LivenessService.Clamp(degrees / Policy.TurnDegrees);
            Peak = Math.Max(Peak, degrees);
            done = Hold(degrees >= Policy.TurnDegrees && Math.Abs(f.Pitch) < Policy.TurnDegrees);
        }
        else if (kind == "look" && f.Yaw is { } lookYaw)
        {
            var degrees = challenge == "look-up" ? f.Pitch : -f.Pitch;
            ActionProgress = LivenessService.Clamp(degrees / Policy.LookDegrees);
            Peak = Math.Max(Peak, degrees);
            done = Hold(degrees >= Policy.LookDegrees && Math.Abs(lookYaw) < Policy.TurnDegrees);
        }
        else if (kind == "circle" && f.Yaw != null) done = CircleStep(challenge == "circle-clockwise", f);
        else if (kind == "blink" && f.Eyes is { } eyes)
        {
            var baseline = BaselineEyes is { } b && b != 0 ? b : Policy.EyesOpen;
            if (eyes <= Policy.EyesClosed || baseline - eyes >= Policy.BlinkDrop) { Peak = Math.Max(Peak, 1 - eyes); ActionProgress = 0.6; }
            done = ActionProgress >= 0.6 && eyes >= Math.Min(Policy.EyesOpen, baseline - 0.1);
        }
        else if (kind == "smile" && f.Smile is { } smile)
        {
            ActionProgress = LivenessService.Clamp(smile / Policy.Smile);
            Peak = Math.Max(Peak, smile);
            done = Hold(smile >= Policy.Smile);
        }
        else if (kind == "mouth" && f.Mouth is { } mouth)
        {
            var target = Math.Max(Policy.MouthOpen, (BaselineMouth ?? 0) + Policy.MouthRise);
            ActionProgress = LivenessService.Clamp(mouth / target);
            Peak = Math.Max(Peak, mouth);
            done = Hold(mouth >= target);
        }
        if (!done) return;
        if ((now - ArmedAt) * 1000 < Policy.MinReactionMs) { Fail("The response came faster than a person can react."); return; }
        if (Index == SpotIndex) SpotFrame = frame;
        Results.Add(new JsonObject { ["challenge"] = challenge, ["durationMs"] = Math.Round((now - PhaseStarted) * 1000), ["peak"] = LivenessService.Round(Peak, 2) });
        if (Index + 1 < Challenges.Count) Begin(Index + 1, now);
        else { Advance("final", now); Prompt = "look_straight"; }
    }

    bool Neutral(string kind, LivenessSignals f) => LivenessService.Movements.Contains(kind) ? Frontal(f) : kind switch
    {
        "blink" => f.Eyes is { } eyes && eyes >= Policy.EyesOpen,
        "smile" => f.Smile is { } smile && smile < Policy.SmileNeutral,
        _ => f.Mouth is { } mouth && mouth < Policy.MouthClosed,
    };

    bool Frontal(LivenessSignals f) => f.Yaw is { } yaw && Math.Abs(yaw) < Policy.FrontalDegrees && Math.Abs(f.Pitch) < Policy.FrontalDegrees * 1.6;

    bool CircleStep(bool clockwise, LivenessSignals f)
    {
        double t = Policy.CircleDegrees, yaw = f.Yaw!.Value, pitch = f.Pitch;
        int sector;
        if (yaw >= t && Math.Abs(pitch) < t * 1.5) sector = 0;
        else if (pitch >= t * 0.8 && Math.Abs(yaw) < t * 1.8) sector = 1;
        else if (yaw <= -t && Math.Abs(pitch) < t * 1.5) sector = 2;
        else if (pitch <= -t * 0.8 && Math.Abs(yaw) < t * 1.8) sector = 3;
        else return false;
        var step = clockwise ? 1 : 3;
        if (Circle.Count == 0 || sector == (Circle[^1] + step) % 4) Circle.Add(sector);
        else if (sector != Circle[^1]) Circle = [sector];
        ActionProgress = Math.Max(0, Circle.Count - 1) / 3.0;
        return Circle.Count >= 4;
    }

    bool Hold(bool condition)
    {
        Held = condition ? Held + 1 : 0;
        return Held >= Policy.HoldReadings;
    }

    void Away(double now)
    {
        OutsideSince ??= now;
        Outside = true;
        Held = 0;
        Prompt = "keep_in_oval";
        if (now - OutsideSince > Policy.OutsideToleranceSeconds) Fail("The face left the oval during the challenge.");
    }

    void Begin(int index, double now)
    {
        Index = index;
        Armed = false;
        Circle = [];
        Peak = 0;
        ActionProgress = 0;
        Advance("challenge", now);
        Prompt = "relax";
    }

    void Advance(string phase, double now) { Phase = phase; Held = 0; PhaseStarted = now; }

    void KeepFrontal(byte[] frame, LivenessSignals f, bool start)
    {
        var yaw = Math.Abs(f.Yaw ?? 0);
        if (start && (StartFrame == null || yaw < StartYaw)) { StartFrame = frame; StartYaw = yaw; }
        if (!start && (EndFrame == null || yaw < EndYaw)) { EndFrame = frame; EndYaw = yaw; }
    }

    internal void Fail(string reason)
    {
        Failure ??= reason;
        Phase = "finished";
        Prompt = "failed";
    }

    string PhaseName => Phase == "challenge" ? $"{Index + 1}-{Challenge}" + (Armed ? "" : "-neutral") : Phase;

    internal JsonObject State()
    {
        var challenge = Challenge;
        return new JsonObject
        {
            ["sessionId"] = Id,
            ["frameToken"] = Closed ? null : FrameToken,
            ["phase"] = Phase,
            ["prompt"] = new JsonObject { ["code"] = Prompt, ["text"] = LivenessService.Prompts.GetValueOrDefault(Prompt, "") },
            ["challenge"] = challenge == null ? null : new JsonObject
            {
                ["index"] = Index, ["count"] = Challenges.Count, ["id"] = challenge, ["kind"] = LivenessService.KindOf(challenge), ["armed"] = Armed,
            },
            ["completed"] = Results.Count,
            ["count"] = Challenges.Count,
            ["progress"] = LivenessService.Round(Progress, 3),
            ["actionProgress"] = LivenessService.Round(ActionProgress, 3),
            ["outside"] = Outside,
            ["guide"] = Guide?.DeepClone(),
            ["face"] = Face?.DeepClone(),
            ["failure"] = Failure,
            ["readyToFinish"] = Closed,
            ["expiresInSeconds"] = Math.Max(0, Math.Round(Policy.SessionSeconds - (LivenessService.Monotonic() - Created))),
        };
    }
}

/// <summary>Runs active liveness sessions for one product.</summary>
public sealed class LivenessService
{
    public static readonly HashSet<string> Operations = ["startLivenessChallenge", "submitLivenessFrame", "finishLivenessChallenge", "verifyLivenessResult"];
    internal static readonly string[] Kinds = ["turn", "look", "circle", "blink", "smile", "mouth"];
    internal static readonly HashSet<string> Movements = ["turn", "look", "circle"];
    const string TokenPrefix = "ixl1";
    internal static readonly Dictionary<string, string> Prompts = new()
    {
        ["no_face"] = "Place your face inside the oval",
        ["multiple_faces"] = "Only one person should be in view",
        ["move_closer"] = "Move closer",
        ["move_back"] = "Move a little farther away",
        ["center"] = "Center your face in the oval",
        ["keep_in_oval"] = "Keep your face inside the oval",
        ["look_straight"] = "Look straight at the screen",
        ["hold_still"] = "Hold still",
        ["relax"] = "Relax your face and look straight ahead",
        ["turn-left"] = "Slowly turn your head to the left",
        ["turn-right"] = "Slowly turn your head to the right",
        ["look-up"] = "Slowly look up",
        ["look-down"] = "Slowly look down",
        ["circle-clockwise"] = "Slowly move your head in a circle",
        ["circle-counterclockwise"] = "Slowly move your head in a circle",
        ["blink"] = "Blink your eyes",
        ["smile"] = "Smile",
        ["mouth"] = "Open your mouth",
        ["checking"] = "Verifying…",
        ["failed"] = "The check could not be completed",
    };

    /// <summary>Executes one SDK request and returns the parsed response.</summary>
    public delegate JsonNode Runner(string pipeline, JsonObject request, Dictionary<string, byte[]> parts);

    readonly Runner run;
    public readonly LivenessPolicy Policy;
    readonly HashSet<string> capabilities = ["turn", "look", "circle"];
    readonly bool deepfake, sameFace;
    readonly byte[] secret;
    internal readonly ConcurrentDictionary<string, LivenessSession> Sessions = new();
    readonly Dictionary<string, double> consumed = [];
    readonly object gate = new();

    /// <summary>Reads the policy and signing secret from config.yaml; the product's model files decide the challenges offered.</summary>
    public LivenessService(Runner run, IEnumerable<string> modelFiles, string config)
    {
        this.run = run;
        Policy = LivenessPolicy.From(config);
        var models = string.Join(" ", modelFiles);
        if (models.Contains("quality-s5")) capabilities.Add("blink");
        if (models.Contains("attributes-s7")) capabilities.Add("smile");
        if (models.Contains("landmarks/")) capabilities.Add("mouth");
        deepfake = models.Contains("deepfake/");
        sameFace = models.Contains("recognition/");
        var configured = Environment.GetEnvironmentVariable("IDENTIXIA_LIVENESS_SECRET");
        if (string.IsNullOrEmpty(configured)) configured = ReadSection(config, "liveness").GetValueOrDefault("secret") as string ?? "";
        if (configured.Length > 0)
        {
            if (configured.Length < 32) throw new InvalidOperationException("The liveness signing secret must be at least 32 characters");
            secret = Encoding.UTF8.GetBytes(configured);
        }
        else secret = RandomNumberGenerator.GetBytes(32);
    }

    /// <summary>The flat <c>key: value</c> and <c>key: [a, b]</c> entries of one top-level section of a config.yaml.</summary>
    public static Dictionary<string, object> ReadSection(string config, string section)
    {
        var values = new Dictionary<string, object>();
        if (!File.Exists(config)) return values;
        string? current = null;
        foreach (var raw in File.ReadAllLines(config))
        {
            var line = raw.Split(" #")[0].TrimEnd();
            if (line.Trim().Length == 0 || line.Trim().StartsWith('#')) continue;
            if (!line.StartsWith(' ')) { current = line.Split(':')[0].Trim(); continue; }
            var at = line.IndexOf(':');
            if (current != section || at < 0) continue;
            var key = line[..at].Trim();
            var value = line[(at + 1)..].Trim().Trim('"', '\'');
            values[key] = value.StartsWith('[') && value.EndsWith(']')
                ? value[1..^1].Split(',').Select(item => item.Trim().Trim('"', '\'')).Where(item => item.Length > 0).ToList()
                : value;
        }
        return values;
    }

    /// <summary>The format, width, and height of a JPEG or PNG, read from its header.</summary>
    internal static (string Format, int Width, int Height) ImageSize(byte[] data)
    {
        static int U16(byte[] d, int i) => (d[i] << 8) | d[i + 1];
        static int U32(byte[] d, int i) => (int)(((uint)d[i] << 24) | ((uint)d[i + 1] << 16) | ((uint)d[i + 2] << 8) | d[i + 3]);
        if (data.Length >= 24 && data.AsSpan(0, 8).SequenceEqual(new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A }) && Encoding.ASCII.GetString(data, 12, 4) == "IHDR")
            return ("png", U32(data, 16), U32(data, 20));
        if (data.Length > 2 && data[0] == 0xFF && data[1] == 0xD8)
        {
            var index = 2;
            while (index + 9 < data.Length)
            {
                if (data[index] != 0xFF) { index++; continue; }
                int marker = data[index + 1];
                if (marker is 0xD8 or 0x01 or (>= 0xD0 and <= 0xD7) or 0xFF) { index += marker == 0xFF ? 1 : 2; continue; }
                var length = U16(data, index + 2);
                if (marker is 0xC0 or 0xC1 or 0xC2 or 0xC3 or 0xC5 or 0xC6 or 0xC7 or 0xC9 or 0xCA or 0xCB or 0xCD or 0xCE or 0xCF)
                    return ("jpeg", U16(data, index + 7), U16(data, index + 5));
                index += 2 + length;
            }
        }
        throw new LivenessException("invalid_frame", "A frame must be a JPEG or PNG image");
    }

    internal static string Token() => Base64Url(RandomNumberGenerator.GetBytes(24));
    static string Base64Url(byte[] data) => Convert.ToBase64String(data).TrimEnd('=').Replace('+', '-').Replace('/', '_');

    static byte[]? FromBase64Url(string text)
    {
        if (text.Length == 0 || text.Any(c => !(char.IsAsciiLetterOrDigit(c) || c == '-' || c == '_'))) return null;
        var padded = text.Replace('-', '+').Replace('_', '/');
        padded += new string('=', (4 - padded.Length % 4) % 4);
        try { return Convert.FromBase64String(padded); } catch (FormatException) { return null; }
    }

    internal static double Clamp(double value) => Math.Max(0, Math.Min(1, value));
    internal static double Round(double value, int digits) => Math.Round(value, digits, MidpointRounding.AwayFromZero);
    internal static string KindOf(string challenge) => challenge.Split('-', 2)[0];
    internal static double Monotonic() => System.Diagnostics.Stopwatch.GetTimestamp() / (double)System.Diagnostics.Stopwatch.Frequency;

    static bool SafeEquals(string a, string b) => CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(a), Encoding.UTF8.GetBytes(b));

    static double? Number(JsonNode? node) =>
        node is JsonValue value && value.GetValueKind() == JsonValueKind.Number ? value.GetValue<double>() : null;

    internal static JsonObject OvalGuide(int width, int height)
    {
        var ovalHeight = Math.Min(height * 0.72, width * 0.82 / 0.75);
        var ovalWidth = ovalHeight * 0.75;
        return new JsonObject { ["centerX"] = 0.5, ["centerY"] = Round((height * 0.08 + ovalHeight / 2) / height, 4), ["radiusX"] = Round(ovalWidth / 2 / width, 4), ["radiusY"] = Round(ovalHeight / 2 / height, 4) };
    }

    internal static List<LivenessSignals> SignalsOf(JsonNode? result)
    {
        var faces = new List<LivenessSignals>();
        if (result?["faces"] is not JsonArray list) return faces;
        foreach (var face in list)
        {
            if (face?["boundingBox"] is not JsonObject box) continue;
            var pose = face["headPose"] as JsonObject ?? face["quality"]?["angles"] as JsonObject;
            var closed = face["quality"]?["eyesClosed"];
            var sides = new[] { Number(closed?["left"]), Number(closed?["right"]) }.Where(v => v != null).Select(v => v!.Value).ToList();
            faces.Add(new LivenessSignals(Number(box["x"]) ?? 0, Number(box["y"]) ?? 0, Number(box["width"]) ?? 0, Number(box["height"]) ?? 0,
                Number(pose?["yaw"]), Number(pose?["pitch"]) ?? 0, sides.Count > 0 ? 1 - sides.Average() : null,
                Number(face["attributes"]?["smile"]?["score"]), MouthOpenness(face)));
        }
        return faces;
    }

    /// <summary>The inner lip gap over the mouth width, from the server.29 or mobile.29 points 22 to 26.</summary>
    static double? MouthOpenness(JsonNode face)
    {
        if (face["landmarks"]?["points"] is not JsonArray points || points.Count < 27) return null;
        (double X, double Y) P(int i) => (Number(points[i]?["x"]) ?? 0, Number(points[i]?["y"]) ?? 0);
        var (left, right, upper, lower) = (P(22), P(23), P(25), P(26));
        var width = Math.Sqrt(Math.Pow(right.X - left.X, 2) + Math.Pow(right.Y - left.Y, 2));
        if (width < 1) return null;
        return Math.Sqrt(Math.Pow(lower.X - upper.X, 2) + Math.Pow(lower.Y - upper.Y, 2)) / width;
    }

    /// <summary>A stable identifier of the caller a session is bound to.</summary>
    public static string Binding(string? address, string? userAgent, string? authorization) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes($"{address}|{userAgent}|{authorization}"))).ToLowerInvariant();

    /// <summary>Answers one liveness request; <paramref name="binding"/> identifies the caller.</summary>
    public JsonObject Handle(JsonNode request, string binding)
    {
        var operation = request["operation"]?.GetValue<string>() ?? "";
        var input = request["input"] as JsonObject ?? [];
        var options = request["options"] as JsonObject ?? [];
        try
        {
            var result = operation switch
            {
                "startLivenessChallenge" => Start(binding),
                "submitLivenessFrame" => Submit(input, binding),
                "finishLivenessChallenge" => Finish(input, options, binding),
                _ => Verify(input, options),
            };
            return new JsonObject { ["schema"] = "ix.face/1", ["operation"] = operation, ["metadata"] = new JsonObject { ["status"] = 0, ["state"] = "completed" },
                ["result"] = result, ["error"] = null };
        }
        catch (Exception error)
        {
            var failure = error as LivenessException;
            return new JsonObject { ["schema"] = "ix.face/1", ["operation"] = operation, ["metadata"] = new JsonObject { ["status"] = -1, ["state"] = "error" },
                ["result"] = null, ["error"] = new JsonObject { ["code"] = failure?.Code ?? "internal", ["message"] = error.Message, ["retryable"] = failure?.Retryable ?? false } };
        }
    }

    JsonObject Start(string binding)
    {
        LivenessSession session;
        lock (gate)
        {
            Expire();
            if (Sessions.Count >= Policy.MaxSessions) throw new LivenessException("busy", "Too many liveness sessions are running; try again shortly.", true);
            session = new LivenessSession(Policy, capabilities, binding);
            Sessions[session.Id] = session;
        }
        var state = session.State();
        state["guide"] = OvalGuide(640, 480);
        state["frame"] = new JsonObject { ["format"] = "jpeg", ["minSide"] = Policy.MinFrameSide, ["maxSide"] = Policy.MaxFrameSide, ["maxBytes"] = Policy.MaxFrameBytes,
            ["minIntervalMs"] = Policy.MinFrameIntervalMs, ["recommendedWidth"] = 640 };
        state["policy"] = Policy.Public();
        return state;
    }

    JsonObject Submit(JsonObject data, string binding)
    {
        var session = Session(data["sessionId"], binding);
        var encoded = data["frame"]?["base64"] is JsonValue v && v.GetValueKind() == JsonValueKind.String ? v.GetValue<string>() : "";
        if (encoded.Length == 0) throw new LivenessException("invalid_frame", "input.frame.base64 must hold a JPEG or PNG frame");
        if (encoded.Length > Policy.MaxFrameBytes * 4L / 3 + 4) throw new LivenessException("invalid_frame", $"A frame must be at most {Policy.MaxFrameBytes / 1024} KB");
        byte[] image;
        try { image = Convert.FromBase64String(encoded); }
        catch (FormatException) { throw new LivenessException("invalid_frame", "input.frame.base64 is not valid base64"); }
        if (!session.Gate.Wait(0)) throw new LivenessException("rate_limited", "Wait for each response before sending the next frame.", true);
        try
        {
            var token = data["frameToken"] is JsonValue t && t.GetValueKind() == JsonValueKind.String ? t.GetValue<string>() : "";
            if (!SafeEquals(token, session.FrameToken))
            {
                session.Fail("A frame arrived out of order or was replayed.");
                throw new LivenessException("session_closed", session.Failure!);
            }
            if (session.Closed) throw new LivenessException("session_closed", session.Failure ?? "Every challenge is done; finish the session.");
            var now = Monotonic();
            if (now - session.Created > Policy.SessionSeconds) { session.Fail("The session expired."); throw new LivenessException("session_closed", session.Failure!); }
            session.Accept(image, now);
            session.Update(Measure(image, session.Needs), image, now);
            session.FrameToken = Token();
            return session.State();
        }
        finally { session.Gate.Release(); }
    }

    static JsonObject ImageInput() => new() { ["media"] = new JsonObject { ["image"] = new JsonObject { ["part"] = "photo" } } };

    static double? ScoreOf(JsonNode response)
    {
        var score = response["result"]?["score"];
        if (score is JsonObject value) score = value["value"];
        return Number(score);
    }

    JsonObject Finish(JsonObject data, JsonObject options, string binding)
    {
        var session = Session(data["sessionId"], binding);
        session.Gate.Wait();
        try
        {
            Sessions.TryRemove(session.Id, out _);
            if (options["cancel"] is JsonValue cancel && cancel.GetValueKind() == JsonValueKind.True)
            {
                var reason = options["reason"] is JsonValue r && r.GetValueKind() == JsonValueKind.String ? r.GetValue<string>() : "";
                if (reason.Length == 0) reason = "Cancelled by the user.";
                session.Fail(reason.Length > 200 ? reason[..200] : reason);
            }
            else if (!session.Closed) session.Fail("The session was finished before every challenge was done.");
            var checks = new JsonObject();
            var scores = new List<double>();
            var passive = new List<double>();
            double? deepfakeScore = null;
            if (session.Failure == null)
            {
                var frames = new[] { session.StartFrame, session.SpotFrame, session.EndFrame }.Where(f => f != null).Select(f => f!).ToList();
                foreach (var frame in frames)
                {
                    var score = ScoreOf(run("face.liveness.v1", new JsonObject { ["operation"] = "detectPresentationAttack", ["input"] = ImageInput(),
                        ["options"] = new JsonObject { ["policy"] = "liveness.passive.v1", ["faceSelection"] = "largest" } }, new() { ["photo"] = frame }));
                    if (score == null) { session.Fail("The passive liveness check could not measure a frame."); break; }
                    passive.Add(Round(score.Value, 4));
                    scores.Add(score.Value);
                }
                checks["passive"] = new JsonObject { ["frames"] = frames.Count, ["scores"] = new JsonArray([.. passive.Select(s => (JsonNode)s)]), ["threshold"] = Policy.Threshold };
                if (session.Failure == null && deepfake && session.EndFrame != null)
                {
                    var score = ScoreOf(run("face.liveness.v1", new JsonObject { ["operation"] = "detectDeepfake", ["input"] = ImageInput(), ["options"] = new JsonObject { ["captureSource"] = "camera" } },
                        new() { ["photo"] = session.EndFrame }));
                    if (score != null) { deepfakeScore = Round(score.Value, 4); }
                    checks["deepfake"] = new JsonObject { ["score"] = deepfakeScore, ["threshold"] = Policy.DeepfakeThreshold };
                }
                if (session.Failure == null && sameFace && session.StartFrame != null && session.EndFrame != null)
                {
                    var response = run("face.identity.method3.v1", new JsonObject
                    {
                        ["operation"] = "compareFaces",
                        ["input"] = new JsonObject { ["probe"] = new JsonObject { ["image"] = new JsonObject { ["part"] = "photo" } },
                            ["reference"] = new JsonObject { ["image"] = new JsonObject { ["part"] = "portrait" } } },
                    }, new() { ["photo"] = session.StartFrame, ["portrait"] = session.EndFrame });
                    var similarity = Number(response["result"]?["similarityScore"]?["value"]);
                    checks["sameFace"] = new JsonObject { ["similarity"] = similarity, ["threshold"] = Policy.SameFaceThreshold };
                    if (similarity == null || similarity < Policy.SameFaceThreshold) session.Fail("The face at the end of the challenge is not the face at the start.");
                }
            }
            var spoof = session.Failure == null && (passive.Count == 0 || passive.Min() < Policy.Threshold || (deepfakeScore != null && deepfakeScore > Policy.DeepfakeThreshold));
            var status = session.Failure != null ? "failed" : spoof ? "spoof" : "live";
            var reasonText = session.Failure ?? (spoof ? "The passive liveness check found signs of a presentation attack." : "Every challenge and the passive liveness check passed.");
            double? overall = scores.Count > 0 ? Round(scores.Min(), 4) : null;
            var issued = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
            var expires = issued + (long)Policy.ResultTtlSeconds;
            var claims = new SortedDictionary<string, object?>(StringComparer.Ordinal)
            {
                ["v"] = 1, ["iss"] = "identixia", ["typ"] = "liveness", ["sid"] = session.Id, ["status"] = status, ["live"] = status == "live",
                ["score"] = overall, ["challenges"] = session.Challenges, ["completed"] = session.Results.Count, ["iat"] = issued, ["exp"] = expires,
            };
            var result = new JsonObject
            {
                ["sessionId"] = session.Id, ["status"] = status, ["live"] = status == "live", ["reason"] = reasonText, ["score"] = overall,
                ["token"] = Sign(claims), ["expiresAt"] = expires, ["checks"] = checks,
                ["report"] = new JsonObject
                {
                    ["durationMs"] = Math.Round((Monotonic() - session.Created) * 1000),
                    ["challenges"] = new JsonArray([.. session.Challenges.Select(c => (JsonNode)c)]),
                    ["completed"] = new JsonArray([.. session.Results.Select(r => r.DeepClone())]),
                    ["frames"] = session.Frames,
                    ["policy"] = Policy.Public(),
                    ["trace"] = new JsonArray([.. session.Trace.Skip(Math.Max(0, session.Trace.Count - 120)).Select(r => r.DeepClone())]),
                },
            };
            if (options["returnSelfie"] is JsonValue selfie && selfie.GetValueKind() == JsonValueKind.True && status == "live" && session.EndFrame != null)
                result["selfie"] = new JsonObject { ["base64"] = Convert.ToBase64String(session.EndFrame), ["format"] = ImageSize(session.EndFrame).Format };
            return result;
        }
        finally { session.Gate.Release(); }
    }

    JsonObject Verify(JsonObject data, JsonObject options)
    {
        if (data["token"] is not JsonValue value || value.GetValueKind() != JsonValueKind.String)
            throw new LivenessException("argument", "input.token must be a liveness result token");
        var parts = value.GetValue<string>().Split('.');
        if (parts.Length != 3 || parts[0] != TokenPrefix) return new JsonObject { ["valid"] = false, ["reason"] = "malformed" };
        var signature = FromBase64Url(parts[2]);
        var body = FromBase64Url(parts[1]);
        if (signature == null || body == null) return new JsonObject { ["valid"] = false, ["reason"] = "malformed" };
        if (!CryptographicOperations.FixedTimeEquals(signature, HMACSHA256.HashData(secret, Encoding.UTF8.GetBytes(parts[0] + "." + parts[1]))))
            return new JsonObject { ["valid"] = false, ["reason"] = "signature" };
        JsonNode? claims;
        try { claims = JsonNode.Parse(body); } catch (JsonException) { return new JsonObject { ["valid"] = false, ["reason"] = "malformed" }; }
        var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0;
        var expires = Number(claims?["exp"]) ?? 0;
        if (expires < now) return new JsonObject { ["valid"] = false, ["reason"] = "expired", ["claims"] = claims };
        var sid = claims?["sid"]?.GetValue<string>() ?? "";
        lock (gate)
        {
            foreach (var stale in consumed.Where(item => item.Value < now).Select(item => item.Key).ToList()) consumed.Remove(stale);
            if (consumed.ContainsKey(sid)) return new JsonObject { ["valid"] = false, ["reason"] = "consumed", ["claims"] = claims };
            if (options["consume"] is JsonValue consume && consume.GetValueKind() == JsonValueKind.True) consumed[sid] = expires;
        }
        return new JsonObject { ["valid"] = true, ["claims"] = claims };
    }

    LivenessSession Session(JsonNode? id, string binding)
    {
        if (id is not JsonValue value || value.GetValueKind() != JsonValueKind.String) throw new LivenessException("argument", "input.sessionId is required");
        lock (gate) Expire();
        if (!Sessions.TryGetValue(value.GetValue<string>(), out var session) || !SafeEquals(session.Binding, binding))
            throw new LivenessException("session_not_found", "The liveness session does not exist or has expired");
        return session;
    }

    void Expire()
    {
        var now = Monotonic();
        foreach (var (id, session) in Sessions)
            if (now - session.Created > Policy.SessionSeconds + 30) Sessions.TryRemove(id, out _);
    }

    List<LivenessSignals> Measure(byte[] image, ISet<string> needs)
    {
        var fields = new JsonArray("faces.boundingBox", "faces.headPose");
        if (needs.Contains("eyes")) fields.Add("faces.quality.eyesClosed");
        if (needs.Contains("smile")) fields.Add("faces.attributes.smile");
        if (needs.Contains("mouth")) fields.Add("faces.landmarks");
        var response = run("face.analyze.v1", new JsonObject { ["operation"] = "analyzeFaces", ["input"] = ImageInput(), ["options"] = new JsonObject { ["maxFaces"] = 3 }, ["fields"] = fields },
            new() { ["photo"] = image });
        if (response["error"] is JsonObject error)
        {
            var code = error["code"]?.GetValue<string>() ?? "";
            if (code is "no_face" or "face_not_found") return [];
            throw new LivenessException("analysis_failed", error["message"]?.GetValue<string>() ?? "The frame could not be analyzed", true);
        }
        return SignalsOf(response["result"]);
    }

    string Sign(SortedDictionary<string, object?> claims)
    {
        var body = Base64Url(JsonSerializer.SerializeToUtf8Bytes(claims));
        return $"{TokenPrefix}.{body}.{Base64Url(HMACSHA256.HashData(secret, Encoding.UTF8.GetBytes(TokenPrefix + "." + body)))}";
    }
}
