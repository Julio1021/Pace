package br.com.julio.pace

import android.app.Activity
import android.os.Bundle
import android.widget.FrameLayout

/** Só no teste do emulador: mostra o widget da tela inicial como o lançador do Android o monta. */
class VitrineDoWidget : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val d = resources.displayMetrics.density
        val root = FrameLayout(this)
        root.setBackgroundColor(0xFF6E7F88.toInt())
        val lp = FrameLayout.LayoutParams((320 * d).toInt(), (172 * d).toInt())
        lp.topMargin = (90 * d).toInt()
        lp.leftMargin = (20 * d).toInt()
        root.addView(PaceWidget.views(this).apply(applicationContext, root), lp)
        setContentView(root)
    }
}
