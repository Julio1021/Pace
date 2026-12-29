package br.com.julio.pace

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews

/**
 * Widget da tela inicial: mostra a meta da semana (ou a corrida ao vivo)
 * e um botão que abre o PACE direto na tela de treino.
 * Os textos vêm do app (Flutter) e ficam em SharedPreferences "pace_widget".
 */
class PaceWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, views(context))
    }

    companion object {
        const val PREFS = "pace_widget"
        const val ACTION_RUN = "br.com.julio.pace.OPEN_RUN"
        const val ACTION_OPEN = "br.com.julio.pace.OPEN_APP"

        /** Guarda os textos enviados pelo app e redesenha todos os widgets. */
        fun save(context: Context, data: Map<*, *>) {
            val e = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            for ((k, v) in data) {
                val key = k as? String ?: continue
                when (v) {
                    is Int -> e.putInt(key, v)
                    is Long -> e.putInt(key, v.toInt())
                    is Double -> e.putInt(key, v.toInt())
                    is Boolean -> e.putBoolean(key, v)
                    null -> e.remove(key)
                    else -> e.putString(key, v.toString())
                }
            }
            e.apply()
            updateAll(context)
        }

        fun updateAll(context: Context) {
            val m = AppWidgetManager.getInstance(context)
            val ids = m.getAppWidgetIds(ComponentName(context, PaceWidget::class.java))
            if (ids.isEmpty()) return
            val v = views(context)
            for (id in ids) m.updateAppWidget(id, v)
        }

        private fun pending(context: Context, action: String, code: Int): PendingIntent {
            val i = Intent(context, MainActivity::class.java).apply {
                this.action = action
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            return PendingIntent.getActivity(context, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        fun views(context: Context): RemoteViews {
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val rv = RemoteViews(context.packageName, R.layout.pace_widget)
            rv.setTextViewText(R.id.widget_title, p.getString("title", "Meta da semana"))
            rv.setTextViewText(R.id.widget_value, p.getString("value", "—"))
            rv.setTextViewText(R.id.widget_sub, p.getString("sub", "Abra o PACE para começar"))
            rv.setTextViewText(R.id.widget_foot, p.getString("foot", "Bora correr?"))
            rv.setTextViewText(R.id.widget_button, p.getString("button", "Correr"))
            // Uma barra de cada verde: antes do Android 12 o widget não deixa mudar a cor dela.
            val lime = p.getBoolean("lime", false)
            val bar = if (lime) R.id.widget_progress_lime else R.id.widget_progress
            rv.setTextColor(R.id.widget_name, if (lime) 0xFFB4FF52.toInt() else 0xFF3DE0AE.toInt())
            rv.setViewVisibility(if (lime) R.id.widget_progress else R.id.widget_progress_lime, View.GONE)
            val progress = p.getInt("progress", -1)
            if (progress < 0) {
                rv.setViewVisibility(bar, View.GONE)
            } else {
                rv.setViewVisibility(bar, View.VISIBLE)
                rv.setProgressBar(bar, 100, progress.coerceIn(0, 100), false)
            }
            rv.setOnClickPendingIntent(R.id.widget_root, pending(context, ACTION_OPEN, 1))
            rv.setOnClickPendingIntent(R.id.widget_button, pending(context, ACTION_RUN, 2))
            return rv
        }
    }
}
