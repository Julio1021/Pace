package br.com.julio.pace

import android.Manifest
import android.annotation.SuppressLint
import android.app.ActivityManager
import android.app.AlarmManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.GnssStatus
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.LocationRequest
import android.media.AudioAttributes
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import org.json.JSONObject
import java.io.FileOutputStream
import java.util.Locale
import java.util.concurrent.Executor
import kotlin.math.max
import kotlin.math.min

/**
 * Gravador do treino.
 *
 * Roda num processo só dele (":gps"), separado do resto do app, e escreve cada
 * posição direto na caixa-preta ([Box]). Se o app travar ou for fechado, a
 * gravação segue; se o próprio gravador for derrubado, o Android ou o alarme de
 * segurança ([ReviveAlarm]) o religa e ele continua no mesmo arquivo.
 *
 * Linhas do arquivo (separadas por vírgula, hora em milissegundos):
 *   F  posição: chegou, hora do GPS, lat, lon, precisão, altitude, precisão da
 *      altitude, velocidade, precisão da velocidade, direção, fonte, simulada
 *   B  batida a cada 10 s: posições até agora, silêncio (ms), satélites usados,
 *      satélites vistos (-1 = o GPS está desligado, nem procura), tela acesa,
 *      bateria, economia, app vivo, localização ligada, fonte reserva
 *   E  acontecimento: código, texto
 */
class TrackService : Service() {

    companion object {
        const val ACTION_START = "br.com.julio.pace.track.START"
        const val ACTION_KICK = "br.com.julio.pace.track.KICK"
        const val ACTION_STOP = "br.com.julio.pace.track.STOP"
        const val ACTION_REVIVE = "br.com.julio.pace.track.REVIVE"
        private const val EXTRA_WHY = "why"
        private const val EXTRA_NOTE = "note"

        private const val TICK = 5_000L

        /** Situação do serviço: fora do primeiro plano, nele mas sem direito ao GPS, completo. */
        private const val NONE = 0
        private const val BLIND = 1
        private const val FULL = 2

        /** Parado por mais tempo que isto, o treino não continua sozinho: o app pergunta. */
        const val STALE_MS = 10 * 60_000L

        /** Treino esquecido ligado: desliga o GPS depois disto. */
        private const val MAX_MS = 16 * 3_600_000L

        /**
         * Liga o gravador (com o app aberto: regra do Android 12+). Devolve o
         * caminho do arquivo, ou nulo se não deu. [minutes] > 0 desliga sozinho.
         */
        fun start(ctx: Context, session: String, title: String, minutes: Int): String? {
            val old = Box.state(ctx)
            if (old == null || !old.optBoolean("on") || old.optString("session") != session) {
                val now = System.currentTimeMillis()
                Box.clean(ctx)
                Box.save(
                    ctx,
                    JSONObject()
                        .put("on", true)
                        .put("session", session)
                        .put("title", title)
                        .put("startedAt", now)
                        .put("until", if (minutes > 0) now + minutes * 60_000L else 0L)
                )
            }
            Reminders.hide(ctx, STOPPED_NOTE)
            ReviveAlarm.arm(ctx)
            if (!send(ctx, ACTION_START, "")) {
                off(ctx)
                ReviveAlarm.cancel(ctx)
                return null
            }
            return Box.log(ctx, session).absolutePath
        }

        /** Refaz o pedido de posições; se o gravador tiver caído, religa. */
        fun kick(ctx: Context): Boolean {
            if (Box.state(ctx)?.optBoolean("on") != true) return false
            return send(ctx, ACTION_KICK, "")
        }

        fun stop(ctx: Context) {
            Reminders.hide(ctx, STOPPED_NOTE)
            off(ctx)
            ReviveAlarm.cancel(ctx)
            if (!running(ctx)) return
            try {
                ctx.startService(Intent(ctx, TrackService::class.java).setAction(ACTION_STOP))
            } catch (_: Throwable) {
                try {
                    ctx.stopService(Intent(ctx, TrackService::class.java))
                } catch (_: Throwable) {
                }
            }
        }

        private fun off(ctx: Context) {
            val s = Box.state(ctx) ?: return
            if (s.optBoolean("on")) Box.save(ctx, s.put("on", false))
        }

        /** Religa o gravador se havia um treino valendo (alarme, reinício do celular). */
        fun revive(ctx: Context, why: String): Boolean {
            val s = Box.state(ctx) ?: return false
            if (!s.optBoolean("on") || expired(ctx, s)) {
                ReviveAlarm.cancel(ctx)
                return false
            }
            // Se este religamento falhar, o alarme tenta de novo.
            ReviveAlarm.arm(ctx)
            if (send(ctx, ACTION_REVIVE, why)) return true
            // O Android não deixou religar com o app fechado: um toque resolve.
            Reminders.show(ctx, STOPPED_NOTE, "A gravação parou", "Toque para o treino continuar de onde estava.", urgent = true)
            return false
        }

        /** Tempo demais parado: deixa de valer e avisa, em vez de voltar a gravar do nada. */
        private fun expired(ctx: Context, s: JSONObject): Boolean {
            val now = System.currentTimeMillis()
            val until = s.optLong("until")
            val fresh = now - lastSeen(ctx, s) <= STALE_MS && now - s.optLong("startedAt") < MAX_MS
            if (fresh && (until == 0L || now <= until)) return false
            Box.save(ctx, s.put("on", false).put("stale", true))
            if (until == 0L) {
                Reminders.show(ctx, STOPPED_NOTE, "Seu treino foi interrompido", "Toque para continuar ou salvar o que foi gravado.", urgent = true)
            }
            return true
        }

        const val STOPPED_NOTE = 900
        const val TEST_NOTE = 901

        private fun lastSeen(ctx: Context, s: JSONObject): Long {
            val f = Box.log(ctx, s.optString("session"))
            return if (f.exists()) f.lastModified() else s.optLong("startedAt")
        }

        fun running(ctx: Context): Boolean = try {
            val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            @Suppress("DEPRECATION")
            am.getRunningServices(100).any { it.service.className == TrackService::class.java.name && it.pid != 0 }
        } catch (_: Throwable) {
            false
        }

        fun info(ctx: Context): Map<String, Any?> {
            val s = Box.state(ctx)
            val session = s?.optString("session") ?: ""
            return mapOf(
                "on" to (s?.optBoolean("on") ?: false),
                "stale" to (s?.optBoolean("stale") ?: false),
                "session" to session,
                "startedAt" to (s?.optLong("startedAt") ?: 0L),
                "until" to (s?.optLong("until") ?: 0L),
                "lastSeen" to (if (s == null) 0L else lastSeen(ctx, s)),
                "dir" to Box.dir(ctx).absolutePath,
                "running" to running(ctx),
            )
        }

        private fun send(ctx: Context, action: String, why: String): Boolean = try {
            val i = Intent(ctx, TrackService::class.java).setAction(action).putExtra(EXTRA_WHY, why)
            // O que o app já está mostrando na notificação, para ela não piscar.
            if (action == ACTION_START) RunNotification.bundle()?.let { i.putExtra(EXTRA_NOTE, it) }
            ctx.startForegroundService(i)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private lateinit var thread: HandlerThread
    private lateinit var h: Handler
    private val lm by lazy { getSystemService(Context.LOCATION_SERVICE) as LocationManager }
    private val pm by lazy { getSystemService(Context.POWER_SERVICE) as PowerManager }
    private var wake: PowerManager.WakeLock? = null

    // Daqui até "app": só mexidos na thread do gravador.
    private var session = ""
    private var title = ""
    private var until = 0L
    private var out: FileOutputStream? = null
    private var ticks = 0
    private var fixes = 0L
    private var lastFix = 0L
    private var lastGps = 0L
    private var lastKick = 0L
    private var kicks = 0
    private var lost = false
    private var buzzed = false
    private var revived = false
    private var asked = false
    private var fusedOn = false
    private var fusedAt = 0L
    private var lastSat = 0L
    private var satUsed = 0
    private var satSeen = 0
    private var saver = 0
    private var located = true
    private var meters = 0.0
    private var good: Location? = null
    private var listening = false

    // Processo do app (telas e voz), mantido vivo por este serviço.
    private var bound = false
    private var appLost = false

    @Volatile private var appAlive = false
    @Volatile private var appGoneAt = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        thread = HandlerThread("pace-gps", Process.THREAD_PRIORITY_FOREGROUND).apply { start() }
        h = Handler(thread.looper)
    }

    // Só mexidos na thread principal.
    private val main = Handler(Looper.getMainLooper())
    private var front = NONE
    private var lastId = 0

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastId = startId
        // Sem intenção nenhuma, foi o Android que religou o gravador depois de encerrá-lo.
        val action = intent?.action ?: ACTION_REVIVE
        val why = if (intent == null) "o Android religou" else intent.getStringExtra(EXTRA_WHY) ?: ""
        val s = Box.state(this)
        if (action != ACTION_STOP && front != FULL) front = goForeground(s, intent?.getBundleExtra(EXTRA_NOTE))
        if (action == ACTION_STOP || s == null || !s.optBoolean("on") || (action == ACTION_REVIVE && expired(this, s))) {
            h.post { quit() }
            return START_NOT_STICKY
        }
        val ok = front != NONE
        h.post { open(s, action, why, ok) }
        return START_STICKY
    }

    private fun goForeground(s: JSONObject?, note: Bundle?): Int {
        val n = if (note != null) {
            RunNotification.build(applicationContext, RunNotification.args(note))
        } else {
            RunNotification.recorder(applicationContext, s?.optString("title") ?: "", s?.optLong("until") ?: 0L, null)
        }
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(RunNotification.ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(RunNotification.ID, n)
            }
            return FULL
        } catch (_: Throwable) {
        }
        // Android 14+, religado sem a permissão "o tempo todo": entra sem o GPS (senão o
        // sistema derruba o gravador) e pede um toque para tê-lo de volta.
        if (Build.VERSION.SDK_INT >= 34) {
            try {
                startForeground(RunNotification.ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
                return BLIND
            } catch (_: Throwable) {
            }
        }
        return NONE
    }

    // -----------------------------------------------------------------------
    // Gravação
    // -----------------------------------------------------------------------

    private fun open(s: JSONObject, action: String, why: String, front: Boolean) {
        val id = s.optString("session")
        val now = SystemClock.elapsedRealtime()
        if (id == session) {
            // Já estava gravando: só confere o GPS se ele estiver calado.
            if (action != ACTION_REVIVE && now - lastFix > 5_000 && !searching(now)) request("pedido do app")
            return
        }
        if (session.isNotEmpty()) event("fim", "Outra gravação começou")
        closeFile()
        session = id
        title = s.optString("title")
        until = s.optLong("until")
        out = Box.append(this, id)
        ticks = 0
        fixes = 0
        lastFix = now
        lastGps = now
        kicks = 0
        lost = false
        revived = action != ACTION_START
        asked = false
        meters = 0.0
        good = null
        when (action) {
            ACTION_REVIVE -> event("religado", "Gravador religado ($why)")
            ACTION_KICK -> event("religado", "Gravador religado (pedido do app)")
            else -> event("inicio", "Gravador ligado")
        }
        if (!front) event("fundo", "O Android ainda não deixou o gravador em primeiro plano")
        holdWake()
        listenSystem()
        bindApp()
        checkSaver(first = true)
        checkLocated(first = true)
        request(null)
        h.removeCallbacks(tick)
        h.postDelayed(tick, TICK)
        // Sem primeiro plano o Android pode calar o GPS: tenta de novo já.
        ReviveAlarm.arm(this, if (front) ReviveAlarm.WAIT else 5_000L)
    }

    private fun always() = Build.VERSION.SDK_INT < 29 ||
        checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED

    /** O GPS está ligado e procurando (mesmo que ainda sem posição). */
    private fun searching(now: Long) = now - lastSat < 4_000

    private val gps = object : LocationListener {
        override fun onLocationChanged(l: Location) = onFix(l, "gps")

        @Deprecated("API antiga")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {
        }
        override fun onProviderEnabled(provider: String) = checkLocated(false)
        override fun onProviderDisabled(provider: String) = checkLocated(false)
    }

    private val second = object : LocationListener {
        override fun onLocationChanged(l: Location) = onFix(l, "reserva")

        @Deprecated("API antiga")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {
        }
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
    }

    private val sky = object : GnssStatus.Callback() {
        override fun onSatelliteStatusChanged(s: GnssStatus) {
            lastSat = SystemClock.elapsedRealtime()
            satSeen = s.satelliteCount
            satUsed = (0 until s.satelliteCount).count { s.usedInFix(it) }
        }
    }

    @SuppressLint("MissingPermission")
    private fun request(why: String?) {
        lastKick = SystemClock.elapsedRealtime()
        if (why != null) event("pedido", "GPS pedido de novo ($why)")
        try {
            lm.removeUpdates(gps)
        } catch (_: Throwable) {
        }
        try {
            if (lm.allProviders.contains(LocationManager.GPS_PROVIDER)) {
                if (Build.VERSION.SDK_INT >= 31) {
                    lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, everySecond(), Executor { h.post(it) }, gps)
                } else {
                    lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 0f, gps, thread.looper)
                }
            }
        } catch (e: Throwable) {
            event("erro", "GPS negado (${e.javaClass.simpleName})")
        }
        if (!listening) {
            listening = true
            try {
                lm.registerGnssStatusCallback(sky, h)
            } catch (_: Throwable) {
            }
        }
        if (fusedOn) fused(true, again = true)
    }

    /**
     * Uma posição por segundo. O mínimo de meio segundo é a folga: sem ela o Android 14
     * joga fora as que chegam um tiquinho antes da hora e a gravação cai para uma a cada 2 s.
     */
    @SuppressLint("NewApi")
    private fun everySecond() = LocationRequest.Builder(1000L)
        .setQuality(LocationRequest.QUALITY_HIGH_ACCURACY)
        .setMinUpdateIntervalMillis(500L)
        .build()

    /** Fonte reserva do Android 12+ (junta GPS, Wi-Fi e torres): entra quando o GPS se cala. */
    @SuppressLint("MissingPermission")
    private fun fused(on: Boolean, again: Boolean = false) {
        if (Build.VERSION.SDK_INT < 31 || (on == fusedOn && !again)) return
        try {
            lm.removeUpdates(second)
            if (on) {
                if (!lm.allProviders.contains(LocationManager.FUSED_PROVIDER)) return
                lm.requestLocationUpdates(LocationManager.FUSED_PROVIDER, everySecond(), Executor { h.post(it) }, second)
            }
            if (on && !fusedOn) fusedAt = SystemClock.elapsedRealtime()
            fusedOn = on
            if (!again) event("reserva", if (on) "Fonte reserva ligada" else "Fonte reserva desligada")
        } catch (_: Throwable) {
        }
    }

    private fun onFix(l: Location, from: String) {
        if (session.isEmpty()) return
        val now = SystemClock.elapsedRealtime()
        val silent = now - lastFix
        fixes++
        lastFix = now
        if (from == "gps") lastGps = now
        if (lost) {
            lost = false
            event("gps_volta", "GPS de volta depois de ${silent / 1000} s")
        }
        if (asked) {
            asked = false
            Reminders.hide(this, STOPPED_NOTE)
        }
        val b = StringBuilder(150)
        b.append("F,").append(System.currentTimeMillis()).append(',').append(l.time)
            .append(',').append(String.format(Locale.US, "%.7f,%.7f", l.latitude, l.longitude))
            .append(',').append(if (l.hasAccuracy()) l.accuracy else 0f)
            .append(',')
        if (l.hasAltitude()) b.append(String.format(Locale.US, "%.1f", l.altitude))
        b.append(',')
        if (l.hasVerticalAccuracy()) b.append(l.verticalAccuracyMeters)
        b.append(',')
        if (l.hasSpeed()) b.append(l.speed)
        b.append(',')
        if (l.hasSpeedAccuracy()) b.append(l.speedAccuracyMetersPerSecond)
        b.append(',')
        if (l.hasBearing()) b.append(l.bearing)
        b.append(',').append(from).append(',')
        b.append(if (if (Build.VERSION.SDK_INT >= 31) l.isMock else @Suppress("DEPRECATION") l.isFromMockProvider) 1 else 0)
        write(b.toString())
        roughDistance(l)
    }

    /** Distância aproximada, só para a notificação enquanto o app estiver fora do ar. */
    private fun roughDistance(l: Location) {
        if (!l.hasAccuracy() || l.accuracy > 25f) return
        val g = good
        if (g == null) {
            good = l
            return
        }
        val d = g.distanceTo(l)
        if (d < max(3f, l.accuracy * 0.4f)) return
        val dt = (l.elapsedRealtimeNanos - g.elapsedRealtimeNanos) / 1e9
        if (dt > 0 && d / dt < 25) meters += d
        good = l
    }

    private fun write(line: String) {
        try {
            out?.write((line + "\n").toByteArray())
        } catch (_: Throwable) {
        }
    }

    private fun event(code: String, text: String) {
        write("E,${System.currentTimeMillis()},$code,${text.replace('\n', ' ')}")
    }

    private fun closeFile() {
        try {
            out?.fd?.sync()
            out?.close()
        } catch (_: Throwable) {
        }
        out = null
    }

    // -----------------------------------------------------------------------
    // Vigia
    // -----------------------------------------------------------------------

    private val tick = object : Runnable {
        override fun run() {
            h.postDelayed(this, TICK)
            try {
                watch()
            } catch (_: Throwable) {
            }
        }
    }

    private fun watch() {
        ticks++
        val s = Box.state(this)
        if (s == null || !s.optBoolean("on") || s.optString("session") != session) {
            quit()
            return
        }
        val wall = System.currentTimeMillis()
        if (until > 0 && wall >= until) {
            Box.save(this, s.put("on", false).put("done", true))
            Buzz.done(this)
            Reminders.show(this, TEST_NOTE, "Teste concluído", "Toque para ver como o PACE se saiu com a tela apagada.", action = "br.com.julio.pace.OPEN_TEST", urgent = true)
            quit()
            return
        }
        if (wall - s.optLong("startedAt") >= MAX_MS && expired(this, s)) {
            quit()
            return
        }
        val now = SystemClock.elapsedRealtime()
        val silent = now - lastFix
        if (silent >= 8_000) {
            fused(true)
        } else if (fusedOn && now - lastGps < 3_000 && now - fusedAt > 60_000) {
            fused(false)
        }
        if (silent >= 20_000 && !lost) {
            lost = true
            event("gps_mudo", if (searching(now)) "Sem posição há ${silent / 1000} s ($satSeen satélites à vista)" else "GPS desligado há ${silent / 1000} s")
        }
        // Com o app fora do ar não há voz: vibra para avisar que algo parou.
        if (silent >= 60_000 && !buzzed && !appAlive && until == 0L) {
            buzzed = true
            Buzz.warn(this)
        }
        // Procurando, o GPS está trabalhando (é só sinal fraco): insiste pouco.
        // Desligado, foi cortado: insiste mais.
        val mute = now - lastGps
        val wait = if (searching(now)) 120_000L else min(12_000L * (1 + kicks), 60_000L)
        if (mute >= 12_000 && now - lastKick >= wait) {
            kicks++
            request("${mute / 1000} s sem posição")
        }
        if (mute < 5_000) kicks = 0
        if (silent < 5_000) buzzed = false
        // Religado sem a permissão "o tempo todo", o Android liga o gravador mas não
        // devolve o GPS: só abrir o app resolve.
        if (revived && !asked && silent >= 15_000 && !searching(now) && !always()) {
            asked = true
            event("toque", "Sem a permissão \"o tempo todo\", o GPS só volta ao abrir o app")
            Reminders.show(this, STOPPED_NOTE, "O GPS do treino parou", "Toque para ele voltar. O tempo continua contando.", urgent = true)
        }
        if (ticks % 2 == 0) beat(silent)
        if (ticks % 6 == 0) {
            try {
                out?.fd?.sync()
            } catch (_: Throwable) {
            }
            ReviveAlarm.arm(this)
        }
        // App fora do ar: a notificação fica por conta do gravador, que insiste em trazê-lo de volta.
        if (!appAlive && now - appGoneAt > 15_000) {
            if (ticks % 2 == 0) RunNotification.post(this, RunNotification.recorder(this, title, until, meters))
            if (now - appGoneAt > 60_000) {
                unbindApp()
                bindApp()
            }
        }
    }

    private fun beat(silent: Long) {
        val bat = try {
            (getSystemService(Context.BATTERY_SERVICE) as BatteryManager).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        } catch (_: Throwable) {
            -1
        }
        if (!searching(SystemClock.elapsedRealtime())) {
            satSeen = -1
            satUsed = 0
        }
        fun n(b: Boolean) = if (b) 1 else 0
        write("B,${System.currentTimeMillis()},$fixes,$silent,$satUsed,$satSeen,${n(pm.isInteractive)},$bat,$saver,${n(appAlive)},${n(located)},${n(fusedOn)}")
    }

    /** 0 = economia desligada; 10 + modo de localização quando ligada. */
    private fun checkSaver(first: Boolean) {
        val v = if (!pm.isPowerSaveMode) 0 else if (Build.VERSION.SDK_INT >= 28) 10 + pm.locationPowerSaveMode else 10
        if (v == saver && !first) return
        saver = v
        if (v == 0 && first) return
        event("economia", if (v == 0) "Economia de bateria desligada" else "Economia de bateria ligada (modo ${v - 10})")
    }

    private fun checkLocated(first: Boolean) {
        val on = try {
            if (Build.VERSION.SDK_INT >= 28) lm.isLocationEnabled else lm.isProviderEnabled(LocationManager.GPS_PROVIDER)
        } catch (_: Throwable) {
            true
        }
        if (on == located && !first) return
        val was = located
        located = on
        if (!on) event("localizacao", "Localização do celular desligada")
        if (on && !was) {
            event("localizacao", "Localização do celular ligada de novo")
            request(null)
        }
    }

    private val system = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            when (i.action) {
                PowerManager.ACTION_POWER_SAVE_MODE_CHANGED -> checkSaver(false)
                Intent.ACTION_SCREEN_OFF -> event("tela", "Tela apagada")
                Intent.ACTION_SCREEN_ON -> event("tela", "Tela acesa")
                else -> checkLocated(false)
            }
        }
    }
    private var hearing = false

    private fun listenSystem() {
        if (hearing) return
        hearing = true
        val f = IntentFilter().apply {
            addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
            addAction(LocationManager.PROVIDERS_CHANGED_ACTION)
            addAction(LocationManager.MODE_CHANGED_ACTION)
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
        }
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(system, f, null, h, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(system, f, null, h)
            }
        } catch (_: Throwable) {
            hearing = false
        }
    }

    @SuppressLint("WakelockTimeout")
    private fun holdWake() {
        if (wake?.isHeld == true) return
        try {
            wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "pace:gravador").apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Throwable) {
        }
    }

    // -----------------------------------------------------------------------
    // App (telas e voz)
    // -----------------------------------------------------------------------

    private val app = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, b: IBinder?) {
            appAlive = true
            h.post {
                if (appLost) event("app_volta", "App de volta")
                appLost = false
            }
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            appAlive = false
            appGoneAt = SystemClock.elapsedRealtime()
            h.post {
                appLost = true
                event("app_caiu", "O app foi encerrado; a gravação continua")
            }
        }
    }

    /**
     * Segura o processo do app junto deste serviço: a voz e os avisos seguem com a
     * tela apagada e, se o Android encerrar o app, ele mesmo o traz de volta.
     */
    private fun bindApp() {
        if (bound) return
        if (!appAlive) appGoneAt = SystemClock.elapsedRealtime()
        bound = try {
            bindService(Intent(this, EngineService::class.java), app, Context.BIND_AUTO_CREATE or Context.BIND_IMPORTANT)
        } catch (_: Throwable) {
            false
        }
    }

    private fun unbindApp() {
        if (!bound) return
        bound = false
        appAlive = false
        try {
            unbindService(app)
        } catch (_: Throwable) {
        }
    }

    /** App fechado na lista de recentes: alguns celulares derrubam tudo em seguida. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        h.post {
            if (session.isEmpty()) return@post
            event("recentes", "App fechado na lista de recentes; a gravação continua")
            ReviveAlarm.arm(this, 4_000L)
        }
        super.onTaskRemoved(rootIntent)
    }

    /** Desliga o GPS e solta tudo; [code] e [text] vão para o arquivo como último registro. */
    private fun letGo(code: String, text: String) {
        h.removeCallbacks(tick)
        for (l in listOf(gps, second)) {
            try {
                lm.removeUpdates(l)
            } catch (_: Throwable) {
            }
        }
        if (listening) {
            listening = false
            try {
                lm.unregisterGnssStatusCallback(sky)
            } catch (_: Throwable) {
            }
        }
        fusedOn = false
        if (hearing) {
            hearing = false
            try {
                unregisterReceiver(system)
            } catch (_: Throwable) {
            }
        }
        if (session.isNotEmpty()) event(code, text)
        closeFile()
        session = ""
        unbindApp()
        try {
            wake?.let { if (it.isHeld) it.release() }
        } catch (_: Throwable) {
        }
        wake = null
    }

    /** Fim da gravação. */
    private fun quit() {
        letGo("fim", "Gravador desligado")
        main.post {
            // Outro treino pode ter começado enquanto este terminava: aí o serviço fica.
            if (Box.state(this)?.optBoolean("on") == true) return@post
            ReviveAlarm.cancel(this)
            try {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } catch (_: Throwable) {
            }
            front = NONE
            stopSelf(lastId)
        }
    }

    override fun onDestroy() {
        // Com um treino valendo, o alarme de segurança continua armado e religa o gravador.
        h.post { letGo("derrubado", "O Android desligou o gravador") }
        thread.quitSafely()
        super.onDestroy()
    }
}

/**
 * Alarme de segurança: enquanto o gravador está vivo ele empurra o alarme para a
 * frente; se for derrubado, o alarme toca em até 70 s e o religa.
 */
object ReviveAlarm {
    const val WAIT = 70_000L

    private fun pending(ctx: Context) = PendingIntent.getBroadcast(
        ctx,
        7400,
        Intent(ctx, ReviveReceiver::class.java).setAction("br.com.julio.pace.track.ALARM"),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    fun arm(ctx: Context, wait: Long = WAIT) {
        try {
            val am = ctx.getSystemService(AlarmManager::class.java)
            val at = SystemClock.elapsedRealtime() + wait
            if (Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()) {
                am.setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, pending(ctx))
            } else {
                am.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, pending(ctx))
            }
        } catch (_: Throwable) {
        }
    }

    fun cancel(ctx: Context) {
        try {
            ctx.getSystemService(AlarmManager::class.java).cancel(pending(ctx))
        } catch (_: Throwable) {
        }
    }
}

class ReviveReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        TrackService.revive(context.applicationContext, "alarme de segurança")
    }
}

/** Vibração dos avisos (vale também com a tela apagada). */
object Buzz {
    fun warn(ctx: Context) = go(ctx, longArrayOf(0, 500, 200, 500))
    fun done(ctx: Context) = go(ctx, longArrayOf(0, 250, 150, 250, 150, 600))

    private fun go(ctx: Context, pattern: LongArray) {
        try {
            @Suppress("DEPRECATION")
            val v = ctx.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            val a = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
            @Suppress("DEPRECATION")
            v.vibrate(VibrationEffect.createWaveform(pattern, -1), a)
        } catch (_: Throwable) {
        }
    }
}
