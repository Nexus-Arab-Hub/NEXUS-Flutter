package com.example.untitled

import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Intent
import android.graphics.Bitmap
import android.media.AudioManager
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.sqrt
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity : FlutterActivity() {
    private var previewChannel: MethodChannel? = null
    private var otpClipboardChannel: MethodChannel? = null
    private val otpPattern = Regex("[0-9]{6}")
    private val clipboard by lazy { getSystemService(ClipboardManager::class.java) }
    private val clipboardChanged = ClipboardManager.OnPrimaryClipChangedListener {
        if (hasWindowFocus()) otpClipboardChannel?.invokeMethod("changed", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "nexus/theme").setMethodCallHandler { call, result ->
            if (call.method != "setMode") {
                result.notImplemented()
            } else {
                setLaunchTheme(call.arguments as? String)
                result.success(null)
            }
        }
        MethodChannel(messenger, "nexus/phone").setMethodCallHandler { call, result ->
            if (call.method != "callActive") {
                result.notImplemented()
            } else {
                // Ringing, in a phone call, or in a call of another app.
                val mode = getSystemService(AudioManager::class.java)?.mode
                result.success(
                    mode == AudioManager.MODE_RINGTONE || mode == AudioManager.MODE_IN_CALL ||
                        mode == AudioManager.MODE_IN_COMMUNICATION
                )
            }
        }
        otpClipboardChannel = MethodChannel(messenger, "nexus/otp_clipboard").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "readCode") {
                    result.notImplemented()
                } else {
                    val since = call.argument<Number>("since")?.toLong()
                    result.success(since?.let(::readOtpClipboard))
                }
            }
        }
        clipboard?.addPrimaryClipChangedListener(clipboardChanged)
        previewChannel = MethodChannel(
            messenger, "nexus/chat_media", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "assistantVideoSupported") {
                    runOnUiThread {
                        result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1)
                    }
                    return@setMethodCallHandler
                }
                if (call.method !in setOf("waveform", "videoThumbnail", "assistantFrames")) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val preview = runCatching {
                    val file = call.argument<String>("path")?.let { File(it).canonicalFile }
                    val data = File(applicationInfo.dataDir).canonicalFile
                    if (file == null || !file.path.startsWith(data.path + File.separator) ||
                        !file.isFile
                    ) {
                        null
                    } else if (call.method == "assistantFrames") {
                        assistantFrames(file)
                    } else if (call.method == "waveform") {
                        voiceEnvelope(file)
                    } else {
                        videoThumbnail(file)
                    }
                }.getOrNull()
                runOnUiThread { result.success(preview) }
            }
        }
    }

    /** The request the gallery app is answering, if any. */
    private var galleryRequest: Int? = null

    // Every "Gallery" button passes here, whichever screen it is on.
    @Deprecated("Deprecated in Java")
    override fun startActivityForResult(intent: Intent, requestCode: Int, options: Bundle?) {
        val gallery = GalleryFallback.galleryIntent(intent)
        if (gallery != null) {
            try {
                super.startActivityForResult(gallery, requestCode, options)
                galleryRequest = requestCode
                return
            } catch (_: ActivityNotFoundException) {
                // No gallery app: the Files screen, as asked.
            }
        }
        super.startActivityForResult(intent, requestCode, options)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val fromGallery = requestCode == galleryRequest
        if (fromGallery) galleryRequest = null
        super.onActivityResult(
            requestCode,
            resultCode,
            if (fromGallery) data?.let(GalleryFallback::allChosen) else data
        )
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        clipboard?.removePrimaryClipChangedListener(clipboardChanged)
        otpClipboardChannel?.setMethodCallHandler(null)
        otpClipboardChannel = null
        previewChannel?.setMethodCallHandler(null)
        previewChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** Remembered by the system, which draws the launch screen with it. */
    private fun setLaunchTheme(mode: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        getSystemService(UiModeManager::class.java)?.setApplicationNightMode(
            when (mode) {
                "light" -> UiModeManager.MODE_NIGHT_NO
                "dark" -> UiModeManager.MODE_NIGHT_YES
                else -> UiModeManager.MODE_NIGHT_AUTO // the phone's setting
            }
        )
    }

    private fun readOtpClipboard(since: Long): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !hasWindowFocus()) return null
        val manager = clipboard ?: return null
        val description = manager.primaryClipDescription ?: return null
        if (description.timestamp !in since..System.currentTimeMillis() ||
            !description.hasMimeType(ClipDescription.MIMETYPE_TEXT_PLAIN)
        ) return null

        val clip = manager.primaryClip ?: return null
        if (clip.itemCount != 1 || clip.description.timestamp != description.timestamp) return null
        return clip.getItemAt(0).text?.toString()?.trim()?.takeIf(otpPattern::matches)
    }
}

private fun assistantFrames(file: File): List<ByteArray> {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1) return emptyList()
    val retriever = MediaMetadataRetriever()
    try {
        retriever.setDataSource(file.path)
        val duration = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
            ?.toLongOrNull() ?: return emptyList()
        return listOf(100L, 500L, 900L).map { position ->
            val frame = retriever.getScaledFrameAtTime(
                duration * position, MediaMetadataRetriever.OPTION_CLOSEST, 768, 768
            ) ?: return emptyList()
            try {
                ByteArrayOutputStream().use { output ->
                    frame.compress(Bitmap.CompressFormat.JPEG, 85, output)
                    output.toByteArray()
                }
            } finally {
                frame.recycle()
            }
        }
    } finally {
        retriever.release()
    }
}

private fun videoThumbnail(file: File): ByteArray? {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1) return null
    val retriever = MediaMetadataRetriever()
    try {
        retriever.setDataSource(file.path)
        val frame = retriever.getScaledFrameAtTime(
            -1, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 360, 360
        ) ?: return null
        try {
            return ByteArrayOutputStream().use { output ->
                frame.compress(Bitmap.CompressFormat.JPEG, 82, output)
                output.toByteArray()
            }
        } finally {
            frame.recycle()
        }
    } finally {
        retriever.release()
    }
}

/** Peak amplitude in equal time buckets, using the decoded PCM samples. */
private fun voiceEnvelope(file: File): List<Double>? {
    val extractor = MediaExtractor()
    var codec: MediaCodec? = null
    try {
        extractor.setDataSource(file.path)
        val track = (0 until extractor.trackCount).firstOrNull {
            extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
        } ?: return null
        val format = extractor.getTrackFormat(track)
        val mime = format.getString(MediaFormat.KEY_MIME) ?: return null
        val durationUs = format.getLong(MediaFormat.KEY_DURATION)
        if (durationUs <= 0 || durationUs > 600_000_000L) return null
        extractor.selectTrack(track)

        val decoder = MediaCodec.createDecoderByType(mime)
        codec = decoder
        decoder.configure(format, null, null, 0)
        decoder.start()
        val peaks = IntArray(24)
        val info = MediaCodec.BufferInfo()
        var inputEnded = false
        var outputEnded = false
        var decoded = false
        val deadline = SystemClock.elapsedRealtime() + 2500
        while (!outputEnded && SystemClock.elapsedRealtime() < deadline &&
            !Thread.currentThread().isInterrupted
        ) {
            if (!inputEnded) {
                val input = decoder.dequeueInputBuffer(5_000)
                if (input >= 0) {
                    val buffer = decoder.getInputBuffer(input) ?: return null
                    val size = extractor.readSampleData(buffer, 0)
                    if (size < 0) {
                        decoder.queueInputBuffer(input, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputEnded = true
                    } else {
                        decoder.queueInputBuffer(input, 0, size, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                }
            }

            val output = decoder.dequeueOutputBuffer(info, 5_000)
            if (output < 0) continue
            val pcm = decoder.getOutputBuffer(output)
            if (pcm != null && info.size > 0) {
                val outputFormat = decoder.outputFormat
                if (outputFormat.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                    outputFormat.getInteger(MediaFormat.KEY_PCM_ENCODING) != android.media.AudioFormat.ENCODING_PCM_16BIT
                ) return null
                val channels = outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                val sampleRate = outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                if (channels <= 0 || sampleRate <= 0) return null

                pcm.order(ByteOrder.nativeOrder())
                pcm.position(info.offset)
                pcm.limit(info.offset + info.size)
                var sampleIndex = 0L
                while (pcm.remaining() >= 2) {
                    val timeUs = info.presentationTimeUs +
                        (sampleIndex / channels) * 1_000_000 / sampleRate
                    val bucket = (timeUs * peaks.size / durationUs).toInt().coerceIn(peaks.indices)
                    peaks[bucket] = maxOf(peaks[bucket], abs(pcm.short.toInt()))
                    sampleIndex++
                }
                decoded = true
            }
            decoder.releaseOutputBuffer(output, false)
            outputEnded = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
        }
        if (!decoded || !outputEnded) return null
        val max = maxOf(1, peaks.maxOrNull() ?: 1)
        return peaks.map { sqrt(it.toDouble() / max) }
    } finally {
        codec?.release()
        extractor.release()
    }
}
