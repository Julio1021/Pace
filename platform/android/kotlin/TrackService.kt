package br.com.julio.pace

import android.annotation.SuppressLint
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager

/**
 * Gravação do GPS feita pelo próprio Android, num serviço em primeiro plano.
 *
 * O serviço é ligado uma única vez, com o app aberto, e fica de pé até o fim
 * do treino — com a tela apagada ou o app em segundo plano. As posições ficam
 * guardadas aqui e o app (Flutter) busca o que chegou a cada segundo; se o
 * Android congelar o app por um tempo, nada se perde: ele busca tudo depois.
 */
class TrackService : Service(), LocationListener {

    companion object {
        const val ACTION_START = "br.com.julio.pace.track.START"
        const val ACTION_KICK = "br.com.julio.pace.track.KICK"
        const val ACTION_STOP = "br.com.julio.pace.track.STOP"
        private const val MAX_BUFFER = 40000

        @Volatile var running = false
            private set
        @Volatile var provider = ""
            private set
        @Volatile var lastFixAt = 0L
            private set
        @Volatile var fixes = 0L
            private set

        private val buffer = ArrayList<Map<String, Any?>>()

        /** Entrega (e esquece) as posições que chegaram desde a última busca. */
        fun drain(): List<Map<String, Any?>> = synchronized(buffer) {
            val out = ArrayList(buffer)
            buffer.clear()
            out
        }

        fun status(): Map<String, Any?> = mapOf(
            "running" to running,
            "provider" to provider,
            "fixes" to fixes,
            "lastFixAgoMs" to if (lastFixAt == 0L) null else System.currentTimeMillis() - lastFixAt,
            "buffered" to synchronized(buffer) { buffer.size },
        )

        /** Liga o serviço. Precisa ser chamado com o app aberto (regra do Android 12+). */
        fun start(ctx: Context): Boolean = send(ctx, ACTION_START, foreground = true)

        /** Refaz o pedido de posições, trocando de provedor. Pode ser chamado em segundo plano. */
        fun kick(ctx: Context): Boolean = if (running) send(ctx, ACTION_KICK, foreground = false) else false

        fun stop(ctx: Context): Boolean {
            if (!running) {
                synchronized(buffer) { buffer.clear() }
                return true
            }
            return send(ctx, ACTION_STOP, foreground = false)
        }

        private fun send(ctx: Context, action: String, foreground: Boolean): Boolean = try {
            val i = Intent(ctx, TrackService::class.java).setAction(action)
            if (foreground && Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var wake: PowerManager.WakeLock? = null
    private var useGps = true

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                shutdown()
                return START_NOT_STICKY
            }
            ACTION_KICK -> {
                if (running) {
                    useGps = !useGps || !hasFused()
                    request()
                }
                return START_STICKY
            }
            else -> {
                if (!goForeground()) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                if (!running) {
                    running = true
                    fixes = 0
                    lastFixAt = 0
                    useGps = true
                    synchronized(buffer) { buffer.clear() }
                    acquireWake()
                    request()
                }
            }
        }
        return START_STICKY
    }

    private fun goForeground(): Boolean = try {
        val n = RunNotification.build(applicationContext, RunNotification.lastArgs)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(RunNotification.ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            startForeground(RunNotification.ID, n)
        }
        true
    } catch (_: Throwable) {
        false
    }

    private fun hasFused() = Build.VERSION.SDK_INT >= 31

    @SuppressLint("MissingPermission")
    private fun request() {
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        try {
            lm.removeUpdates(this)
        } catch (_: Throwable) {
        }
        val wanted = if (useGps) LocationManager.GPS_PROVIDER else "fused"
        val p = when {
            wanted == "fused" && hasFused() && lm.allProviders.contains("fused") -> "fused"
            lm.allProviders.contains(LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
            else -> LocationManager.NETWORK_PROVIDER
        }
        provider = p
        try {
            lm.requestLocationUpdates(p, 1000L, 0f, this, Looper.getMainLooper())
        } catch (_: Throwable) {
            provider = "erro"
        }
    }

    override fun onLocationChanged(l: Location) {
        fixes++
        lastFixAt = System.currentTimeMillis()
        val m = HashMap<String, Any?>()
        m["latitude"] = l.latitude
        m["longitude"] = l.longitude
        m["timestamp"] = l.time
        m["accuracy"] = if (l.hasAccuracy()) l.accuracy.toDouble() else 0.0
        m["altitude"] = if (l.hasAltitude()) l.altitude else 0.0
        m["altitude_accuracy"] = if (Build.VERSION.SDK_INT >= 26 && l.hasVerticalAccuracy()) l.verticalAccuracyMeters.toDouble() else 0.0
        m["heading"] = if (l.hasBearing()) l.bearing.toDouble() else 0.0
        m["heading_accuracy"] = if (Build.VERSION.SDK_INT >= 26 && l.hasBearingAccuracy()) l.bearingAccuracyDegrees.toDouble() else 0.0
        m["speed"] = if (l.hasSpeed()) l.speed.toDouble() else 0.0
        m["speed_accuracy"] = if (Build.VERSION.SDK_INT >= 26 && l.hasSpeedAccuracy()) l.speedAccuracyMetersPerSecond.toDouble() else 0.0
        m["is_mocked"] = if (Build.VERSION.SDK_INT >= 31) l.isMock else @Suppress("DEPRECATION") l.isFromMockProvider
        m["provider"] = provider
        synchronized(buffer) {
            if (buffer.size >= MAX_BUFFER) buffer.removeAt(0)
            buffer.add(m)
        }
    }

    @Deprecated("API antiga")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
    override fun onProviderEnabled(provider: String) {}
    override fun onProviderDisabled(provider: String) {}

    @SuppressLint("WakelockTimeout")
    private fun acquireWake() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "pace:track").apply {
                setReferenceCounted(false)
                acquire(8 * 60 * 60 * 1000L)
            }
        } catch (_: Throwable) {
        }
    }

    private fun shutdown() {
        running = false
        try {
            (getSystemService(Context.LOCATION_SERVICE) as LocationManager).removeUpdates(this)
        } catch (_: Throwable) {
        }
        try {
            wake?.let { if (it.isHeld) it.release() }
        } catch (_: Throwable) {
        }
        wake = null
        synchronized(buffer) { buffer.clear() }
        try {
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
        } catch (_: Throwable) {
        }
        stopSelf()
    }

    override fun onDestroy() {
        if (running) shutdown()
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }
}
