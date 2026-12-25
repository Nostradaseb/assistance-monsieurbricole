package com.carriez.flutter_hbb

// Assistance Monsieur Bricole (OP 2026-12-23 : « Le client installe, le client approuve,
// l'accès complet est en place. ») : raccourcis vers les bons écrans des Paramètres.

import android.app.Activity
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import ffi.FFI

// Demande de connexion entrante (2026-12-24, S23 Ultra de l'OP : la demande arrivait, le badge
// montait, mais aucune fenêtre « Accepter » n'était visible). Désormais :
//  - avis sur un canal à part, importance haute, plein écran (full-screen intent), boutons
//    Accepter / Refuser directement dans l'avis ;
//  - l'app est ramenée au premier plan (permis tant que l'accessibilité est liée) ;
//  - l'écran « Prêt » lit la liste des demandes en attente côté Rust et montre un gros bouton.
const val MB_CANAL_DEMANDES = "mb_demandes"
const val MB_EXTRA_DEMANDE = "mb_demande"
const val MB_EXTRA_REPONSE = "mb_reponse"
const val MB_ACT_REFUSER = "net.monsieurbricole.assistance.REFUSER"

/** Bouton « Refuser » de l'avis : pas besoin d'ouvrir l'app. */
class MbRefusReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != MB_ACT_REFUSER) return
        val id = intent.getIntExtra(MB_EXTRA_DEMANDE, -1)
        if (id >= 0) MbAssistance.repondre(context, id, false)
    }
}

object MbAssistance {
    private const val TAG = "MbAssistance"

    // Portail (mb6) : la page web ouverte (MbWebActivity) affiche elle-même la demande par-dessus.
    @Volatile
    var ecouteurDemande: ((Int, String) -> Unit)? = null
    private val enAttente = java.util.concurrent.ConcurrentHashMap<Int, Pair<String, Long>>()

    /** Demande encore sans réponse (moins de 10 minutes), pour la page qui revient au premier plan. */
    fun demandeEnAttente(): Pair<Int, String>? {
        val limite = System.currentTimeMillis() - 10 * 60 * 1000L
        enAttente.entries.removeIf { it.value.second < limite }
        return enAttente.entries.maxByOrNull { it.value.second }?.let { Pair(it.key, it.value.first) }
    }

    /** MainService : demande acceptée ailleurs (interface Flutter) ou séance ouverte. */
    fun demandeReglee(id: Int) {
        enAttente.remove(id)
    }

    // ------------------------------------------------------------ demandes entrantes
    private fun canalDemandes(ctx: Context): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(MB_CANAL_DEMANDES) == null) {
                val canal = NotificationChannel(
                    MB_CANAL_DEMANDES, "Demandes d'aide", NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Quand Sébastien ou Octet demande à voir votre écran"
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 400, 200, 400, 200, 400)
                    setSound(
                        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                }
                nm.createNotificationChannel(canal)
            }
        }
        return MB_CANAL_DEMANDES
    }

    private fun intentApp(ctx: Context, id: Int, reponse: String?): Intent =
        Intent(ctx, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
            putExtra(MB_EXTRA_DEMANDE, id)
            if (reponse != null) putExtra(MB_EXTRA_REPONSE, reponse)
        }

    fun idAvis(id: Int) = id + NOTIFY_ID_OFFSET

    /** Appelé par MainService quand une demande non autorisée arrive. */
    fun notifierDemande(ctx: Context, id: Int, nom: String, peerId: String) {
        enAttente[id] = Pair(nom, System.currentTimeMillis())
        try {
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            val voir = PendingIntent.getActivity(ctx, id * 4 + 1, intentApp(ctx, id, null), flags)
            val accepter = PendingIntent.getActivity(
                ctx, id * 4 + 2, intentApp(ctx, id, "accepter"), flags
            )
            val refuser = PendingIntent.getBroadcast(
                ctx, id * 4 + 3,
                Intent(ctx, MbRefusReceiver::class.java).apply {
                    action = MB_ACT_REFUSER
                    putExtra(MB_EXTRA_DEMANDE, id)
                }, flags
            )
            val qui = if (nom.isNotBlank()) nom else "Monsieur Bricole"
            val avis = NotificationCompat.Builder(ctx, canalDemandes(ctx))
                .setSmallIcon(R.mipmap.ic_stat_logo)
                .setColor(ContextCompat.getColor(ctx, R.color.primary))
                .setContentTitle("Demande d'aide : touchez Accepter")
                .setContentText("$qui veut voir votre écran pour vous aider.")
                .setStyle(NotificationCompat.BigTextStyle().bigText(
                    "$qui veut voir votre écran pour vous aider.\nTouchez « Accepter » pour commencer."))
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_CALL)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setDefaults(Notification.DEFAULT_ALL)
                .setOngoing(true)
                .setAutoCancel(false)
                .setContentIntent(voir)
                .setFullScreenIntent(voir, true)
                .addAction(R.drawable.check_blue, "Accepter", accepter)
                .addAction(R.drawable.close_red, "Refuser", refuser)
                .setTimeoutAfter(10 * 60 * 1000L)
                .build()
            val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(idAvis(id), avis)
        } catch (e: Exception) {
            Log.e(TAG, "notifierDemande: $e")
        }
        // Une page du portail est ouverte : elle montre la demande elle-même.
        ecouteurDemande?.let { ecoute ->
            android.os.Handler(android.os.Looper.getMainLooper()).post { ecoute(id, nom) }
            return
        }
        // Et l'app elle-même par-dessus tout (Android le permet à une app dont le service
        // d'accessibilité est lié ; sinon l'avis plein écran prend le relais).
        try {
            ctx.startActivity(intentApp(ctx, id, null))
        } catch (e: Exception) {
            Log.w(TAG, "ouverture de l'app pour la demande: $e")
        }
    }

    fun annulerAvis(ctx: Context, id: Int) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(idAvis(id))
    }

    fun repondre(ctx: Context, id: Int, accepter: Boolean) {
        Log.i(TAG, "réponse à la demande $id : $accepter")
        enAttente.remove(id)
        try {
            FFI.mbLoginRes(id, accepter)
        } catch (e: Throwable) {
            Log.e(TAG, "mbLoginRes: $e")
        }
        annulerAvis(ctx, id)
        // Le partage d'écran est demandé maintenant (« Démarrer maintenant »), puis l'image démarre.
        if (accepter) MainService.instance?.mbDemarrerCapture()
        MainActivity.flutterMethodChannel?.let { canal ->
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                canal.invokeMethod("mb_demandes_maj", null)
            }
        }
    }

    /** MainActivity.onCreate / onNewIntent : demande ouverte depuis l'avis. */
    fun traiterIntent(act: Activity, intent: Intent?) {
        // Retour de « Continuer avec Google » (onglet Chrome) : mbaide://centre?jeton=…
        val d = intent?.data
        if (d != null && d.scheme == "mbaide" && d.host == "centre") {
            val j = d.getQueryParameter("jeton") ?: ""
            intent?.data = null
            val url = if (Regex("^[\\w-]{40,50}$").matches(j))
                "${MbWebActivity.SITE}/centre/lien/$j" else "${MbWebActivity.SITE}/centre"
            MbWebActivity.ouvrir(act, url, "Centre d'achat")
            return
        }
        val id = intent?.getIntExtra(MB_EXTRA_DEMANDE, -1) ?: -1
        if (id < 0) return
        // Par-dessus l'écran verrouillé, écran allumé, le temps de répondre.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            act.setShowWhenLocked(true)
            act.setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            act.window.addFlags(
                android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
        when (intent?.getStringExtra(MB_EXTRA_REPONSE)) {
            "accepter" -> {
                repondre(act, id, true)
                // Sur un écran verrouillé, demander le déverrouillage (le technicien doit voir).
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val km = act.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                    if (km.isKeyguardLocked) km.requestDismissKeyguard(act, null)
                }
            }
            else -> {}
        }
        intent?.removeExtra(MB_EXTRA_DEMANDE)
        intent?.removeExtra(MB_EXTRA_REPONSE)
    }

    fun finDemande(act: Activity) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            act.setShowWhenLocked(false)
            act.setTurnScreenOn(false)
        }
    }

    /** Démarre le service (premier plan) sans partage d'écran : le poste est joignable. */
    fun veille(ctx: Context): Boolean {
        return try {
            val i = Intent(ctx, MainService::class.java).apply { action = ACT_MB_VEILLE }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) ctx.startForegroundService(i)
            else ctx.startService(i)
            true
        } catch (e: Exception) {
            Log.w(TAG, "veille: $e")
            false
        }
    }

    // ------------------------------------------------------------ batterie
    fun batterieLibre(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(ctx.packageName)
    }

    /** Fenêtre système « Autoriser l'exécution en arrière-plan ? » : un seul toucher. */
    @android.annotation.SuppressLint("BatteryLife")
    fun demanderBatterie(ctx: Context): Boolean {
        if (batterieLibre(ctx)) return true
        return try {
            ctx.startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:" + ctx.packageName)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            })
            true
        } catch (e: Exception) {
            Log.w(TAG, "REQUEST_IGNORE_BATTERY_OPTIMIZATIONS: $e")
            try {
                ctx.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                true
            } catch (e2: Exception) {
                false
            }
        }
    }

    // Vrai quand l'app a envoyé le client activer l'accessibilité : dès que le service
    // s'active, InputService ramène l'app au premier plan (un service d'accessibilité lié par
    // le système a le droit de lancer une activité depuis l'arrière-plan).
    @Volatile
    var revenirApresAccessibilite = false

    /** Ouvre la liste Accessibilité avec NOTRE ligne mise en évidence.
     *  (ACCESSIBILITY_DETAILS_SETTINGS exige une permission système : refusé sur Android 14,
     *  constaté à l'émulateur le 2026-12-23.) */
    fun ouvrirAccessibilite(ctx: Context): Boolean {
        revenirApresAccessibilite = true
        val composant = ComponentName(ctx, InputService::class.java).flattenToString()
        return try {
            ctx.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                // Surlignage de la ligne de l'app (Paramètres AOSP, Pixel, Samsung)
                putExtra(":settings:fragment_args_key", composant)
                putExtra(":settings:show_fragment_args", Bundle().apply {
                    putString(":settings:fragment_args_key", composant)
                })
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
