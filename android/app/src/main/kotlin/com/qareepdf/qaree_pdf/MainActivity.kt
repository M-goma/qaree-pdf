package com.qareepdf.qaree_pdf

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * يستقبل ملفات PDF المفتوحة من تطبيقات أخرى (واتساب، البريد، مدير الملفات)
 * وينسخها إلى ملف مؤقت ثم يرسل مساره إلى Flutter.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "qaree/intent"
    private var channel: MethodChannel? = null
    private var initialPath: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialPath = extractPdf(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "getInitialFile") {
                    result.success(initialPath)
                    initialPath = null
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        extractPdf(intent)?.let { channel?.invokeMethod("onNewFile", it) }
    }

    private fun extractPdf(intent: Intent?): String? {
        if (intent == null) return null
        val found: Uri? = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND ->
                if (Build.VERSION.SDK_INT >= 33)
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                else
                    @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_STREAM)
            else -> null
        }
        val uri: Uri = found ?: return null

        return try {
            if (uri.scheme == "file") return uri.path
            val name = displayName(uri) ?: "document.pdf"
            val safe = name.replace(Regex("[\\\\/:*?\"<>|]"), "_")
                .let { if (it.lowercase().endsWith(".pdf")) it else "$it.pdf" }
            val dir = File(cacheDir, "incoming").apply { mkdirs() }
            val out = File(dir, safe)
            contentResolver.openInputStream(uri)?.use { input ->
                out.outputStream().use { input.copyTo(it) }
            } ?: return null
            out.absolutePath
        } catch (e: Exception) {
            null
        }
    }

    private fun displayName(uri: Uri): String? =
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
}
