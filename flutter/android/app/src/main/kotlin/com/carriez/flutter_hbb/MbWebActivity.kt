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
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Parcel
import android.print.PrintAttributes
import android.print.PrintManager
import android.provider.CalendarContract
import android.provider.MediaStore
import android.text.TextUtils
import android.util.Base64
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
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
import android.widget.Toast

class MbWebActivity : Activity() {
    companion object {
        const val SITE = "https://www.monsieurbricole.net"
        const val EXTRA_URL = "mb_url"
        const val EXTRA_TITRE = "mb_titre"
        private const val TAG = "MbWeb"
        private const val ETAT_WEB = "mb_etat_web"
        private const val ETAT_URL = "mb_etat_url"
        private const val ETAT_PORTE = "mb_etat_porte"
        private const val ECHEC = "Le fichier n’a pas pu être enregistré. Réessayez."
        private const val REQ_FICHIER = 7301
        private const val REQ_ENREGISTRER = 7302
        private const val TAILLE_MAX = 40_000_000 // base64, environ 30 Mo

        // Une vue web Android ignore window.print(), navigator.share et les fichiers créés par la page
        // (blob:) : le client touchait « Imprimer » et rien ne se passait. On les relie au téléphone.
        private const val RELAIS = """(function(){
var A=window.ExcaliburApp;if(!A||window.__excalibur)return;window.__excalibur=1;
window.print=function(){A.imprimer()};
navigator.share=function(d){d=d||{};if(d.files&&d.files.length)return Promise.reject(new TypeError('fichiers'));
A.partager(String(d.title||''),String(d.text||''),String(d.url||''));return Promise.resolve()};
document.addEventListener('click',function(e){
var a=e.target&&e.target.closest?e.target.closest('a[download]'):null;
if(!a||!/^(blob|data):/.test(a.href))return;e.preventDefault();
fetch(a.href).then(function(r){return r.blob()}).then(function(b){var f=new FileReader();
f.onload=function(){A.enregistrer(a.download||'fichier',b.type||'',String(f.result).split(',')[1]||'')};
f.onerror=function(){A.echec()};f.readAsDataURL(b)}).catch(function(){A.echec()})},true)})();"""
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
    private var titrePorte: String? = null // nom de la tuile touchée, gardé en haut tant qu'on est sur sa page
    private var adressePorte: String? = null
    private lateinit var progres: ProgressBar
    private var fichierRappel: ValueCallback<Array<Uri>>? = null
    private var dialogue: AlertDialog? = null
    @Volatile private var surNotreSite = false // le relais ne répond qu'à nos pages
    private var aEnregistrer: ByteArray? = null // Android 9 et moins : en attente du choix du dossier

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
            ellipsize = TextUtils.TruncateAt.END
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
        // Android 15+ dessine l'app sous l'heure et sous les boutons du bas : on leur laisse leur place
        // (Samsung de Sébastien, 2026-12-28 : « Accueil » était écrit par-dessus l'heure).
        if (Build.VERSION.SDK_INT >= 35) {
            racine.setOnApplyWindowInsetsListener { _, i ->
                val b = i.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                val clavier = i.getInsets(WindowInsets.Type.ime()).bottom
                barre.setPadding(dp(6) + b.left, dp(6) + b.top, dp(12) + b.right, dp(6))
                zone.setPadding(b.left, 0, b.right, maxOf(b.bottom, clavier))
                WindowInsets.CONSUMED
            }
        }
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
        web.addJavascriptInterface(Relais(), "ExcaliburApp")
        // Fichier à télécharger (mise à jour de l'app, PDF) : la vue web ne sait pas faire, le navigateur oui
        web.setDownloadListener { url, _, _, _, _ ->
            if (url.startsWith("https://")) ongletChrome(this, url)
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, req: WebResourceRequest): Boolean =
                (req.isForMainFrame && googlePay(view, req.url)) || intercepter(req.url)

            override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
                progres.visibility = View.VISIBLE
                surNotreSite = estDuSite(url?.let { Uri.parse(it) })
            }

            override fun onPageCommitVisible(view: WebView, url: String?) = relier(view)

            // Page trop lourde (Centre 3D sur un petit téléphone) : sans ceci, Android ferme toute l'app
            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                dire("Cette page demandait trop de mémoire. Fermez d’autres applications, puis réessayez.")
                finish()
                return true
            }

            // Pas d'Internet : une phrase claire et un gros bouton, pas la page d'erreur d'Android
            override fun onReceivedError(view: WebView, req: WebResourceRequest, err: WebResourceError) {
                if (!req.isForMainFrame) return
                urlRatee = req.url.toString()
                titre.text = "Pas de connexion"
                panne.visibility = View.VISIBLE
            }

            override fun onPageFinished(view: WebView, url: String?) {
                progres.visibility = View.GONE
                relier(view)
                CookieManager.getInstance().flush() // témoins gardés même si Android tue l'app
            }
        }
        web.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView, p: Int) {
                progres.progress = p
            }

            override fun onReceivedTitle(view: WebView, t: String?) {
                // Titre court : « Le Circuit du Cercle », pas toute la phrase écrite pour Google
                if (!t.isNullOrBlank() && !t.startsWith("http") && panne.visibility != View.VISIBLE) {
                    // Sur la page de la tuile : le nom de la tuile (« Jeux », « Le Gym »), toujours court
                    val ici = view.url?.substringBefore('#')?.substringBefore('?')
                    if (adressePorte == null) adressePorte = ici
                    titre.text = titrePorte?.takeIf { ici == adressePorte }
                        ?: t.split(" | ", " – ", " — ", " : ", "\u00a0: ").first()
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
        if (!reprendre(savedInstanceState)) charger(intent)
    }

    // Android ferme parfois cet écran pendant qu'on est dans une autre application : on retrouve la page où l'on
    // était et son historique, au lieu de repartir de la première (Sébastien, 2027-01-01).
    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        val b = Bundle()
        if (web.saveState(b) == null) return
        // Android refuse les états trop gros (limite d'environ 1 Mo par application) : l'adresse suffit alors
        val p = Parcel.obtain()
        try {
            p.writeBundle(b)
            if (p.dataSize() < 200_000) outState.putBundle(ETAT_WEB, b)
        } finally { p.recycle() }
        web.url?.let { if (it.length < 4000) outState.putString(ETAT_URL, it) }
        outState.putString(ETAT_PORTE, adressePorte)
    }

    private fun reprendre(etat: Bundle?): Boolean {
        if (etat == null) return false
        titrePorte = intent?.getStringExtra(EXTRA_TITRE)?.takeIf { it.isNotBlank() }
        adressePorte = etat.getString(ETAT_PORTE)
        etat.getBundle(ETAT_WEB)?.let { if (web.restoreState(it) != null) return true }
        val u = etat.getString(ETAT_URL)?.takeIf { Uri.parse(it).scheme == "https" && estDuSite(Uri.parse(it)) } ?: return false
        web.loadUrl(u)
        return true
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
            gravity = Gravity.CENTER
            setPadding(dp(34), dp(16), dp(34), dp(16))
            setOnClickListener {
                panne.visibility = View.GONE
                web.loadUrl(urlRatee ?: SITE)
            }
        })
    }

    private fun charger(i: Intent?) {
        panne.visibility = View.GONE
        // Cet écran peut être appelé par une autre application : il n'ouvre que notre site
        val demande = i?.getStringExtra(EXTRA_URL) ?: i?.data?.toString() ?: SITE
        val u = Uri.parse(demande)
        if (u.scheme != "https" || !estDuSite(u)) {
            Log.w(TAG, "adresse refusée : ${u.host}")
            finish()
            return
        }
        titrePorte = i?.getStringExtra(EXTRA_TITRE)?.takeIf { it.isNotBlank() }
        adressePorte = null
        titrePorte?.let { titre.text = it }
        web.loadUrl(demande)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        charger(intent)
    }

    /**
     * Google Pay ouvre une deuxième fenêtre : dans la vue web, elle prenait la place de la caisse, sans retour
     * possible. Google n'offre son paiement dans une app qu'aux apps inscrites chez lui. La même caisse (même
     * panier, son numéro est dans l'adresse) s'ouvre donc dans Chrome, où Google Pay fonctionne.
     */
    private fun googlePay(view: WebView, uri: Uri): Boolean {
        if (uri.host?.lowercase() != "pay.google.com") return false
        val caisse = view.url?.let { Uri.parse(it) }
        val h = caisse?.host?.lowercase() ?: ""
        if (caisse?.scheme == "https" && (estDuSite(caisse) || h == "boutique.monsieurbricole.net")) {
            Log.i(TAG, "Google Pay : caisse ouverte dans Chrome")
            dire("La caisse s’ouvre dans Chrome. Touchez encore Google Pay.")
            ongletChrome(this, caisse.toString())
        } else dire("Google Pay ne s’ouvre pas ici. Payez par carte.")
        view.reload() // enlève le voile gris que Google Pay laisse sur la caisse
        return true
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
                val i = if (s == "intent") Intent.parseUri(uri.toString(), Intent.URI_INTENT_SCHEME).apply {
                    // Une page web n'a pas le droit de viser un écran précis d'une application
                    addCategory(Intent.CATEGORY_BROWSABLE); component = null; selector = null
                }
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
        if (requestCode == REQ_ENREGISTRER) {
            val o = aEnregistrer
            aEnregistrer = null
            val ou = data?.data
            if (resultCode != RESULT_OK || o == null || ou == null) return
            try {
                contentResolver.openOutputStream(ou)!!.use { it.write(o) }
                dire("Fichier enregistré.")
            } catch (e: Exception) {
                Log.w(TAG, "enregistrer: $e"); dire(ECHEC)
            }
        }
    }

    // ------------------------------------------------ imprimer, partager, enregistrer
    private fun relier(view: WebView) {
        if (estDuSite(view.url?.let { Uri.parse(it) })) view.evaluateJavascript(RELAIS, null)
    }

    private fun dire(texte: String) = runOnUiThread {
        Toast.makeText(applicationContext, texte, Toast.LENGTH_LONG).show()
    }

    /** Appelé par nos pages (voir RELAIS), sur un fil à part. */
    private inner class Relais {
        @JavascriptInterface
        fun imprimer() {
            if (!surNotreSite) return
            runOnUiThread {
                if (isFinishing) return@runOnUiThread
                try {
                    val nom = titre.text.toString().ifBlank { "Monsieur Bricole" }
                    (getSystemService(Context.PRINT_SERVICE) as PrintManager).print(
                        nom, web.createPrintDocumentAdapter(nom),
                        PrintAttributes.Builder().setMediaSize(PrintAttributes.MediaSize.NA_LETTER).build()
                    )
                } catch (e: Exception) {
                    Log.w(TAG, "imprimer: $e"); dire("L’impression n’est pas offerte sur ce téléphone.")
                }
            }
        }

        @JavascriptInterface
        fun partager(sujet: String, texte: String, url: String) {
            if (!surNotreSite) return
            val corps = listOf(texte, url).filter { it.isNotBlank() }.joinToString("\n").ifBlank { sujet }
            if (corps.isBlank()) return
            runOnUiThread {
                try {
                    startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_SUBJECT, sujet)
                        putExtra(Intent.EXTRA_TEXT, corps)
                    }, "Partager"))
                } catch (e: Exception) {
                    Log.w(TAG, "partager: $e")
                }
            }
        }

        /** Ouvre le calendrier du téléphone, événement déjà rempli : le client n'a qu'à enregistrer. Aucune permission. */
        @JavascriptInterface
        fun calendrier(sujet: String, debut: String, fin: String, note: String) {
            if (!surNotreSite) return
            val d = debut.toLongOrNull() ?: return
            val f = fin.toLongOrNull()?.takeIf { it > d } ?: (d + 3_600_000L)
            runOnUiThread {
                if (isFinishing) return@runOnUiThread
                try {
                    startActivity(Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI).apply {
                        putExtra(CalendarContract.Events.TITLE, sujet.take(120))
                        putExtra(CalendarContract.Events.DESCRIPTION, note.take(500))
                        putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, d)
                        putExtra(CalendarContract.EXTRA_EVENT_END_TIME, f)
                        // Dans sa propre fenêtre : sinon, en revenant à Excalibur, on retombait sur le calendrier
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    })
                } catch (e: Exception) {
                    Log.w(TAG, "aucun calendrier: $e"); dire("Aucun calendrier sur ce téléphone.")
                }
            }
        }

        @JavascriptInterface
        fun enregistrer(nom: String, genre: String, base64: String) {
            if (!surNotreSite) return
            if (base64.isEmpty() || base64.length > TAILLE_MAX) return dire(ECHEC)
            val propre = nom.replace(Regex("[^\\p{L}\\p{N} ._-]"), "_").trimStart('.', ' ').take(80).ifBlank { "fichier" }
            val type = genre.substringBefore(';').ifBlank { "application/octet-stream" }
            try {
                val o = Base64.decode(base64, Base64.DEFAULT)
                if (Build.VERSION.SDK_INT >= 29) {
                    val ou = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, propre)
                        put(MediaStore.MediaColumns.MIME_TYPE, type)
                        put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    })!!
                    contentResolver.openOutputStream(ou)!!.use { it.write(o) }
                    dire("Enregistré dans « Téléchargements ».")
                } else runOnUiThread {
                    aEnregistrer = o
                    try {
                        startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            this.type = type
                            putExtra(Intent.EXTRA_TITLE, propre)
                        }, REQ_ENREGISTRER)
                    } catch (e: Exception) {
                        aEnregistrer = null; dire(ECHEC)
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "enregistrer: $e"); dire(ECHEC)
            }
        }

        @JavascriptInterface
        fun echec() { if (surNotreSite) dire(ECHEC) }
    }

    override fun onBackPressed() {
        panne.visibility = View.GONE // sinon le message « Pas de connexion » resterait sur la page d'avant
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
