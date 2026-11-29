package com.felipe.apuntes

import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException

// Run on a serial background task queue since clipboard URIs can require I/O.
class ImageClipboardBridge(private val context: Context) : MethodChannel.MethodCallHandler {
    private val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    private val resolver = context.contentResolver
    private val directory = File(context.cacheDir, "nala-clipboard")
    private val authority = "${context.packageName}.nala.share"

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "readImage" -> {
                    val captureTime = call.argument<Number>("internalCopyTime")?.toLong()
                    result.success(readImage(captureTime))
                }
                "writeImage" -> {
                    val png = call.argument<ByteArray>("bytes")
                    if (png == null || png.isEmpty()) {
                        result.error("INVALID_IMAGE", "La imagen está vacía.", null)
                        return
                    }
                    val captureTime = call.argument<Number>("internalCopyTime")?.toLong()
                    if (captureTime == null) {
                        result.error("INVALID_CAPTURE", "No se pudo identificar la copia de la imagen.", null)
                        return
                    }
                    writeImage(png, captureTime)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (_: ImageTooLarge) {
            result.error("IMAGE_TOO_LARGE", "La imagen es demasiado grande (máximo 25 MB).", null)
        } catch (_: Exception) {
            result.error("CLIPBOARD_FAILED", "No se pudo acceder a la imagen del portapapeles.", null)
        }
    }

    private fun readImage(internalCopyTime: Long?): ByteArray? {
        val clip = clipboard.primaryClip ?: return null
        if (internalCopyTime != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val timestamp = clip.description.timestamp
            if (timestamp > 0 && timestamp < internalCopyTime) return null
        }
        val imageClip = clip.description.hasMimeType("image/*")
        for (index in 0 until clip.itemCount) {
            val uri = clip.getItemAt(index).uri ?: continue
            if (uri.scheme != ContentResolver.SCHEME_CONTENT) continue
            if (internalCopyTime != null) {
                val captureTime = ownCaptureTime(uri)
                if (captureTime != null && captureTime <= internalCopyTime) continue
            }
            val type = resolver.getType(uri)
            if (type?.startsWith("image/", ignoreCase = true) != true && !imageClip) continue
            val stream = resolver.openInputStream(uri) ?: throw IOException()
            return stream.use { input ->
                val output = ByteArrayOutputStream()
                val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    if (count > maxImageBytes - output.size()) throw ImageTooLarge()
                    output.write(buffer, 0, count)
                }
                output.toByteArray()
            }
        }
        return null
    }

    private fun ownCaptureTime(uri: Uri): Long? {
        val path = uri.pathSegments
        if (uri.authority != authority || path.size != 2 || path[0] != "clipboard_image") {
            return null
        }
        return stampedImage.matchEntire(path[1])?.groupValues?.get(1)?.toLongOrNull()
    }

    private fun writeImage(png: ByteArray, captureTime: Long) {
        if (png.size > maxImageBytes) throw ImageTooLarge()
        if (!directory.isDirectory && !directory.mkdirs()) throw IOException()
        val file = File.createTempFile("imagen-$captureTime-", ".png", directory)
        try {
            file.writeBytes(png)
            val uri = FileProvider.getUriForFile(context, authority, file)
            clipboard.setPrimaryClip(ClipData.newUri(resolver, "Imagen de Nala", uri))
        } catch (error: Exception) {
            file.delete()
            throw error
        }
        // Keep recent copies long enough for apps already opening their URIs.
        directory.listFiles()
            ?.filter { it != file && it.extension == "png" }
            ?.sortedByDescending { it.lastModified() }
            ?.drop(2)
            ?.forEach { it.delete() }
    }

    private class ImageTooLarge : IOException()

    private companion object {
        const val maxImageBytes = 25 * 1024 * 1024
        val stampedImage = Regex("imagen-(-?\\d+)-.+\\.png")
    }
}
