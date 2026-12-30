using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using Identixia.Evaluation;
using System.Text.Json;
using System.Text.Json.Nodes;
using Identixia.FaceSDK.Native;

var root = Environment.GetEnvironmentVariable("IDENTIXIA_PROJECT_ROOT") ?? Path.GetFullPath("../..");
var config = JsonNode.Parse(File.ReadAllText(Path.Combine(root, "project.json")))!;
var target = (OperatingSystem.IsWindows() ? "windows-" : OperatingSystem.IsMacOS() ? "macos-" : "linux-")
    + (RuntimeInformation.ProcessArchitecture == Architecture.Arm64 ? (OperatingSystem.IsLinux() ? "aarch64" : "arm64") : (OperatingSystem.IsWindows() ? "x64" : "x86_64"));
var filename = OperatingSystem.IsWindows() ? "identixia_face.dll" : OperatingSystem.IsMacOS() ? "libidentixia_face.dylib" : "libidentixia_face.so";
var deps = Path.Combine(root, "sdk/deps", target);
if (Directory.Exists(deps))
{
    foreach (var key in new[] { "PATH", "LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH" })
        Environment.SetEnvironmentVariable(key, deps + Path.PathSeparator + (Environment.GetEnvironmentVariable(key) ?? ""));
    if (OperatingSystem.IsWindows())
        foreach (var item in Directory.GetFiles(deps, "*.dll")) NativeLibrary.Load(item);
}
NativeLibrary.SetDllImportResolver(typeof(FaceSdk).Assembly, (name, assembly, path) =>
    name == "identixia_face" ? NativeLibrary.Load(Path.Combine(root, "sdk/lib", target, filename)) : IntPtr.Zero);
var modelRoot = Configured(root, "models", "path", Path.Combine(root, "sdk/models"));
var grantPath = Configured(root, "license", "grant", Path.Combine(root, "grant.json"));
var licensePath = Configured(root, "license", "key", Path.Combine(root, "license.txt"));
var gate = new object();
var contexts = new Dictionary<string, IntPtr>();
var allowed = config["operations"]!.AsArray().Select(item => item!.GetValue<string>()).ToHashSet();
var licenseOperations = new HashSet<string> { "getMachineCode", "getLicenseStatus", "activateLicense" };
var settingsPath = Path.Combine(root, "config.yaml");
var server = LivenessService.ReadSection(settingsPath, "server");
string Setting(string env, string key, string fallback) {
    var value = Environment.GetEnvironmentVariable(env);
    if (!string.IsNullOrEmpty(value)) return value;
    return server.GetValueOrDefault(key) is string text && text.Length > 0 ? text : fallback;
}
var token = Setting("FACE_TOKEN", "token", "");
var host = Setting("HOST", "host", "127.0.0.1");
var port = Setting("PORT", "port", "9470");
var expected = SHA256.HashData(Encoding.UTF8.GetBytes("Bearer " + token));

IntPtr ContextFor(string pipeline) {
    if (contexts.TryGetValue(pipeline, out var context)) return context;
    var first = contexts.Count == 0;
    context = FaceSdk.Open(JsonSerializer.Serialize(new { pipeline, modelRoot, licenseRef = grantPath, threads = 2, device = "cpu" }));
    contexts[pipeline] = context;
    if (first) {
        try { FaceSdk.Activate(File.ReadAllText(licensePath).Trim()); }
        catch (Exception) { Console.WriteLine("license.txt was not accepted on this machine. Activate a license from the License tab."); }
    }
    return context;
}
JsonNode Run(string pipeline, JsonObject request, Dictionary<string, byte[]> parts) {
    try {
        lock (gate) return JsonNode.Parse(FaceSdk.Execute(ContextFor(pipeline), request.ToJsonString(), parts)) ?? new JsonObject();
    } catch (Exception error) {
        return new JsonObject { ["error"] = new JsonObject { ["code"] = "internal", ["message"] = error.Message } };
    }
}
var liveness = allowed.Overlaps(LivenessService.Operations)
    ? new LivenessService(Run, config["modelFiles"]?.AsArray().Select(item => item!.GetValue<string>()) ?? [], settingsPath) : null;

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.ConfigureKestrel(options => {
    options.Limits.MaxRequestBodySize = 32 * 1024 * 1024;
    options.AddServerHeader = false;
});
builder.WebHost.UseUrls($"http://{(host.Contains(':') ? "[" + host + "]" : host)}:{port}");
var app = builder.Build();
app.Use(async (context, next) => {
    var headers = context.Response.Headers;
    headers.CacheControl = "no-store";
    headers.XContentTypeOptions = "nosniff";
    headers.XFrameOptions = "DENY";
    headers["Referrer-Policy"] = "no-referrer";
    headers["Permissions-Policy"] = "camera=(self), microphone=(), geolocation=()";
    await next();
});
var assets = new Dictionary<string, (string Path, string Mime)> {
    ["/"] = ("index.html", "text/html"),
    ["/config"] = ("project.json", "application/json"),
    ["/active.js"] = ("active.js", "text/javascript"),
    ["/liveness-client.js"] = ("liveness-client.js", "text/javascript"),
    ["/theme.css"] = ("theme/identixia.css", "text/css"),
    ["/logo.png"] = ("theme/logo.png", "image/png"),
    ["/logo-white.png"] = ("theme/logo-white.png", "image/png"),
    ["/favicon.png"] = ("theme/favicon.png", "image/png")
};
foreach (var asset in assets) {
    var value = asset.Value;
    app.MapGet(asset.Key, () => Results.File(Path.Combine(root, value.Path), value.Mime));
}
async Task<IResult> Execute(HttpRequest http) {
    try {
        var given = SHA256.HashData(Encoding.UTF8.GetBytes(http.Headers.Authorization.ToString()));
        if (token.Length > 0 && !CryptographicOperations.FixedTimeEquals(given, expected))
            return Results.Unauthorized();
        var request = await JsonNode.ParseAsync(http.Body) ?? throw new ArgumentException("Missing request");
        var operation = request["operation"]!.GetValue<string>();
        if (LivenessService.Operations.Contains(operation)) {
            if (liveness == null || !allowed.Contains(operation)) return Results.BadRequest(new { error = "Operation is outside this product" });
            var caller = LivenessService.Binding(http.HttpContext.Connection.RemoteIpAddress?.ToString(), http.Headers.UserAgent, http.Headers.Authorization);
            return Results.Text(liveness.Handle(request, caller).ToJsonString(), "application/json");
        }
        var licensing = licenseOperations.Contains(operation);
        if (!allowed.Contains(operation) && !licensing) return Results.BadRequest(new { error = "Operation is outside this product" });
        var parts = new Dictionary<string, byte[]>();
        Collect(request, parts);
        var pipeline = operation is "detectPresentationAttack" or "detectDeepfake" or "assessLiveness"
            ? (request["input"]?["media"]?["frames"] != null ? "face.liveness.temporal.v1" : "face.liveness.v1")
            : operation is "runWorkflow" or "validateWorkflow" ? "face.onboard.method3.v1"
            : operation is "compareFaces" or "verifyFace" or "extractFaceTemplate" or "searchFaces" or "identifyFace" or "enrollFace" or "listEnrollments" or "removeEnrollment" || operation.Contains("Gallery")
            ? "face.identity.method3.v1" : "face.analyze.v1";
        string result;
        lock (gate) {
            if (licensing) pipeline = contexts.Keys.FirstOrDefault() ?? "face.analyze.v1";
            result = FaceSdk.Execute(ContextFor(pipeline), request.ToJsonString(), parts);
            if (operation == "activateLicense" && JsonNode.Parse(result)?["metadata"]?["status"]?.GetValue<int>() == 0)
                File.WriteAllText(licensePath, (request["license"]?.GetValue<string>() ?? "").Trim() + "\n");
        }
        return Results.Text(result, "application/json");
    } catch (Exception error) { return Results.BadRequest(new { error = error.Message }); }
}
// The dispatcher and the named routes of the HTTP API; the operation is always in the body.
foreach (var route in new[] { "/execute", "/api/face/execute", "/api/face/v1/{**route}" }) app.MapPost(route, Execute);
app.Lifetime.ApplicationStopped.Register(() => {
    lock (gate) foreach (var context in contexts.Values) FaceSdk.Close(context);
});
if (host is not ("127.0.0.1" or "localhost" or "::1") && token.Length == 0)
    Console.WriteLine("Serving the network without a token: every device that reaches this port can run requests. Set server.token or FACE_TOKEN.");
Console.WriteLine($"Identixia {config["feature"]} at http://{host}:{port}");
app.Run();

static void Collect(JsonNode? node, Dictionary<string, byte[]> parts, string? preferred = null) {
    if (node is JsonObject obj) {
        if (obj["base64"] is JsonValue value) {
            var name = preferred ?? (parts.Count == 0 ? "photo" : parts.Count == 1 ? "portrait" : "frame" + parts.Count);
            parts[name] = Convert.FromBase64String(value.GetValue<string>());
            obj.Clear();
            obj["part"] = name;
        } else {
            foreach (var item in obj.ToArray()) {
                if (item.Key == "frames" && item.Value is JsonArray frames)
                    for (var index = 0; index < frames.Count; index++) Collect(frames[index], parts, "frame" + (index + 1));
                else Collect(item.Value, parts, item.Key == "probe" ? "photo" : item.Key == "reference" ? "portrait" : preferred);
            }
        }
    } else if (node is JsonArray array) foreach (var item in array) Collect(item, parts, preferred);
}

// models.path, license.key, and license.grant from config.yaml, relative to the product folder.
static string Configured(string root, string section, string key, string fallback)
{
    var file = Path.Combine(root, "config.yaml");
    if (!File.Exists(file)) return fallback;
    string? current = null;
    foreach (var raw in File.ReadAllLines(file))
    {
        var line = raw.Split(" #")[0].TrimEnd();
        if (line.Trim().Length == 0 || line.Trim().StartsWith('#')) continue;
        if (!line.StartsWith(' ')) { current = line.Split(':')[0].Trim(); continue; }
        var at = line.IndexOf(':');
        if (current != section || at < 0 || line[..at].Trim() != key) continue;
        var value = line[(at + 1)..].Trim().Trim('"', '\'');
        if (value.Length == 0) return fallback;
        if (value.StartsWith('~')) value = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) + value[1..];
        return Path.GetFullPath(Path.IsPathRooted(value) ? value : Path.Combine(root, value));
    }
    return fallback;
}
