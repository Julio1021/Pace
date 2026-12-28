package br.com.julio.pace

import android.content.Context
import android.os.Process
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile

/**
 * Arquivos da gravação ("caixa-preta").
 *
 * Cada treino tem um arquivo de texto com uma linha por posição, escrita no
 * instante em que ela chega. O "estado.json" diz qual treino está valendo e
 * sobrevive ao app ser fechado e ao celular reiniciar.
 */
object Box {
    fun dir(ctx: Context): File = File(ctx.filesDir, "gps").apply { mkdirs() }

    fun log(ctx: Context, session: String) = File(dir(ctx), "$session.log")

    /** Abre o arquivo para continuar; se a última linha ficou pela metade, fecha ela antes. */
    fun append(ctx: Context, session: String): FileOutputStream? = try {
        val f = log(ctx, session)
        val broken = f.length() > 0 && RandomAccessFile(f, "r").use {
            it.seek(f.length() - 1)
            it.read() != '\n'.code
        }
        FileOutputStream(f, true).also { if (broken) it.write('\n'.code) }
    } catch (_: Throwable) {
        null
    }

    private fun stateFile(ctx: Context) = File(dir(ctx), "estado.json")

    fun state(ctx: Context): JSONObject? = try {
        val f = stateFile(ctx)
        if (f.exists()) JSONObject(f.readText()) else null
    } catch (_: Throwable) {
        null
    }

    /** Troca o estado de uma vez só: quem lê nunca encontra o arquivo pela metade. */
    @Synchronized
    fun save(ctx: Context, s: JSONObject) {
        try {
            val tmp = File(dir(ctx), "estado.${Process.myPid()}.tmp")
            FileOutputStream(tmp).use {
                it.write(s.toString().toByteArray())
                it.fd.sync()
            }
            if (!tmp.renameTo(stateFile(ctx))) {
                stateFile(ctx).writeText(s.toString())
                tmp.delete()
            }
        } catch (_: Throwable) {
        }
    }

    /** Apaga as gravações antigas, menos as [keep] mais novas. */
    fun clean(ctx: Context, keep: Int = 4) {
        try {
            dir(ctx).listFiles { f -> f.name.endsWith(".log") }
                ?.sortedByDescending { it.lastModified() }
                ?.drop(keep)
                ?.forEach { it.delete() }
        } catch (_: Throwable) {
        }
    }
}
