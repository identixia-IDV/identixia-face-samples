using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json.Nodes;

namespace Identixia.Workspace;

/// The native side of the workspace: points the SDK at its models, writes the grant, activates license keys,
/// and runs ix.face/1 requests on one SDK context through the C API. Calls are serialized.
public sealed class IdentixiaBridge
{
#if IOS && !MACCATALYST
    private const string Library = "@rpath/IdentixiaFaceSDK.framework/IdentixiaFaceSDK";
#else
    private const string Library = "identixia_face";
#endif

    static IdentixiaBridge()
    {
        NativeLibrary.SetDllImportResolver(typeof(IdentixiaBridge).Assembly, ResolveNative);
    }

    private static IntPtr ResolveNative(string name, System.Reflection.Assembly assembly, DllImportSearchPath? path)
    {
        if (name != "identixia_face") return IntPtr.Zero;
        foreach (var candidate in LibraryCandidates())
        {
            if (File.Exists(candidate) && NativeLibrary.TryLoad(candidate, out var handle)) return handle;
        }
        return IntPtr.Zero;
    }

    private static IEnumerable<string> LibraryCandidates()
    {
        var root = AppContext.BaseDirectory;
        yield return Path.Combine(root, "libidentixia_face.dylib");
        yield return Path.Combine(root, "identixia_face.dll");
        yield return Path.Combine(root, "libidentixia_face.so");
        var desktop = DesktopRoot();
        if (desktop == null) yield break;
        yield return Path.Combine(desktop, "lib", "libidentixia_face.dylib");
        yield return Path.Combine(desktop, "lib", "identixia_face.dll");
        yield return Path.Combine(desktop, "lib", "libidentixia_face.so");
    }

    private static string? DesktopPlatform()
    {
#if MACCATALYST
        return "macos";
#elif WINDOWS
        return "windows";
#else
        return null;
#endif
    }

    private static string? DesktopRoot()
    {
        var platform = DesktopPlatform();
        if (platform == null) return null;
        foreach (var root in new[] { AppContext.BaseDirectory, Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", "..")) })
        {
            var desktop = Path.Combine(root, "desktop", platform);
            if (File.Exists(Path.Combine(desktop, "grant.json"))) return desktop;
        }
        return null;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Bytes { public IntPtr Ptr; public UIntPtr Len; }

    [StructLayout(LayoutKind.Sequential)]
    private struct Part { public Bytes Name; public Bytes Data; }

    [StructLayout(LayoutKind.Sequential)]
    private struct Request { public uint StructSize; public Bytes Json; public IntPtr Parts; public UIntPtr PartCount; }

    [DllImport(Library)] private static extern uint ix_face_abi_version();
    [DllImport(Library)] private static extern int ix_face_create(ref Request config, out IntPtr ctx, out IntPtr result);
    [DllImport(Library)] private static extern int ix_face_execute(IntPtr ctx, ref Request request, out IntPtr result);
    [DllImport(Library)] private static extern Bytes ix_face_result_json(IntPtr result);
    [DllImport(Library)] private static extern void ix_face_result_release(IntPtr result);
    [DllImport(Library)] private static extern void ix_face_destroy(IntPtr ctx);
    [DllImport(Library)] private static extern int ix_face_activate(byte[] license);

    private readonly SemaphoreSlim gate = new(1, 1);
    private IntPtr ctx;
    private readonly Dictionary<string, IntPtr> contexts = new();

    /// Answers a workspace call with {"ok": true, "value": ...} or {"ok": false, "error": "..."}.
    public async Task<string> Call(string method, string args)
    {
        await gate.WaitAsync();
        try
        {
            var input = JsonNode.Parse(args) as JsonObject ?? new JsonObject();
            var value = await Task.Run(() => Dispatch(method, input));
            return new JsonObject { ["ok"] = true, ["value"] = value }.ToJsonString();
        }
        catch (Exception error)
        {
            return new JsonObject { ["ok"] = false, ["error"] = error.Message }.ToJsonString();
        }
        finally
        {
            gate.Release();
        }
    }

    private JsonNode? Dispatch(string method, JsonObject args)
    {
        string Text(string key, string fallback) => args[key]?.GetValue<string>() ?? fallback;
        switch (method)
        {
            case "setup":
                return Setup(Text("grant", ""));
            case "activate":
                var status = ix_face_activate(Encoding.UTF8.GetBytes(Text("license", "") + "\0"));
                if (status != 0) throw new InvalidOperationException($"The license was not accepted (status {status}).");
                return 0;
            case "open":
                Open(Text("config", "{}"));
                return null;
            case "execute":
                var parts = new Dictionary<string, byte[]>();
                if (args["parts"] is JsonObject given)
                    foreach (var (name, value) in given) parts[name] = Convert.FromBase64String(value!.GetValue<string>());
                return Execute(Text("request", "{}"), parts);
            default:
                throw new InvalidOperationException($"Unknown method {method}.");
        }
    }

    private static InvalidOperationException NoModels() =>
        new("The app has no Identixia models. Bundle catalog.ixm and the licensed model files as identixia/models in the app's assets.");

#if WINDOWS
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern uint GetShortPathNameW(string path, StringBuilder output, uint size);
#endif
    private static string SdkPath(string path)
    {
#if WINDOWS
        foreach (char ch in path)
        {
            if (ch <= 127) continue;
            var output = new StringBuilder(32768);
            var length = GetShortPathNameW(path, output, (uint)output.Capacity);
            if (length > 0 && length < output.Capacity) return output.ToString();
            break;
        }
#endif
        return path;
    }

    private static JsonObject Setup(string grant)
    {
        var root = Path.Combine(FileSystem.AppDataDirectory, "identixia");
        Directory.CreateDirectory(root);
        var grantPath = Path.Combine(root, "grant.json");
        var desktop = DesktopRoot();
        if (desktop != null)
        {
            File.Copy(Path.Combine(desktop, "grant.json"), grantPath, true);
            var desktopModels = Path.Combine(desktop, "models");
            if (!File.Exists(Path.Combine(desktopModels, "catalog.ixm"))) throw NoModels();
            return new JsonObject { ["modelRoot"] = SdkPath(desktopModels), ["grantPath"] = SdkPath(grantPath), ["platform"] = DesktopPlatform() };
        }
        File.WriteAllText(grantPath, grant);
#if ANDROID
        var models = Path.Combine(root, "models");
        var stamp = Path.Combine(root, ".installed");
        var context = Android.App.Application.Context;
        var version = context.PackageManager!.GetPackageInfo(context.PackageName!, 0)!.LastUpdateTime.ToString();
        if (!File.Exists(stamp) || File.ReadAllText(stamp) != version)
        {
            if (context.Assets!.List("identixia/models")?.Contains("catalog.ixm") != true) throw NoModels();
            if (Directory.Exists(models)) Directory.Delete(models, true);
            CopyAssets(context.Assets!, "identixia/models", models);
            File.WriteAllText(stamp, version);
        }
        return new JsonObject { ["modelRoot"] = models, ["grantPath"] = grantPath, ["platform"] = "android" };
#elif IOS || MACCATALYST
        var bundle = Foundation.NSBundle.MainBundle;
        var models = Path.Combine(bundle.ResourcePath!, "identixia", "models");
        if (!File.Exists(Path.Combine(models, "catalog.ixm")))
            models = Path.Combine(bundle.PrivateFrameworksPath!, "IdentixiaFaceSDK.framework", "identixia", "models");
        if (!File.Exists(Path.Combine(models, "catalog.ixm"))) throw NoModels();
        return new JsonObject { ["modelRoot"] = models, ["grantPath"] = grantPath, ["platform"] = "ios" };
#else
        throw NoModels();
#endif
    }

#if ANDROID
    private static void CopyAssets(Android.Content.Res.AssetManager assets, string source, string destination)
    {
        var children = assets.List(source);
        if (children is { Length: > 0 })
        {
            Directory.CreateDirectory(destination);
            foreach (var child in children) CopyAssets(assets, $"{source}/{child}", Path.Combine(destination, child));
            return;
        }
        using var input = assets.Open(source);
        using var output = File.Create(destination);
        input.CopyTo(output);
    }
#endif

    private void Open(string config)
    {
        if ((ix_face_abi_version() >> 16) != 1) throw new InvalidOperationException("The SDK ABI major version is not 1.");
        var pipeline = "default";
        try { pipeline = JsonNode.Parse(config)?["pipeline"]?.GetValue<string>() ?? "default"; } catch { }
        if (contexts.TryGetValue(pipeline, out var existing)) { ctx = existing; return; }
        using var call = new NativeCall(config, null);
        var status = ix_face_create(ref call.Request, out var opened, out var result);
        var reason = "";
        if (result != IntPtr.Zero)
        {
            var json = ix_face_result_json(result);
            reason = " " + (Marshal.PtrToStringUTF8(json.Ptr, checked((int)json.Len)) ?? "");
            ix_face_result_release(result);
        }
        if (status != 0 || opened == IntPtr.Zero) throw new InvalidOperationException($"The SDK could not open (status {status}).{reason}");
        contexts[pipeline] = opened;
        ctx = opened;
    }

    private string Execute(string request, IDictionary<string, byte[]> parts)
    {
        if (ctx == IntPtr.Zero) throw new InvalidOperationException("The SDK is not open.");
        using var call = new NativeCall(request, parts);
        ix_face_execute(ctx, ref call.Request, out var result);
        if (result == IntPtr.Zero) throw new InvalidOperationException("The SDK returned no result.");
        try
        {
            var json = ix_face_result_json(result);
            return Marshal.PtrToStringUTF8(json.Ptr, checked((int)json.Len)) ?? "{}";
        }
        finally
        {
            ix_face_result_release(result);
        }
    }

    /// Pins the request JSON and the parts for one native call.
    private sealed class NativeCall : IDisposable
    {
        private readonly List<GCHandle> pins = new();
        public Request Request;

        public NativeCall(string json, IDictionary<string, byte[]>? parts)
        {
            Request = new Request { StructSize = (uint)Marshal.SizeOf<Request>(), Json = Pin(Encoding.UTF8.GetBytes(json)) };
            if (parts is null || parts.Count == 0) return;
            var native = parts.Select(p => new Part { Name = Pin(Encoding.UTF8.GetBytes(p.Key)), Data = Pin(p.Value) }).ToArray();
            var handle = GCHandle.Alloc(native, GCHandleType.Pinned);
            pins.Add(handle);
            Request.Parts = handle.AddrOfPinnedObject();
            Request.PartCount = (UIntPtr)native.Length;
        }

        private Bytes Pin(byte[] bytes)
        {
            var handle = GCHandle.Alloc(bytes.Length == 0 ? new byte[1] : bytes, GCHandleType.Pinned);
            pins.Add(handle);
            return new Bytes { Ptr = handle.AddrOfPinnedObject(), Len = (UIntPtr)bytes.Length };
        }

        public void Dispose()
        {
            foreach (var pin in pins) pin.Free();
        }
    }
}
