package com.carriez.flutter_hbb

// Portail Bricole (OP 2026-12-24) : les sections de monsieurbricole.net (boutique, Circuit, centre 3D,
// coffre à outils, Octet) s'ouvrent ICI, dans une vue web intégrée aux témoins persistants : la
// connexion au centre est gardée d'une fois à l'autre. Google refuse la connexion dans une vue web
// (disallowed_useragent) : « Continuer avec Google » part dans un onglet personnalisé (Chrome) et
// revient par mbaide://centre?jeton=… (jeton à usage unique, voir connexion.js du portail).
// Une demande d'aide à distance s'affiche par-dessus cette page (fenêtre Accepter / Refuser).

import android.app.Activity
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView

class MbWebActivity : Activity() {
    companion object {
        const val SITE = "https://www.monsieurbricole.net"
        const val EXTRA_URL = "mb_url"
        const val EXTRA_TITRE = "mb_titre"
        private const val TAG = "MbWeb"
        private const val REQ_FICHIER = 7301
        private val BLEU = 0xFF1A2D5E.toInt()
        private val BEIGE = 0xFFF5F0E4.toInt()
        private val OR = 0xFFD4A843.toInt()

        fun ouvrir(ctx: Context, url: String, titre: String) {
            ctx.startActivity(Intent(ctx, MbWebActivity::class.java).apply {
                putExtra(EXTRA_URL, url)
                putExtra(EXTRA_TITRE, titre)
                if (ctx !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            })
        }

        /** Onglet personnalisé (Chrome) sans dépendance androidx.browser. */
        fun ongletChrome(ctx: Context, url: String) {
            val i = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                putExtra("android.support.customtabs.extra.SESSION", null as Bundle?)
                putExtra("android.support.customtabs.extra.TOOLBAR_COLOR", BLEU)
                putExtra("android.support.customtabs.extra.TITLE_VISIBILITY", 1)
                if (ctx !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            try {
                ctx.startActivity(i)
            } catch (e: ActivityNotFoundException) {
                Log.w(TAG, "aucun navigateur: $e")
            }
        }

        /** Téléphone virtuel des essais : ses ouvertures ne comptent pas dans les chiffres. */
        fun estEmulateur(): Boolean = Build.HARDWARE == "ranchu" || Build.HARDWARE == "goldfish"

        /** URL du portail qui doit s'ouvrir dans l'app (lien magique, centre…). */
        fun estDuSite(uri: Uri?): Boolean {
            val h = uri?.host?.lowercase() ?: return false
            return h == "www.monsieurbricole.net" || h == "monsieurbricole.net"
        }
    }

    private lateinit var web: WebView
    private lateinit var titre: TextView
    private lateinit var panne: View
    private var urlRatee: String? = null
    private lateinit var progres: ProgressBar
    private var fichierRappel: ValueCallback<Array<Uri>>? = null
    private var dialogue: AlertDialog? = null

    private fun dp(v: Int) = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics
    ).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = BLEU

        val racine = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(BEIGE) }

        // Barre du haut : gros bouton « Accueil » + titre de la section
        val barre = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(BLEU)
            setPadding(dp(6), dp(6), dp(12), dp(6))
        }
        val accueil = TextView(this).apply {
            text = "‹  Accueil"
            setTextColor(OR)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 19f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(12), dp(10), dp(16), dp(10))
            contentDescription = "Retour à l'accueil"
            setOnClickListener { finish() }
        }
        titre = TextView(this).apply {
            setTextColor(BEIGE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            maxLines = 1
            text = intent.getStringExtra(EXTRA_TITRE) ?: "Excalibur"
        }
        barre.addView(accueil)
        barre.addView(titre, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        racine.addView(barre)

        progres = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
            progressTintList = android.content.res.ColorStateList.valueOf(OR)
        }
        racine.addView(progres, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(4)))

        web = WebView(this)
        val zone = FrameLayout(this)
        zone.addView(web, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        panne = ecranPanne()
        zone.addView(panne, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        racine.addView(zone, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        setContentView(racine)

        val cm = CookieManager.getInstance()
        cm.setAcceptCookie(true)
        // Dit aux pages du site qu'elles sont ouvertes dans l'app (achats et demandes comptés, sans identifiant)
        cm.setCookie(SITE, "mb_app=${numeroVersion()}; Path=/; Secure; SameSite=Lax")
        if (estEmulateur()) cm.setCookie(SITE, "mb_app_e=1; Path=/; Secure; SameSite=Lax")
        cm.setAcceptThirdPartyCookies(web, true) // caisse Wix, fournisseurs de paiement
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            mediaPlaybackRequiresUserGesture = false
            loadWithOverviewMode = true
            useWideViewPort = true
            setSupportMultipleWindows(false) // window.open / target=_blank : même vue
            javaScriptCanOpenWindowsAutomatically = true
            mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            // Agent utilisateur d'origine : avec un suffixe ajouté, la caisse Wix reste bloquée sur son
            // squelette de chargement dans une vue web (vérifié le 2026-12-25).
        }
        // Fichier à télécharger (mise à jour de l'app, PDF) : la vue web ne sait pas faire, le navigateur oui
        web.setDownloadListener { url, _, _, _, _ ->
            if (url.startsWith("https://")) ongletChrome(this, url)
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, req: WebResourceRequest): Boolean =
                intercepter(req.url)

            override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
                progres.visibility = View.VISIBLE
            }

            // Pas d'Internet : une phrase claire et un gros bouton, pas la page d'erreur d'Android
            override fun onReceivedError(view: WebView, req: WebResourceRequest, err: WebResourceError) {
                if (!req.isForMainFrame) return
                urlRatee = req.url.toString()
                panne.visibility = View.VISIBLE
            }

            override fun onPageFinished(view: WebView, url: String?) {
                progres.visibility = View.GONE
                CookieManager.getInstance().flush() // témoins gardés même si Android tue l'app
            }
        }
        web.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView, p: Int) {
                progres.progress = p
            }

            override fun onReceivedTitle(view: WebView, t: String?) {
                if (!t.isNullOrBlank() && !t.startsWith("http")) {
                    titre.text = t.substringBefore(" | ").substringBefore(" – ")
                }
            }

            override fun onShowFileChooser(
                view: WebView, rappel: ValueCallback<Array<Uri>>, params: WebChromeClient.FileChooserParams
            ): Boolean {
                fichierRappel?.onReceiveValue(null)
                fichierRappel = rappel
                return try {
                    startActivityForResult(params.createIntent(), REQ_FICHIER)
                    true
                } catch (e: Exception) {
                    fichierRappel = null
                    false
                }
            }
        }
        charger(intent)
    }

    private fun numeroVersion(): Int = try {
        // versionCode = 155500 + numéro de version (mbN)
        @Suppress("DEPRECATION")
        packageManager.getPackageInfo(packageName, 0).versionCode - 155500
    } catch (e: Exception) { 0 }

    private fun ecranPanne(): View = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER
        setBackgroundColor(BEIGE)
        setPadding(dp(28), dp(28), dp(28), dp(28))
        visibility = View.GONE
        isClickable = true
        addView(TextView(this@MbWebActivity).apply {
            text = "La page ne s’ouvre pas.\nVérifiez votre connexion Internet."
            setTextColor(BLEU)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 21f)
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, dp(22))
        })
        addView(TextView(this@MbWebActivity).apply {
            text = "Réessayer"
            setTextColor(BLEU)
            setBackgroundColor(OR)
            typeface = Typeface.DEFAULT_BOLD
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 21f)
            setPadding(dp(34), dp(16), dp(34), dp(16))
            setOnClickListener {
                panne.visibility = View.GONE
                web.loadUrl(urlRatee ?: SITE)
            }
        })
    }

    private fun charger(i: Intent?) {
        panne.visibility = View.GONE
        val url = i?.getStringExtra(EXTRA_URL) ?: i?.data?.toString() ?: SITE
        i?.getStringExtra(EXTRA_TITRE)?.let { titre.text = it }
        web.loadUrl(url)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        charger(intent)
    }

    /** true = on s'en occupe (la vue web ne charge pas l'URL). */
    private fun intercepter(uri: Uri): Boolean {
        val s = uri.scheme?.lowercase() ?: return false
        if (s == "mbaide") {
            startActivity(Intent(Intent.ACTION_VIEW, uri).setPackage(packageName))
            return true
        }
        if (s != "http" && s != "https") {
            // tel:, mailto:, intent:, geo:… : l'app du téléphone
            try {
                val i = if (s == "intent") Intent.parseUri(uri.toString(), Intent.URI_INTENT_SCHEME)
                else Intent(Intent.ACTION_VIEW, uri)
                startActivity(i)
            } catch (e: Exception) {
                Log.w(TAG, "lien externe $uri: $e")
            }
            return true
        }
        val h = uri.host?.lowercase() ?: ""
        // « Continuer avec Google » : Google refuse les vues web → onglet Chrome, retour par mbaide://
        if (estDuSite(uri) && uri.path == "/centre/google") {
            val retour = uri.getQueryParameter("retour") ?: "/centre"
            val r = if (retour.startsWith("/")) retour else "/centre"
            ongletChrome(this, "$SITE/centre/google?retour=" + Uri.encode("/centre/app?suite=" + r))
            return true
        }
        if (h == "accounts.google.com" || h.endsWith(".accounts.google.com")) {
            ongletChrome(this, uri.toString())
            return true
        }
        return false
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_FICHIER) {
            fichierRappel?.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(resultCode, data))
            fichierRappel = null
        }
    }

    override fun onBackPressed() {
        if (web.canGoBack()) web.goBack() else super.onBackPressed()
    }

    // ------------------------------------------------ demande d'aide par-dessus la page
    override fun onResume() {
        super.onResume()
        web.onResume()
        MbAssistance.ecouteurDemande = { id, nom -> montrerDemande(id, nom) }
        MbAssistance.demandeEnAttente()?.let { (id, nom) -> montrerDemande(id, nom) }
    }

    override fun onPause() {
        MbAssistance.ecouteurDemande = null
        web.onPause()
        CookieManager.getInstance().flush()
        super.onPause()
    }

    private fun montrerDemande(id: Int, nom: String) {
        runOnUiThread {
            if (isFinishing) return@runOnUiThread
            dialogue?.dismiss()
            val qui = if (nom.isNotBlank()) nom else "Monsieur Bricole"
            dialogue = AlertDialog.Builder(this)
                .setTitle("Demande d'aide")
                .setMessage("$qui veut voir votre écran pour vous aider.\n\nTouchez « Accepter » pour commencer.")
                .setCancelable(false)
                .setPositiveButton("Accepter") { _, _ -> MbAssistance.repondre(this, id, true) }
                .setNegativeButton("Refuser") { _, _ -> MbAssistance.repondre(this, id, false) }
                .create()
            dialogue?.show()
            dialogue?.getButton(AlertDialog.BUTTON_POSITIVE)?.apply {
                setTextColor(Color.WHITE)
                setBackgroundColor(0xFF2A5A3A.toInt())
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
                setPadding(dp(22), dp(10), dp(22), dp(10))
            }
        }
    }

    fun fermerDemande(id: Int) {
        runOnUiThread { dialogue?.dismiss(); dialogue = null }
    }

    override fun onDestroy() {
        dialogue?.dismiss()
        web.destroy()
        super.onDestroy()
    }
}
