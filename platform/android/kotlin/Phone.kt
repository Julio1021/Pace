package br.com.julio.pace

import android.app.ActivityManager
import android.app.AlarmManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings

/** O que este celular faz com os apps em segundo plano, e os atalhos para ajustar. */
object Phone {
    /** Gerenciador da MediaTek que encerra apps em segundo plano. */
    private const val DURASPEED = "com.mediatek.duraspeed"

    fun power(ctx: Context): Map<String, Any?> {
        val pm = ctx.getSystemService(PowerManager::class.java)
        val am = ctx.getSystemService(ActivityManager::class.java)
        val alarms = ctx.getSystemService(AlarmManager::class.java)
        val lm = ctx.getSystemService(LocationManager::class.java)
        return mapOf(
            "saver" to pm.isPowerSaveMode,
            // 0 não mexe no GPS; 1, 2 e 4 desligam com a tela apagada; 3 só vale para apps sem serviço ativo.
            "saverMode" to (if (Build.VERSION.SDK_INT >= 28 && pm.isPowerSaveMode) pm.locationPowerSaveMode else 0),
            "unrestricted" to pm.isIgnoringBatteryOptimizations(ctx.packageName),
            "blocked" to (Build.VERSION.SDK_INT >= 28 && am.isBackgroundRestricted),
            "exact" to (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()),
            "located" to (Build.VERSION.SDK_INT < 28 || lm.isLocationEnabled),
            "duraspeed" to installed(ctx, DURASPEED),
            "maker" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "android" to Build.VERSION.RELEASE,
        )
    }

    private fun installed(ctx: Context, pkg: String) = try {
        ctx.packageManager.getApplicationInfo(pkg, 0).enabled
    } catch (_: Throwable) {
        false
    }

    fun open(ctx: Context, what: String): Boolean {
        val app = Uri.parse("package:" + ctx.packageName)
        return when (what) {
            "saver" -> go(ctx, Intent(Settings.ACTION_BATTERY_SAVER_SETTINGS)) || go(ctx, Intent(Settings.ACTION_SETTINGS))
            "location" -> go(ctx, Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
            "duraspeed" -> duraSpeed(ctx) || go(ctx, Intent(Settings.ACTION_SETTINGS))
            else -> go(ctx, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app))
        }
    }

    /** A tela do DuraSpeed muda de nome entre versões: abre a primeira que o celular aceitar. */
    private fun duraSpeed(ctx: Context): Boolean {
        val pm = ctx.packageManager
        pm.getLaunchIntentForPackage(DURASPEED)?.let { if (go(ctx, it)) return true }
        return try {
            @Suppress("DEPRECATION")
            val info = pm.getPackageInfo(DURASPEED, PackageManager.GET_ACTIVITIES)
            info.activities.orEmpty()
                .filter { it.exported && it.enabled }
                .any { go(ctx, Intent().setComponent(ComponentName(it.packageName, it.name))) }
        } catch (_: Throwable) {
            false
        }
    }

    private fun go(ctx: Context, i: Intent): Boolean = try {
        ctx.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: Throwable) {
        false
    }
}
