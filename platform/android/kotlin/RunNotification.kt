package br.com.julio.pace

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Notificação ao vivo da corrida (barra de notificações e tela de bloqueio). */
object RunNotification {
    const val ACTION_TOGGLE = "br.com.julio.pace.action.TOGGLE"
    const val ID = 7301

    /** Últimos dados mostrados: o gravador usa ao ligar, para a notificação não piscar. */
    @Volatile private var lastArgs: Map<String, Any?> = emptyMap()

    fun bundle(): Bundle? {
        val a = lastArgs
        if (a.isEmpty()) return null
        return Bundle().apply {
            for ((k, v) in a) when (v) {
                is String -> putString(k, v)
                is Boolean -> putBoolean(k, v)
                is Number -> putLong(k, v.toLong())
            }
        }
    }

    @Suppress("DEPRECATION")
    fun args(b: Bundle): Map<String, Any?> = b.keySet().associateWith { b.get(it) }

    // Canal novo com importância padrão: canais "silenciosos" não aparecem na
    // tela de bloqueio na maioria dos celulares. Som e vibração seguem desligados.
    private const val CHANNEL_ID = "pace_run_live_v2"
    private const val OLD_CHANNEL_ID = "pace_run_live"

    private fun manager(ctx: Context) = ctx.getSystemService(NotificationManager::class.java)

    private fun ensureChannel(ctx: Context) {
        val nm = manager(ctx)
        if (nm.getNotificationChannel(OLD_CHANNEL_ID) != null) nm.deleteNotificationChannel(OLD_CHANNEL_ID)
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        val c = NotificationChannel(CHANNEL_ID, "Corrida ao vivo", NotificationManager.IMPORTANCE_DEFAULT).apply {
            description = "Tempo, distância e pace durante a corrida, também na tela de bloqueio"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }
        nm.createNotificationChannel(c)
    }

    fun show(ctx: Context, a: Map<String, Any?>) {
        lastArgs = a
        post(ctx, build(ctx, a))
    }

    fun post(ctx: Context, n: Notification) {
        try {
            manager(ctx).notify(ID, n)
        } catch (_: Throwable) {
        }
    }

    private fun open(ctx: Context): PendingIntent {
        val i = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
        }
        return PendingIntent.getActivity(ctx, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun base(ctx: Context): Notification.Builder {
        ensureChannel(ctx)
        val b = Notification.Builder(ctx, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_pace)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setCategory("workout")
            .setColor(0xFF14B887.toInt())
            .setContentIntent(open(ctx))
        if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        return b
    }

    /** Notificação do próprio gravador, enquanto o app não está no ar para fazer a dele. */
    fun recorder(ctx: Context, title: String, until: Long, meters: Double?): Notification {
        val text = when {
            until > 0 -> "Apague a tela e guarde o celular até " + SimpleDateFormat("HH:mm", Locale("pt", "BR")).format(Date(until)) + "."
            meters != null && meters >= 50 -> "Cerca de " + String.format(Locale("pt", "BR"), "%.1f", meters / 1000) + " km neste trecho. O GPS continua ligado."
            else -> "O GPS está ligado e o percurso está sendo salvo."
        }
        return base(ctx)
            .setContentTitle(title.ifEmpty { "Gravando seu treino" })
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .build()
    }

    /** Monta a notificação da corrida. */
    fun build(ctx: Context, a: Map<String, Any?>): Notification {
        val title = a["title"] as? String ?: "Corrida em andamento"
        val text = a["text"] as? String ?: ""
        val chip = a["chip"] as? String ?: ""
        val paused = a["paused"] as? Boolean ?: false
        val movingMs = (a["movingMs"] as? Number)?.toLong() ?: 0L
        val progress = (a["progress"] as? Number)?.toInt() ?: -1

        val togglePi = PendingIntent.getBroadcast(
            ctx, 1, Intent(ctx, RunActionReceiver::class.java).setAction(ACTION_TOGGLE),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val action = Notification.Action.Builder(
            Icon.createWithResource(ctx, if (paused) R.drawable.ic_stat_play else R.drawable.ic_stat_pause),
            if (paused) "Retomar" else "Pausar",
            togglePi
        ).build()

        val b = base(ctx)
            .setContentTitle(title)
            .setContentText(text.substringBefore('\n'))
            .setStyle(Notification.BigTextStyle().bigText(text))
            .addAction(action)
        if (paused) {
            b.setShowWhen(false)
        } else {
            // O próprio Android conta o tempo, segundo a segundo, mesmo com a tela apagada.
            b.setUsesChronometer(true)
                .setWhen(System.currentTimeMillis() - movingMs)
                .setShowWhen(true)
        }
        if (progress in 0..1000) b.setProgress(1000, progress, false)

        // Android 16: pede para virar "Live Update" (chip na barra e destaque na tela de bloqueio).
        if (Build.VERSION.SDK_INT >= 36) {
            try {
                b.javaClass.getMethod("setRequestPromotedOngoing", Boolean::class.javaPrimitiveType).invoke(b, true)
                if (chip.isNotEmpty()) {
                    b.javaClass.getMethod("setShortCriticalText", String::class.java).invoke(b, chip)
                }
            } catch (_: Throwable) {
            }
        }
        return b.build()
    }

    /** Se as notificações do app e do canal estão liberadas. */
    fun status(ctx: Context): Map<String, Any> {
        val nm = manager(ctx)
        ensureChannel(ctx)
        val ch = nm.getNotificationChannel(CHANNEL_ID)
        return mapOf(
            "enabled" to nm.areNotificationsEnabled(),
            "channelOn" to (ch == null || ch.importance != NotificationManager.IMPORTANCE_NONE),
            "lockScreenPublic" to (ch == null || ch.lockscreenVisibility != Notification.VISIBILITY_SECRET),
        )
    }

    fun openSettings(ctx: Context) {
        try {
            val i = Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, ctx.packageName)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            ctx.startActivity(i)
        } catch (_: Throwable) {
        }
    }

    /** Tira a notificação (com o gravador ligado o Android ignora: ela é dele). */
    fun cancel(ctx: Context) {
        lastArgs = emptyMap()
        try {
            manager(ctx).cancel(ID)
        } catch (_: Throwable) {
        }
    }
}

/** Recebe o toque em "Pausar/Retomar" e repassa para o app. */
class RunActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == RunNotification.ACTION_TOGGLE) Bridge.action("toggle")
    }
}
