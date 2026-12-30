import com.identixia.FaceSdk;
import java.nio.file.*;
import java.util.*;

public class Run {
    public static void main(String[] args) throws Exception {
        if(args.length<2)throw new IllegalArgumentException("Usage: Run pipeline request.json [photo=path portrait=path]");
        Path root=Path.of("../..").toAbsolutePath().normalize();
        String os=System.getProperty("os.name").toLowerCase();
        boolean arm=System.getProperty("os.arch").matches("aarch64|arm64");
        String folder=(os.contains("win")?"windows-":os.contains("mac")?"macos-":"linux-")+(arm?(os.contains("win")||os.contains("mac")?"arm64":"aarch64"):(os.contains("win")?"x64":"x86_64"));
        String filename=os.contains("win")?"identixia_face.dll":os.contains("mac")?"libidentixia_face.dylib":"libidentixia_face.so";
        Path deps=root.resolve("sdk/deps").resolve(folder);
        if(Files.isDirectory(deps)){
            try(var files=Files.list(deps)){
                files.filter(Files::isRegularFile).sorted().forEach(path->{
                    String name=path.getFileName().toString();
                    if(name.endsWith(".dll")||name.endsWith(".dylib")||name.endsWith(".so")||name.contains(".so.")) System.load(path.toString());
                });
            }
        }
        System.setProperty("identixia.library",root.resolve("sdk/lib").resolve(folder).resolve(filename).toString());
        String models=configured(root,"models","path",root.resolve("sdk/models")).toString().replace("\\","\\\\");
        Path grantFile=configured(root,"license","grant",root.resolve("grant.json"));
        Path licenseFile=configured(root,"license","key",root.resolve("license.txt"));
        String osName=System.getProperty("os.name").toLowerCase();
        if(osName.contains("win")){
            if(Files.isRegularFile(root.resolve("license.windows.txt"))) licenseFile=root.resolve("license.windows.txt");
            if(Files.isRegularFile(root.resolve("grant.windows.json"))) grantFile=root.resolve("grant.windows.json");
        } else if(!osName.contains("mac")){
            if(Files.isRegularFile(root.resolve("license.linux.txt"))) licenseFile=root.resolve("license.linux.txt");
            if(Files.isRegularFile(root.resolve("grant.linux.json"))) grantFile=root.resolve("grant.linux.json");
        }
        String grant=grantFile.toString().replace("\\","\\\\");
        long context=FaceSdk.open("{\"pipeline\":\""+args[0]+"\",\"modelRoot\":\""+models+"\",\"licenseRef\":\""+grant+"\"}");
        try {
            FaceSdk.activate(Files.readString(licenseFile).trim());
            String[] names=new String[args.length-2];
            byte[][] parts=new byte[args.length-2][];
            for(int i=2;i<args.length;i++){
                int equal=args[i].indexOf('=');
                if(equal<1)throw new IllegalArgumentException("Image parts require name=path");
                names[i-2]=args[i].substring(0,equal);
                parts[i-2]=Files.readAllBytes(Path.of(args[i].substring(equal+1)));
            }
            System.out.println(FaceSdk.execute(context,Files.readString(Path.of(args[1])),names,parts));
        } finally { FaceSdk.close(context); }
    }

    /** models.path, license.key, or license.grant from config.yaml, relative to the product folder. */
    static Path configured(Path root, String section, String key, Path fallback) {
        try {
            String current = null;
            for (String raw : Files.readAllLines(root.resolve("config.yaml"))) {
                String line = raw.split(" #", 2)[0].stripTrailing();
                if (line.isBlank() || line.strip().startsWith("#")) continue;
                if (!line.startsWith(" ")) { current = line.split(":", 2)[0].strip(); continue; }
                int at = line.indexOf(':');
                if (!section.equals(current) || at < 0 || !line.substring(0, at).strip().equals(key)) continue;
                String value = line.substring(at + 1).strip().replaceAll("^[\"']|[\"']$", "");
                if (value.isEmpty()) return fallback;
                if (value.startsWith("~")) value = System.getProperty("user.home") + value.substring(1);
                Path path = Path.of(value);
                return (path.isAbsolute() ? path : root.resolve(path)).normalize();
            }
        } catch (java.io.IOException ignored) { }
        return fallback;
    }
}
