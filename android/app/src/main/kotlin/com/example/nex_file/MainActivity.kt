package com.example.nex_file

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.webkit.MimeTypeMap
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Android intents for Super File Explorer.
 *
 * Sharing goes through FileProvider so no `file://` URI is ever exposed.
 * The channel name must match `NativeFileChannel` on the Dart side.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "com.superfileexplorer/native"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "shareFiles" -> shareFiles(call, result)
                        "openFile" -> openFile(call, result)
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error(
                        "NATIVE_ERROR",
                        error.message ?: "Android intent failed.",
                        null,
                    )
                }
            }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.superfileexplorer/foreground",
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        ContextCompat.startForegroundService(
                            this,
                            foregroundIntent(OperationForegroundService.ACTION_START, call),
                        )
                        result.success(null)
                    }
                    "update" -> {
                        OperationForegroundService.instance?.updateFromDart(
                            call.argument<String>("title") ?: "File operation",
                            call.argument<String>("text") ?: "",
                            call.argument<Int>("progress") ?: -1,
                        )
                        result.success(null)
                    }
                    "stop" -> {
                        val service = OperationForegroundService.instance
                        if (service != null) {
                            service.stopFromDart()
                        } else {
                            // The service may still be starting for a very short job.
                            stopService(
                                Intent(this, OperationForegroundService::class.java),
                            )
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error(
                    "FOREGROUND_ERROR",
                    error.message ?: "Could not start the foreground service.",
                    null,
                )
            }
        }
    }

    private fun foregroundIntent(
        action: String,
        call: MethodCall,
    ): Intent {
        return Intent(this, OperationForegroundService::class.java).apply {
            this.action = action
            putExtra(
                OperationForegroundService.EXTRA_TITLE,
                call.argument<String>("title") ?: "File operation",
            )
            putExtra(
                OperationForegroundService.EXTRA_TEXT,
                call.argument<String>("text") ?: "",
            )
            putExtra(
                OperationForegroundService.EXTRA_PROGRESS,
                call.argument<Int>("progress") ?: -1,
            )
        }
    }

    private fun shareFiles(call: MethodCall, result: MethodChannel.Result) {
        val paths = call.argument<List<String>>("paths").orEmpty().distinct()
        if (paths.isEmpty()) {
            result.error("NO_FILES", "Select at least one file to share.", null)
            return
        }

        val uris = ArrayList<Uri>()
        val mimeTypes = HashSet<String>()
        for (path in paths) {
            val file = File(path)
            if (!file.exists() || !file.isFile) {
                result.error("FILE_NOT_FOUND", "Cannot share missing file: $path", null)
                return
            }
            uris.add(uriFor(file))
            mimeTypes.add(mimeTypeFor(path))
        }

        val type = if (mimeTypes.size == 1) mimeTypes.first() else "*/*"
        val intent = if (uris.size == 1) {
            Intent(Intent.ACTION_SEND).apply {
                putExtra(Intent.EXTRA_STREAM, uris.first())
            }
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            }
        }

        intent.type = type
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        intent.clipData = buildClipData(uris)

        startActivity(Intent.createChooser(intent, "Share via"))
        result.success(null)
    }

    private fun openFile(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        if (path.isNullOrBlank()) {
            result.error("INVALID_PATH", "No file path was supplied.", null)
            return
        }

        val file = File(path)
        if (!file.exists() || !file.isFile) {
            result.error("FILE_NOT_FOUND", "File no longer exists: $path", null)
            return
        }

        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uriFor(file), mimeTypeFor(path))
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }

        try {
            startActivity(Intent.createChooser(intent, "Open with"))
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error("NO_VIEWER", "No installed app can open this file.", null)
        }
    }

    private fun uriFor(file: File): Uri {
        return FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            file,
        )
    }

    private fun buildClipData(uris: List<Uri>): ClipData {
        val clip = ClipData.newRawUri("Selected files", uris.first())
        for (uri in uris.drop(1)) {
            clip.addItem(ClipData.Item(uri))
        }
        return clip
    }

    private fun mimeTypeFor(path: String): String {
        val extension = path.substringAfterLast('.', "").lowercase()
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "*/*"
    }
}
