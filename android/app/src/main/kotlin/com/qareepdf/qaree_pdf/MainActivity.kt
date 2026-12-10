package com.qareepdf.qaree_pdf

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import com.google.android.gms.common.moduleinstall.InstallStatusListener
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate
import com.google.mlkit.vision.documentscanner.GmsDocumentScanner
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult

/**
 * يستقبل ملفات PDF المفتوحة من تطبيقات أخرى (واتساب، البريد، مدير الملفات)
 * وينسخها إلى ملف مؤقت ثم يرسل مساره إلى Flutter.
 */
class MainActivity : FlutterFragmentActivity() {
    private val channelName = "qaree/intent"
    private var channel: MethodChannel? = null
    private var initialPath: String? = null
    private var scanChannel: MethodChannel? = null
    private var scanResult: MethodChannel.Result? = null
    private val scanRequest = 0x5CA7

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialPath = extractPdf(intent)
        setupScanner(flutterEngine)
        setupShare(flutterEngine)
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

    // ---------------- الماسح الضوئي ----------------
    // ---------------- إرسال ملف إلى واتساب مباشرة ----------------
    private fun setupShare(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "qaree/share").setMethodCallHandler { call, result ->
            if (call.method != "whatsapp") return@setMethodCallHandler result.notImplemented()
            try {
                val src = File(call.argument<String>("path")!!)
                val name = call.argument<String>("name") ?: src.name
                val dir = File(cacheDir, "share").apply { mkdirs() }
                val out = File(dir, name.replace(Regex("[\\\\/:*?\"<>|]"), "_"))
                src.copyTo(out, overwrite = true)
                val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.qareefiles", out)
                val mime = when (out.extension.lowercase()) {
                    "pdf" -> "application/pdf"
                    "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                    "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                    "pptx" -> "application/vnd.openxmlformats-officedocument.presentationml.presentation"
                    else -> "*/*"
                }
                val pkg = listOf("com.whatsapp", "com.whatsapp.w4b").firstOrNull {
                    try { packageManager.getPackageInfo(it, 0); true } catch (e: Exception) { false }
                }
                if (pkg == null) {
                    result.success(false) // واتساب غير مثبّت
                    return@setMethodCallHandler
                }
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = mime
                    putExtra(Intent.EXTRA_STREAM, uri)
                    setPackage(pkg)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                startActivity(intent)
                result.success(true)
            } catch (e: Throwable) {
                result.error("share", describe(e), null)
            }
        }
    }

    private fun setupScanner(flutterEngine: FlutterEngine) {
        scanChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "qaree/scanner").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "scan") {
                    try {
                        startScan(result)
                    } catch (e: Throwable) {
                        scanResult = null
                        result.error("start", describe(e), android.util.Log.getStackTraceString(e).take(1500))
                    }
                } else result.notImplemented()
            }
        }
    }

    private fun describe(e: Throwable): String =
        e.javaClass.simpleName + (e.message?.let { ": $it" } ?: "") +
            (e.cause?.let { " ← " + it.javaClass.simpleName + (it.message?.let { m -> ": $m" } ?: "") } ?: "")

    private fun startScan(result: MethodChannel.Result) {
        if (scanResult != null) {
            result.error("busy", "الماسح يعمل بالفعل", null)
            return
        }
        val options = GmsDocumentScannerOptions.Builder()
            .setGalleryImportAllowed(true)
            .setPageLimit(50)
            .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_JPEG)
            .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_BASE) // بدون فلاتر: الصورة بألوانها الأصلية
            .build()
        val scanner = GmsDocumentScanning.getClient(options)
        val modules = ModuleInstall.getClient(this)

        // أول مرة: تُحمَّل إضافة الماسح داخل خدمات Google Play، فننتظرها ثم نفتح الكاميرا
        val listener = object : InstallStatusListener {
            override fun onInstallStatusUpdated(update: ModuleInstallStatusUpdate) {
                when (update.installState) {
                    ModuleInstallStatusUpdate.InstallState.STATE_COMPLETED -> {
                        modules.unregisterListener(this)
                        launchScanner(scanner, result)
                    }
                    ModuleInstallStatusUpdate.InstallState.STATE_FAILED,
                    ModuleInstallStatusUpdate.InstallState.STATE_CANCELED -> {
                        modules.unregisterListener(this)
                        result.error("install", "تعذّر تحميل الماسح من خدمات Google Play (رمز ${update.errorCode})", null)
                    }
                    else -> {
                        val p = update.progressInfo
                        val pct = if (p != null && p.totalBytesToDownload > 0)
                            (p.bytesDownloaded * 100 / p.totalBytesToDownload).toInt() else -1
                        scanChannel?.invokeMethod("downloading", pct)
                    }
                }
            }
        }
        val request = ModuleInstallRequest.newBuilder().addApi(scanner).setListener(listener).build()
        modules.installModules(request)
            .addOnSuccessListener { response ->
                if (response.areModulesAlreadyInstalled()) {
                    modules.unregisterListener(listener)
                    launchScanner(scanner, result)
                } else {
                    scanChannel?.invokeMethod("downloading", -1)
                }
            }
            .addOnFailureListener { e ->
                modules.unregisterListener(listener)
                result.error("install", describe(e), null)
            }
    }

    private fun launchScanner(scanner: GmsDocumentScanner, result: MethodChannel.Result) {
        scanner.getStartScanIntent(this)
            .addOnSuccessListener { sender ->
                try {
                    scanResult = result
                    startIntentSenderForResult(sender, scanRequest, null, 0, 0, 0)
                } catch (e: Exception) {
                    scanResult = null
                    result.error("start", describe(e), null)
                }
            }
            .addOnFailureListener { e -> result.error("start", describe(e), null) }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != scanRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val r = scanResult ?: return
        scanResult = null
        if (resultCode != Activity.RESULT_OK) {
            r.success(null) // ألغى المستخدم
            return
        }
        try {
            // نأخذ صور الصفحات ونبني ملف PDF بأنفسنا مع احترام اتجاه كل صورة
            val pages = GmsDocumentScanningResult.fromActivityResultIntent(data)?.pages
            if (pages.isNullOrEmpty()) {
                r.error("result", "لم يُرجع الماسح أي صفحة", null)
                return
            }
            val dir = File(cacheDir, "scans").apply { mkdirs() }
            val stamp = System.currentTimeMillis()
            val paths = pages.mapIndexed { i, page ->
                val out = File(dir, "scan_${stamp}_$i.jpg")
                contentResolver.openInputStream(page.imageUri)?.use { input ->
                    out.outputStream().use { input.copyTo(it) }
                }
                out.absolutePath
            }
            r.success(paths)
        } catch (e: Exception) {
            r.error("result", describe(e), null)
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
            // نحافظ على امتداد الملف (pdf / docx / xlsx / pptx) حتى يُفتح بالعارض الصحيح
            val ext = when (contentResolver.getType(uri)) {
                "application/vnd.openxmlformats-officedocument.wordprocessingml.document" -> "docx"
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" -> "xlsx"
                "application/vnd.openxmlformats-officedocument.presentationml.presentation" -> "pptx"
                else -> "pdf"
            }
            val name = displayName(uri) ?: "document.$ext"
            val known = listOf(".pdf", ".docx", ".xlsx", ".pptx", ".docm", ".xlsm", ".pptm")
            val safe = name.replace(Regex("[\\\\/:*?\"<>|]"), "_")
                .let { n -> if (known.any { n.lowercase().endsWith(it) }) n else "$n.$ext" }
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
