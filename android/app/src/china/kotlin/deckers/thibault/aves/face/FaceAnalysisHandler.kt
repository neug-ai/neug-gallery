package deckers.thibault.aves.face

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.Handler
import android.os.Looper
import com.bumptech.glide.Glide
import com.bumptech.glide.request.RequestOptions
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.opencv.android.OpenCVLoader
import org.opencv.android.Utils
import org.opencv.core.Mat
import org.opencv.core.Size
import org.opencv.imgproc.Imgproc
import org.opencv.objdetect.FaceDetectorYN
import org.opencv.objdetect.FaceRecognizerSF
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.roundToInt

/** Processes one MediaStore image at a time off the Flutter UI thread. */
class FaceAnalysisHandler(private val context: Context) : MethodChannel.MethodCallHandler, AutoCloseable {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var detector: FaceDetectorYN? = null
    private var recognizer: FaceRecognizerSF? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "analyze") {
            result.notImplemented()
            return
        }
        val uri = call.argument<String>("uri")
        if (uri == null) {
            result.error("invalid_uri", "Missing image URI", null)
            return
        }
        worker.execute {
            try {
                val faces = analyze(Uri.parse(uri))
                main.post { result.success(faces) }
            } catch (error: Exception) {
                main.post { result.error("face_analysis_failed", error.message, null) }
            }
        }
    }

    private fun ensureModels() {
        if (detector != null && recognizer != null) return
        check(OpenCVLoader.initLocal()) { "OpenCV could not load" }
        val detectorFile = copyModel("face_detection_yunet_2023mar.onnx")
        val recognizerFile = copyModel("face_recognition_sface_2021dec.onnx")
        // shortcut: high-confidence game faces can still pass; calibrate with phone samples if they remain.
        val nextDetector = FaceDetectorYN.create(detectorFile.path, "", Size(320.0, 320.0), 0.9f)
        val nextRecognizer = FaceRecognizerSF.create(recognizerFile.path, "")
        detector = nextDetector
        recognizer = nextRecognizer
    }

    private fun copyModel(name: String): File {
        val directory = File(context.filesDir, "face_models").apply { mkdirs() }
        val target = File(directory, name)
        if (!target.exists()) {
            val temporary = File.createTempFile("model-", ".tmp", directory)
            try {
                context.assets.open("face_models/$name").use { input ->
                    temporary.outputStream().use { output -> input.copyTo(output) }
                }
                check(temporary.renameTo(target)) { "Could not install face model $name" }
            } finally {
                temporary.delete()
            }
        }
        return target
    }

    private fun analyze(uri: Uri): List<Map<String, Any>> {
        ensureModels()
        val glide = Glide.with(context.applicationContext)
        val target = glide.asBitmap().load(uri)
            .apply(RequestOptions().fitCenter().disallowHardwareConfig())
            .submit(1280, 1280)
        val rgba = Mat()
        val bgr = Mat()
        val faces = Mat()
        try {
            val bitmap = target.get()
            Utils.bitmapToMat(bitmap, rgba)
            Imgproc.cvtColor(rgba, bgr, Imgproc.COLOR_RGBA2BGR)
            detector!!.setInputSize(Size(bgr.cols().toDouble(), bgr.rows().toDouble()))
            detector!!.detect(bgr, faces)
            return (0 until faces.rows()).mapNotNull { index ->
                val values = FloatArray(15)
                check(faces.cols() == values.size) { "Unexpected face detection result: ${faces.cols()} columns" }
                faces.get(index, 0, values)
                if (values[2] < 24 || values[3] < 24) return@mapNotNull null
                val face = faces.row(index)
                val aligned = Mat()
                val feature = Mat()
                try {
                    recognizer!!.alignCrop(bgr, face, aligned)
                    recognizer!!.feature(aligned, feature)
                    val vector = FloatArray((feature.total() * feature.channels()).toInt())
                    feature.get(0, 0, vector)
                    mapOf(
                        "box" to values.take(4).map { it.toDouble() },
                        "score" to values[14].toDouble(),
                        "vector" to vector.map { it.toDouble() },
                        "crop" to cropFace(bitmap, values),
                    )
                } finally {
                    face.release()
                    aligned.release()
                    feature.release()
                }
            }
        } finally {
            rgba.release()
            bgr.release()
            faces.release()
            glide.clear(target)
        }
    }

    private fun cropFace(bitmap: Bitmap, face: FloatArray): ByteArray {
        val side = (maxOf(face[2], face[3]) * 1.5f).roundToInt().coerceIn(1, minOf(bitmap.width, bitmap.height))
        val left = (face[0] + face[2] / 2 - side / 2f).roundToInt().coerceIn(0, bitmap.width - side)
        val top = (face[1] + face[3] / 2 - side / 2f).roundToInt().coerceIn(0, bitmap.height - side)
        check(left + side <= bitmap.width && top + side <= bitmap.height)
        val crop = Bitmap.createBitmap(bitmap, left, top, side, side)
        val thumbnail = if (side > 256) Bitmap.createScaledBitmap(crop, 256, 256, true) else crop
        return try {
            ByteArrayOutputStream().use { output ->
                check(thumbnail.compress(Bitmap.CompressFormat.JPEG, 85, output)) { "Could not encode face crop" }
                output.toByteArray()
            }
        } finally {
            if (thumbnail !== crop) thumbnail.recycle()
            if (crop !== bitmap) crop.recycle()
        }
    }

    override fun close() {
        worker.shutdown()
    }
}
