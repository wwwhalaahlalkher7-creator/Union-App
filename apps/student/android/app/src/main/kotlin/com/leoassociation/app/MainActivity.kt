package com.leoassociation.app

import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import java.io.FileInputStream
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val downloadsChannel = "app.trinex/downloads"
    private val systemChannel = "app.trinex/system"
    private val einoImageChannel = "app.trinex/eino_image"
    private val privacyChannel = "app.trinex/privacy"
    private val homeWidgetChannel = "app.trinex/home_widget"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getTimeZoneId" -> result.success(java.util.TimeZone.getDefault().id)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, homeWidgetChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        val values = call.arguments as? Map<*, *>
                        if (values == null) {
                            result.error("INVALID_WIDGET_DATA", "Widget snapshot is missing.", null)
                            return@setMethodCallHandler
                        }
                        HomeDashboardWidgetProvider.update(applicationContext, values)
                        result.success(true)
                    }
                    "clear" -> {
                        val values = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        HomeDashboardWidgetProvider.clear(applicationContext, values)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, privacyChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setCaptureBlocked" -> {
                        val blocked = call.argument<Boolean>("blocked") ?: false
                        if (blocked) {
                            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, einoImageChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "optimize" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val contentType = call.argument<String>("contentType") ?: ""
                        if (bytes == null || bytes.isEmpty() || bytes.size > 20 * 1024 * 1024) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            val optimized = try {
                                EinoVisionImageOptimizer.optimize(bytes, contentType)
                            } catch (_: Throwable) {
                                // Optimization must never block the original upload.
                                null
                            }
                            runOnUiThread { result.success(optimized) }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, downloadsChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isWifiConnected" -> {
                        try {
                            val manager = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
                            val network = manager.activeNetwork
                            val capabilities = network?.let(manager::getNetworkCapabilities)
                            val connected = capabilities != null &&
                                capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                                capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) &&
                                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                            result.success(connected)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "deletePublicPdf" -> {
                        val filename = call.argument<String>("filename")?.trim()
                        if (filename.isNullOrEmpty() || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val resolver = applicationContext.contentResolver
                            val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
                            val relativePath = Environment.DIRECTORY_DOWNLOADS + "/TRINEX/"
                            val selection = "${MediaStore.MediaColumns.RELATIVE_PATH}=? AND ${MediaStore.MediaColumns.DISPLAY_NAME}=?"
                            var deleted = false
                            resolver.query(
                                collection,
                                arrayOf(MediaStore.MediaColumns._ID),
                                selection,
                                arrayOf(relativePath, filename),
                                null
                            )?.use { cursor ->
                                while (cursor.moveToNext()) {
                                    val id = cursor.getLong(0)
                                    deleted = resolver.delete(android.content.ContentUris.withAppendedId(collection, id), null, null) > 0 || deleted
                                }
                            }
                            result.success(deleted)
                        } catch (error: Exception) {
                            result.error("DOWNLOAD_CLEANUP_FAILED", error.message ?: "تعذر حذف النسخة المكررة.", null)
                        }
                    }
                    "savePdfFromFile" -> {
                        val filename = call.argument<String>("filename")?.trim()
                        val sourcePath = call.argument<String>("sourcePath")?.trim()
                        if (filename.isNullOrEmpty() || sourcePath.isNullOrEmpty()) {
                            result.error("INVALID_FILE", "اسم الملف أو مساره غير صالح.", null)
                            return@setMethodCallHandler
                        }
                        val source = java.io.File(sourcePath)
                        if (!source.isFile || source.length() < 12) {
                            result.error("INVALID_FILE", "الملف المصدر غير موجود أو غير مكتمل.", null)
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val resolver = applicationContext.contentResolver
                            val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
                            val relativePath = Environment.DIRECTORY_DOWNLOADS + "/TRINEX/"
                            // Write under a temporary pending name first. Keep the previous
                            // public copy intact unless the new file is fully copied and published.
                            val temporaryName = "$filename.pending-${System.currentTimeMillis()}"
                            val values = ContentValues().apply {
                                put(MediaStore.MediaColumns.DISPLAY_NAME, temporaryName)
                                put(MediaStore.MediaColumns.MIME_TYPE, "application/pdf")
                                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                                put(MediaStore.MediaColumns.IS_PENDING, 1)
                            }
                            val uri = resolver.insert(collection, values)
                                ?: throw IllegalStateException("تعذر إنشاء الملف في التنزيلات.")
                            try {
                                FileInputStream(source).use { input ->
                                    resolver.openOutputStream(uri, "w")?.use { output -> input.copyTo(output) }
                                        ?: throw IllegalStateException("تعذر فتح ملف التنزيلات.")
                                }
                                val ready = ContentValues().apply {
                                    put(MediaStore.MediaColumns.DISPLAY_NAME, filename)
                                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                                }
                                if (resolver.update(uri, ready, null, null) <= 0) {
                                    throw IllegalStateException("تعذر اعتماد الملف في مجلد التنزيلات.")
                                }

                            } catch (error: Exception) {
                                resolver.delete(uri, null, null)
                                throw error
                            }

                            // Remove older copies only after the new one is safely published.
                            // Cleanup is best-effort: it must not delete or invalidate the new copy.
                            try {
                                val selection = "${MediaStore.MediaColumns.RELATIVE_PATH}=? AND ${MediaStore.MediaColumns.DISPLAY_NAME}=?"
                                resolver.query(
                                    collection,
                                    arrayOf(MediaStore.MediaColumns._ID),
                                    selection,
                                    arrayOf(relativePath, filename),
                                    null
                                )?.use { cursor ->
                                    while (cursor.moveToNext()) {
                                        val id = cursor.getLong(0)
                                        val oldUri = android.content.ContentUris.withAppendedId(collection, id)
                                        if (oldUri != uri) resolver.delete(oldUri, null, null)
                                    }
                                }
                            } catch (_: Exception) {
                                // The successfully published file remains available.
                            }
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("DOWNLOAD_SAVE_FAILED", error.message ?: "تعذر الحفظ في التنزيلات.", null)
                        }
                    }
                    "savePdf" -> {
                        val filename = call.argument<String>("filename")?.trim()
                        val bytes = call.argument<ByteArray>("bytes")
                        if (filename.isNullOrEmpty() || bytes == null || bytes.isEmpty()) {
                            result.error("INVALID_FILE", "اسم الملف أو محتواه غير صالح.", null)
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val resolver = applicationContext.contentResolver
                            val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
                            val relativePath = Environment.DIRECTORY_DOWNLOADS + "/TRINEX/"
                            val selection = "${MediaStore.MediaColumns.RELATIVE_PATH}=? AND ${MediaStore.MediaColumns.DISPLAY_NAME}=?"
                            resolver.query(
                                collection,
                                arrayOf(MediaStore.MediaColumns._ID),
                                selection,
                                arrayOf(relativePath, filename),
                                null
                            )?.use { cursor ->
                                while (cursor.moveToNext()) {
                                    val id = cursor.getLong(0)
                                    resolver.delete(android.content.ContentUris.withAppendedId(collection, id), null, null)
                                }
                            }

                            val values = ContentValues().apply {
                                put(MediaStore.MediaColumns.DISPLAY_NAME, filename)
                                put(MediaStore.MediaColumns.MIME_TYPE, "application/pdf")
                                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                                put(MediaStore.MediaColumns.IS_PENDING, 1)
                            }
                            val uri = resolver.insert(collection, values)
                                ?: throw IllegalStateException("تعذر إنشاء الملف في التنزيلات.")
                            try {
                                resolver.openOutputStream(uri, "w")?.use { output -> output.write(bytes) }
                                    ?: throw IllegalStateException("تعذر كتابة الملف في التنزيلات.")
                                val ready = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                                resolver.update(uri, ready, null, null)
                                result.success(true)
                            } catch (error: Exception) {
                                resolver.delete(uri, null, null)
                                throw error
                            }
                        } catch (error: Exception) {
                            result.error("DOWNLOAD_SAVE_FAILED", error.message ?: "تعذر الحفظ في التنزيلات.", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
