package com.example.app

import android.content.ClipData
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.app/alarm"
    private val GEMINI_SHARE_CHANNEL = "com.example.app/gemini_share"
    private val GEMINI_PACKAGE = "com.google.android.apps.bard"
    private var mediaPlayer: MediaPlayer? = null
    private val handler = Handler(Looper.getMainLooper())
    private var stopRunnable: Runnable? = null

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
                    val imagePath = call.argument<String>("imagePath")
                    val prompt = call.argument<String>("prompt") ?: ""
                    if (imagePath.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "imagePath is required", null)
                    } else {
                        val launched = shareImageAndPromptToGemini(imagePath, prompt)
                        result.success(mapOf("launchedDirectly" to launched))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun shareImageAndPromptToGemini(imagePath: String, prompt: String): Boolean {
        return try {
            val source = File(imagePath)
            if (!source.exists() || !source.isFile) return false

            val shareDir = File(cacheDir, "gemini_share").apply { mkdirs() }
            shareDir.listFiles()?.forEach { old ->
                if (System.currentTimeMillis() - old.lastModified() > 3600_000L) {
                    old.delete()
                }
            }

            val ext = source.extension.lowercase().takeIf { it in setOf("jpg", "jpeg", "png", "webp") } ?: "jpg"
            val mimeType = when (ext) {
                "png" -> "image/png"
                "webp" -> "image/webp"
                else -> "image/jpeg"
            }

            val staged = File(shareDir, "question_${System.currentTimeMillis()}.$ext")
            source.copyTo(staged, overwrite = true)

            val uri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.kistas.fileprovider",
                staged
            )

            val intent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                if (prompt.isNotBlank()) {
                    putExtra(Intent.EXTRA_TEXT, prompt)
                }
                clipData = ClipData.newRawUri("question_photo", uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                setPackage(GEMINI_PACKAGE)
            }

            val resolved = packageManager.resolveActivity(intent, 0) ?: return false
            grantUriPermission(
                resolved.activityInfo.packageName,
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION
            )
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
