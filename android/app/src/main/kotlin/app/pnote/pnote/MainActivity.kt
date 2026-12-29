package app.pnote.pnote

import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Clase propia para no chocar con los FileProvider de los plugins.
class UpdateFileProvider : FileProvider()

// local_auth necesita una FragmentActivity para mostrar el diálogo de huella / PIN.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Estrenar un parche de Shorebird: el parche entra al arrancar el proceso, así que
        // se abre la app de nuevo (una tarea limpia) y se termina este proceso. Lo llama
        // Dart desde el aviso «Aggiornamento pronto» (ProcessAppRestarter).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.pnote/restart")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "supported" -> result.success(true)
                    "restart" -> restartApp(result)
                    else -> result.notImplemented()
                }
            }
        // La versión completa descargada (AndroidInstaller): abre el instalador del sistema.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.pnote/updater")
            .setMethodCallHandler { call, result ->
                if (call.method != "install") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val apk = File(call.argument<String>("path")!!)
                    val uri = FileProvider.getUriForFile(this, "$packageName.updates", apk)
                    startActivity(
                        Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    )
                    result.success(null)
                } catch (e: Exception) {
                    result.error("install", e.message, null)
                }
            }
    }

    private fun restartApp(result: MethodChannel.Result) {
        val component = packageManager.getLaunchIntentForPackage(packageName)?.component
        if (component == null) {
            result.error("no_launch_intent", "Sin actividad de arranque", null)
            return
        }
        startActivity(Intent.makeRestartActivityTask(component))
        Runtime.getRuntime().exit(0)
    }
}
