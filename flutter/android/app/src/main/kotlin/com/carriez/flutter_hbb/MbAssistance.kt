package com.carriez.flutter_hbb

// Assistance Monsieur Bricole (OP 2026-12-23 : « Le client installe, le client approuve,
// l'accès complet est en place. ») : raccourcis vers les bons écrans des Paramètres.

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log

object MbAssistance {
    private const val TAG = "MbAssistance"

    // Vrai quand l'app a envoyé le client activer l'accessibilité : dès que le service
    // s'active, InputService ramène l'app au premier plan (un service d'accessibilité lié par
    // le système a le droit de lancer une activité depuis l'arrière-plan).
    @Volatile
    var revenirApresAccessibilite = false

    /** Ouvre directement l'interrupteur de NOTRE service (Android 11+), sinon la liste. */
    fun ouvrirAccessibilite(ctx: Context): Boolean {
        revenirApresAccessibilite = true
        val composant = ComponentName(ctx, InputService::class.java).flattenToString()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                ctx.startActivity(Intent("android.settings.ACCESSIBILITY_DETAILS_SETTINGS").apply {
                    putExtra(Intent.EXTRA_COMPONENT_NAME, composant)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                })
                return true
            } catch (e: Exception) {
                Log.w(TAG, "ACCESSIBILITY_DETAILS_SETTINGS: $e")
            }
        }
        return try {
            ctx.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            })
            true
        } catch (e: Exception) {
            Log.w(TAG, "ACTION_ACCESSIBILITY_SETTINGS: $e")
            false
        }
    }

    /** Infos sur l'appli : menu ⋮ → « Autoriser les paramètres restreints » (Android 13+). */
    fun ouvrirInfosAppli(ctx: Context): Boolean {
        return try {
            ctx.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:" + ctx.packageName)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            })
            true
        } catch (e: Exception) {
            Log.w(TAG, "APPLICATION_DETAILS_SETTINGS: $e")
            false
        }
    }

    /** Appelé par InputService.onServiceConnected. */
    fun accessibiliteActivee(ctx: Context) {
        if (!revenirApresAccessibilite) return
        revenirApresAccessibilite = false
        try {
            ctx.startActivity(Intent(ctx, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            })
        } catch (e: Exception) {
            Log.w(TAG, "retour à l'app: $e")
        }
    }
}
