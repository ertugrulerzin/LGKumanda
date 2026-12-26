package com.ertugrul.lg_kumanda

import android.app.Activity
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Size
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.util.concurrent.Executors
import kotlin.math.max

/// The phone's photos and videos and picked documents, read where they are for the cast
/// screen: nothing is copied. Channel "lgkumanda/media".
class MediaLibrary(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "lgkumanda/media")
    private val io = Executors.newFixedThreadPool(3)
    private val main = Handler(Looper.getMainLooper())
    private val open = mutableMapOf<String, Pair<ParcelFileDescriptor, FileChannel>>()
    private var permissionResult: MethodChannel.Result? = null
    private var pickResult: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result -> handle(call, result) }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        synchronized(open) { open.values.forEach { runCatching { it.second.close(); it.first.close() } }; open.clear() }
        io.shutdown()
    }

    private fun permissions(): Array<String> = when {
        Build.VERSION.SDK_INT >= 34 -> arrayOf("android.permission.READ_MEDIA_IMAGES", "android.permission.READ_MEDIA_VIDEO",
            "android.permission.READ_MEDIA_VISUAL_USER_SELECTED")
        Build.VERSION.SDK_INT >= 33 -> arrayOf("android.permission.READ_MEDIA_IMAGES", "android.permission.READ_MEDIA_VIDEO")
        else -> arrayOf("android.permission.READ_EXTERNAL_STORAGE")
    }

    /// "full", "partial" (Android 14 selected photos) or "denied".
    private fun access(): String {
        fun granted(name: String) = activity.checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED
        return when {
            Build.VERSION.SDK_INT >= 33 && granted("android.permission.READ_MEDIA_IMAGES") -> "full"
            Build.VERSION.SDK_INT >= 34 && granted("android.permission.READ_MEDIA_VISUAL_USER_SELECTED") -> "partial"
            Build.VERSION.SDK_INT < 33 && granted("android.permission.READ_EXTERNAL_STORAGE") -> "full"
            else -> "denied"
        }
    }

    fun onPermissions(requestCode: Int): Boolean {
        if (requestCode != REQUEST_MEDIA) return false
        permissionResult?.success(access())
        permissionResult = null
        return true
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK) return false
        val result = pickResult ?: return true
        pickResult = null
        if (resultCode != Activity.RESULT_OK || data == null) { result.success(emptyList<Any>()); return true }
        val uris = mutableListOf<Uri>()
        data.clipData?.let { clip -> for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri) }
        if (uris.isEmpty()) data.data?.let { uris.add(it) }
        background(result) {
            uris.mapNotNull { uri ->
                runCatching { activity.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
                document(uri)
            }
        }
        return true
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "access" -> result.success(access())
            "request" -> {
                if (access() == "full") { result.success("full"); return }
                if (permissionResult != null) { result.error("pending", "İzin isteği zaten açık.", null); return }
                permissionResult = result
                activity.requestPermissions(permissions(), REQUEST_MEDIA)
            }
            "list" -> background(result) { list() }
            "thumb" -> {
                val uri = Uri.parse(call.argument<String>("uri"))
                val side = call.argument<Int>("size") ?: 240
                background(result) { thumbnail(uri, side) }
            }
            "pick" -> {
                if (pickResult != null) { result.error("pending", "Dosya seçici zaten açık.", null); return }
                pickResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*"))
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                }
                activity.startActivityForResult(intent, REQUEST_PICK)
            }
            "size" -> { val uri = call.argument<String>("uri")!!; background(result) { channelFor(uri).size() } }
            "read" -> {
                val uri = call.argument<String>("uri")!!
                val offset = (call.argument<Number>("offset") ?: 0).toLong()
                val length = (call.argument<Number>("length") ?: 0).toInt().coerceIn(0, 1024 * 1024)
                background(result) {
                    val buffer = ByteBuffer.allocate(length)
                    val file = channelFor(uri)
                    var position = offset
                    while (buffer.hasRemaining()) {
                        val n = file.read(buffer, position)
                        if (n <= 0) break
                        position += n
                    }
                    buffer.array().copyOf(buffer.position())
                }
            }
            "release" -> {
                val uri = call.argument<String>("uri")!!
                synchronized(open) { open.remove(uri)?.let { runCatching { it.second.close(); it.first.close() } } }
                result.success(null)
            }
            "prepareImage" -> { val uri = Uri.parse(call.argument<String>("uri")); background(result) { prepareImage(uri) } }
            else -> result.notImplemented()
        }
    }

    private fun <T> background(result: MethodChannel.Result, work: () -> T) {
        io.execute {
            val outcome = runCatching(work)
            main.post {
                outcome.fold({ result.success(it) }, { result.error("media", it.message ?: it.javaClass.simpleName, null) })
            }
        }
    }

    private fun channelFor(uri: String): FileChannel = synchronized(open) {
        open[uri]?.second ?: run {
            val descriptor = activity.contentResolver.openFileDescriptor(Uri.parse(uri), "r")
                ?: throw IllegalStateException("Dosya açılamadı.")
            val file = FileInputStream(descriptor.fileDescriptor).channel
            open[uri] = descriptor to file
            file
        }
    }

    private fun list(): List<Map<String, Any?>> {
        val collection = MediaStore.Files.getContentUri("external")
        val projection = arrayOf(MediaStore.Files.FileColumns._ID, MediaStore.Files.FileColumns.MEDIA_TYPE,
            MediaStore.Files.FileColumns.MIME_TYPE, MediaStore.Video.VideoColumns.DURATION,
            MediaStore.Files.FileColumns.DISPLAY_NAME)
        val selection = "${MediaStore.Files.FileColumns.MEDIA_TYPE} IN (${MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE}, ${MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO})"
        val items = mutableListOf<Map<String, Any?>>()
        activity.contentResolver.query(collection, projection, selection, null,
            "${MediaStore.Files.FileColumns.DATE_ADDED} DESC")?.use { cursor ->
            val id = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns._ID)
            val type = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns.MEDIA_TYPE)
            val mime = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns.MIME_TYPE)
            val duration = cursor.getColumnIndex(MediaStore.Video.VideoColumns.DURATION)
            val name = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns.DISPLAY_NAME)
            while (cursor.moveToNext()) {
                val video = cursor.getInt(type) == MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO
                val base = if (video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                items.add(mapOf(
                    "uri" to ContentUris.withAppendedId(base, cursor.getLong(id)).toString(),
                    "video" to video,
                    "mime" to (cursor.getString(mime) ?: if (video) "video/mp4" else "image/jpeg"),
                    "duration" to if (video && duration >= 0) cursor.getLong(duration) else 0L,
                    "name" to (cursor.getString(name) ?: ""),
                ))
            }
        }
        return items
    }

    private fun document(uri: Uri): Map<String, Any?>? {
        val resolver = activity.contentResolver
        var name = uri.lastPathSegment ?: "Dosya"
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0)?.let { name = it }
        }
        val mime = resolver.getType(uri) ?: return null
        if (!mime.startsWith("image/") && !mime.startsWith("video/")) return null
        return mapOf("uri" to uri.toString(), "video" to mime.startsWith("video/"), "mime" to mime, "duration" to 0L, "name" to name)
    }

    private fun thumbnail(uri: Uri, side: Int): ByteArray? {
        val bitmap: Bitmap? = if (Build.VERSION.SDK_INT >= 29) {
            runCatching { activity.contentResolver.loadThumbnail(uri, Size(side, side), null) }.getOrNull()
        } else {
            val id = runCatching { ContentUris.parseId(uri) }.getOrNull()
            when {
                id == null -> decodeSampled(uri, side)
                uri.toString().contains("/video/") -> @Suppress("DEPRECATION")
                    MediaStore.Video.Thumbnails.getThumbnail(activity.contentResolver, id, MediaStore.Video.Thumbnails.MINI_KIND, null)
                else -> @Suppress("DEPRECATION")
                    MediaStore.Images.Thumbnails.getThumbnail(activity.contentResolver, id, MediaStore.Images.Thumbnails.MINI_KIND, null)
            }
        }
        bitmap ?: return null
        return ByteArrayOutputStream().use { out -> bitmap.compress(Bitmap.CompressFormat.JPEG, 80, out); out.toByteArray() }
    }

    private fun decodeSampled(uri: Uri, side: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        activity.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= side) sample *= 2
        return activity.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        }
    }

    /// Null when the TV can open the image as it is (JPEG or PNG, upright, at most 4K);
    /// otherwise an upright JPEG no larger than 4K (HEIC, huge or rotated pictures).
    private fun prepareImage(uri: Uri): ByteArray? {
        val resolver = activity.contentResolver
        val mime = resolver.getType(uri) ?: ""
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        val orientation = runCatching {
            resolver.openInputStream(uri)?.use { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) }
        }.getOrNull() ?: ExifInterface.ORIENTATION_NORMAL
        val longest = max(bounds.outWidth, bounds.outHeight)
        val upright = orientation == ExifInterface.ORIENTATION_NORMAL || orientation == ExifInterface.ORIENTATION_UNDEFINED
        if ((mime == "image/jpeg" || mime == "image/png") && longest in 1..LONGEST && upright) return null

        val bitmap: Bitmap = if (Build.VERSION.SDK_INT >= 28) {
            // ImageDecoder reads HEIC and applies the EXIF orientation itself.
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri)) { decoder, info, _ ->
                val size = info.size
                val scale = minOf(1.0, LONGEST.toDouble() / max(size.width, size.height))
                decoder.setTargetSize(max(1, (size.width * scale).toInt()), max(1, (size.height * scale).toInt()))
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
        } else {
            val decoded = decodeSampled(uri, LONGEST) ?: throw IllegalStateException("Resim açılamadı.")
            val degrees = when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
            if (degrees == 0f) decoded
            else Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, Matrix().apply { postRotate(degrees) }, true)
        }
        return ByteArrayOutputStream().use { out -> bitmap.compress(Bitmap.CompressFormat.JPEG, 88, out); out.toByteArray() }
    }

    companion object {
        const val REQUEST_MEDIA = 7431
        const val REQUEST_PICK = 7432
        const val LONGEST = 3840
    }
}
