package com.docusmart.ocr

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.googlecode.tesseract.android.TessBaseAPI
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * On-device OCR. English uses ML Kit's bundled Latin model; Tamil and mixed
 * text use Tesseract. All work runs on one background thread, so one
 * Tesseract instance is never used by two pages at once.
 *
 * Errors carry only a short code: never image content or file paths.
 */
class DocusmartOcrPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private companion object {
        const val TAG = "DocusmartOcr"
    }

    private var latin: TextRecognizer? = null
    private var tess: TessBaseAPI? = null
    private var tessKey: String? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "docusmart/ocr")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        executor.execute {
            latin?.close()
            latin = null
            tess?.recycle()
            tess = null
            tessKey = null
        }
        executor.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "recognize") {
            result.notImplemented()
            return
        }
        val path = call.argument<String>("path")
        val engine = call.argument<String>("engine")
        val language = call.argument<String>("language")
        val tessdataDir = call.argument<String>("tessdataDir")
        if (path == null || engine == null) {
            result.error("OCR", "Missing arguments", null)
            return
        }
        executor.execute {
            val outcome: Pair<String?, String?> = try {
                when (engine) {
                    "latin" -> Pair(recognizeLatin(path), null)
                    "tesseract" -> recognizeTesseract(path, language, tessdataDir)
                    else -> Pair(null, "OCR")
                }
            } catch (e: OutOfMemoryError) {
                Log.w(TAG, "recognize failed: OutOfMemoryError")
                Pair(null, "IMAGE")
            } catch (e: Exception) {
                // Only the error type and its cause's type: never the
                // message, which may hold a file path.
                Log.w(TAG, "recognize failed ($engine): ${e.javaClass.name}" +
                    (e.cause?.let { " caused by ${it.javaClass.name}" } ?: ""))
                Log.w(TAG, "TEMP-TRACE", e)
                Pair(null, if (e is java.io.IOException) "IMAGE" else "OCR")
            }
            main.post {
                val (text, error) = outcome
                if (error != null) result.error(error, error, null) else result.success(text ?: "")
            }
        }
    }

    private fun recognizeLatin(path: String): String {
        val recognizer = latin ?: TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            .also { latin = it }
        val image = InputImage.fromFilePath(context, Uri.fromFile(File(path)))
        return Tasks.await(recognizer.process(image)).text
    }

    private fun recognizeTesseract(
        path: String,
        language: String?,
        tessdataDir: String?,
    ): Pair<String?, String?> {
        if (language.isNullOrBlank() || tessdataDir.isNullOrBlank()) return Pair(null, "DATA")
        // Every requested language must have its data file, or init fails.
        val missing = language.split('+').any {
            val file = File(File(tessdataDir, "tessdata"), "$it.traineddata")
            !file.isFile || file.length() == 0L
        }
        if (missing) return Pair(null, "DATA")

        val key = "$tessdataDir|$language"
        var api = tess
        if (api == null || tessKey != key) {
            api?.recycle()
            api = TessBaseAPI()
            if (!api.init(tessdataDir, language, TessBaseAPI.OEM_LSTM_ONLY)) {
                api.recycle()
                tess = null
                tessKey = null
                return Pair(null, "DATA")
            }
            api.setPageSegMode(TessBaseAPI.PageSegMode.PSM_AUTO)
            api.setVariable("preserve_interword_spaces", "1")
            tess = api
            tessKey = key
        }
        val bitmap = BitmapFactory.decodeFile(path) ?: return Pair(null, "IMAGE")
        return try {
            api.setImage(bitmap)
            Pair(api.getUTF8Text() ?: "", null)
        } finally {
            api.clear()
            bitmap.recycle()
        }
    }
}
