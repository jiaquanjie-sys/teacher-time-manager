package top.teacherdesk.teacher_time_manager

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class AgendaWidgetProvider : HomeWidgetProvider() {
    private fun instant(raw: String): Date? = try {
        Date.from(java.time.Instant.parse(raw))
    } catch (_: Exception) { null }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        val prefs = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        onUpdate(context, appWidgetManager, intArrayOf(appWidgetId), prefs)
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray, data: SharedPreferences) {
        val state = try { JSONObject(data.getString("agenda", "{}") ?: "{}") } catch (_: Exception) { JSONObject() }
        val prepared = state.optJSONObject("widgets")
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.agenda_widget)
            val height = manager.getAppWidgetOptions(id)
                .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
            if (state.has("signedIn") && !state.optBoolean("signedIn")) {
                signedOut(views)
            } else if (prepared != null) {
                val spec = prepared.optJSONObject(id.toString()) ?: prepared.optJSONObject("default")
                if (spec == null) placeholder(views) else render(context, views, spec, height)
            } else {
                legacy(context, views, state)
            }
            val open = HomeWidgetLaunchIntent.getActivity(
                context, MainActivity::class.java, Uri.parse("ttm://agenda"))
            views.setOnClickPendingIntent(R.id.widget_root, open)
            views.setOnClickPendingIntent(R.id.widget_title, open)
            manager.updateAppWidget(id, views)
        }
    }

    private fun signedOut(views: RemoteViews) {
        views.setTextViewText(R.id.widget_title, "登录后查看")
        views.setTextViewText(R.id.widget_next, "课程和课酬已清除")
        views.setTextViewText(R.id.widget_status, "点击打开应用")
        hideDays(views)
        hideRows(views)
        views.setViewVisibility(R.id.widget_pay, View.GONE)
        views.setContentDescription(R.id.widget_pay, "")
    }

    private fun placeholder(views: RemoteViews) {
        views.setTextViewText(R.id.widget_title, "打开应用以更新这张卡片")
        views.setTextViewText(R.id.widget_next, "金额默认不显示")
        views.setTextViewText(R.id.widget_status, "同步后显示已缓存的日程")
        hideDays(views)
        hideRows(views)
        views.setViewVisibility(R.id.widget_pay, View.GONE)
    }

    private fun render(context: Context, views: RemoteViews, spec: JSONObject, height: Int) {
        val week = spec.optString("mode") == "week"
        views.setTextViewText(R.id.widget_title, spec.optString("title", "日程"))
        views.setTextViewText(R.id.widget_next, spec.optString("subtitle"))
        val pay = spec.opt("pay")
        if (pay == null || pay == JSONObject.NULL || pay.toString().isEmpty()) {
            views.setViewVisibility(R.id.widget_pay, View.GONE)
            views.setContentDescription(R.id.widget_pay, "")
        } else {
            views.setViewVisibility(R.id.widget_pay, View.VISIBLE)
            views.setTextViewText(R.id.widget_pay, "预计课酬 $pay")
        }
        val status = if (spec.optBoolean("missing")) "尚未缓存，打开应用同步" else "点击查看对应日程"
        views.setTextViewText(R.id.widget_status, status)
        if (week) {
            hideRows(views)
            views.setViewVisibility(R.id.widget_days, View.VISIBLE)
            val days = spec.optJSONArray("days") ?: JSONArray()
            val ids = listOf(R.id.widget_d1, R.id.widget_d2, R.id.widget_d3, R.id.widget_d4, R.id.widget_d5, R.id.widget_d6, R.id.widget_d7)
            val compact = height in 1..159
            for ((index, viewId) in ids.withIndex()) {
                val day = if (index < days.length()) days.getJSONObject(index) else null
                if (day == null) {
                    views.setTextViewText(viewId, "")
                    continue
                }
                val label = day.optString("label")
                val date = day.optString("date")
                val body = if (compact) day.optString("compact") else day.optString("full")
                views.setTextViewText(viewId, "$label\n$date\n$body")
                views.setContentDescription(viewId, "$label $date ${day.optString("full")}")
                val uri = Uri.Builder().scheme("ttm").authority("agenda")
                    .appendQueryParameter("date", day.optString("dateIso"))
                val eventId = day.optString("eventId")
                if (eventId.isNotEmpty()) uri.appendQueryParameter("event", eventId)
                views.setOnClickPendingIntent(
                    viewId,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, uri.build()))
            }
        } else {
            hideDays(views)
            val rows = spec.optJSONArray("rows") ?: JSONArray()
            val ids = listOf(R.id.widget_row1, R.id.widget_row2, R.id.widget_row3, R.id.widget_row4)
            for ((index, viewId) in ids.withIndex()) {
                val row = if (index < rows.length()) rows.getJSONObject(index) else null
                views.setViewVisibility(viewId, if (row == null) View.GONE else View.VISIBLE)
                if (row != null) {
                    views.setTextViewText(viewId, row.optString("text"))
                    val uri = Uri.Builder().scheme("ttm").authority("agenda")
                        .appendQueryParameter("event", row.optString("eventId"))
                        .appendQueryParameter("date", row.optString("dateIso"))
                        .build()
                    views.setOnClickPendingIntent(
                        viewId,
                        HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, uri))
                }
            }
        }
    }

    private fun legacy(context: Context, views: RemoteViews, state: JSONObject) {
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
        hideDays(views)
        views.setViewVisibility(R.id.widget_pay, View.GONE)
        views.setTextViewText(R.id.widget_title, SimpleDateFormat("M月d日 EEEE", Locale.CHINA).format(now))
        views.setTextViewText(
            R.id.widget_next,
            if (!state.optBoolean("signedIn", true)) "登录后查看" else if (pending.isEmpty()) "今日暂无后续安排" else pending.first().optString("title"))
        val rowIds = listOf(R.id.widget_row1, R.id.widget_row2, R.id.widget_row3, R.id.widget_row4)
        for ((index, rowId) in rowIds.withIndex()) {
            val event = pending.getOrNull(index)
            views.setViewVisibility(rowId, if (event == null) View.GONE else View.VISIBLE)
            if (event != null) {
                views.setTextViewText(rowId, clock.format(instant(event.optString("start"))!!) + "  " + event.optString("title"))
                val uri = Uri.Builder().scheme("ttm").authority("agenda")
                    .appendQueryParameter("event", event.optString("id")).build()
                views.setOnClickPendingIntent(
                    rowId, HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, uri))
            }
        }
        val synced = instant(state.optString("synced"))
        views.setTextViewText(
            R.id.widget_status,
            if (synced == null) "点击打开应用并同步" else "同步于 " + SimpleDateFormat("M/d HH:mm", Locale.CHINA).format(synced))
    }

    private fun hideDays(views: RemoteViews) {
        views.setViewVisibility(R.id.widget_days, View.GONE)
    }

    private fun hideRows(views: RemoteViews) {
        for (id in listOf(R.id.widget_row1, R.id.widget_row2, R.id.widget_row3, R.id.widget_row4)) {
            views.setViewVisibility(id, View.GONE)
        }
    }
}
