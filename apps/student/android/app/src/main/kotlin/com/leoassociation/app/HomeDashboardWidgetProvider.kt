package com.leoassociation.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.View
import android.util.TypedValue
import android.widget.RemoteViews
import org.json.JSONArray
import java.util.Calendar

/**
 * Native Android home-screen widget. Flutter writes a compact, localized copy
 * of the timetable while the student uses the app. Android recalculates the
 * next lecture locally on widget refresh; no background service or network
 * polling is needed.
 */
class HomeDashboardWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        appWidgetIds.forEach { updateWidget(context, appWidgetManager, it) }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        updateWidget(context, appWidgetManager, appWidgetId)
    }

    companion object {
        private const val PREFS = "trinex_home_widget"
        private const val DEFAULT_ACCENT = 0xFFE78100.toInt()

        private data class DisplayText(
            val title: String,
            val subtitle: String,
            val detail: String,
            val status: String,
        )

        private data class Lecture(
            val day: Int,
            val start: Int,
            val end: Int,
            val title: String,
            val room: String,
            val lecturer: String,
        )

        fun update(context: Context, values: Map<*, *>) {
            val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            preferences.edit()
                .putString("header", values["header"]?.toString().orEmpty())
                .putString("title", values["title"]?.toString().orEmpty())
                .putString("subtitle", values["subtitle"]?.toString().orEmpty())
                .putString("detail", values["detail"]?.toString().orEmpty())
                .putString("status", values["status"]?.toString().orEmpty())
                .putString("openLabel", values["openLabel"]?.toString().orEmpty())
                .putString("scheduleJson", values["scheduleJson"]?.toString() ?: "[]")
                .putString("todayLabel", values["todayLabel"]?.toString().orEmpty())
                .putString("tomorrowLabel", values["tomorrowLabel"]?.toString().orEmpty())
                .putString("inProgressLabel", values["inProgressLabel"]?.toString().orEmpty())
                .putString("upcomingLabel", values["upcomingLabel"]?.toString().orEmpty())
                .putString("noLecturesLabel", values["noLecturesLabel"]?.toString().orEmpty())
                .putString("roomLabel", values["roomLabel"]?.toString().orEmpty())
                .putString("amLabel", values["amLabel"]?.toString().orEmpty())
                .putString("pmLabel", values["pmLabel"]?.toString().orEmpty())
                .putString("dayNamesJson", values["dayNamesJson"]?.toString() ?: "[]")
                .putInt("accentColor", (values["accentColor"] as? Number)?.toInt() ?: DEFAULT_ACCENT)
                .putBoolean("hasSnapshot", true)
                .apply()
            refreshAll(context)
        }

        fun clear(context: Context, values: Map<*, *>) {
            val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            preferences.edit()
                .clear()
                .putString("header", values["header"]?.toString() ?: "TRINEX")
                .putString("title", values["title"]?.toString().orEmpty())
                .putString("subtitle", values["subtitle"]?.toString().orEmpty())
                .putString("detail", "")
                .putString("status", "")
                .putString("openLabel", values["openLabel"]?.toString().orEmpty())
                .putInt("accentColor", DEFAULT_ACCENT)
                .putBoolean("hasSnapshot", false)
                .apply()
            refreshAll(context)
        }

        private fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, HomeDashboardWidgetProvider::class.java)
            manager.getAppWidgetIds(component).forEach { updateWidget(context, manager, it) }
        }

        private fun updateWidget(context: Context, manager: AppWidgetManager, widgetId: Int) {
            val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val views = RemoteViews(context.packageName, R.layout.widget_home_schedule)
            val current = if (preferences.getBoolean("hasSnapshot", false)) {
                calculateCurrentDisplay(preferences)
            } else {
                null
            }

            views.setTextViewText(R.id.widget_header, preferences.getString("header", context.getString(R.string.widget_header_default)))
            views.setTextViewText(
                R.id.widget_title,
                current?.title ?: preferences.getString("title", context.getString(R.string.widget_initial_title)),
            )
            views.setTextViewText(R.id.widget_subtitle, current?.subtitle ?: preferences.getString("subtitle", ""))
            views.setTextViewText(R.id.widget_detail, current?.detail ?: preferences.getString("detail", ""))
            views.setTextViewText(R.id.widget_status, current?.status ?: preferences.getString("status", ""))
            views.setTextViewText(R.id.widget_open, preferences.getString("openLabel", context.getString(R.string.widget_initial_open)))

            val accent = preferences.getInt("accentColor", DEFAULT_ACCENT)
            views.setTextColor(R.id.widget_header, accent)
            views.setTextColor(R.id.widget_status, accent)
            views.setTextColor(R.id.widget_open, accent)

            val options = manager.getAppWidgetOptions(widgetId)
            val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 180)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110)
            val compact = width < 190 || height < 125
            val showFooter = height >= 155 && width >= 190
            val detailText = current?.detail ?: preferences.getString("detail", "").orEmpty()
            views.setViewVisibility(
                R.id.widget_detail,
                if (!compact && detailText.isNotBlank()) View.VISIBLE else View.GONE,
            )
            views.setViewVisibility(R.id.widget_open, if (showFooter) View.VISIBLE else View.GONE)
            views.setTextViewTextSize(
                R.id.widget_title,
                TypedValue.COMPLEX_UNIT_SP,
                if (compact) 15f else 18f,
            )

            val launchIntent = Intent(
                Intent.ACTION_VIEW,
                android.net.Uri.parse("trinex://app/schedule"),
                context,
                MainActivity::class.java,
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                widgetId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
            manager.updateAppWidget(widgetId, views)
        }

        private fun calculateCurrentDisplay(preferences: android.content.SharedPreferences): DisplayText? {
            val schedule = try {
                JSONArray(preferences.getString("scheduleJson", "[]") ?: "[]")
            } catch (_: Exception) {
                return null
            }
            val lectures = ArrayList<Lecture>(schedule.length())
            for (index in 0 until schedule.length()) {
                val item = schedule.optJSONObject(index) ?: continue
                val start = parseMinutes(item.optString("start"))
                val end = parseMinutes(item.optString("end"))
                val title = item.optString("title").trim()
                if (start < 0 || end <= start || title.isEmpty()) continue
                lectures.add(
                    Lecture(
                        day = item.optInt("day", -1),
                        start = start,
                        end = end,
                        title = title,
                        room = item.optString("room").trim(),
                        lecturer = item.optString("lecturer").trim(),
                    ),
                )
            }

            val now = Calendar.getInstance()
            val nowMinutes = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
            val todayLabel = preferences.getString("todayLabel", "Today").orEmpty()
            val tomorrowLabel = preferences.getString("tomorrowLabel", "Tomorrow").orEmpty()
            val inProgressLabel = preferences.getString("inProgressLabel", "In progress").orEmpty()
            val upcomingLabel = preferences.getString("upcomingLabel", "Upcoming").orEmpty()
            val noLecturesLabel = preferences.getString("noLecturesLabel", "No upcoming lectures").orEmpty()
            val roomLabel = preferences.getString("roomLabel", "Room").orEmpty()
            val amLabel = preferences.getString("amLabel", "AM").orEmpty()
            val pmLabel = preferences.getString("pmLabel", "PM").orEmpty()
            val dayNames = try {
                JSONArray(preferences.getString("dayNamesJson", "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }

            for (offset in 0..7) {
                val date = (now.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, offset) }
                val weekday = date.get(Calendar.DAY_OF_WEEK) - 1 // Calendar: Sunday=1.
                val dayLectures = lectures.filter { it.day == weekday }.sortedBy { it.start }
                for (lecture in dayLectures) {
                    val ongoing = offset == 0 && lecture.start <= nowMinutes && nowMinutes < lecture.end
                    if (offset == 0 && lecture.end <= nowMinutes) continue

                    val dayLabel = when (offset) {
                        0 -> todayLabel
                        1 -> tomorrowLabel
                        else -> {
                            val name = dayNames.optString(weekday).ifBlank { weekdayNameFallback(weekday) }
                            "$name ${date.get(Calendar.DAY_OF_MONTH)}/${date.get(Calendar.MONTH) + 1}"
                        }
                    }
                    val time = "${formatTime(lecture.start, amLabel, pmLabel)} – ${formatTime(lecture.end, amLabel, pmLabel)}"
                    val detail = when {
                        lecture.room.isNotEmpty() -> "$roomLabel ${lecture.room}"
                        lecture.lecturer.isNotEmpty() -> lecture.lecturer
                        else -> ""
                    }
                    return DisplayText(
                        title = lecture.title,
                        subtitle = "$dayLabel • $time",
                        detail = detail,
                        status = if (ongoing) inProgressLabel else upcomingLabel,
                    )
                }
            }
            return DisplayText(noLecturesLabel, "", "", "")
        }

        private fun parseMinutes(value: String): Int {
            val parts = value.split(":")
            if (parts.size < 2) return -1
            val hour = parts[0].toIntOrNull() ?: return -1
            val minute = parts[1].toIntOrNull() ?: return -1
            if (hour !in 0..23 || minute !in 0..59) return -1
            return hour * 60 + minute
        }

        private fun formatTime(minutes: Int, amLabel: String, pmLabel: String): String {
            val hour24 = minutes / 60
            val hour12 = if (hour24 % 12 == 0) 12 else hour24 % 12
            val minute = (minutes % 60).toString().padStart(2, '0')
            return "$hour12:$minute ${if (hour24 < 12) amLabel else pmLabel}"
        }

        private fun weekdayNameFallback(weekday: Int): String = when (weekday) {
            0 -> "Sunday"
            1 -> "Monday"
            2 -> "Tuesday"
            3 -> "Wednesday"
            4 -> "Thursday"
            5 -> "Friday"
            else -> "Saturday"
        }
    }
}
