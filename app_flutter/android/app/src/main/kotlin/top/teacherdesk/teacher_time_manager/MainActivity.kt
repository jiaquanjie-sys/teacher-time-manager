package top.teacherdesk.teacher_time_manager

import io.flutter.embedding.android.FlutterActivity
import android.content.Intent

class MainActivity : FlutterActivity() {
    override fun onNewIntent(intent: Intent) {
        // A retained task can deliver the widget URI before the new Dart
        // engine has subscribed. Keep it available to the initial-launch API.
        setIntent(intent)
        super.onNewIntent(intent)
    }
}
