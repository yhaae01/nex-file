package com.example.nex_file

import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.os.storage.StorageManager
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.zip.ZipFile

/**
 * Android intents for Nex File.
 *
 * Sharing & viewing goes through FileProvider so no `file://` URI is ever exposed.
 * The channel name must match `NativeFileChannel` on the Dart side.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "com.superfileexplorer/native"

    companion object {
        const val ACTION_INSTALL_COMPLETE = "com.example.nex_file.INSTALL_COMPLETE"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "shareFiles" -> shareFiles(call, result)
                        "openFile" -> openFile(call, result)
                        "installPackage" -> installPackage(call, result)
                        "canRequestPackageInstalls" -> {
                            val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                packageManager.canRequestPackageInstalls()
                            } else {
                                true
                            }
                            result.success(canInstall)
                        }
                        "openInstallSettings" -> {
                            openInstallPermissionSettings()
                            result.success(null)
                        }
                        "getStorageVolumes" -> getStorageVolumes(result)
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

        val ext = path.substringAfterLast('.', "").lowercase()
        // If it's an application package (APK, XAPK, APKM), route to specialized package installation
        if (ext == "apk" || ext == "xapk" || ext == "apkm") {
            installPackage(call, result)
            return
        }

        val uri = uriFor(file)
        val mime = mimeTypeFor(path)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            clipData = ClipData.newRawUri("Selected file", uri)
        }

        try {
            val chooser = Intent.createChooser(intent, "Open with").apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(chooser)
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error("NO_VIEWER", "No installed app can open this file.", null)
        }
    }

    private fun openInstallPermissionSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        }
    }

    private fun installPackage(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        if (path.isNullOrBlank()) {
            result.error("INVALID_PATH", "Path file APK tidak boleh kosong.", null)
            return
        }

        val file = File(path)
        if (!file.exists() || !file.isFile) {
            result.error("FILE_NOT_FOUND", "File instalasi tidak ditemukan: $path", null)
            return
        }

        // Check unknown app sources permission on Android 8.0+
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (!packageManager.canRequestPackageInstalls()) {
                openInstallPermissionSettings()
                result.error(
                    "INSTALL_PERMISSION_REQUIRED",
                    "Izin instalasi aplikasi tidak dikenal belum diaktifkan. Silakan aktifkan di menu Pengaturan yang terbuka.",
                    null,
                )
                return
            }
        }

        val ext = path.substringAfterLast('.', "").lowercase()
        if (ext == "apk") {
            installSingleApk(file, result)
        } else if (ext == "xapk" || ext == "apkm") {
            installSplitArchive(file, result)
        } else {
            result.error("UNSUPPORTED_PACKAGE", "Format paket tidak didukung: .$ext", null)
        }
    }

    private fun installSingleApk(file: File, result: MethodChannel.Result) {
        val uri = uriFor(file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            clipData = ClipData.newRawUri("APK", uri)
        }

        try {
            startActivity(intent)
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error(
                "NO_INSTALLER",
                "Package Installer tidak ditemukan pada perangkat ini.",
                null,
            )
        } catch (error: Exception) {
            result.error(
                "INSTALL_ERROR",
                "Gagal membuka Package Installer: ${error.message}",
                null,
            )
        }
    }

    private fun installSplitArchive(file: File, result: MethodChannel.Result) {
        Thread {
            try {
                val packageInstaller = packageManager.packageInstaller
                val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
                val sessionId = packageInstaller.createSession(params)
                val session = packageInstaller.openSession(sessionId)

                var apkCount = 0
                val zipFile = ZipFile(file)
                val entries = zipFile.entries()

                while (entries.hasMoreElements()) {
                    val entry = entries.nextElement()
                    val entryName = entry.name
                    if (!entry.isDirectory && entryName.endsWith(".apk", ignoreCase = true)) {
                        val cleanName = File(entryName).name
                        val inputStream = zipFile.getInputStream(entry)
                        val outputStream = session.openWrite(cleanName, 0, entry.size)
                        inputStream.copyTo(outputStream)
                        session.fsync(outputStream)
                        inputStream.close()
                        outputStream.close()
                        apkCount++
                    } else if (!entry.isDirectory && entryName.contains("Android/obb/", ignoreCase = true)) {
                        // Extract OBB if bundled in XAPK
                        try {
                            val obbSubPath = entryName.substring(entryName.indexOf("Android/obb/"))
                            val obbTarget = File(Environment.getExternalStorageDirectory(), obbSubPath)
                            obbTarget.parentFile?.mkdirs()
                            zipFile.getInputStream(entry).use { inStream ->
                                FileOutputStream(obbTarget).use { outStream ->
                                    inStream.copyTo(outStream)
                                }
                            }
                        } catch (_: Exception) {
                            // Ignored if storage access restrictions prevent direct OBB write
                        }
                    }
                }
                zipFile.close()

                if (apkCount == 0) {
                    session.abandon()
                    runOnUiThread {
                        result.error(
                            "INVALID_PACKAGE",
                            "Tidak ada file .apk yang valid di dalam file arsip.",
                            null,
                        )
                    }
                    return@Thread
                }

                val callbackIntent = Intent(this@MainActivity, MainActivity::class.java).apply {
                    action = ACTION_INSTALL_COMPLETE
                }
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val pendingIntent = PendingIntent.getActivity(
                    this@MainActivity,
                    sessionId,
                    callbackIntent,
                    flags,
                )
                session.commit(pendingIntent.intentSender)
                session.close()

                runOnUiThread {
                    result.success(null)
                }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error(
                        "INSTALL_ERROR",
                        "Gagal menginstal paket XAPK/APKM: ${e.message}",
                        null,
                    )
                }
            }
        }.start()
    }

    private fun getStorageVolumes(result: MethodChannel.Result) {
        val volumes = mutableListOf<Map<String, Any>>()
        val seenPaths = mutableSetOf<String>()

        // 1. Primary Internal Storage
        val primaryDir = Environment.getExternalStorageDirectory()
        val primaryPath = primaryDir?.absolutePath ?: "/storage/emulated/0"
        if (File(primaryPath).exists()) {
            try {
                val stat = StatFs(primaryPath)
                val blockSize = stat.blockSizeLong
                val totalBytes = stat.blockCountLong * blockSize
                val availableBytes = stat.availableBlocksLong * blockSize
                val canonical = try { File(primaryPath).canonicalPath } catch (_: Exception) { primaryPath }
                seenPaths.add(canonical)
                volumes.add(
                    mapOf(
                        "id" to "internal",
                        "name" to "Internal Storage",
                        "path" to primaryPath,
                        "isRemovable" to false,
                        "totalBytes" to totalBytes,
                        "availableBytes" to availableBytes,
                        "usedBytes" to (totalBytes - availableBytes).coerceAtLeast(0L),
                    )
                )
            } catch (_: Exception) {
                // Ignore stat errors
            }
        }

        // 2. StorageManager volumes (Android 7.0+)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val sm = getSystemService(StorageManager::class.java)
            if (sm != null) {
                for (volume in sm.storageVolumes) {
                    if (volume.isPrimary) continue
                    val state = volume.state
                    if (state != Environment.MEDIA_MOUNTED && state != Environment.MEDIA_MOUNTED_READ_ONLY) continue

                    val path = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        volume.directory?.absolutePath
                    } else {
                        try {
                            val getPathMethod = volume.javaClass.getMethod("getPath")
                            getPathMethod.invoke(volume) as? String
                        } catch (_: Exception) {
                            null
                        }
                    }

                    if (path != null && File(path).exists()) {
                        val canonical = try { File(path).canonicalPath } catch (_: Exception) { path }
                        if (!seenPaths.contains(canonical)) {
                            try {
                                val stat = StatFs(path)
                                val blockSize = stat.blockSizeLong
                                val totalBytes = stat.blockCountLong * blockSize
                                val availableBytes = stat.availableBlocksLong * blockSize
                                val desc = volume.getDescription(this) ?: "External SD Card"
                                seenPaths.add(canonical)
                                volumes.add(
                                    mapOf(
                                        "id" to "sdcard_${File(path).name}",
                                        "name" to desc,
                                        "path" to path,
                                        "isRemovable" to true,
                                        "totalBytes" to totalBytes,
                                        "availableBytes" to availableBytes,
                                        "usedBytes" to (totalBytes - availableBytes).coerceAtLeast(0L),
                                    )
                                )
                            } catch (_: Exception) {
                                // Ignore stat errors
                            }
                        }
                    }
                }
            }
        }

        // 3. getExternalFilesDirs fallback
        val externalDirs = ContextCompat.getExternalFilesDirs(this, null)
        for (dir in externalDirs) {
            if (dir == null) continue
            val absPath = dir.absolutePath
            val androidIndex = absPath.indexOf("/Android")
            if (androidIndex != -1) {
                val rootPath = absPath.substring(0, androidIndex)
                val canonical = try { File(rootPath).canonicalPath } catch (_: Exception) { rootPath }
                if (!seenPaths.contains(canonical) && File(rootPath).exists()) {
                    try {
                        val stat = StatFs(rootPath)
                        val blockSize = stat.blockSizeLong
                        val totalBytes = stat.blockCountLong * blockSize
                        val availableBytes = stat.availableBlocksLong * blockSize
                        val name = "SD Card (${File(rootPath).name})"
                        seenPaths.add(canonical)
                        volumes.add(
                            mapOf(
                                "id" to "sdcard_${File(rootPath).name}",
                                "name" to name,
                                "path" to rootPath,
                                "isRemovable" to true,
                                "totalBytes" to totalBytes,
                                "availableBytes" to availableBytes,
                                "usedBytes" to (totalBytes - availableBytes).coerceAtLeast(0L),
                            )
                        )
                    } catch (_: Exception) {
                        // Ignore stat errors
                    }
                }
            }
        }

        result.success(volumes)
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
        return when (extension) {
            "apk" -> "application/vnd.android.package-archive"
            "xapk", "apkm" -> "application/octet-stream"
            else -> MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "*/*"
        }
    }
}
