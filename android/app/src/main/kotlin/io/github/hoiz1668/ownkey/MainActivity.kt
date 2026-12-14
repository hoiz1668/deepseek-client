package io.github.hoiz1668.ownkey

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "io.github.hoiz1668.ownkey/storage"
    private val backgroundChannelName = "io.github.hoiz1668.ownkey/background"
    private val notificationPermissionRequestCode = 4312
    private val verifyExecutor = Executors.newSingleThreadExecutor()
    private var backgroundChannel: MethodChannel? = null
    private var pendingOpenConversationId: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // На Android 12+ система по умолчанию анимирует поворот скриншотом
        // окна (seamless/rotate): контент растягивается и дёргается, пока
        // Flutter не пришлёт кадр в новой ориентации. Crossfade мягче
        // переключает старый и новый кадры без растяжения текста.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            window.attributes = window.attributes.apply {
                rotationAnimation =
                    WindowManager.LayoutParams.ROTATION_ANIMATION_CROSSFADE
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        configureBackgroundChannel(flutterEngine)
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
    private fun configureBackgroundChannel(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            backgroundChannelName,
        )
        backgroundChannel = channel
        takeOpenConversationFromIntent(intent)?.let { pendingOpenConversationId = it }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startForeground" -> {
                    val title = call.argument<String>("title") ?: "Ownkey Chat"
                    val text = call.argument<String>("text") ?: ""
                    val conversationId = call.argument<String>("conversationId")
                    val kind = call.argument<String>("kind")
                    try {
                        BackgroundRunService.start(
                            this,
                            title,
                            text,
                            conversationId,
                            kind,
                        )
                        result.success(true)
                    } catch (error: Exception) {
                        result.error(
                            "foreground_start_failed",
                            error.message ?: "unknown error",
                            null,
                        )
                    }
                }

                "stopForeground" -> {
                    try {
                        BackgroundRunService.stop(this)
                        result.success(true)
                    } catch (error: Exception) {
                        result.error(
                            "foreground_stop_failed",
                            error.message ?: "unknown error",
                            null,
                        )
                    }
                }

                "showResult" -> {
                    val title = call.argument<String>("title") ?: "Ownkey Chat"
                    val body = call.argument<String>("body") ?: ""
                    val conversationId = call.argument<String>("conversationId")
                    val resultId = call.argument<Int>("resultId")
                        ?: BackgroundRunService.resultIdFor(conversationId)
                    try {
                        if (call.argument<Boolean>("notify") != false) {
                            BackgroundRunService.showResult(
                                this,
                                resultId,
                                conversationId,
                                title,
                                body,
                            )
                        }
                        result.success(true)
                    } catch (error: Exception) {
                        result.error(
                            "notification_failed",
                            error.message ?: "unknown error",
                            null,
                        )
                    }
                }

                "cancelResult" -> {
                    val resultId = call.argument<Int>("resultId")
                    if (resultId != null) {
                        BackgroundRunService.cancelResult(this, resultId)
                    }
                    result.success(true)
                }

                "hasNotificationPermission" -> {
                    result.success(hasNotificationPermission())
                }

                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                        !hasNotificationPermission()
                    ) {
                        requestPermissions(
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            notificationPermissionRequestCode,
                        )
                    }
                    result.success(true)
                }

                "getPendingConversationId" -> {
                    val id = pendingOpenConversationId
                    pendingOpenConversationId = null
                    result.success(id)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun hasNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun takeOpenConversationFromIntent(intent: Intent?): String? {
        if (intent == null) return null
        val id = intent.getStringExtra(BackgroundRunService.EXTRA_OPEN_CONVERSATION)
        if (id != null) {
            intent.removeExtra(BackgroundRunService.EXTRA_OPEN_CONVERSATION)
        }
        return id?.takeIf { it.isNotBlank() }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val id = takeOpenConversationFromIntent(intent)
        if (id != null) {
            val channel = backgroundChannel
            if (channel != null) {
                channel.invokeMethod(
                    "onNotificationTap",
                    mapOf("conversationId" to id),
                )
            } else {
                pendingOpenConversationId = id
            }
        }
    }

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
        if (archiveCode <= installedCode) {
            throw SecurityException("Версия APK должна быть новее установленной")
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

    override fun onDestroy() {
        verifyExecutor.shutdown()
        super.onDestroy()
    }

    /**
     * Сохраняет текст в общую папку «Загрузки/Ownkey».
     * На Android 10+ используется MediaStore, поэтому разрешения не нужны.
     */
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
