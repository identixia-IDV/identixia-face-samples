package main
import (
 "encoding/json"
 "fmt"
 "os"
 "path/filepath"
 "strings"
 facesdk "github.com/identixia-IDV/facesdk-go/v2/native"
 "runtime"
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
func main(){
 if len(os.Args)<3{panic("Usage: identixia pipeline request.json [photo=path portrait=path]")}
 root,err:=filepath.Abs("../..");if err!=nil{panic(err)}
 grant:=configured(root,"license","grant",filepath.Join(root,"grant.json"))
 key:=configured(root,"license","key",filepath.Join(root,"license.txt"))
 if runtime.GOOS=="windows" {
  if _,err:=os.Stat(filepath.Join(root,"license.windows.txt")); err==nil { key=filepath.Join(root,"license.windows.txt") }
  if _,err:=os.Stat(filepath.Join(root,"grant.windows.json")); err==nil { grant=filepath.Join(root,"grant.windows.json") }
 } else if runtime.GOOS=="linux" {
  if _,err:=os.Stat(filepath.Join(root,"license.linux.txt")); err==nil { key=filepath.Join(root,"license.linux.txt") }
  if _,err:=os.Stat(filepath.Join(root,"grant.linux.json")); err==nil { grant=filepath.Join(root,"grant.linux.json") }
 }
 config,_:=json.Marshal(map[string]any{"pipeline":os.Args[1],"modelRoot":configured(root,"models","path",filepath.Join(root,"sdk/models")),"licenseRef":grant})
 context,err:=facesdk.Open(string(config));if err!=nil{panic(err)};defer facesdk.Close(context)
 license,err:=os.ReadFile(key);if err!=nil{panic(err)}
 if err=facesdk.Activate(strings.TrimSpace(string(license)));err!=nil{panic(err)}
 request,err:=os.ReadFile(os.Args[2]);if err!=nil{panic(err)}
 parts:=map[string][]byte{}
 for _,argument:=range os.Args[3:]{
  name,path,ok:=strings.Cut(argument,"=");if !ok{panic("Image parts require name=path")}
  bytes,err:=os.ReadFile(path);if err!=nil{panic(err)};parts[name]=bytes
 }
 result,err:=facesdk.Execute(context,string(request),parts);if err!=nil{panic(err)}
 fmt.Println(string(result))
}
