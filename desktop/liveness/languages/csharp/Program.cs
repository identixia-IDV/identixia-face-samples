using System.Runtime.InteropServices;
using System.Text.Json;
using Identixia.FaceSDK.Native;
if(args.Length<2)throw new ArgumentException("Usage: Identixia pipeline request.json [photo=path portrait=path]");
var root=Path.GetFullPath("../..");
using var document=JsonDocument.Parse(File.ReadAllText(Path.Combine(root,"project.json")));
var target = (OperatingSystem.IsWindows() ? "windows-" : OperatingSystem.IsMacOS() ? "macos-" : "linux-")
    + (RuntimeInformation.ProcessArchitecture == Architecture.Arm64 ? (OperatingSystem.IsLinux() ? "aarch64" : "arm64") : (OperatingSystem.IsWindows() ? "x64" : "x86_64"));
var filename=OperatingSystem.IsWindows()?"identixia_face.dll":OperatingSystem.IsMacOS()?"libidentixia_face.dylib":"libidentixia_face.so";
var deps=Path.Combine(root,"sdk/deps",target);
if(Directory.Exists(deps)){
 foreach(var key in new[]{"PATH","LD_LIBRARY_PATH","DYLD_LIBRARY_PATH"}) Environment.SetEnvironmentVariable(key, deps+Path.PathSeparator+(Environment.GetEnvironmentVariable(key)??""));
 if(OperatingSystem.IsWindows()) foreach(var item in Directory.GetFiles(deps,"*.dll")) NativeLibrary.Load(item);
}
NativeLibrary.SetDllImportResolver(typeof(FaceSdk).Assembly,(name,assembly,path)=>name=="identixia_face"?NativeLibrary.Load(Path.Combine(root,"sdk/lib",target,filename)):IntPtr.Zero);
var grantPath=Configured(root,"license","grant",Path.Combine(root,"grant.json"));
var licensePath=Configured(root,"license","key",Path.Combine(root,"license.txt"));
if(OperatingSystem.IsWindows()){
 if(File.Exists(Path.Combine(root,"license.windows.txt"))) licensePath=Path.Combine(root,"license.windows.txt");
 if(File.Exists(Path.Combine(root,"grant.windows.json"))) grantPath=Path.Combine(root,"grant.windows.json");
}else if(OperatingSystem.IsLinux()){
 if(File.Exists(Path.Combine(root,"license.linux.txt"))) licensePath=Path.Combine(root,"license.linux.txt");
 if(File.Exists(Path.Combine(root,"grant.linux.json"))) grantPath=Path.Combine(root,"grant.linux.json");
}
var context=FaceSdk.Open(JsonSerializer.Serialize(new{pipeline=args[0],modelRoot=Configured(root,"models","path",Path.Combine(root,"sdk/models")),licenseRef=grantPath}));
try{
 FaceSdk.Activate(File.ReadAllText(licensePath).Trim());
 var parts=new Dictionary<string,byte[]>();
 foreach(var argument in args.Skip(2)){
  var equal=argument.IndexOf('=');
  if(equal<1)throw new ArgumentException("Image parts require name=path");
  parts[argument[..equal]]=File.ReadAllBytes(argument[(equal+1)..]);
 }
 var response=FaceSdk.Execute(context,File.ReadAllText(args[1]),parts);
 Console.WriteLine(response);
 using var result=JsonDocument.Parse(response);
 if(result.RootElement.GetProperty("metadata").GetProperty("status").GetInt32()<0)Environment.ExitCode=1;
}finally{FaceSdk.Close(context);}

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
