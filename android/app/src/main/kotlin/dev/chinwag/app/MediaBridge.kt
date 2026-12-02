package dev.chinwag.app

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Native Android MethodChannel handler for on-device PDF text extraction
 * (via Apache-2.0 pdfbox-android) and video thumbnail/keyframe extraction
 * (via Android MediaMetadataRetriever).
 */
class MediaBridge(context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "app.media_bridge"

        private val pdfBoxInitLock = Any()

        @Volatile
        private var pdfBoxInitialized = false
    }

    private val appContext: Context = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor: ExecutorService = Executors.newFixedThreadPool(2)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "extractPdfText" -> {
                val filePath = call.argument<String>("filePath")
                val maxPages = call.argument<Int>("maxPages") ?: 60
                val maxChars = call.argument<Int>("maxChars") ?: 60000
                if (filePath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "filePath is required", null)
                    return
                }
                executor.execute {
                    try {
                        val payload = extractPdfText(filePath, maxPages, maxChars)
                        mainHandler.post { result.success(payload) }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error(
                                "PDF_EXTRACT_ERROR",
                                t.message ?: "Failed to extract PDF text",
                                null,
                            )
                        }
                    }
                }
            }

            "extractVideoFrames" -> {
                val filePath = call.argument<String>("filePath")
                val outputDir = call.argument<String>("outputDir")
                val maxFrames = call.argument<Int>("maxFrames") ?: 6
                val maxDimension = call.argument<Int>("maxDimension") ?: 768
                val jpegQuality = call.argument<Int>("jpegQuality") ?: 78
                if (filePath.isNullOrBlank() || outputDir.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "filePath and outputDir are required", null)
                    return
                }
                executor.execute {
                    try {
                        val payload = extractVideoFrames(
                            filePath = filePath,
                            outputDir = outputDir,
                            maxFrames = maxFrames,
                            maxDimension = maxDimension,
                            jpegQuality = jpegQuality,
                        )
                        mainHandler.post { result.success(payload) }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error(
                                "VIDEO_EXTRACT_ERROR",
                                t.message ?: "Failed to extract video frames",
                                null,
                            )
                        }
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    fun dispose() {
        executor.shutdownNow()
    }

    private fun ensurePdfBoxInitialized() {
        if (pdfBoxInitialized) return
        synchronized(pdfBoxInitLock) {
            if (!pdfBoxInitialized) {
                PDFBoxResourceLoader.init(appContext)
                pdfBoxInitialized = true
            }
        }
    }

    private fun extractPdfText(
        filePath: String,
        maxPages: Int,
        maxChars: Int,
    ): Map<String, Any> {
        val file = File(filePath)
        if (!file.exists() || !file.isFile) {
            throw IllegalArgumentException("PDF file does not exist: $filePath")
        }

        ensurePdfBoxInitialized()

        var document: PDDocument? = null
        try {
            document = PDDocument.load(file)
            val pageCount = document.numberOfPages
            if (pageCount <= 0) {
                return mapOf(
                    "text" to "",
                    "pageCount" to 0,
                    "truncated" to false,
                )
            }

            val safeMaxPages = maxPages.coerceAtLeast(1)
            val pagesToRead = min(pageCount, safeMaxPages)

            val stripper = PDFTextStripper().apply {
                sortByPosition = true
                startPage = 1
                endPage = pagesToRead
            }

            val extracted = (stripper.getText(document) ?: "")
                .replace("\r\n", "\n")
                .replace('\r', '\n')
                .trim()

            var truncated = pageCount > pagesToRead
            val finalText = if (maxChars > 0 && extracted.length > maxChars) {
                truncated = true
                extracted.substring(0, maxChars)
            } else {
                extracted
            }

            return mapOf(
                "text" to finalText,
                "pageCount" to pageCount,
                "truncated" to truncated,
            )
        } finally {
            try {
                document?.close()
            } catch (_: Throwable) {
                // Ignore close failures.
            }
        }
    }

    private fun extractVideoFrames(
        filePath: String,
        outputDir: String,
        maxFrames: Int,
        maxDimension: Int,
        jpegQuality: Int,
    ): Map<String, Any> {
        val videoFile = File(filePath)
        if (!videoFile.exists() || !videoFile.isFile) {
            throw IllegalArgumentException("Video file does not exist: $filePath")
        }

        val outDirectory = File(outputDir)
        if (!outDirectory.exists() && !outDirectory.mkdirs()) {
            throw IllegalStateException("Could not create output directory: $outputDir")
        }

        val safeMaxDim = maxDimension.coerceIn(128, 2048)
        val safeQuality = jpegQuality.coerceIn(30, 100)
        val safeMaxFrames = maxFrames.coerceIn(0, 24)
        val thumbMaxDim = min(safeMaxDim, 360)

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(filePath)

            val durationMs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()
                ?.coerceAtLeast(0L)
                ?: 0L

            val rawWidth = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                ?.toIntOrNull()
                ?: 0
            val rawHeight = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                ?.toIntOrNull()
                ?: 0
            val rotation = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull()
                ?: 0

            var width = if (rotation == 90 || rotation == 270) rawHeight else rawWidth
            var height = if (rotation == 90 || rotation == 270) rawWidth else rawHeight

            // 1. Extract thumbnail JPEG.
            val thumbTimeUs = if (durationMs > 1000L) {
                min(durationMs * 100L, 1_000_000L)
            } else {
                0L
            }
            var thumbnailPath = ""
            val thumbBitmap = extractScaledBitmap(retriever, thumbTimeUs, thumbMaxDim)
                ?: if (thumbTimeUs != 0L) extractScaledBitmap(retriever, 0L, thumbMaxDim) else null
            if (thumbBitmap != null) {
                try {
                    if (width <= 0 || height <= 0) {
                        width = thumbBitmap.width
                        height = thumbBitmap.height
                    }
                    val thumbFile = File(outDirectory, "thumbnail.jpg")
                    saveJpeg(thumbBitmap, thumbFile, min(safeQuality, 80))
                    thumbnailPath = thumbFile.absolutePath
                } finally {
                    thumbBitmap.recycle()
                }
            }

            // 2. Extract evenly-spaced scaled JPEG keyframes.
            val framePaths = mutableListOf<String>()
            if (safeMaxFrames > 0) {
                val timestampsUs = computeEvenlySpacedTimestampsUs(durationMs, safeMaxFrames)
                timestampsUs.forEachIndexed { index, timeUs ->
                    val frameBitmap = extractScaledBitmap(retriever, timeUs, safeMaxDim)
                    if (frameBitmap != null) {
                        try {
                            if (width <= 0 || height <= 0) {
                                width = frameBitmap.width
                                height = frameBitmap.height
                            }
                            val fileName = String.format(Locale.US, "frame_%02d.jpg", index)
                            val frameFile = File(outDirectory, fileName)
                            saveJpeg(frameBitmap, frameFile, safeQuality)
                            framePaths.add(frameFile.absolutePath)
                        } finally {
                            frameBitmap.recycle()
                        }
                    }
                }
            }

            return mapOf(
                "durationMs" to durationMs.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(),
                "width" to width,
                "height" to height,
                "thumbnailPath" to thumbnailPath,
                "framePaths" to framePaths,
            )
        } finally {
            try {
                retriever.release()
            } catch (_: Throwable) {
                // Ignore release failures.
            }
        }
    }

    private fun computeEvenlySpacedTimestampsUs(durationMs: Long, count: Int): List<Long> {
        if (count <= 0) return emptyList()
        val durationUs = durationMs * 1000L
        if (durationUs <= 0L) {
            return listOf(0L)
        }
        if (count == 1) {
            return listOf(durationUs / 2L)
        }
        return List(count) { index ->
            val fraction = (index + 0.5) / count.toDouble()
            (durationUs * fraction).toLong().coerceIn(0L, durationUs)
        }
    }

    private fun extractScaledBitmap(
        retriever: MediaMetadataRetriever,
        timeUs: Long,
        maxDim: Int,
    ): Bitmap? {
        val raw: Bitmap? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            retriever.getScaledFrameAtTime(
                timeUs,
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                maxDim,
                maxDim,
            ) ?: retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
        } else {
            retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
        }

        if (raw == null) return null

        val largest = max(raw.width, raw.height)
        if (largest <= maxDim || largest <= 0) {
            return raw
        }

        val scale = maxDim.toDouble() / largest.toDouble()
        val targetWidth = max(1, (raw.width * scale).roundToInt())
        val targetHeight = max(1, (raw.height * scale).roundToInt())
        val scaled = Bitmap.createScaledBitmap(raw, targetWidth, targetHeight, true)
        if (scaled != raw) {
            raw.recycle()
        }
        return scaled
    }

    private fun saveJpeg(bitmap: Bitmap, file: File, quality: Int) {
        FileOutputStream(file).use { out ->
            if (!bitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)) {
                throw IllegalStateException("Failed to encode JPEG to ${file.absolutePath}")
            }
            out.flush()
        }
    }
}
