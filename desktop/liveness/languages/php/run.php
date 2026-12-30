<?php
require __DIR__ . '/vendor/autoload.php';
// models.path, license.key, or license.grant from config.yaml, relative to the product folder.
function configured(string $root, string $section, string $key, string $fallback): string {
    $file = $root . '/config.yaml';
    if (!is_file($file)) return $fallback;
    $current = null;
    foreach (file($file) as $raw) {
        $line = rtrim(explode(' #', $raw, 2)[0]);
        if (trim($line) === '' || str_starts_with(trim($line), '#')) continue;
        if (!str_starts_with($line, ' ')) { $current = trim(explode(':', $line, 2)[0]); continue; }
        $at = strpos($line, ':');
        if ($current !== $section || $at === false || trim(substr($line, 0, $at)) !== $key) continue;
        $value = trim(trim(substr($line, $at + 1)), "\"'");
        if ($value === '') return $fallback;
        if (str_starts_with($value, '~')) $value = getenv('HOME') . substr($value, 1);
        return str_starts_with($value, '/') || preg_match('#^[A-Za-z]:[\\\\/]#', $value) ? $value : $root . '/' . $value;
    }
    return $fallback;
}
if ($argc < 3) throw new RuntimeException('Usage: php run.php pipeline request.json [photo=path portrait=path]');
$root = dirname(__DIR__, 2);
$config = json_decode(file_get_contents($root . '/project.json'), true);
$filename = PHP_OS_FAMILY === 'Windows' ? 'identixia_face.dll' : (PHP_OS_FAMILY === 'Darwin' ? 'libidentixia_face.dylib' : 'libidentixia_face.so');
$arm = in_array(strtolower(php_uname('m')), ['arm64', 'aarch64'], true);
$folder = (PHP_OS_FAMILY === 'Windows' ? 'windows-' : (PHP_OS_FAMILY === 'Darwin' ? 'macos-' : 'linux-'))
    . ($arm ? (PHP_OS_FAMILY === 'Linux' ? 'aarch64' : 'arm64') : (PHP_OS_FAMILY === 'Windows' ? 'x64' : 'x86_64'));
$deps = $root . '/sdk/deps/' . $folder;
$libdir = $root . '/sdk/lib/' . $folder;
if (PHP_OS_FAMILY === 'Windows' && is_dir($libdir)) {
    $kernel = FFI::cdef('int SetDllDirectoryA(const char *lpPathName);', 'kernel32.dll');
    $kernel->SetDllDirectoryA($libdir);
}
if (is_dir($deps)) {
    foreach (scandir($deps) as $name) {
        $path = $deps . '/' . $name;
        if (is_file($path) && (str_ends_with($name, '.dll') || str_ends_with($name, '.dylib') || str_ends_with($name, '.so') || str_contains($name, '.so.'))) {
            FFI::cdef('', $path);
        }
    }
}
$sdk = FaceSdk::load($root . '/sdk/lib/' . $folder . '/' . $filename);
$grant = configured($root, 'license', 'grant', $root . '/grant.json');
$license = configured($root, 'license', 'key', $root . '/license.txt');
if (PHP_OS_FAMILY === 'Windows') {
    if (is_file($root . '/license.windows.txt')) $license = $root . '/license.windows.txt';
    if (is_file($root . '/grant.windows.json')) $grant = $root . '/grant.windows.json';
} elseif (PHP_OS_FAMILY === 'Linux') {
    if (is_file($root . '/license.linux.txt')) $license = $root . '/license.linux.txt';
    if (is_file($root . '/grant.linux.json')) $grant = $root . '/grant.linux.json';
}
$context = $sdk->open(json_encode(['pipeline'=>$argv[1], 'modelRoot'=>configured($root, 'models', 'path', $root . '/sdk/models'), 'licenseRef'=>$grant]));
try {
    $sdk->activate(trim(file_get_contents($license)));
    $parts=[];
    foreach (array_slice($argv,3) as $part) {
        [$name,$path]=explode('=',$part,2);
        $parts[$name]=file_get_contents($path);
    }
    echo json_encode($sdk->execute($context,file_get_contents($argv[2]),$parts)), PHP_EOL;
} finally { $sdk->close($context); }
