package main

import (
 "crypto/sha256"
 "crypto/subtle"
 "encoding/base64"
 "encoding/json"
 "errors"
 "fmt"
 "net"
 "net/http"
 "os"
 "path/filepath"
 "strings"
 "sync"
 "github.com/gin-gonic/gin"
 facesdk "github.com/identixia-IDV/facesdk-go/v2/native"
)

// configured reads models.path, license.key, or license.grant from config.yaml, relative to the product folder.
func configured(root, section, key, fallback string) string {
 data, err := os.ReadFile(filepath.Join(root, "config.yaml"))
 if err != nil { return fallback }
 current := ""
 for _, raw := range strings.Split(string(data), "\n") {
  line := strings.TrimRight(strings.SplitN(raw, " #", 2)[0], " \t\r")
  if strings.TrimSpace(line) == "" || strings.HasPrefix(strings.TrimSpace(line), "#") { continue }
  if !strings.HasPrefix(line, " ") { current = strings.TrimSpace(strings.SplitN(line, ":", 2)[0]); continue }
  name, value, ok := strings.Cut(line, ":")
  if !ok || current != section || strings.TrimSpace(name) != key { continue }
  value = strings.Trim(strings.TrimSpace(value), "\"'")
  if value == "" { return fallback }
  if strings.HasPrefix(value, "~") { if home, err := os.UserHomeDir(); err == nil { value = home + value[1:] } }
  if filepath.IsAbs(value) { return filepath.Clean(value) }
  return filepath.Join(root, value)
 }
 return fallback
}

func collect(value any, parts map[string][]byte, preferred string) error {
 switch node := value.(type) {
 case map[string]any:
  if encoded, ok := node["base64"].(string); ok {
   name := preferred
   if name == "" { if len(parts)==0 { name="photo" } else if len(parts)==1 { name="portrait" } else { name=fmt.Sprint("frame",len(parts)) } }
   bytes,err:=base64.StdEncoding.DecodeString(encoded)
   if err!=nil{return err}
   parts[name]=bytes
   for key:=range node{delete(node,key)}
   node["part"]=name
  } else {
   for key,child:=range node{
    if frames,ok:=child.([]any);key=="frames"&&ok{
     for index,frame:=range frames{if err:=collect(frame,parts,fmt.Sprint("frame",index+1));err!=nil{return err}}
    }else{
     name:=preferred
     if key=="probe"{name="photo"}else if key=="reference"{name="portrait"}
     if err:=collect(child,parts,name);err!=nil{return err}
    }
   }
  }
 case []any:
  for _,child:=range node{if err:=collect(child,parts,preferred);err!=nil{return err}}
 }
 return nil
}
func pipeline(operation string,request map[string]any) string {
 switch operation {
 case "detectPresentationAttack","detectDeepfake","assessLiveness":
  if input,ok:=request["input"].(map[string]any);ok{
   if media,ok:=input["media"].(map[string]any);ok{if _,ok:=media["frames"];ok{return "face.liveness.temporal.v1"}}
  }
  return "face.liveness.v1"
 case "runWorkflow","validateWorkflow":return "face.onboard.method3.v1"
 case "compareFaces","verifyFace","extractFaceTemplate","searchFaces","identifyFace","enrollFace","listEnrollments","removeEnrollment":return "face.identity.method3.v1"
 }
 if strings.Contains(operation,"Gallery"){return "face.identity.method3.v1"}
 return "face.analyze.v1"
}
func main(){
 root,err:=filepath.Abs("../..");if err!=nil{panic(err)}
 raw,err:=os.ReadFile(filepath.Join(root,"project.json"));if err!=nil{panic(err)}
 var config struct{Feature string;Operations []string;ModelFiles []string `json:"modelFiles"`}
 if err=json.Unmarshal(raw,&config);err!=nil{panic(err)}
 settingsPath:=filepath.Join(root,"config.yaml")
 settings:=readSection(settingsPath,"server")
 setting:=func(env,key,fallback string)string{if value:=os.Getenv(env);value!=""{return value};if value,_:=settings[key].(string);value!=""{return value};return fallback}
 token:=setting("FACE_TOKEN","token","")
 host:=setting("HOST","host","127.0.0.1")
 port:=setting("PORT","port","9470")
 allowed:=map[string]bool{};for _,op:=range config.Operations{allowed[op]=true}
 licenseOps:=map[string]bool{"getMachineCode":true,"getLicenseStatus":true,"activateLicense":true}
 contexts:=map[string]*facesdk.Context{}
 var mutex sync.Mutex
 defer func(){for _,context:=range contexts{facesdk.Close(context)}}()
 // contextFor opens a pipeline on first use; the caller holds mutex.
 contextFor:=func(product string)(*facesdk.Context,error){
  if context:=contexts[product];context!=nil{return context,nil}
  options,_:=json.Marshal(map[string]any{"pipeline":product,"modelRoot":configured(root,"models","path",filepath.Join(root,"sdk/models")),"licenseRef":configured(root,"license","grant",filepath.Join(root,"grant.json")),"threads":2,"device":"cpu"})
  opened,err:=facesdk.Open(string(options))
  if err!=nil{return nil,err}
  if len(contexts)==0{
   if license,readError:=os.ReadFile(configured(root,"license","key",filepath.Join(root,"license.txt")));readError==nil{
    if facesdk.Activate(strings.TrimSpace(string(license)))!=nil{fmt.Println("license.txt was not accepted on this machine. Activate a license from the License tab.")}
   }
  }
  contexts[product]=opened
  return opened,nil
 }
 run:=func(product string,request map[string]any,parts map[string][]byte)map[string]any{
  mutex.Lock();defer mutex.Unlock()
  failure:=func(err error)map[string]any{return map[string]any{"error":map[string]any{"code":"internal","message":err.Error()}}}
  context,err:=contextFor(product);if err!=nil{return failure(err)}
  payload,err:=json.Marshal(request);if err!=nil{return failure(err)}
  result,err:=facesdk.Execute(context,string(payload),parts);if err!=nil{return failure(err)}
  var decoded map[string]any
  if err:=json.Unmarshal(result,&decoded);err!=nil{return failure(err)}
  return decoded
 }
 var liveness *LivenessService
 for _,op:=range config.Operations{if LivenessOperations[op]{
  if liveness,err=NewLivenessService(run,config.ModelFiles,settingsPath);err!=nil{panic(err)}
  break
 }}
 gin.SetMode(gin.ReleaseMode)
 router:=gin.New()
 router.Use(gin.Recovery(),func(c *gin.Context){
  for name,value:=range map[string]string{"Cache-Control":"no-store","X-Content-Type-Options":"nosniff","X-Frame-Options":"DENY","Referrer-Policy":"no-referrer","Permissions-Policy":"camera=(self), microphone=(), geolocation=()"}{c.Header(name,value)}
  c.Next()
 })
 for route,file:=range map[string]string{"/":"index.html","/config":"project.json","/theme.css":"theme/identixia.css","/logo.png":"theme/logo.png","/logo-white.png":"theme/logo-white.png","/favicon.png":"theme/favicon.png","/active.js":"active.js","/liveness-client.js":"liveness-client.js"}{router.StaticFile(route,filepath.Join(root,file))}
 expected:=sha256.Sum256([]byte("Bearer "+token))
 // The HTTP API's dispatcher and named routes run the same handler; the operation is in the body.
 alias:=func(c *gin.Context){c.Request.URL.Path="/execute";router.HandleContext(c)}
 router.POST("/api/face/execute",alias)
 router.POST("/api/face/v1/*route",alias)
 router.POST("/execute",func(c *gin.Context){
  given:=sha256.Sum256([]byte(c.GetHeader("Authorization")))
  if token!=""&&subtle.ConstantTimeCompare(given[:],expected[:])!=1{c.JSON(401,gin.H{"error":"Unauthorized"});return}
  c.Request.Body=http.MaxBytesReader(c.Writer,c.Request.Body,32*1024*1024)
  var request map[string]any
  if err:=c.ShouldBindJSON(&request);err!=nil{c.JSON(400,gin.H{"error":err.Error()});return}
  op,_:=request["operation"].(string)
  if !allowed[op]&&!licenseOps[op]{c.JSON(400,gin.H{"error":"Operation is outside this product"});return}
  if LivenessOperations[op]{
   c.JSON(200,liveness.Handle(request,LivenessBinding(c.RemoteIP(),c.GetHeader("User-Agent"),c.GetHeader("Authorization"))))
   return
  }
  parts:=map[string][]byte{}
  if err:=collect(request,parts,"");err!=nil{c.JSON(400,gin.H{"error":err.Error()});return}
  product:=pipeline(op,request)
  mutex.Lock();defer mutex.Unlock()
  if licenseOps[op]{
   product=pipeline(config.Operations[0],map[string]any{})
   for name:=range contexts{product=name;break}
  }
  context,err:=contextFor(product)
  if err!=nil{c.JSON(400,gin.H{"error":err.Error()});return}
  payload,err:=json.Marshal(request)
  if err!=nil{c.JSON(400,gin.H{"error":err.Error()});return}
  result,err:=facesdk.Execute(context,string(payload),parts)
  if err!=nil{c.JSON(400,gin.H{"error":err.Error()});return}
  if op=="activateLicense"{
   var reply struct{Metadata struct{Status int}}
   if json.Unmarshal(result,&reply)==nil&&reply.Metadata.Status==0{
    license,_:=request["license"].(string)
    os.WriteFile(configured(root,"license","key",filepath.Join(root,"license.txt")),[]byte(strings.TrimSpace(license)+"\n"),0o600)
   }
  }
  c.Data(200,"application/json",result)
 })
 if host!="127.0.0.1"&&host!="localhost"&&host!="::1"&&token==""{fmt.Println("Serving the network without a token: every device that reaches this port can run requests. Set server.token or FACE_TOKEN.")}
 fmt.Printf("Identixia %s at http://%s:%s\n",config.Feature,host,port)
 if err:=router.Run(net.JoinHostPort(host,port));err!=nil&&!errors.Is(err,http.ErrServerClosed){panic(err)}
}
