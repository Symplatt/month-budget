package cn.symplatt.month_budget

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
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val storage = AtomicFile(File(filesDir, "budget-v1.json"))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cn.symplatt.month_budget/storage").setMethodCallHandler { call, result ->
            if (call.method != "read" && call.method != "write") {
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
