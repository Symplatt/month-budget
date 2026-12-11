package cn.symplatt.month_budget

import android.content.Intent
import android.app.Activity
import android.util.AtomicFile
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    private val storageExecutor = Executors.newSingleThreadExecutor()

    private var documentResult: MethodChannel.Result? = null
    private var documentJson: String? = null

    @Deprecated("Activity result bridge")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 41 && requestCode != 42) return
        val callback = documentResult ?: return
        documentResult = null
        val json = documentJson
        documentJson = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            callback.success(if (requestCode == 41) false else null)
            return
        }
        storageExecutor.execute {
            try {
                val value: Any = if (requestCode == 41) {
                    contentResolver.openOutputStream(uri, "wt")!!.use { it.write(json!!.toByteArray(Charsets.UTF_8)) }
                    true
                } else {
                    contentResolver.openInputStream(uri)!!.use { input ->
                        val output = java.io.ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            require(output.size() + count <= 16 * 1024 * 1024) { "Backup too large" }
                            output.write(buffer, 0, count)
                        }
                        output.toString("UTF-8")
                    }
                }
                runOnUiThread { callback.success(value) }
            } catch (error: Exception) {
                Log.e("MonthBudget", "Document operation failed: ${error.javaClass.simpleName}")
                runOnUiThread { callback.error("DOCUMENT_ERROR", "无法读写备份文件", null) }
            }
        }
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val storage = AtomicFile(File(filesDir, "budget-v1.json"))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cn.symplatt.month_budget/storage").setMethodCallHandler { call, result ->
            if (call.method == "export" || call.method == "import") {
                if (documentResult != null) {
                    result.error("BUSY", "正在选择文件", null)
                    return@setMethodCallHandler
                }
                documentResult = result
                documentJson = call.arguments as? String
                val exporting = call.method == "export"
                val intent = Intent(if (exporting) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE).setType(if (exporting) "application/json" else "*/*")
                if (exporting) intent.putExtra(Intent.EXTRA_TITLE, "MonthBudget-${System.currentTimeMillis()}.json")
                try { startActivityForResult(intent, if (exporting) 41 else 42) }
                catch (error: Exception) {
                    documentResult = null
                    documentJson = null
                    result.error("DOCUMENT_ERROR", "无法打开文件选择器", null)
                }
                return@setMethodCallHandler
            }
            if (call.method != "read"  && call.method != "write") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            storageExecutor.execute {
                try {
                    val response: String? = if (call.method == "read") {
                        // openRead recovers an interrupted AtomicFile transaction before reading.
                        try { storage.openRead().bufferedReader(Charsets.UTF_8).use { it.readText() } }
                        catch (error: java.io.FileNotFoundException) {
                            if (storage.baseFile.exists()) throw error else null
                        }
                    } else {
                        val json = call.arguments as String
                        require(JSONObject(json).getInt("schema") == 1)
                        val stream = storage.startWrite()
                        try {
                            stream.write(json.toByteArray(Charsets.UTF_8))
                            storage.finishWrite(stream)
                        } catch (error: Exception) { storage.failWrite(stream); throw error }
                        Log.i("MonthBudget", "Local data saved")
                        null
                    }
                    runOnUiThread { result.success(response) }
                } catch (error: Exception) {
                    Log.e("MonthBudget", "Storage operation failed: ${error.javaClass.simpleName}")
                    runOnUiThread { result.error("STORAGE_ERROR", "无法访问本地数据", null) }
                }
            }
        }
    }
}
