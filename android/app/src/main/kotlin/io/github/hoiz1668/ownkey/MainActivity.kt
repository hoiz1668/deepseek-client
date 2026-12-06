package io.github.hoiz1668.ownkey

import android.content.ContentValues
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "io.github.hoiz1668.ownkey/storage"
    private val verifyExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> {
                        val filename = call.argument<String>("filename")
                        val content = call.argument<String>("content")
                        if (filename.isNullOrBlank() || content == null) {
                            result.error("bad_args", "filename and content are required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(saveToDownloads(filename, content))
                        } catch (error: Exception) {
                            result.error(
                                "save_failed",
                                error.message ?: "unknown error",
                                null,
                            )
                        }
                    }

                    "verifyApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("bad_args", "path is required", null)
                            return@setMethodCallHandler
                        }
                        verifyExecutor.execute {
                            try {
                                val verified = verifyApk(path)
                                runOnUiThread { result.success(verified) }
                            } catch (error: Exception) {
                                runOnUiThread {
                                    result.error(
                                        "verify_failed",
                                        error.message ?: "unknown error",
                                        null,
                                    )
                                }
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Проверяет, что скачанный APK принадлежит этому приложению, подписан
     * тем же сертификатом и не является downgrade-версией.
     */
    @Suppress("DEPRECATION")
    private fun verifyApk(path: String): Map<String, Any> {
        val pm = packageManager
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }

        val archive = pm.getPackageArchiveInfo(path, flags)
            ?: throw IllegalArgumentException("APK не найден или повреждён")
        if (archive.packageName != packageName) {
            throw SecurityException("APK принадлежит другому приложению")
        }

        val installed = pm.getPackageInfo(packageName, flags)
        val archiveSigners = signerDigests(archive)
        val installedSigners = signerDigests(installed)
        if (archiveSigners.isEmpty() ||
            installedSigners.isEmpty() ||
            archiveSigners != installedSigners
        ) {
            throw SecurityException("Подпись APK не совпадает с установленным приложением")
        }

        val archiveCode = versionCode(archive)
        val installedCode = versionCode(installed)
        if (archiveCode < installedCode) {
            throw SecurityException("Версия APK ниже установленной")
        }

        return mapOf(
            "packageName" to archive.packageName,
            "versionCode" to archiveCode,
            "versionName" to (archive.versionName ?: ""),
        )
    }

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }

    @Suppress("DEPRECATION")
    private fun signerDigests(info: PackageInfo): Set<String> {
        val signatures: Array<Signature> =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val signing = info.signingInfo ?: return emptySet()
                if (signing.hasMultipleSigners()) {
                    signing.apkContentsSigners
                } else {
                    signing.signingCertificateHistory
                }
            } else {
                info.signatures ?: return emptySet()
            }

        return signatures.map { signature ->
            MessageDigest.getInstance("SHA-256")
                .digest(signature.toByteArray())
                .joinToString("") { byte -> "%02x".format(byte.toInt() and 0xff) }
        }.toSet()
    }

    /**
     * Сохраняет текст в общую папку «Загрузки/DeepChat».
     * На Android 10+ используется MediaStore, поэтому разрешения не нужны.
     */
    override fun onDestroy() {
        verifyExecutor.shutdown()
        super.onDestroy()
    }

    private fun saveToDownloads(filename: String, content: String): String {
        // Не доверяем имени из Dart-слоя: защищаемся от path traversal и
        // управляющих символов на уровне нативного кода.
        var safeFilename = filename
            .replace(Regex("[\\\\/:*?\"<>|\\r\\n]"), "_")
            .trim()
        if (safeFilename.isEmpty() || safeFilename == "." || safeFilename == "..") {
            safeFilename = "file.txt"
        }
        if (safeFilename.length > 120) {
            safeFilename = safeFilename.substring(0, 120)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, safeFilename)
                put(MediaStore.MediaColumns.MIME_TYPE, "text/plain")
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    Environment.DIRECTORY_DOWNLOADS + "/Ownkey",
                )
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }

            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore отказал в создании файла")

            resolver.openOutputStream(uri)?.use { stream ->
                stream.write(content.toByteArray(Charsets.UTF_8))
            } ?: throw IllegalStateException("Не удалось открыть поток записи")

            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)

            return "Загрузки/Ownkey/$safeFilename"
        }

        // Android 9 и ниже: пишем в папку приложения на внешнем хранилище.
        val base = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?: filesDir
        val directory = File(base, "Ownkey")
        if (!directory.exists()) directory.mkdirs()
        val file = uniqueFile(directory, safeFilename)
        file.writeText(content, Charsets.UTF_8)
        return file.absolutePath
    }

    /** Не перезаписываем уже сохранённый файл: добавляем «(1)», «(2)» и т.д. */
    private fun uniqueFile(directory: File, filename: String): File {
        val candidate = File(directory, filename)
        if (!candidate.exists()) return candidate

        val dot = filename.lastIndexOf('.')
        val base = if (dot > 0) filename.substring(0, dot) else filename
        val extension = if (dot > 0) filename.substring(dot) else ""

        var index = 1
        while (true) {
            val next = File(directory, "$base ($index)$extension")
            if (!next.exists()) return next
            index++
        }
    }
}
