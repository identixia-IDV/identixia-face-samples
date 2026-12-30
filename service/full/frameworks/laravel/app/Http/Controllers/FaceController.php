<?php
namespace App\Http\Controllers;

use Illuminate\Http\Request;
use Illuminate\Support\Facades\Http;

class FaceController extends Controller
{
    public function execute(Request $request)
    {
        $root = dirname(base_path(), 2);
        $config = json_decode(file_get_contents($root . '/project.json'), true);
        $body = $request->json()->all();
        $licensing = ['getMachineCode', 'getLicenseStatus', 'activateLicense'];
        if (!in_array($body['operation'] ?? '', array_merge($config['operations'], $licensing), true)) {
            return response()->json(['error' => 'Operation is outside this product'], 400);
        }
        try {
            $url = getenv('IDENTIXIA_UPSTREAM') ?: 'http://127.0.0.1:9470/execute';
            $reply = Http::timeout(120)->withHeaders([
                'Authorization' => $request->header('Authorization', ''),
                'Accept' => 'application/json',
            ])->post($url, $body);
            return response($reply->body(), $reply->status())->header('Content-Type', 'application/json');
        } catch (\Exception $error) {
            return response()->json(['error' => 'SDK service is unavailable', 'detail' => $error->getMessage()], 503);
        }
    }

    public function assets(Request $request)
    {
        $files = [
            '/' => ['index.html', 'text/html'],
            '/config' => ['project.json', 'application/json'],
            '/theme.css' => ['theme/identixia.css', 'text/css'],
            '/logo.png' => ['theme/logo.png', 'image/png'],
            '/logo-white.png' => ['theme/logo-white.png', 'image/png'],
            '/favicon.png' => ['theme/favicon.png', 'image/png'],
            '/active.js' => ['active.js', 'text/javascript'],
        ];
        $selected = $files[$request->getPathInfo()] ?? null;
        abort_unless($selected, 404);
        return response()->file(dirname(base_path(), 2) . '/' . $selected[0], ['Content-Type' => $selected[1]]);
    }
}
