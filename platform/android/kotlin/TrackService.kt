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
import android.location.GnssMeasurementRequest
import android.location.GnssMeasurementsEvent
import android.location.GnssStatus
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.LocationRequest
import android.location.OnNmeaMessageListener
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
import kotlin.math.roundToInt

/**
 * Gravador do treino.
 *
 * Roda num processo só dele (":gps"), separado do resto do app, e escreve cada
 * posição direto na caixa-preta ([Box]). Se o app travar ou for fechado, a
 * gravação segue; se o próprio gravador for derrubado, o Android ou o alarme de
 * segurança ([ReviveAlarm]) o religa e ele continua no mesmo arquivo.
 *
 * O GPS trabalha em força total do começo ao fim: se o celular tentar deixá-lo
 * mais lento ou desligá-lo com a tela apagada, o gravador percebe e reage (ver
 * "Força total" e "Modo bolso").
 *
 * Linhas do arquivo (separadas por vírgula, hora em milissegundos):
 *   F  posição: chegou, hora do GPS, lat, lon, precisão, altitude, precisão da
 *      altitude, velocidade, precisão da velocidade, direção, fonte (gps, chip
 *      ou reserva), simulada
 *   B  batida a cada 10 s: posições até agora, silêncio do GPS (ms), satélites
 *      usados, satélites vistos (-1 = o GPS está desligado, nem procura), tela
 *      acesa, bateria, economia, app vivo, localização ligada, fonte reserva,
 *      força do sinal (dB-Hz), medidas brutas e cochilos do chip desde a última
 *      batida, degrau da insistência, sono do processador (ms), modo bolso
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

        /** Janela em que se mede o ritmo do GPS: o normal são 15 posições nela. */
        private const val WINDOW = 15_000L

        /** Este celular desliga o GPS quando a tela apaga (ver "Modo bolso"). */
        private const val CUTS = "corta"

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

    /**
     * Para os pedidos que passam direto ao chip e podem travar lá dentro do Android
     * (já aconteceu no Android 14 emulado): se travarem, a gravação nem percebe.
     */
    private lateinit var aside: HandlerThread
    private lateinit var x: Handler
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

    /** Última posição do satélite entregue pelo Android, lida do chip e que servia para o treino. */
    private var lastGps = 0L
    private var lastChip = 0L
    private var lastGood = 0L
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

    // Força total.
    private val pace = Pace(WINDOW)
    private val chipPace = Pace(WINDOW)
    private val words = Nmea()
    private var fullOn = false
    private var fullAt = 0L
    private var fullDrops = 0
    private var raws = 0
    private var naps = 0
    private var napCount = -1
    private var signal = 0f
    private var clearSince = 0L
    private var slow = 0
    private var force = 0
    private var forceAt = 0L
    private var chipOn = false
    private var chipAt = 0L
    private var gpsTime = 0L
    private var gpsAccuracy = 0f
    private var gpsSince = 0L
    private var sleepBase = 0L

    /** Só no teste do emulador (tool/emulador/roda.py): finge que o Android entrega uma posição em cada [hold]. */
    private var hold = 0
    private var held = 0
    private var samples = 0

    // Modo bolso.
    private var near: PowerManager.WakeLock? = null
    private var dim: PowerManager.WakeLock? = null
    private var pocketAt = 0L
    private var pocketWorks = false
    private var pocketFails = 0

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
        aside = HandlerThread("pace-chip").apply { start() }
        x = Handler(aside.looper)
    }

    // Só mexidos na thread principal.
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var front = NONE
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
            if (action != ACTION_REVIVE && mute(now) > 5_000 && !searching(now)) request("pedido do app")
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
        lastGps = now
        lastChip = 0
        lastGood = now
        kicks = 0
        lost = false
        revived = action != ACTION_START
        asked = false
        meters = 0.0
        good = null
        pace.clear()
        chipPace.clear()
        fullDrops = 0
        raws = 0
        naps = 0
        clearSince = 0
        slow = 0
        force = 0
        forceAt = 0
        gpsTime = 0
        gpsSince = 0
        sleepBase = asleep()
        pocketWorks = false
        pocketFails = 0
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
        full(true)
        h.removeCallbacks(tick)
        h.postDelayed(tick, TICK)
        // Sem primeiro plano o Android pode calar o GPS: tenta de novo já.
        ReviveAlarm.arm(this, if (front) ReviveAlarm.WAIT else 5_000L)
    }

    private fun always() = Build.VERSION.SDK_INT < 29 ||
        checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED

    /** O GPS está ligado e procurando (mesmo que ainda sem posição). */
    private fun searching(now: Long) = now - lastSat < 4_000

    /** Há quanto tempo não vem posição do satélite (a reserva não conta). */
    private fun mute(now: Long) = now - max(lastGps, lastChip)

    /** Tempo em que o processador esteve dormindo desde que o celular ligou. */
    private fun asleep() = SystemClock.elapsedRealtime() - SystemClock.uptimeMillis()

    private val gps = object : LocationListener {
        override fun onLocationChanged(l: Location) {
            if (hold <= 1 || ++held % hold == 0) onFix(l, "gps")
        }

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
            val now = SystemClock.elapsedRealtime()
            if (now - lastSat > 8_000) clearSince = 0
            lastSat = now
            satSeen = s.satelliteCount
            satUsed = (0 until satSeen).count { s.usedInFix(it) }
            val best = FloatArray(satSeen) { s.getCn0DbHz(it) }.apply { sort() }
            signal = if (satSeen < 4) 0f else (1..4).map { best[satSeen - it] }.sum() / 4
            // Quatro satélites em uso bastam para uma posição por segundo.
            if (satUsed < 4) clearSince = 0 else if (clearSince == 0L) clearSince = now
        }
    }

    /**
     * Pede as posições. O normal é desligar e ligar de novo, o que acorda um GPS
     * calado; [soft] só troca o pedido, sem mexer no que está funcionando.
     */
    @SuppressLint("MissingPermission")
    private fun request(why: String?, every: Long = 1000L, soft: Boolean = false) {
        lastKick = SystemClock.elapsedRealtime()
        if (why != null) event("pedido", "GPS pedido de novo ($why)")
        if (!soft) {
            try {
                lm.removeUpdates(gps)
            } catch (_: Throwable) {
            }
        }
        try {
            if (lm.allProviders.contains(LocationManager.GPS_PROVIDER)) {
                if (Build.VERSION.SDK_INT >= 31) {
                    lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, order(every), Executor { h.post(it) }, gps)
                } else {
                    lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, every, 0f, gps, thread.looper)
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

    /** Uma posição a cada [every] ms, com folga para não perder as que chegam um pouco antes da hora. */
    @SuppressLint("NewApi")
    private fun order(every: Long) = LocationRequest.Builder(every)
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
                lm.requestLocationUpdates(LocationManager.FUSED_PROVIDER, order(1000L), Executor { h.post(it) }, second)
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
        fixes++
        if (from != "reserva") {
            val quiet = mute(now)
            if (lost) {
                lost = false
                event("gps_volta", "GPS de volta depois de ${quiet / 1000} s")
            }
            if (from == "gps") {
                if (quiet >= 12_000 || gpsSince == 0L) gpsSince = now
                lastGps = now
                gpsTime = l.time
                gpsAccuracy = if (l.hasAccuracy()) l.accuracy else 0f
                pace.mark(now)
            } else {
                lastChip = now
                chipPace.mark(now)
            }
        }
        // Torre de celular a 800 m não segura um treino: só conta a reserva que serve.
        if (from != "reserva" || (l.hasAccuracy() && l.accuracy <= 20f)) lastGood = now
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
        hold = s.optInt("ensaio")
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
        val mute = mute(now)
        val silent = now - lastGood
        if (mute >= 8_000) {
            fused(true)
        } else if (fusedOn && mute < 3_000 && now - fusedAt > 60_000) {
            fused(false)
        }
        if (mute >= 20_000 && !lost) {
            lost = true
            event("gps_mudo", if (searching(now)) "GPS sem posição há ${mute / 1000} s ($satSeen satélites à vista)" else "GPS desligado há ${mute / 1000} s")
        }
        // Com o app fora do ar não há voz: vibra para avisar que algo parou.
        if (silent >= 60_000 && !buzzed && !appAlive && until == 0L) {
            buzzed = true
            Buzz.warn(this)
        }
        // Procurando, o GPS está trabalhando (é só sinal fraco): insiste pouco.
        // Desligado, foi cortado: insiste mais.
        val wait = if (searching(now)) 120_000L else min(12_000L * (1 + kicks), 60_000L)
        if (mute >= 12_000 && now - lastKick >= wait) {
            kicks++
            request("${mute / 1000} s sem posição")
        }
        if (mute < 5_000) kicks = 0
        if (silent < 5_000) buzzed = false
        keepStrong(now, mute)
        keepPace(now)
        keepLit(now, mute)
        // Religado sem a permissão "o tempo todo", o Android liga o gravador mas não
        // devolve o GPS: só abrir o app resolve.
        if (revived && !asked && mute >= 15_000 && !searching(now) && !always()) {
            asked = true
            event("toque", "Sem a permissão \"o tempo todo\", o GPS só volta ao abrir o app")
            Reminders.show(this, STOPPED_NOTE, "O GPS do treino parou", "Toque para ele voltar. O tempo continua contando.", urgent = true)
        }
        if (ticks % 2 == 0) beat(mute)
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

    private fun beat(mute: Long) {
        // Há celulares que soltam a trava por conta própria: segura de novo.
        holdWake()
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
        write(
            "B,${System.currentTimeMillis()},$fixes,$mute,$satUsed,$satSeen,${n(pm.isInteractive)},$bat,$saver,${n(appAlive)},${n(located)},${n(fusedOn)}," +
                "${signal.roundToInt()},$raws,$naps,$force,${asleep() - sleepBase},${n(dim != null)}"
        )
        raws = 0
        naps = 0
    }

    // -----------------------------------------------------------------------
    // Força total
    // -----------------------------------------------------------------------

    /**
     * Medidas brutas dos satélites. O conteúdo não interessa: enquanto alguém as
     * pede com rastreio completo, o chip não pode cochilar entre uma posição e
     * outra, que é como ele poupa energia com a tela apagada.
     */
    private val raw = object : GnssMeasurementsEvent.Callback() {
        override fun onGnssMeasurementsReceived(e: GnssMeasurementsEvent) {
            raws++
            // O contador do chip muda sempre que o rastreio foi interrompido.
            val n = e.clock.hardwareClockDiscontinuityCount
            if (napCount >= 0 && n != napCount) naps++
            napCount = n
        }
    }

    /** Liga o rastreio completo (Android 12+). Num aparelho sem ele, nada muda. */
    @SuppressLint("MissingPermission", "NewApi")
    private fun full(on: Boolean) {
        if (Build.VERSION.SDK_INT < 31 || on == fullOn) return
        fullOn = on
        fullAt = SystemClock.elapsedRealtime()
        napCount = -1
        x.post {
            try {
                if (on) {
                    val r = GnssMeasurementRequest.Builder().setFullTracking(true)
                    if (Build.VERSION.SDK_INT >= 33) r.setIntervalMillis(1000)
                    lm.registerGnssMeasurementsCallback(r.build(), Executor { h.post(it) }, raw)
                } else {
                    lm.unregisterGnssMeasurementsCallback(raw)
                }
            } catch (e: Throwable) {
                h.post { event("erro", "Força total negada (${e.javaClass.simpleName})") }
            }
        }
    }

    /**
     * Quatro minutos procurando sem achar posição nenhuma: tenta sem a força total,
     * para o caso de ser ela que atrapalha neste aparelho. Com o GPS de volta ao
     * ritmo ela retorna; na segunda vez, fica de fora até o fim.
     */
    private fun keepStrong(now: Long, mute: Long) {
        if (fullOn) {
            if (fullDrops < 2 && mute >= 240_000 && now - fullAt >= 240_000 && searching(now)) {
                fullDrops++
                full(false)
            }
        } else if (fullDrops < 2 && now - fullAt > 60_000 && pace.count(now) >= 12) {
            full(true)
        }
    }

    /**
     * Com satélites em uso, o GPS manda uma posição por segundo. Se vier bem menos
     * que isso não é o céu, é o celular poupando energia. Insiste, um degrau por
     * vez, até o ritmo voltar: pedido mais rápido, leitura direta do chip e, por
     * fim, GPS desligado e ligado de novo.
     */
    private fun keepPace(now: Long) {
        val got = pace.count(now)
        if (got >= 12) {
            slow = 0
            if (force > 0 && now - forceAt > 20_000) {
                force = 0
                event("ritmo", "GPS de volta a uma posição por segundo")
            }
            // O Android voltou a entregar tudo: não precisa mais ler o chip.
            if (chipOn && force == 0 && now - chipAt > 60_000) chip(false)
            return
        }
        // Há céu quando satélites de sobra estão em uso, ou quando as posições, mesmo
        // espaçadas, seguem chegando precisas. Se pararam de vez, o caso é outro.
        val inUse = searching(now) && clearSince > 0 && now - clearSince >= 20_000
        val sharp = gpsSince > 0 && now - gpsSince >= 20_000 && now - lastGps < 7_000 && gpsAccuracy > 0 && gpsAccuracy <= 15
        slow = if ((inUse || sharp) && got < 9) slow + 1 else 0
        if (slow < 2 || now - forceAt < 20_000) return
        // A leitura direta já dá conta: não mexe em mais nada.
        if (chipOn && chipPace.count(now) + got >= 9) return
        when {
            force == 0 -> {
                event("lento", "GPS lento: $got posições em 15 s, com $satUsed satélites em uso. Pedindo com mais força")
                request(null, every = 500L, soft = true)
            }
            force == 1 -> chip(true)
            force == 2 || now - forceAt > 180_000 -> request("ritmo lento", every = 500L)
            else -> return
        }
        force = min(force + 1, 3)
        forceAt = now
    }

    /** O texto que o chip escreve a cada segundo. Serve quando o Android segura as posições. */
    private val nmea = OnNmeaMessageListener { line, _ ->
        // No teste do emulador, guarda uma amostra do texto.
        if (hold > 1 && samples++ < 6) event("nmea", line.trim())
        val f = try {
            words.read(line)
        } catch (_: Throwable) {
            null
        }
        // Espera um pouco: se o Android entregar a mesma posição, ela vem mais completa.
        if (f != null) h.postDelayed({ if (chipOn && session.isNotEmpty() && f.time >= gpsTime + 400) onFix(fromChip(f), "chip") }, 350)
    }

    private fun fromChip(f: Nmea.Fix) = Location("chip").apply {
        time = f.time
        elapsedRealtimeNanos = SystemClock.elapsedRealtimeNanos()
        latitude = f.lat
        longitude = f.lon
        // O chip não diz a precisão em metros: vale a da última posição do Android.
        accuracy = if (gpsAccuracy > 0) gpsAccuracy else max(f.hdop * 5f, 5f)
        if (!f.alt.isNaN()) altitude = f.alt
        if (f.speed >= 0) speed = f.speed
        if (f.bearing >= 0) bearing = f.bearing
    }

    @SuppressLint("MissingPermission")
    private fun chip(on: Boolean) {
        if (on == chipOn) return
        chipOn = on
        chipAt = SystemClock.elapsedRealtime()
        event("chip", if (on) "Lendo o GPS direto do chip" else "Leitura direta do chip desligada")
        x.post {
            try {
                if (on) lm.addNmeaListener(nmea, h) else lm.removeNmeaListener(nmea)
            } catch (_: Throwable) {
            }
        }
    }

    // -----------------------------------------------------------------------
    // Modo bolso
    // -----------------------------------------------------------------------

    /**
     * Há celulares (e a economia de bateria de alguns) que desligam o GPS quando a
     * tela apaga, e pedido nenhum o traz de volta. Neles a tela fica acesa, bem
     * fraca, e é o sensor de proximidade que a apaga dentro do bolso: o Android
     * continua se achando acordado e o GPS segue ligado.
     */
    private fun keepLit(now: Long, mute: Long) {
        if (dim != null) {
            if (pocketWorks) {
                if (!pm.isInteractive && now - pocketAt > 10_000) pocket(true)
            } else if (mute < 4_000) {
                pocketWorks = true
                // Lembra para o próximo treino, menos quando a culpa é da economia de bateria.
                if (!saverCuts()) habits.edit().putBoolean(CUTS, true).apply()
                event("corta", "O celular desliga o GPS com a tela apagada: ela fica acesa, bem fraca")
            } else if (now - pocketAt > 40_000) {
                pocketFails++
                pocket(false)
                event("bolso", "Não era a tela: ela pode apagar de novo")
            } else if (now - lastKick > 8_000) {
                request("tela acesa")
            }
            return
        }
        if (pm.isInteractive || searching(now) || !located || front != FULL || pocketFails >= 2 || (revived && !always())) return
        // Sabendo que é a tela, age logo; sem saber, primeiro tenta só pedir de novo.
        val known = saverCuts() || habits.getBoolean(CUTS, false)
        if (mute >= (if (known) 10_000 else 30_000)) {
            event("bolso", "Acendendo a tela para ver se o GPS volta")
            lastKick = now
            pocket(true)
        }
    }

    /** O que já se sabe sobre este celular. */
    private val habits by lazy { getSharedPreferences("pace_gps", Context.MODE_PRIVATE) }

    /** A economia de bateria está num modo que desliga o GPS com a tela apagada. */
    private fun saverCuts() = saver == 11 || saver == 12 || saver == 14

    /** Acende a tela no mínimo e deixa o sensor de proximidade apagá-la. */
    @Suppress("DEPRECATION")
    @SuppressLint("WakelockTimeout")
    private fun pocket(on: Boolean) {
        try {
            dim?.release()
            // Dentro do bolso a tela só volta quando ele sair de lá.
            near?.release(PowerManager.RELEASE_FLAG_WAIT_FOR_NO_PROXIMITY)
        } catch (_: Throwable) {
        }
        dim = null
        near = null
        if (!on) return
        pocketAt = SystemClock.elapsedRealtime()
        try {
            // Sem o sensor, a tela acesa no bolso tocaria em tudo.
            if (!pm.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)) {
                pocketFails = 2
                return
            }
            near = pm.newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "pace:bolso").apply {
                setReferenceCounted(false)
                acquire()
            }
            dim = pm.newWakeLock(PowerManager.SCREEN_DIM_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP, "pace:tela").apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Throwable) {
            pocketFails = 2
        }
    }

    /** A tela apagou pelo botão: se este celular corta o GPS assim, volta ao modo bolso. */
    private fun onDark() {
        if (pocketWorks) h.postDelayed({ if (pocketWorks && session.isNotEmpty() && !pm.isInteractive) pocket(true) }, 1_500)
    }

    /** O celular foi desbloqueado: a tela volta a ser de quem o usa. */
    private fun onUnlock() {
        if (dim != null && SystemClock.elapsedRealtime() - pocketAt > 5_000) pocket(false)
    }

    /** 0 = economia desligada; 10 + modo de localização quando ligada. */
    private fun checkSaver(first: Boolean) {
        val v = if (!pm.isPowerSaveMode) 0 else if (Build.VERSION.SDK_INT >= 28) 10 + pm.locationPowerSaveMode else 10
        if (v == saver && !first) return
        saver = v
        if (v == 0 && pocketWorks) {
            // Era a economia que cortava o GPS: a tela já pode apagar.
            pocketWorks = false
            pocket(false)
        }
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
                Intent.ACTION_SCREEN_OFF -> {
                    event("tela", "Tela apagada")
                    onDark()
                }
                Intent.ACTION_SCREEN_ON -> event("tela", "Tela acesa")
                Intent.ACTION_USER_PRESENT -> onUnlock()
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
            addAction(Intent.ACTION_USER_PRESENT)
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

    /** Mantém o processador acordado. Pedir de novo não acumula: só garante que vale. */
    @SuppressLint("WakelockTimeout")
    private fun holdWake() {
        try {
            val w = wake ?: pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "pace:gravador").apply { setReferenceCounted(false) }
            wake = w
            w.acquire()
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
        full(false)
        chip(false)
        pocketWorks = false
        pocket(false)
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
        h.post {
            letGo("derrubado", "O Android desligou o gravador")
            aside.quitSafely()
        }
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

/** Quantas posições chegaram nos últimos [span] ms. */
private class Pace(private val span: Long) {
    private val at = LongArray(64)
    private var next = 0

    init {
        clear()
    }

    fun mark(now: Long) {
        at[next] = now
        next = (next + 1) % at.size
    }

    fun count(now: Long) = at.count { now - it < span }

    fun clear() = at.fill(-span)
}
