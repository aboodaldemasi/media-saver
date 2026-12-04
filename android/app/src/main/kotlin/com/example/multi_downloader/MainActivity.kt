package com.example.multi_downloader

import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "app.ezoo/downloads"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> {
                        val srcPath = call.argument<String>("srcPath")
                        val fileName = call.argument<String>("fileName") ?: "media"
                        val mimeType = call.argument<String>("mimeType")
                            ?: "application/octet-stream"
                        if (srcPath == null) {
                            result.error("bad_args", "srcPath is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(
                                saveToDownloads(File(srcPath), fileName, mimeType)
                            )
                        } catch (e: Exception) {
                            result.error("save_failed", e.message ?: "unknown", null)
                        }
                    }

                    "openFile" -> {
                        val uri = call.argument<String>("uri")
                        val displayPath = call.argument<String>("displayPath")
                        val fileName = call.argument<String>("fileName")
                        val mimeType = call.argument<String>("mimeType")
                            ?: "application/octet-stream"
                        try {
                            openSavedFile(uri, displayPath, fileName, mimeType)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("open_failed", e.message ?: "unknown", null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Copies [source] into the public Downloads folder.
     *
     * Android 10+ writes through MediaStore, so no storage permission is
     * required. Older versions use the legacy public directory.
     *
     * Returns a map with a user-visible [displayPath] and, on Android 10+, a
     * content [uri] that can be handed to another app via ACTION_VIEW.
     */
    private fun saveToDownloads(
        source: File,
        fileName: String,
        mimeType: String
    ): Map<String, String> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    Environment.DIRECTORY_DOWNLOADS + File.separator + "MediaSaver"
                )
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }

            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw Exception("MediaStore insert failed")

            try {
                resolver.openOutputStream(uri)?.use { output ->
                    source.inputStream().use { input -> input.copyTo(output) }
                } ?: throw Exception("Cannot open MediaStore output stream")

                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, values, null, null)

                // MediaStore may adjust the name to avoid collisions, so read
                // back the real one for the label shown in the app.
                val displayName = queryDisplayName(uri) ?: fileName
                return mapOf(
                    "displayPath" to "Download/MediaSaver/$displayName",
                    "uri" to uri.toString()
                )
            } catch (e: Exception) {
                try {
                    resolver.delete(uri, null, null)
                } catch (_: Exception) {
                }
                throw e
            }
        }

        @Suppress("DEPRECATION")
        val directory = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            "MediaSaver"
        )
        if (!directory.exists() && !directory.mkdirs()) {
            throw Exception("Cannot create Downloads/MediaSaver folder")
        }

        var target = File(directory, fileName)
        val dot = fileName.lastIndexOf('.')
        val base = if (dot > 0) fileName.substring(0, dot) else fileName
        val extension = if (dot > 0) fileName.substring(dot) else ""
        var index = 1
        while (target.exists()) {
            target = File(directory, "$base ($index)$extension")
            index++
        }

        source.inputStream().use { input ->
            target.outputStream().use { output -> input.copyTo(output) }
        }
        return mapOf("displayPath" to target.absolutePath)
    }

    private fun queryDisplayName(uri: Uri): String? {
        contentResolver.query(
            uri,
            arrayOf(MediaStore.MediaColumns.DISPLAY_NAME),
            null,
            null,
            null
        )?.use { cursor ->
            if (cursor.moveToFirst()) return cursor.getString(0)
        }
        return null
    }

    /**
     * Opens a MediaStore entry with the system viewer. Handles both a direct
     * content URI and old tasks that only stored a "Download/MediaSaver/..."
     * label by looking the row up by name.
     */
    private fun openSavedFile(
        uriString: String?,
        displayPath: String?,
        fileName: String?,
        mimeType: String
    ) {
        val uri: Uri = when {
            !uriString.isNullOrBlank() -> Uri.parse(uriString)

            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                !displayPath.isNullOrBlank() &&
                !fileName.isNullOrBlank() ->
                findDownloadUri(displayPath, fileName)
                    ?: throw Exception("File not found in Downloads")

            else -> throw Exception("Invalid file location")
        }

        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mimeType)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        if (intent.resolveActivity(packageManager) == null) {
            throw Exception("No app found to open this file")
        }
        startActivity(intent)
    }

    private fun findDownloadUri(displayPath: String, fileName: String): Uri? {
        val relative = displayPath.substringBeforeLast('/', "")
            .let { if (it.isEmpty() || it.endsWith("/")) it else "$it/" }
        val projection = arrayOf(MediaStore.MediaColumns._ID)
        val selection =
            "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND " +
                "${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?"
        val args = arrayOf(fileName, "$relative%")

        contentResolver.query(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            projection,
            selection,
            args,
            "${MediaStore.MediaColumns._ID} DESC"
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val id = cursor.getLong(0)
                return ContentUris.withAppendedId(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    id
                )
            }
        }
        return null
    }
}
