package br.com.julio.pace

import android.content.Context
import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/** A tela. O app que ela mostra vive em [Engine], que pode continuar sem ela durante um treino. */
class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Bridge.keep(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        Bridge.keep(intent)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        Engine.enter(this)
        return Engine.get(context)
    }

    // Quem decide se o app acaba junto com a tela é o Engine.
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun shouldRestoreAndSaveState(): Boolean = false

    override fun onDestroy() {
        super.onDestroy()
        Engine.leave(this, isChangingConfigurations)
    }
}
