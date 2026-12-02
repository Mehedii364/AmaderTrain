package com.mehedi364.traintracker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * "Next train" home-screen widget.
 *
 * Extends home_widget's [HomeWidgetProvider] so each system widget
 * update also triggers the Dart background callback
 * (homeWidgetBackgroundCallback in home_widget_service.dart), which
 * re-points the widget at the next still-future train from the
 * snapshot the app saved on its last foreground refresh.
 *
 * Data arrives via [widgetData] (the plugin's HomeWidgetPreferences
 * store), written by HomeWidgetService in Dart: station_name,
 * train_number, train_name, time_text, updated_text,
 * schedule_label. The values are scheduled timetable times — the
 * widget never claims live status, and it always shows the
 * "updated" stamp so a stale widget is visible as stale.
 *
 * Android refreshes widgets at most every 30 minutes
 * (updatePeriodMillis) and may delay that to save battery.
 * Tapping the widget opens the app, which refreshes everything.
 */
class NextTrainWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        for (appWidgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, appWidgetId, widgetData)
        }
    }

    private fun updateWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        widgetData: SharedPreferences
    ) {
        val stationName = widgetData.getString("station_name", null)
            ?: "আমাদের ট্রেন"
        val trainNumber = widgetData.getString("train_number", "") ?: ""
        val trainName = widgetData.getString("train_name", null)
            ?: "অ্যাপ খুলে উইজেটের স্টেশন বেছে নিন"
        val timeText = widgetData.getString("time_text", "") ?: ""
        val updatedText = widgetData.getString("updated_text", "") ?: ""
        val scheduleLabel = widgetData.getString("schedule_label", null)
            ?: "নির্ধারিত সময় (লাইভ নয়)"

        val trainLine = if (trainNumber.isNotEmpty()) {
            "$trainNumber · $trainName"
        } else {
            trainName
        }

        val views = RemoteViews(context.packageName, R.layout.widget_next_train)
        views.setTextViewText(R.id.next_train_station, stationName)
        views.setTextViewText(R.id.next_train_train, trainLine)
        views.setTextViewText(R.id.next_train_time, timeText)
        views.setTextViewText(R.id.next_train_label, scheduleLabel)
        views.setTextViewText(R.id.next_train_updated, updatedText)

        // Tap anywhere on the widget opens the app.
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            appWidgetId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        views.setOnClickPendingIntent(R.id.next_train_root, pendingIntent)

        appWidgetManager.updateAppWidget(appWidgetId, views)
    }
}
