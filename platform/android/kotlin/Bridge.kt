package br.com.julio.pace

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Conversa entre o app (Flutter) e a parte nativa. Não depende de haver uma tela aberta. */
object Bridge {
    private const val CHANNEL = "pace/run_notification"

    var channel: MethodChannel? = null

    /** Último retorno de login (pCloud) ainda não lido pelo app. */
    private var oauthResult: String? = null

    /** Ação pedida por fora ("run" = abrir a tela de treino, "test" = resultado do teste). */
    private var launchAction: String? = null

    /** Toque na notificação que chegou antes de o app estar pronto. */
    private var pendingAction: String? = null
    private var listening = false

    fun keep(i: Intent?) {
        when (i?.action) {
            PaceWidget.ACTION_RUN -> launchAction = "run"
            Reminders.ACTION_TEST -> launchAction = "test"
        }
        val d = i?.data ?: return
        if (d.scheme == "pace-pcloud") oauthResult = d.toString()
    }

    /** Repassa ao app um toque na notificação. */
    fun action(name: String) {
        val ch = channel
        if (ch != null && listening) ch.invokeMethod("action", name) else pendingAction = name
    }

    fun attach(ctx: Context, engine: FlutterEngine) {
        listening = false
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            try {
                handle(ctx, call, result)
            } catch (e: Throwable) {
                result.error("nativo", e.javaClass.simpleName, e.message)
            }
        }
    }

    private fun handle(ctx: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "show" -> {
                @Suppress("UNCHECKED_CAST")
                RunNotification.show(ctx, (call.arguments as? Map<String, Any?>) ?: emptyMap())
                result.success(null)
            }
            "schedule" -> {
                @Suppress("UNCHECKED_CAST")
                Reminders.schedule(ctx, (call.arguments as? List<Map<String, Any?>>) ?: emptyList())
                result.success(null)
            }
            "openUrl" -> result.success(
                try {
                    ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.arguments as String)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    true
                } catch (e: Throwable) {
                    false
                }
            )
            "widget" -> {
                (call.arguments as? Map<*, *>)?.let { PaceWidget.save(ctx, it) }
                result.success(true)
            }
            "takeLaunchAction" -> {
                result.success(launchAction)
                launchAction = null
            }
            "takeOAuthResult" -> {
                result.success(oauthResult)
                oauthResult = null
            }
            // O app está pronto para receber os toques na notificação.
            "takeAction" -> {
                listening = true
                result.success(pendingAction)
                pendingAction = null
            }
            "network" -> {
                // "wifi" (rede sem cobrança por uso), "mobile" ou "none".
                val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                val caps = cm.getNetworkCapabilities(cm.activeNetwork)
                result.success(
                    when {
                        caps == null || !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) -> "none"
                        cm.isActiveNetworkMetered -> "mobile"
                        else -> "wifi"
                    }
                )
            }
            "trackStart" -> result.success(
                TrackService.start(
                    ctx,
                    call.argument<String>("session") ?: "",
                    call.argument<String>("title") ?: "",
                    call.argument<Int>("minutes") ?: 0,
                )
            )
            "trackKick" -> result.success(TrackService.kick(ctx))
            "trackStop" -> {
                TrackService.stop(ctx)
                result.success(null)
            }
            "trackInfo" -> result.success(TrackService.info(ctx))
            "buzz" -> {
                Buzz.warn(ctx)
                result.success(null)
            }
            "power" -> result.success(Phone.power(ctx))
            "openPhone" -> result.success(Phone.open(ctx, call.arguments as? String ?: ""))
            "status" -> result.success(RunNotification.status(ctx))
            "settings" -> {
                RunNotification.openSettings(ctx)
                result.success(null)
            }
            "cancel" -> {
                RunNotification.cancel(ctx)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}
