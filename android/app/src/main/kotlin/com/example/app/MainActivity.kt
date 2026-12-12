package com.example.app

import android.content.ClipData
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.app/alarm"
    private val GEMINI_SHARE_CHANNEL = "com.example.app/gemini_share"
    private val QR_SCANNER_CHANNEL = "com.example.app/qr_scanner"
    private val GEMINI_PACKAGE = "com.google.android.apps.bard"
    private var mediaPlayer: MediaPlayer? = null
    private var qrChannel: MethodChannel? = null
    private var pendingPairingUri: String? = null
    private val handler = Handler(Looper.getMainLooper())
    private var stopRunnable: Runnable? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        capturePairingIntent(intent, notifyFlutter = true)
    }

    private fun capturePairingIntent(intent: Intent?, notifyFlutter: Boolean) {
        val data = intent?.data ?: return
        if (data.scheme == "kistas" && data.host == "pair") {
            val raw = data.toString()
            pendingPairingUri = raw
            if (notifyFlutter) {
                qrChannel?.invokeMethod("onPairingUri", raw)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> {
                    playAlarm()
                    result.success(null)
                }
                "stop" -> {
                    stopAlarm()
                    result.success(null)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, GEMINI_SHARE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "shareToGemini" -> {
                    val pathsArg = call.argument<List<String>>("imagePaths")
                    val singlePath = call.argument<String>("imagePath")
                    val paths = when {
                        !pathsArg.isNullOrEmpty() -> pathsArg
                        !singlePath.isNullOrBlank() -> listOf(singlePath)
                        else -> emptyList()
                    }
                    val prompt = call.argument<String>("prompt") ?: ""
                    if (paths.isEmpty()) {
                        result.error("INVALID_ARGS", "imagePaths is required", null)
                    } else {
                        val launched = shareImagesAndPromptToGemini(paths, prompt)
                        result.success(mapOf("launchedDirectly" to launched))
                    }
                }
                else -> result.notImplemented()
            }
        }

        capturePairingIntent(intent, notifyFlutter = false)
        val scannerChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, QR_SCANNER_CHANNEL)
        qrChannel = scannerChannel
        scannerChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumeInitialPairingUri" -> {
                    val uri = pendingPairingUri
                    pendingPairingUri = null
                    result.success(uri)
                }
                "scanQrCode" -> {
                    val options = GmsBarcodeScannerOptions.Builder()
                        .setBarcodeFormats(Barcode.FORMAT_QR_CODE)
                        .enableAutoZoom()
                        .build()
                    val scanner = GmsBarcodeScanning.getClient(this, options)
                    scanner.startScan()
                        .addOnSuccessListener { barcode ->
                            result.success(barcode.rawValue)
                        }
                        .addOnCanceledListener {
                            result.success(null)
                        }
                        .addOnFailureListener { err ->
                            result.error("QR_SCAN_ERROR", err.localizedMessage ?: "QR tarama başlatılamadı", null)
                        }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun shareImagesAndPromptToGemini(imagePaths: List<String>, prompt: String): Boolean {
        return try {
            val shareDir = File(cacheDir, "gemini_share").apply { mkdirs() }
            shareDir.listFiles()?.forEach { old ->
                if (System.currentTimeMillis() - old.lastModified() > 3600_000L) {
                    old.delete()
                }
            }

            val uris = ArrayList<Uri>()
            var resolvedMime = "image/*"
            val authority = "${applicationContext.packageName}.kistas.fileprovider"
            val now = System.currentTimeMillis()

            imagePaths.forEachIndexed { index, rawPath ->
                val source = File(rawPath)
                if (!source.exists() || !source.isFile) return@forEachIndexed

                val ext = source.extension.lowercase()
                    .takeIf { it in setOf("jpg", "jpeg", "png", "webp") } ?: "jpg"
                val mimeType = when (ext) {
                    "png" -> "image/png"
                    "webp" -> "image/webp"
                    else -> "image/jpeg"
                }
                if (uris.isEmpty()) {
                    resolvedMime = mimeType
                } else if (resolvedMime != mimeType) {
                    resolvedMime = "image/*"
                }

                val staged = File(shareDir, "question_${now}_$index.$ext")
                source.copyTo(staged, overwrite = true)
                uris.add(FileProvider.getUriForFile(this, authority, staged))
            }

            if (uris.isEmpty()) return false

            val clip = ClipData.newUri(contentResolver, "question_photo", uris.first())
            for (i in 1 until uris.size) {
                clip.addItem(ClipData.Item(uris[i]))
            }

            val intent = if (uris.size == 1) {
                Intent(Intent.ACTION_SEND).apply {
                    type = resolvedMime
                    putExtra(Intent.EXTRA_STREAM, uris.first())
                }
            } else {
                Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                    type = "image/*"
                    putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                }
            }.apply {
                if (prompt.isNotBlank()) {
                    putExtra(Intent.EXTRA_TEXT, prompt)
                }
                clipData = clip
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                setPackage(GEMINI_PACKAGE)
            }

            val resolved = packageManager.resolveActivity(intent, 0) ?: return false
            for (uri in uris) {
                grantUriPermission(
                    resolved.activityInfo.packageName,
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION
                )
            }
            startActivity(intent)
            true
        } catch (e: Exception) {
            e.printStackTrace()
            false
        }
    }

    private fun playAlarm() {
        stopAlarm() // Stop previous if any
        try {
            // Play the custom EAS alarm from res/raw/alarm_custom.mp3
            val resId = resources.getIdentifier("alarm_custom", "raw", packageName)
            if (resId != 0) {
                mediaPlayer = MediaPlayer.create(applicationContext, resId).apply {
                    setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build()
                    )
                    isLooping = true
                    start()
                }

                // Auto-stop after 15 seconds
                stopRunnable = Runnable {
                    stopAlarm()
                }
                handler.postDelayed(stopRunnable!!, 15000)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun stopAlarm() {
        stopRunnable?.let {
            handler.removeCallbacks(it)
            stopRunnable = null
        }

        mediaPlayer?.let {
            try {
                if (it.isPlaying) {
                    it.stop()
                }
                it.reset()
                it.release()
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
        mediaPlayer = null
    }
}
