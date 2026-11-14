package top.teacherdesk.teacher_time_manager

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class AgendaWidgetProvider : HomeWidgetProvider() {
    private fun instant(raw: String): Date? = try {
        Date.from(java.time.Instant.parse(raw))
    } catch (_: Exception) { null }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray, data: SharedPreferences) {
        val state = try { JSONObject(data.getString("agenda", "{}") ?: "{}") } catch (_: Exception) { JSONObject() }
        val events = state.optJSONArray("events")
        val day = SimpleDateFormat("yyyy-MM-dd", Locale.CHINA)
        val clock = SimpleDateFormat("HH:mm", Locale.CHINA)
        val now = Date()
        val today = mutableListOf<JSONObject>()
        if (events != null) for (i in 0 until events.length()) {
            val event = events.getJSONObject(i)
            val start = instant(event.optString("start")) ?: continue
            if (day.format(start) == day.format(now)) today.add(event)
        }
        val pending = today.filter { !it.optBoolean("completed") && (instant(it.optString("end"))?.after(now) == true) }
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.agenda_widget)
            val launch = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("ttm://agenda"))
            views.setOnClickPendingIntent(R.id.widget_root, launch)
            views.setTextViewText(R.id.widget_title, SimpleDateFormat("M月d日 EEEE", Locale.CHINA).format(now) + " · ${today.size}项")
            views.setTextViewText(R.id.widget_next, if (!state.optBoolean("signedIn")) "登录后查看今日安排" else if (pending.isEmpty()) "今日暂无后续安排" else "下一项 · " + pending.first().optString("title"))
            val rowIds = listOf(R.id.widget_row1, R.id.widget_row2, R.id.widget_row3)
            for ((index, rowId) in rowIds.withIndex()) {
                val event = pending.getOrNull(index)
                views.setViewVisibility(rowId, if (event == null) View.GONE else View.VISIBLE)
                if (event != null) {
                    views.setTextViewText(rowId, clock.format(instant(event.optString("start"))!!) + "  " + event.optString("title") + " " + event.optString("location"))
                    val uri = Uri.Builder().scheme("ttm").authority("agenda").appendQueryParameter("event", event.optString("id")).build()
                    views.setOnClickPendingIntent(rowId, HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, uri))
                }
            }
            val synced = instant(state.optString("synced"))
            views.setTextViewText(R.id.widget_status, if (synced == null) "点击打开应用并同步" else "同步于 " + SimpleDateFormat("M/d HH:mm", Locale.CHINA).format(synced) + " · 点击查看")
            manager.updateAppWidget(id, views)
        }
    }
}
