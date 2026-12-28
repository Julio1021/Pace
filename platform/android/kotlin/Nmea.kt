package br.com.julio.pace

import java.time.LocalDateTime
import java.time.ZoneOffset
import kotlin.math.floor

/**
 * Lê as frases NMEA, o texto que o próprio chip do GPS escreve a cada segundo:
 * a GGA traz a altitude e a RMC fecha o segundo com posição, velocidade e data.
 */
class Nmea {
    /** [alt] sobre o elipsoide, como o Android informa (NaN sem ela); [speed] em m/s, negativa sem ela. */
    class Fix(val time: Long, val lat: Double, val lon: Double, val alt: Double, val speed: Float, val bearing: Float, val hdop: Float)

    private var alt = Double.NaN
    private var hdop = 0f
    private var last = 0L

    /** Uma frase por vez. Devolve a posição quando ela completa um segundo novo. */
    fun read(line: String): Fix? {
        val s = line.trim()
        val star = s.lastIndexOf('*')
        if (s.length < 12 || s[0] != '$' || star < 0 || s.length < star + 3) return null
        val sum = s.substring(1, star).fold(0) { a, c -> a xor c.code }
        if (sum != s.substring(star + 1, star + 3).toIntOrNull(16)) return null
        val f = s.substring(1, star).split(',')
        return when (f[0].takeLast(3)) {
            "GGA" -> {
                if (f.size > 11 && f[6] != "" && f[6] != "0") {
                    alt = (f[9].toDoubleOrNull() ?: Double.NaN) + (f[11].toDoubleOrNull() ?: 0.0)
                    hdop = f[8].toFloatOrNull() ?: 0f
                }
                null
            }
            "RMC" -> rmc(f)
            else -> null
        }
    }

    private fun rmc(f: List<String>): Fix? {
        // Modo N = sem posição, E = só estimada.
        if (f.size < 10 || f[2] != "A" || (f.size > 12 && (f[12] == "N" || f[12] == "E"))) return null
        val t = utc(f[9], f[1]) ?: return null
        if (t == last) return null
        val lat = degrees(f[3], f[4] == "S") ?: return null
        val lon = degrees(f[5], f[6] == "W") ?: return null
        last = t
        val knots = f[7].toFloatOrNull()
        return Fix(t, lat, lon, alt, if (knots == null) -1f else knots * 0.514444f, f[8].toFloatOrNull() ?: -1f, hdop)
    }

    /** "2248.1234" são 22 graus e 48,1234 minutos. */
    private fun degrees(v: String, negative: Boolean): Double? {
        val x = v.toDoubleOrNull() ?: return null
        val d = floor(x / 100)
        val r = d + (x - d * 100) / 60
        return if (negative) -r else r
    }

    /** Data "ddmmaa" e hora "hhmmss.sss". */
    private fun utc(date: String, time: String): Long? = try {
        val sec = time.substring(4).toDouble()
        LocalDateTime.of(
            2000 + date.substring(4, 6).toInt(), date.substring(2, 4).toInt(), date.substring(0, 2).toInt(),
            time.substring(0, 2).toInt(), time.substring(2, 4).toInt(),
        ).toInstant(ZoneOffset.UTC).toEpochMilli() + Math.round(sec * 1000)
    } catch (_: Throwable) {
        null
    }
}
