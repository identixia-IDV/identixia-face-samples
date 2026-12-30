package com.identixia.identixia_evaluation

import android.content.ClipboardManager
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "identixia_runtime").setMethodCallHandler { call, result ->
            when (call.method) {
                "modelRoot" -> worker.execute {
                    try {
                        val root = install()
                        runOnUiThread { result.success(root) }
                    } catch (error: Exception) {
                        runOnUiThread { result.error("identixia", error.message ?: error.toString(), null) }
                    }
                }
                "pasteImage" -> result.success(pasteImage())
                "videoFrames" -> worker.execute {
                    try {
                        val frames = videoFrames(call.argument<String>("path") ?: "")
                        runOnUiThread { result.success(frames) }
                    } catch (error: Exception) {
                        runOnUiThread { result.error("identixia", error.message ?: error.toString(), null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Copies the models packaged in the release AAR to app storage, once per app install or update. */
    private fun install(): String {
        val models = File(filesDir, "identixia/models")
        val stamp = File(filesDir, "identixia/.installed")
        val version = packageManager.getPackageInfo(packageName, 0).lastUpdateTime.toString()
        if (!stamp.isFile || stamp.readText() != version) {
            models.deleteRecursively()
            copyAssets("identixia/models", models)
            stamp.writeText(version)
        }
        return models.path
    }

    private fun pasteImage(): ByteArray? {
        val clip = getSystemService(ClipboardManager::class.java)?.primaryClip ?: return null
        val uri = clip.getItemAt(0)?.uri ?: return null
        return contentResolver.openInputStream(uri)?.use { it.readBytes() }
    }

    private fun videoFrames(path: String, count: Int = 5): List<ByteArray> {
        val retriever = MediaMetadataRetriever()
        return try {
            if (path.startsWith("content:")) retriever.setDataSource(this, Uri.parse(path)) else retriever.setDataSource(path)
            val duration = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 200L
            (0 until count).mapNotNull { i ->
                val at = (duration * 1000.0 * (i + 0.5) / count).toLong()
                val bitmap = retriever.getFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST) ?: return@mapNotNull null
                val out = ByteArrayOutputStream()
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 90, out)) null else out.toByteArray()
            }
        } finally {
            retriever.release()
        }
    }

    private fun copyAssets(source: String, destination: File) {
        val children = assets.list(source)
        if (!children.isNullOrEmpty()) {
            if (!destination.isDirectory && !destination.mkdirs()) throw IOException("Cannot create $destination")
            for (child in children) copyAssets("$source/$child", File(destination, child))
        } else {
            assets.open(source).use { input -> destination.outputStream().use { input.copyTo(it, 65536) } }
        }
    }
}
