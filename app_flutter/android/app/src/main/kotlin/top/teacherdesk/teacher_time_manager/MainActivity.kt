package top.teacherdesk.teacher_time_manager

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "top.teacherdesk/agenda_widgets")
            .setMethodCallHandler { call, result ->
                if (call.method == "list") {
                    val ids = AppWidgetManager.getInstance(this).getAppWidgetIds(
                        ComponentName(this, AgendaWidgetProvider::class.java))
                    result.success(ids.toList())
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        // A retained task can deliver the widget URI before the new Dart
        // engine has subscribed. Keep it available to the initial-launch API.
        setIntent(intent)
        super.onNewIntent(intent)
    }
}
