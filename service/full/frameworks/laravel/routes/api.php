<?php
use App\Http\Controllers\FaceController;
use Illuminate\Support\Facades\Route;
Route::post('/execute', [FaceController::class, 'execute']);
Route::post('/api/face/execute', [FaceController::class, 'execute']);
Route::post('/api/face/v1/{route}', [FaceController::class, 'execute'])->where('route', '.*');
foreach (['/', '/config', '/logo.png', '/logo-white.png', '/favicon.png', '/active.js', '/liveness-client.js'] as $path) {
    Route::get($path, [FaceController::class, 'assets']);
}
