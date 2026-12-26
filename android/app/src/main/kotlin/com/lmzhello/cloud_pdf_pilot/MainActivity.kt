package com.lmzhello.cloud_pdf_pilot

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Parcelable
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL_NAME = "com.lmzhello.cloud_pdf_pilot/system_files"
        private const val REQ_PICK_PDFS = 4101
        private const val REQ_SAVE_FILE = 4102
        private const val REQ_PICK_IMAGES = 4103
    }

    private var methodChannel: MethodChannel? = null
    private var pendingIncomingFiles: List<Map<String, Any>> = emptyList()
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveSourcePath: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIncomingIntent(intent, notifyFlutter = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent, notifyFlutter = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
        methodChannel = channel

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePendingIncomingFiles" -> {
                    val data = pendingIncomingFiles
                    pendingIncomingFiles = emptyList()
                    result.success(data)
                }

                "pickSystemPdfs" -> {
                    if (pendingPickResult != null) {
                        result.error("BUSY", "已有正在进行的文件选择请求", null)
                        return@setMethodCallHandler
                    }
                    pendingPickResult = result
                    val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/pdf"
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivityForResult(picker, REQ_PICK_PDFS)
                }

                "pickSystemImages" -> {
                    if (pendingPickResult != null) {
                        result.error("BUSY", "已有正在进行的文件选择请求", null)
                        return@setMethodCallHandler
                    }
                    pendingPickResult = result
                    val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/*"
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivityForResult(picker, REQ_PICK_IMAGES)
                }

                "saveFileToSystem" -> {
                    val sourcePath = call.argument<String>("sourcePath")
                    val suggestedName = call.argument<String>("suggestedName") ?: "output.pdf"
                    val mimeType = call.argument<String>("mimeType") ?: guessMimeType(suggestedName)
                    if (sourcePath.isNullOrBlank() || !File(sourcePath).exists()) {
                        result.error("NO_FILE", "待保存的临时文件不存在", null)
                        return@setMethodCallHandler
                    }
                    if (pendingSaveResult != null) {
                        result.error("BUSY", "已有正在进行的保存请求", null)
                        return@setMethodCallHandler
                    }
                    pendingSaveResult = result
                    pendingSaveSourcePath = sourcePath
                    val saver = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = mimeType
                        putExtra(Intent.EXTRA_TITLE, suggestedName)
                    }
                    startActivityForResult(saver, REQ_SAVE_FILE)
                }

                "shareFiles" -> {
                    val paths = call.argument<List<String>>("paths") ?: emptyList()
                    val existing = paths.map { File(it) }.filter { it.exists() }
                    if (existing.isEmpty()) {
                        result.error("NO_FILE", "没有可分享的文件", null)
                        return@setMethodCallHandler
                    }
                    val authority = "${applicationContext.packageName}.fileprovider"
                    val uris = ArrayList<Uri>(
                        existing.map { file ->
                            FileProvider.getUriForFile(this, authority, file)
                        }
                    )
                    val allPdf = existing.all { it.name.lowercase().endsWith(".pdf") }
                    val allImages = existing.all {
                        val n = it.name.lowercase()
                        n.endsWith(".jpg") || n.endsWith(".jpeg") || n.endsWith(".png") || n.endsWith(".webp")
                    }
                    val shareMime = when {
                        allPdf -> "application/pdf"
                        allImages -> "image/*"
                        else -> "*/*"
                    }
                    val shareIntent = if (uris.size == 1) {
                        Intent(Intent.ACTION_SEND).apply {
                            type = shareMime
                            putExtra(Intent.EXTRA_STREAM, uris.first())
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                    } else {
                        Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                            type = shareMime
                            putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                    }
                    startActivity(Intent.createChooser(shareIntent, "发送/保存到云盘或应用"))
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            REQ_PICK_PDFS, REQ_PICK_IMAGES -> {
                val callback = pendingPickResult ?: return
                pendingPickResult = null
                if (resultCode != Activity.RESULT_OK || data == null) {
                    callback.success(emptyList<Map<String, Any>>())
                    return
                }
                val uris = mutableListOf<Uri>()
                val clip = data.clipData
                if (clip != null) {
                    for (i in 0 until clip.itemCount) {
                        clip.getItemAt(i).uri?.let { uris.add(it) }
                    }
                } else {
                    data.data?.let { uris.add(it) }
                }
                val copied = copyUrisToTempCache(
                    uris = uris,
                    enforcePdfExtension = (requestCode == REQ_PICK_PDFS)
                )
                callback.success(copied)
            }

            REQ_SAVE_FILE -> {
                val callback = pendingSaveResult ?: return
                val sourcePath = pendingSaveSourcePath
                pendingSaveResult = null
                pendingSaveSourcePath = null

                if (resultCode != Activity.RESULT_OK || data?.data == null || sourcePath == null) {
                    callback.success(false)
                    return
                }
                try {
                    val destUri = data.data!!
                    val srcFile = File(sourcePath)
                    contentResolver.openOutputStream(destUri)?.use { out ->
                        srcFile.inputStream().use { input ->
                            input.copyTo(out)
                        }
                    } ?: throw IllegalStateException("无法打开目标写入流")
                    callback.success(true)
                } catch (e: Throwable) {
                    callback.error("SAVE_ERROR", e.message ?: "保存失败", null)
                }
            }
        }
    }

    private fun handleIncomingIntent(intent: Intent?, notifyFlutter: Boolean) {
        if (intent == null) return
        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_VIEW -> {
                intent.data?.let { uris.add(it) }
            }

            Intent.ACTION_SEND -> {
                getParcelableExtraCompat<Uri>(intent, Intent.EXTRA_STREAM)?.let {
                    uris.add(it)
                }
            }

            Intent.ACTION_SEND_MULTIPLE -> {
                getParcelableArrayListExtraCompat<Uri>(intent, Intent.EXTRA_STREAM)?.let {
                    uris.addAll(it)
                }
            }
        }

        if (uris.isEmpty()) return
        val copied = copyUrisToTempCache(uris, enforcePdfExtension = true)
        if (copied.isEmpty()) return

        if (notifyFlutter && methodChannel != null) {
            methodChannel?.invokeMethod("onIncomingFiles", copied)
        } else {
            pendingIncomingFiles = pendingIncomingFiles + copied
        }
    }

    private fun copyUrisToTempCache(
        uris: List<Uri>,
        enforcePdfExtension: Boolean
    ): List<Map<String, Any>> {
        val batchDir = File(cacheDir, "cloud_pdf_jobs/incoming_${UUID.randomUUID()}")
        batchDir.mkdirs()

        val result = mutableListOf<Map<String, Any>>()
        uris.forEachIndexed { idx, uri ->
            try {
                val defaultName = if (enforcePdfExtension) "document_${idx + 1}.pdf" else "image_${idx + 1}.jpg"
                val displayName = sanitizeFileName(queryDisplayName(uri) ?: defaultName)
                val finalName = if (enforcePdfExtension && !displayName.lowercase().endsWith(".pdf")) {
                    "$displayName.pdf"
                } else {
                    displayName
                }
                val destFile = File(batchDir, "${idx}_$finalName")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(destFile).use { output ->
                        input.copyTo(output)
                    }
                } ?: return@forEachIndexed

                result.add(
                    mapOf(
                        "name" to finalName,
                        "localPath" to destFile.absolutePath,
                        "sizeBytes" to destFile.length(),
                        "sourceUri" to uri.toString()
                    )
                )
            } catch (_: Throwable) {
            }
        }
        return result
    }

    private fun guessMimeType(fileName: String): String {
        val lower = fileName.lowercase()
        return when {
            lower.endsWith(".jpg") || lower.endsWith(".jpeg") -> "image/jpeg"
            lower.endsWith(".png") -> "image/png"
            lower.endsWith(".txt") -> "text/plain"
            else -> "application/pdf"
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        if (uri.scheme == "file") {
            return File(uri.path ?: "").name
        }
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val col = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (col >= 0) {
                    return cursor.getString(col)
                }
            }
        }
        return uri.lastPathSegment
    }

    private fun sanitizeFileName(name: String): String {
        val cleaned = name.replace(Regex("""[\\/:*?"<>|]"""), "_").trim()
        return if (cleaned.isEmpty()) "document.pdf" else cleaned
    }

    @Suppress("DEPRECATION")
    private inline fun <reified T : Parcelable> getParcelableExtraCompat(intent: Intent, key: String): T? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(key, T::class.java)
        } else {
            intent.getParcelableExtra(key)
        }
    }

    @Suppress("DEPRECATION")
    private inline fun <reified T : Parcelable> getParcelableArrayListExtraCompat(
        intent: Intent,
        key: String
    ): ArrayList<T>? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(key, T::class.java)
        } else {
            intent.getParcelableArrayListExtra(key)
        }
    }
}
