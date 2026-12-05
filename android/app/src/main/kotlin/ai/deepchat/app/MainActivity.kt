package ai.deepchat.app

import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "ai.deepchat.app/storage"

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

                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Сохраняет текст в общую папку «Загрузки/DeepChat».
     * На Android 10+ используется MediaStore, поэтому разрешения не нужны.
     */
    private fun saveToDownloads(filename: String, content: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, filename)
                put(MediaStore.MediaColumns.MIME_TYPE, "text/plain")
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    Environment.DIRECTORY_DOWNLOADS + "/DeepChat",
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

            return "Загрузки/DeepChat/$filename"
        }

        // Android 9 и ниже: пишем в папку приложения на внешнем хранилище.
        val base = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?: filesDir
        val directory = File(base, "DeepChat")
        if (!directory.exists()) directory.mkdirs()
        val file = File(directory, filename)
        file.writeText(content, Charsets.UTF_8)
        return file.absolutePath
    }
}
