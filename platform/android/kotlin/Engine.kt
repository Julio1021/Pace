package br.com.julio.pace

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Binder
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * O app em si (telas, contas e voz), um por processo.
 *
 * Fora de treino ele nasce e morre com a tela, como sempre. Durante um treino
 * fica vivo mesmo com o app fechado na lista de recentes e, se o Android
 * encerrar o processo, o gravador o traz de volta, sem tela nenhuma.
 *
 * Abrir o app de novo sempre começa do zero, também no meio de um treino: o que
 * vinha trabalhando sem tela dá lugar a um novo, que continua dos dados salvos.
 * Assim uma tela que tenha travado nunca volta travada.
 *
 * Tudo aqui roda na thread principal.
 */
object Engine {
    private var engine: FlutterEngine? = null
    private var owner: MainActivity? = null

    /** A tela está só sendo refeita pelo Android (idioma, tamanho da fonte). */
    private var remaking = false

    /** O gravador está segurando o app (há um treino valendo). */
    var held = false

    private val main = Handler(Looper.getMainLooper())

    fun get(ctx: Context): FlutterEngine {
        engine?.let { return it }
        val app = ctx.applicationContext
        val e = FlutterEngine(app)
        engine = e
        Bridge.attach(app, e)
        e.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        return e
    }

    /** O motor para a tela [a], que está nascendo. */
    fun forScreen(a: MainActivity): FlutterEngine {
        if (owner == null && !remaking) end()
        owner = a
        remaking = false
        return get(a)
    }

    /** A tela [a] foi destruída. */
    fun leave(a: MainActivity, coming: Boolean) {
        if (owner !== a) return
        owner = null
        remaking = coming
        if (!coming) release()
    }

    /** Sem tela e sem treino não há por que continuar. */
    fun release() {
        if (owner == null && !held && !remaking) end()
    }

    private fun end() {
        engine?.destroy()
        engine = null
        Bridge.channel = null
    }

    fun later(ms: Long, run: () -> Unit) {
        main.postDelayed({ run() }, ms)
    }
}

/**
 * O gravador se prende a este serviço enquanto grava: é o que mantém o processo
 * do app vivo com a tela apagada e o que faz o Android recriá-lo se cair.
 */
class EngineService : Service() {
    private val binder = Binder()

    override fun onBind(intent: Intent?): IBinder = binder

    override fun onCreate() {
        super.onCreate()
        Engine.held = true
        try {
            Engine.get(this)
        } catch (_: Throwable) {
            // Sem o app, a gravação continua: o arquivo é lido quando ele abrir.
        }
    }

    override fun onDestroy() {
        Engine.held = false
        val app = applicationContext
        if (Box.state(app)?.optBoolean("on") == true) {
            // Foi o gravador que caiu no meio de um treino. Este processo tenta
            // religá-lo e só se despede se ele não voltar.
            Engine.later(1_500) { if (!Engine.held) TrackService.revive(app, "app") }
            Engine.later(180_000) { Engine.release() }
        } else {
            Engine.release()
        }
        super.onDestroy()
    }
}
