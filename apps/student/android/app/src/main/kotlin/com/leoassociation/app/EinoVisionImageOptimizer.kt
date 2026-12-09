package com.leoassociation.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Build
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Best-effort image reduction for Eino Vision. All image decoding/encoding is
 * invoked from a background thread by MainActivity. Unsupported images are
 * returned unchanged by returning null.
 */
internal object EinoVisionImageOptimizer {
    private const val MAX_EDGE = 2560
    private const val JPEG_TRIGGER_BYTES = 1_350_000
    private const val PNG_RESIZE_TRIGGER_EDGE = 3000
    private const val MIN_SAVING_RATIO = 0.08
    private const val MAX_INPUT_BYTES = 20 * 1024 * 1024

    fun optimize(input: ByteArray, contentType: String): Map<String, Any?>? {
        if (input.isEmpty() || input.size > MAX_INPUT_BYTES) return null
        val mime = contentType.lowercase().substringBefore(';').trim()
        if (mime != "image/jpeg" && mime != "image/png") return null

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(input, 0, input.size, bounds)
        val originalWidth = bounds.outWidth
        val originalHeight = bounds.outHeight
        if (originalWidth <= 0 || originalHeight <= 0) return null

        val originalMaxEdge = max(originalWidth, originalHeight)
        val needsResize = if (mime == "image/png") {
            originalMaxEdge > PNG_RESIZE_TRIGGER_EDGE
        } else {
            originalMaxEdge > MAX_EDGE
        }
        val needsJpegReencode = mime == "image/jpeg" && input.size > JPEG_TRIGGER_BYTES
        if (!needsResize && !needsJpegReencode) return null

        // Android's ExifInterface is available from API 24. On older devices,
        // keep JPEG originals rather than risk changing the displayed rotation.
        val rotation = if (mime == "image/jpeg") {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return null
            readRotation(input) ?: return null
        } else {
            0
        }

        var sampleSize = 1
        while (ceil(originalMaxEdge.toDouble() / sampleSize) > MAX_EDGE * 1.5) {
            sampleSize *= 2
        }

        var bitmap = BitmapFactory.decodeByteArray(
            input,
            0,
            input.size,
            BitmapFactory.Options().apply {
                inSampleSize = sampleSize
                inPreferredConfig = Bitmap.Config.ARGB_8888
            },
        ) ?: return null

        try {
            if (rotation != 0) {
                val matrix = Matrix().apply { postRotate(rotation.toFloat()) }
                val rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
                if (rotated !== bitmap) bitmap.recycle()
                bitmap = rotated
            }

            val maxEdge = max(bitmap.width, bitmap.height)
            if (maxEdge > MAX_EDGE) {
                val scale = MAX_EDGE.toDouble() / maxEdge
                val targetWidth = max(1, (bitmap.width * scale).roundToInt())
                val targetHeight = max(1, (bitmap.height * scale).roundToInt())
                val scaled = Bitmap.createScaledBitmap(bitmap, targetWidth, targetHeight, true)
                if (scaled !== bitmap) bitmap.recycle()
                bitmap = scaled
            }

            val output = when (mime) {
                "image/jpeg" -> encodeJpeg(bitmap, input.size)
                "image/png" -> encodePng(bitmap, input.size)
                else -> null
            } ?: return null

            val savingRatio = (input.size - output.size).toDouble() / input.size
            if (savingRatio < MIN_SAVING_RATIO) return null

            return mapOf(
                "bytes" to output,
                "contentType" to mime,
                "width" to bitmap.width,
                "height" to bitmap.height,
                "originalBytes" to input.size,
                "optimizedBytes" to output.size,
            )
        } finally {
            if (!bitmap.isRecycled) bitmap.recycle()
        }
    }

    private fun readRotation(input: ByteArray): Int? {
        return try {
            val orientation = ExifInterface(ByteArrayInputStream(input)).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL,
            )
            when (orientation) {
                ExifInterface.ORIENTATION_NORMAL,
                ExifInterface.ORIENTATION_UNDEFINED -> 0
                ExifInterface.ORIENTATION_ROTATE_90 -> 90
                ExifInterface.ORIENTATION_ROTATE_180 -> 180
                ExifInterface.ORIENTATION_ROTATE_270 -> 270
                // Mirrored EXIF orientations are uncommon. Keep the source
                // untouched rather than silently changing its geometry.
                else -> null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun encodeJpeg(bitmap: Bitmap, originalSize: Int): ByteArray? {
        // Use the first quality that produces meaningful savings. Avoid
        // repeatedly degrading a diagram or text-heavy image for tiny gains.
        for (quality in intArrayOf(88, 82)) {
            val stream = ByteArrayOutputStream()
            if (!bitmap.compress(Bitmap.CompressFormat.JPEG, quality, stream)) continue
            val bytes = stream.toByteArray()
            if (bytes.size <= originalSize * (1.0 - MIN_SAVING_RATIO)) return bytes
        }
        return null
    }

    private fun encodePng(bitmap: Bitmap, originalSize: Int): ByteArray? {
        val stream = ByteArrayOutputStream()
        if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)) return null
        val bytes = stream.toByteArray()
        return bytes.takeIf { it.size <= originalSize * (1.0 - MIN_SAVING_RATIO) }
    }
}
