#include "identixia_face.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned char *read_file(const char *path, size_t *size) {
    FILE *file = fopen(path, "rb");
    if (!file) return NULL;
    if (fseek(file, 0, SEEK_END) != 0) { fclose(file); return NULL; }
    long length = ftell(file);
    if (length < 0 || fseek(file, 0, SEEK_SET) != 0) { fclose(file); return NULL; }
    unsigned char *data = (unsigned char *)malloc((size_t)length + 1);
    if (!data) { fclose(file); return NULL; }
    if (fread(data, 1, (size_t)length, file) != (size_t)length) { free(data); fclose(file); return NULL; }
    fclose(file);
    data[length] = 0;
    *size = (size_t)length;
    return data;
}

/* Writes models.path, license.key, or license.grant from ../../config.yaml into out, relative paths resolved
   against the product folder; writes fallback when the entry is missing. */
static void configured(const char *section, const char *key, const char *fallback, char *out, size_t size) {
    snprintf(out, size, "%s", fallback);
    FILE *file = fopen("../../config.yaml", "r");
    if (!file) return;
    char line[1024], current[128] = "";
    while (fgets(line, sizeof line, file)) {
        char *hash = strstr(line, " #");
        if (hash) *hash = 0;
        size_t length = strlen(line);
        while (length && (line[length - 1] == '\n' || line[length - 1] == '\r' || line[length - 1] == ' ')) line[--length] = 0;
        char *text = line;
        while (*text == ' ') text++;
        if (!*text || *text == '#') continue;
        char *colon = strchr(text, ':');
        if (!colon) continue;
        *colon = 0;
        if (text == line) { snprintf(current, sizeof current, "%s", text); continue; }
        if (strcmp(current, section) != 0 || strcmp(text, key) != 0) continue;
        char *value = colon + 1;
        while (*value == ' ') value++;
        size_t n = strlen(value);
        if (n >= 2 && (value[0] == '"' || value[0] == '\'') && value[n - 1] == value[0]) { value[n - 1] = 0; value++; }
        if (*value) {
            if (value[0] == '/' || (value[0] && value[1] == ':')) snprintf(out, size, "%s", value);
            else snprintf(out, size, "../../%s", value);
        }
        break;
    }
    fclose(file);
}

int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "Usage: Identixia pipeline request.json [photo=path portrait=path]\n"); return 2; }
    char models[600], grant[600], key[600], config[2048];
    configured("models", "path", "../../sdk/models", models, sizeof models);
    configured("license", "grant", "../../grant.json", grant, sizeof grant);
    configured("license", "key", "../../license.txt", key, sizeof key);
#ifdef _WIN32
    { FILE *probe = fopen("../../license.windows.txt", "r"); if (probe) { fclose(probe); snprintf(key, sizeof key, "../../license.windows.txt"); } }
    { FILE *probe = fopen("../../grant.windows.json", "r"); if (probe) { fclose(probe); snprintf(grant, sizeof grant, "../../grant.windows.json"); } }
#elif !defined(__APPLE__)
    { FILE *probe = fopen("../../license.linux.txt", "r"); if (probe) { fclose(probe); snprintf(key, sizeof key, "../../license.linux.txt"); } }
    { FILE *probe = fopen("../../grant.linux.json", "r"); if (probe) { fclose(probe); snprintf(grant, sizeof grant, "../../grant.linux.json"); } }
#endif
    int count = snprintf(config,sizeof config,"{\"pipeline\":\"%s\",\"modelRoot\":\"%s\",\"licenseRef\":\"%s\"}",argv[1],models,grant);
    if (count < 0 || count >= sizeof config) return 2;
    ix_face_request request = {0};
    request.struct_size = sizeof request;
    request.json.ptr = (const uint8_t *)config;
    request.json.len = strlen(config);
    ix_face_ctx *context = NULL;
    ix_face_result *result = NULL;
    if (ix_face_create(&request,&context,&result) != 0) {
        if (result) { ix_face_bytes error = ix_face_result_json(result); fwrite(error.ptr,1,error.len,stderr); ix_face_result_release(result); }
        return 1;
    }
    if (result) ix_face_result_release(result);
    size_t license_size;
    unsigned char *license = read_file(key,&license_size);
    if (!license) { ix_face_destroy(context); return 1; }
    while (license_size && (license[license_size-1]=='\n'||license[license_size-1]=='\r')) license[--license_size]=0;
    int status = ix_face_activate((const char *)license);
    free(license);
    if (status != 0) { ix_face_destroy(context); fprintf(stderr,"License activation failed\n"); return 1; }
    size_t request_size;
    unsigned char *json = read_file(argv[2],&request_size);
    if (!json) { ix_face_destroy(context); return 1; }
    request.json.ptr = json;
    request.json.len = request_size;
    int part_count = argc - 3;
    ix_face_part *parts = (ix_face_part *)calloc(part_count ? part_count : 1,sizeof(ix_face_part));
    int loaded = 0;
    for (int i=0; i<part_count; ++i) {
        char *separator = strchr(argv[i+3],'=');
        if (!separator) { status = -1; break; }
        parts[i].name.ptr=(const uint8_t *)argv[i+3];
        parts[i].name.len=(size_t)(separator-argv[i+3]);
        parts[i].data.ptr=read_file(separator+1,&parts[i].data.len);
        if (!parts[i].data.ptr) { status = -1; break; }
        ++loaded;
    }
    if (loaded==part_count) {
        request.parts=parts; request.part_count=part_count; result=NULL;
        status=ix_face_execute(context,&request,&result);
        if (result) {
            ix_face_bytes response=ix_face_result_json(result);
            fwrite(response.ptr,1,response.len,stdout); fputc('\n',stdout);
            ix_face_result_release(result);
        }
    }
    for(int i=0;i<loaded;++i)free((void *)parts[i].data.ptr);
    free(parts); free(json); ix_face_destroy(context);
    return status==0?0:1;
}
