package com.identixia.evaluation;

import com.identixia.FaceSdk;
import com.fasterxml.jackson.databind.*;
import com.fasterxml.jackson.databind.node.*;
import jakarta.annotation.PreDestroy;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.*;

@SpringBootApplication
@RestController
public class EvaluationApplication {
    private static final ObjectMapper JSON = new ObjectMapper();
    private static final Path ROOT = Path.of("../..").toAbsolutePath().normalize();
    private final Map<String,Long> contexts = new HashMap<>();
    private final Set<String> operations = new HashSet<>();
    private static final Set<String> LICENSE_OPERATIONS = Set.of("getMachineCode","getLicenseStatus","activateLicense");
    private static final Map<String,Object> SERVER = LivenessService.readSection(ROOT.resolve("config.yaml"), "server");
    private static final String TOKEN = setting("FACE_TOKEN", "token", "");
    private final LivenessService liveness;

    private static String setting(String env, String key, String fallback) {
        String value = System.getenv(env);
        if (value != null && !value.isEmpty()) return value;
        Object configured = SERVER.get(key);
        return configured instanceof String text && !text.isEmpty() ? text : fallback;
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

    public static void main(String[] args) throws Exception {
        JsonNode config=JSON.readTree(ROOT.resolve("project.json").toFile());
        String os=System.getProperty("os.name").toLowerCase();
        String filename=os.contains("win")?"identixia_face.dll":os.contains("mac")?"libidentixia_face.dylib":"libidentixia_face.so";
        boolean arm=System.getProperty("os.arch").matches("aarch64|arm64");
        String folder=(os.contains("win")?"windows-":os.contains("mac")?"macos-":"linux-")+(arm?(os.contains("win")||os.contains("mac")?"arm64":"aarch64"):(os.contains("win")?"x64":"x86_64"));
        java.nio.file.Path deps = ROOT.resolve("sdk/deps").resolve(folder);
        if (java.nio.file.Files.isDirectory(deps)) {
            try (var files = java.nio.file.Files.list(deps)) {
                files.filter(java.nio.file.Files::isRegularFile).sorted().forEach(path -> {
                    String name = path.getFileName().toString();
                    if (name.endsWith(".dll") || name.endsWith(".dylib") || name.endsWith(".so") || name.contains(".so.")) System.load(path.toString());
                });
            } catch (java.io.IOException error) { throw new IllegalStateException(error); }
        }
        System.setProperty("identixia.library", ROOT.resolve("sdk/lib").resolve(folder).resolve(filename).toString());
        String host = setting("HOST", "host", "127.0.0.1"), port = setting("SERVER_PORT", "port", "9470");
        System.setProperty("server.address", host);
        System.setProperty("server.port", port);
        System.setProperty("server.server-header", "");
        if (!Set.of("127.0.0.1", "localhost", "::1").contains(host) && TOKEN.isEmpty())
            System.out.println("Serving the network without a token: every device that reaches this port can run requests. Set server.token or FACE_TOKEN.");
        SpringApplication.run(EvaluationApplication.class,args);
    }

    public EvaluationApplication() throws Exception {
        JsonNode project=JSON.readTree(ROOT.resolve("project.json").toFile());
        project.get("operations").forEach(item->operations.add(item.asText()));
        List<String> models=new ArrayList<>();
        project.path("modelFiles").forEach(item->models.add(item.asText()));
        liveness=operations.stream().anyMatch(LivenessService.OPERATIONS::contains)?new LivenessService(this::run,models,ROOT.resolve("config.yaml")):null;
    }

    @ModelAttribute
    void secure(HttpServletResponse response) {
        response.setHeader("Cache-Control","no-store");
        response.setHeader("X-Content-Type-Options","nosniff");
        response.setHeader("X-Frame-Options","DENY");
        response.setHeader("Referrer-Policy","no-referrer");
        response.setHeader("Permissions-Policy","camera=(self), microphone=(), geolocation=()");
    }

    private static boolean authorized(String header) {
        if (TOKEN.isEmpty()) return true;
        return MessageDigest.isEqual(Objects.toString(header,"").getBytes(StandardCharsets.UTF_8),("Bearer "+TOKEN).getBytes(StandardCharsets.UTF_8));
    }

    /** Opens a pipeline on first use; every SDK call goes through here. */
    private synchronized long context(String pipeline) throws Exception {
        if(!contexts.containsKey(pipeline)){
            boolean first=contexts.isEmpty();
            ObjectNode config=JSON.createObjectNode().put("pipeline",pipeline).put("modelRoot",configured(ROOT,"models","path",ROOT.resolve("sdk/models")).toString()).put("licenseRef",configured(ROOT,"license","grant",ROOT.resolve("grant.json")).toString()).put("threads",2).put("device","cpu");
            contexts.put(pipeline,FaceSdk.open(config.toString()));
            if(first){
                try{FaceSdk.activate(Files.readString(configured(ROOT,"license","key",ROOT.resolve("license.txt"))).trim());}
                catch(Exception error){System.out.println("license.txt was not accepted on this machine. Activate a license from the License tab.");}
            }
        }
        return contexts.get(pipeline);
    }

    private synchronized JsonNode run(String pipeline, ObjectNode request, Map<String,byte[]> parts) {
        try {
            return JSON.readTree(FaceSdk.execute(context(pipeline),request.toString(),parts.keySet().toArray(new String[0]),parts.values().toArray(new byte[0][])));
        } catch(Exception error) {
            ObjectNode failure=JSON.createObjectNode();
            failure.putObject("error").put("code","internal").put("message",Objects.toString(error.getMessage(),"SDK failure"));
            return failure;
        }
    }

    @GetMapping({"/","/config","/theme.css","/logo.png","/logo-white.png","/favicon.png","/active.js","/liveness-client.js"})
    public ResponseEntity<byte[]> assets(HttpServletRequest request) throws Exception {
        String path=request.getRequestURI();
        String file=switch(path) {
            case "/" -> "index.html";
            case "/config" -> "project.json";
            case "/theme.css" -> "theme/identixia.css";
            case "/active.js" -> "active.js";
            case "/liveness-client.js" -> "liveness-client.js";
            default -> "theme"+path;
        };
        String mime=path.endsWith(".png")?"image/png":path.endsWith(".css")?"text/css":path.endsWith(".js")?"text/javascript":path.equals("/config")?"application/json":"text/html";
        return ResponseEntity.ok().contentType(MediaType.parseMediaType(mime)).body(Files.readAllBytes(ROOT.resolve(file)));
    }

    @PostMapping({"/execute", "/api/face/execute", "/api/face/v1/**"})
    public ResponseEntity<?> execute(@RequestBody ObjectNode request, @RequestHeader(value="Authorization",required=false) String authorization,
                                     @RequestHeader(value="User-Agent",required=false) String userAgent, HttpServletRequest http) {
        if(!authorized(authorization))
            return ResponseEntity.status(401).body(Map.of("error","Unauthorized"));
        try {
            String operation=request.path("operation").asText();
            if(LivenessService.OPERATIONS.contains(operation)){
                if(liveness==null||!operations.contains(operation))return ResponseEntity.badRequest().body(Map.of("error","Operation is outside this product"));
                return ResponseEntity.ok(liveness.handle(request,LivenessService.binding(http.getRemoteAddr(),userAgent,authorization)));
            }
            boolean licensing=LICENSE_OPERATIONS.contains(operation);
            if(!operations.contains(operation)&&!licensing)return ResponseEntity.badRequest().body(Map.of("error","Operation is outside this product"));
            LinkedHashMap<String,byte[]> parts=new LinkedHashMap<>();
            collect(request,parts,null);
            String pipeline;
            synchronized(this){pipeline=licensing?contexts.keySet().stream().findFirst().orElse("face.analyze.v1"):pipeline(operation,request);}
            JsonNode reply;
            synchronized(this){reply=JSON.readTree(FaceSdk.execute(context(pipeline),request.toString(),parts.keySet().toArray(new String[0]),parts.values().toArray(new byte[0][])));}
            if(operation.equals("activateLicense")&&reply.path("metadata").path("status").asInt(-1)==0)
                Files.writeString(configured(ROOT,"license","key",ROOT.resolve("license.txt")),request.path("license").asText("").trim()+"\n");
            return ResponseEntity.ok(reply);
        }catch(Exception error){return ResponseEntity.badRequest().body(Map.of("error",Objects.toString(error.getMessage(),"SDK failure")));}
    }

    private static String pipeline(String operation,JsonNode request){
        if(Set.of("detectPresentationAttack","detectDeepfake","assessLiveness").contains(operation))
            return request.path("input").path("media").has("frames")?"face.liveness.temporal.v1":"face.liveness.v1";
        if(Set.of("runWorkflow","validateWorkflow").contains(operation))return "face.onboard.method3.v1";
        if(Set.of("compareFaces","verifyFace","extractFaceTemplate","searchFaces","identifyFace","enrollFace","listEnrollments","removeEnrollment").contains(operation)||operation.contains("Gallery"))return "face.identity.method3.v1";
        return "face.analyze.v1";
    }

    private static void collect(JsonNode node,LinkedHashMap<String,byte[]> parts,String preferred){
        if(node instanceof ObjectNode object){
            if(object.has("base64")){
                String name=preferred!=null?preferred:parts.isEmpty()?"photo":parts.size()==1?"portrait":"frame"+parts.size();
                parts.put(name,Base64.getDecoder().decode(object.get("base64").asText()));
                object.removeAll();object.put("part",name);
            }else{
                List<String> keys=new ArrayList<>();object.fieldNames().forEachRemaining(keys::add);
                for(String key:keys){
                    JsonNode value=object.get(key);
                    if(key.equals("frames")&&value.isArray())for(int i=0;i<value.size();i++)collect(value.get(i),parts,"frame"+(i+1));
                    else collect(value,parts,key.equals("probe")?"photo":key.equals("reference")?"portrait":preferred);
                }
            }
        }else if(node.isArray())node.forEach(item->collect(item,parts,preferred));
    }
    @PreDestroy public synchronized void close(){contexts.values().forEach(FaceSdk::close);}
}
