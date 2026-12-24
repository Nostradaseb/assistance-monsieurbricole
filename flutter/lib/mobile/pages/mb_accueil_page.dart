// Assistance Monsieur Bricole (Android) : premier lancement en 3 étapes, puis un seul écran
// « Prêt. Sébastien ou Octet peut vous aider. Touchez Accepter quand on se connecte. »
// OP 2026-12-23 : « Le client installe, le client approuve, l'accès complet est en place. »

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uni_links/uni_links.dart';

import '../../common.dart';
import '../../common/mb_jeton.dart';
import '../../consts.dart';
import '../../models/platform_model.dart';
import '../../models/server_model.dart';
import 'home_page.dart';

// Charte Monsieur Bricole : bleu #1a2d5e, beige #f5f0e4, vert #2a5a3a, or #d4a843
const _bleu = Color(0xFF1A2D5E);
const _vert = Color(0xFF2A5A3A);
const _or = Color(0xFFD4A843);
const _beige = Color(0xFFF5F0E4);

enum _Etape { avis, batterie, controle, ecran, pret }

class MbAccueilPage extends StatefulWidget {
  const MbAccueilPage({Key? key}) : super(key: key);

  @override
  State<MbAccueilPage> createState() => _MbAccueilPageState();
}

class _MbAccueilPageState extends State<MbAccueilPage>
    with WidgetsBindingObserver {
  Timer? _minuterie;
  StreamSubscription? _liens;
  bool _avisOk = false;
  bool _batterieOk = false; // exemptée, ou déjà demandée une fois (refus = on n'insiste pas)
  bool _batterieLibre = true; // vraiment exemptée d'optimisation de batterie
  String _etatClients = '';
  bool _controleOk = false;
  bool _ecranOk = false;
  bool _premierEtat = false;
  int _sdk = 0;
  bool _controleDemande = false; // le client est allé dans les Paramètres
  bool _relie = false;
  String _prenom = '';
  String _id = '';
  DateTime _debut = DateTime.now();
  // Chaque écran système s'ouvre tout seul une fois (le moins de touchers possible) ;
  // le bouton reste pour réessayer.
  final Set<_Etape> _dejaOuvert = {};
  Timer? _auto;
  bool _auPremierPlan = true;
  // Portail (mb6) : accueil à tuiles ; « Aide à distance » = les étapes / l'écran Prêt.
  bool _aideOuverte = false;
  bool _veille = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Pas de fenêtre flottante (une autorisation de moins à donner).
    bind.mainSetLocalOption(key: kOptionDisableFloatingWindow, value: 'Y');
    _liens = uriLinkStream.listen((uri) {
      // mbaide://lier?jeton=… : on arrive pour l'aide à distance
      if (uri != null && uri.host == 'lier' && mounted) {
        setState(() => _aideOuverte = true);
      }
      mbLienProfond(uri);
    }, onError: (_) {});
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await mbLirePressePapiers();
      await _rafraichir();
    });
    _minuterie = Timer.periodic(const Duration(seconds: 2), (_) => _rafraichir());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _minuterie?.cancel();
    _auto?.cancel();
    _liens?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _auPremierPlan = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      if (!_relie) mbLirePressePapiers();
      _rafraichir();
    }
  }

  Future<void> _rafraichir() async {
    try {
      final etat =
          await gFFI.invokeMethodWithResult<Map<dynamic, dynamic>>('mb_etat');
      final sdk = (etat?['sdk'] as int?) ?? 0;
      final batterieLibre = etat?['batterie'] != false;
      final batterieDemandee =
          bind.mainGetLocalOption(key: 'mb-batterie-demandee') == 'Y';
      // Demandes de connexion en attente, lues côté Rust : l'interface peut avoir été
      // recréée après la demande (appli tuée, relancée par le service) sans l'avoir reçue.
      final etatClients = await bind.cmGetClientsState();
      if (etatClients != _etatClients) {
        _etatClients = etatClients;
        await gFFI.serverModel.updateClientState();
      }
      final avis = sdk < 33 ||
          await AndroidPermissionManager.check(kAndroid13Notification);
      final relie = await mbRelie();
      final prenom = await bind.mainGetOption(key: 'mb-prenom');
      final id = await bind.mainGetMyId();
      if (!mounted) return;
      setState(() {
        _sdk = sdk;
        _avisOk = avis;
        _batterieLibre = batterieLibre;
        _batterieOk = batterieLibre || batterieDemandee;
        _controleOk = etat?['input'] == true;
        _ecranOk = etat?['media'] == true;
        _relie = relie;
        _prenom = prenom;
        _id = id;
        _premierEtat = true;
      });
      // Une fois prêt, toute autorisation perdue plus tard (redémarrage, Android 14 qui
      // redemande le partage d'écran) rouvre son écran système toute seule.
      if (_etape == _Etape.pret) {
        _dejaOuvert.clear();
        // Service au premier plan, sans partage d'écran : le poste reste joignable.
        if (!_veille) {
          _veille = true;
          await gFFI.invokeMethod('mb_veille');
          await bind.mainStartService();
        }
      }
      _ouvrirAuto();
    } catch (e) {
      debugPrint('MbAccueil._rafraichir: $e');
    }
  }

  _Etape get _etape {
    if (!_avisOk) return _Etape.avis;
    if (!_batterieOk) return _Etape.batterie;
    if (!_controleOk) return _Etape.controle;
    // Le partage d'écran n'est PLUS tenu en permanence (mb5) : Android masque les notifications
    // tant qu'un partage est actif. Il est demandé à chaque séance, au moment d'Accepter.
    return _Etape.pret;
  }

  void _ouvrirAuto() {
    final e = _etape;
    if (!_aideOuverte) return; // jamais d'écran système depuis l'accueil du portail
    if (e == _Etape.pret || _dejaOuvert.contains(e) || !_auPremierPlan) return;
    if (_auto?.isActive == true) return;
    // Le temps de lire l'explication et de voir le dessin.
    _auto = Timer(
        Duration(
            milliseconds:
                (e == _Etape.avis || e == _Etape.batterie) ? 1200 : 3500), () {
      if (!mounted ||
          !_aideOuverte ||
          !_auPremierPlan ||
          _etape != e ||
          _dejaOuvert.contains(e)) {
        return;
      }
      _agir();
    });
  }

  Future<void> _agir() async {
    _dejaOuvert.add(_etape);
    switch (_etape) {
      case _Etape.avis:
        await AndroidPermissionManager.request(kAndroid13Notification);
        break;
      case _Etape.batterie:
        // Une seule demande : si le client refuse, on passe quand même à la suite.
        await bind.mainSetLocalOption(key: 'mb-batterie-demandee', value: 'Y');
        await gFFI.invokeMethod('mb_demander_batterie');
        break;
      case _Etape.controle:
        setState(() => _controleDemande = true);
        await gFFI.invokeMethod('mb_ouvrir_accessibilite');
        break;
      case _Etape.ecran:
        await gFFI.serverModel.startService();
        break;
      case _Etape.pret:
        break;
    }
    await _rafraichir();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_aideOuverte,
      onPopInvoked: (aFerme) {
        if (!aFerme && _aideOuverte) setState(() => _aideOuverte = false);
      },
      child: Scaffold(
      backgroundColor: _beige,
      appBar: AppBar(
        backgroundColor: _bleu,
        foregroundColor: _or,
        centerTitle: true,
        leading: _aideOuverte
            ? IconButton(
                tooltip: 'Accueil',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => setState(() => _aideOuverte = false))
            : null,
        title: GestureDetector(
          // Appui long sur le titre : écran complet d'origine (dépannage par Sébastien).
          onLongPress: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => HomePage())),
          child: Text(_aideOuverte ? 'Aide à distance' : 'Monsieur Bricole',
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      body: SafeArea(
        child: ChangeNotifierProvider.value(
          value: gFFI.serverModel,
          child: Consumer<ServerModel>(builder: (context, serverModel, _) {
            final demandes = serverModel.clients
                .where((c) => !c.authorized && !c.disconnected)
                .toList();
            final actifs = serverModel.clients
                .where((c) => c.authorized && !c.disconnected)
                .toList();
            // Une demande en attente passe AVANT tout le reste (étapes comprises) :
            // c'est elle que le client doit voir en ouvrant l'app.
            if (demandes.isNotEmpty) return _demande(demandes.first);
            final contenu = !_premierEtat
                ? const Center(child: CircularProgressIndicator(color: _vert))
                : !_aideOuverte
                    ? _accueil()
                    : _etape == _Etape.pret
                        ? _pret()
                        : _etapes();
            if (actifs.isEmpty) return contenu;
            return Column(children: [
              _enCours(actifs.first),
              Expanded(child: contenu),
            ]);
          }),
        ),
      ),
    ),
    );
  }

  // ---------------------------------------------------------------- accueil du portail
  static const _site = 'https://www.monsieurbricole.net';

  void _web(String chemin, String titre) {
    gFFI.invokeMethod('mb_web', {'url': '$_site$chemin', 'titre': titre});
  }

  Widget _accueil() {
    final pret = _etape == _Etape.pret;
    final tuiles = <Widget>[
      _tuile(Icons.storefront_rounded, 'Boutique', 'Outils, pièces, trouvailles',
          _bleu, () => _web('/boutique', 'Boutique')),
      _tuile(Icons.build_circle_rounded, 'Services', 'Le Circuit : réparation, informatique',
          _vert, () => _web('/circuit', 'Services')),
      _tuile(Icons.view_in_ar_rounded, 'Centre 3D', 'Le centre d’achat du Cercle',
          const Color(0xFF6B4E16), () => _web('/centre', 'Centre 3D')),
      _tuile(Icons.handyman_rounded, 'Coffre à outils', 'Calculateurs et outils gratuits',
          const Color(0xFF7A3B2E), () => _web('/coffre', 'Coffre à outils')),
      _tuile(Icons.smart_toy_rounded, 'Octet', 'Posez votre question',
          const Color(0xFF2E5A7A), () => _web('/support?octet=1', 'Octet')),
      _tuile(Icons.support_agent_rounded, 'Aide à distance',
          pret ? 'Prêt' : 'À préparer (1 minute)', _or, () {
        setState(() => _aideOuverte = true);
        _rafraichir();
      }, texteFonce: true, pastille: !pret),
    ];
    return LayoutBuilder(builder: (context, c) {
      final colonnes = c.maxWidth > 600 ? 3 : 2;
      return GridView.count(
        padding: const EdgeInsets.all(14),
        crossAxisCount: colonnes,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 0.92,
        children: tuiles,
      );
    });
  }

  Widget _tuile(IconData icone, String titre, String sous, Color fond,
      VoidCallback action,
      {bool texteFonce = false, bool pastille = false}) {
    final couleur = texteFonce ? _bleu : _beige;
    return Material(
      color: fond,
      borderRadius: BorderRadius.circular(22),
      elevation: 3,
      child: InkWell(
        key: ValueKey('mb-tuile-$titre'),
        borderRadius: BorderRadius.circular(22),
        onTap: action,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Stack(children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icone, size: 64, color: texteFonce ? _bleu : _or),
                const SizedBox(height: 10),
                Text(titre,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: couleur)),
                const SizedBox(height: 4),
                Text(sous,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14, color: couleur.withOpacity(0.85))),
              ],
            ),
            if (pastille)
              const Positioned(
                  right: 0,
                  top: 0,
                  child: CircleAvatar(radius: 8, backgroundColor: Colors.red)),
          ]),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- étapes
  Widget _etapes() {
    final etape = _etape;
    final liste = <_Etape>[
      if (_sdk >= 33) _Etape.avis,
      if (!_batterieLibre || etape == _Etape.batterie) _Etape.batterie,
      _Etape.controle,
    ];
    final n = liste.indexOf(etape) + 1;
    String titre, texte, bouton;
    Widget? dessin;
    switch (etape) {
      case _Etape.avis:
        titre = 'Recevoir les avis';
        texte =
            'Pour vous prévenir quand Sébastien ou Octet veut vous aider.\n\nAndroid vous le demande : touchez « Autoriser ».';
        bouton = 'Continuer';
        dessin = _dessinFenetre('Autoriser les notifications ?', 'Autoriser');
        break;
      case _Etape.batterie:
        titre = 'Rester joignable';
        texte =
            'Pour qu’Android n’endorme pas l’application la nuit : Sébastien ou Octet pourra vous joindre en tout temps.\n\nAndroid vous le demande : touchez « Autoriser ».';
        bouton = 'Continuer';
        dessin = _dessinFenetre(
            'Laisser l’application fonctionner en arrière-plan ?', 'Autoriser');
        break;
      case _Etape.controle:
        titre = 'Permettre l’aide sur l’écran';
        texte =
            'Android ouvre le réglage « Accessibilité ».\n\n1. Touchez « Assistance Monsieur Bricole ».\n2. Activez l’interrupteur.\n3. Touchez « Autoriser ».\n\nL’application revient toute seule.';
        bouton = 'Ouvrir le réglage';
        dessin = _dessinInterrupteur();
        break;
      case _Etape.ecran:
        titre = 'Partager l’écran';
        texte =
            'Pour que Sébastien ou Octet voie ce que vous voyez, seulement pendant l’aide que vous acceptez.\n\nAndroid vous le demande : touchez « Commencer » (ou « Démarrer maintenant »).';
        bouton = 'Continuer';
        dessin = _dessinFenetre('Commencer à partager ?', 'Commencer');
        break;
      case _Etape.pret:
        return _pret();
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Étape $n sur ${liste.length}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black54, fontSize: 16)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < liste.length; i++)
                Container(
                  width: 40,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                      color: i < n ? _or : Colors.black12,
                      borderRadius: BorderRadius.circular(3)),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text(titre,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 26, fontWeight: FontWeight.bold, color: _vert)),
          const SizedBox(height: 16),
          Text(texte,
              style: const TextStyle(
                  fontSize: 19, height: 1.35, color: Colors.black87)),
          const SizedBox(height: 20),
          if (dessin != null) Center(child: dessin),
          const SizedBox(height: 24),
          SizedBox(
            height: 64,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _vert,
                foregroundColor: _or,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _agir,
              child: Text(bouton,
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.bold)),
            ),
          ),
          if (etape == _Etape.controle && _controleDemande && _sdk >= 33)
            _aideRestreint(),
        ],
      ),
    );
  }

  // Android 13+ : une app installée depuis le navigateur a l'interrupteur grisé
  // (« paramètre restreint ») tant que le client ne l'a pas débloqué.
  Widget _aideRestreint() {
    return Container(
      margin: const EdgeInsets.only(top: 24),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _or, width: 2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('L’interrupteur est gris ?',
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.bold, color: _vert)),
          const SizedBox(height: 8),
          const Text(
            '1. Touchez « Infos sur l’appli » ci-dessous.\n'
            '2. En haut à droite, touchez ⋮ (trois points).\n'
            '3. Touchez « Autoriser les paramètres restreints » et confirmez.\n'
            '4. Revenez ici et touchez « Ouvrir le réglage ».',
            style: TextStyle(fontSize: 17, height: 1.35),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
                foregroundColor: _vert,
                side: const BorderSide(color: _vert, width: 2),
                minimumSize: const Size.fromHeight(52)),
            onPressed: () => gFFI.invokeMethod('mb_ouvrir_infos_appli'),
            child: const Text('Infos sur l’appli', style: TextStyle(fontSize: 18)),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- prêt
  Widget _pret() {
    // Sans liaison au compte après 2 minutes : afficher le numéro de l'appareil (à dicter).
    final montrerId = !_relie &&
        _id.isNotEmpty &&
        DateTime.now().difference(_debut) > const Duration(minutes: 2);
    return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.check_circle_rounded, color: _vert, size: 96),
              const SizedBox(height: 20),
              Text('Prêt.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 34, fontWeight: FontWeight.bold, color: _vert)),
              const SizedBox(height: 16),
              const Text('Sébastien ou Octet peut vous aider.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, color: Colors.black87)),
              const SizedBox(height: 12),
              const Text(
                  'Quand on se connecte : touchez « Accepter », puis « Démarrer maintenant ».',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87)),
              if (_relie) ...[
                const SizedBox(height: 18),
                Text(
                    _prenom.isNotEmpty
                        ? 'Relié au compte de $_prenom'
                        : 'Relié à votre compte',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17, color: _vert)),
              ],
              const SizedBox(height: 28),
              if (!_batterieLibre)
                TextButton(
                  onPressed: () => gFFI.invokeMethod('mb_demander_batterie'),
                  child: const Text(
                      'Android peut endormir l’application la nuit. Touchez ici pour l’en empêcher.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: _vert)),
                ),
              if (montrerId) ...[
                const SizedBox(height: 24),
                Text('Numéro de cet appareil : ${_formaterId(_id)}',
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(fontSize: 15, color: Colors.black45)),
              ],
            ],
          ),
    );
  }

  // ---------------------------------------------------------------- demandes
  Future<void> _repondre(Client c, bool oui) async {
    gFFI.dialogManager.dismissByTag(getLoginDialogTag(c.id));
    await gFFI.invokeMethod('mb_repondre', {'id': c.id, 'accepter': oui});
    await Future.delayed(const Duration(milliseconds: 400));
    _etatClients = '';
    await _rafraichir();
  }

  Widget _demande(Client c) {
    final qui = c.name.isNotEmpty ? c.name : 'Monsieur Bricole';
    return SingleChildScrollView(
      // ServerModel.scrollToBottom() vise ce contrôleur à chaque nouvelle demande.
      controller: gFFI.serverModel.controller,
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.support_agent_rounded, color: _vert, size: 96),
          const SizedBox(height: 16),
          const Text('Demande d’aide',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 32, fontWeight: FontWeight.bold, color: _vert)),
          const SizedBox(height: 14),
          Text('$qui veut voir votre écran pour vous aider.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, color: Colors.black87)),
          const SizedBox(height: 10),
          const Text(
              'Après « Accepter », Android demande « Démarrer maintenant » : touchez-le aussi. Le partage s’arrête tout seul à la fin de l’aide.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, color: Colors.black54)),
          const SizedBox(height: 36),
          SizedBox(
            height: 80,
            child: ElevatedButton.icon(
              key: const ValueKey('mb-accepter'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _vert,
                foregroundColor: _or,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: () => _repondre(c, true),
              icon: const Icon(Icons.check_rounded, size: 36),
              label: const Text('Accepter',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 60,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.black54,
                side: const BorderSide(color: Colors.black26, width: 2),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: () => _repondre(c, false),
              child: const Text('Refuser', style: TextStyle(fontSize: 22)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _enCours(Client c) {
    final qui = c.name.isNotEmpty ? c.name : 'Monsieur Bricole';
    return Container(
      width: double.infinity,
      color: _vert,
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(children: [
        const Icon(Icons.visibility_rounded, color: _or),
        const SizedBox(width: 10),
        Expanded(
          child: Text('Aide en cours : $qui voit votre écran.',
              style: const TextStyle(color: _beige, fontSize: 17)),
        ),
        TextButton(
          onPressed: () => bind.cmCloseConnection(connId: c.id),
          child: const Text('Terminer',
              style: TextStyle(
                  color: _or, fontSize: 17, fontWeight: FontWeight.bold)),
        ),
      ]),
    );
  }

  String _formaterId(String id) {
    final b = StringBuffer();
    for (var i = 0; i < id.length; i++) {
      if (i > 0 && (id.length - i) % 3 == 0) b.write(' ');
      b.write(id[i]);
    }
    return b.toString();
  }

  // ---------------------------------------------------------------- dessins
  Widget _dessinFenetre(String question, String bouton) {
    return Container(
      width: 280,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(question,
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              const Text('Refuser',
                  style: TextStyle(fontSize: 16, color: Colors.black38)),
              const SizedBox(width: 18),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                    border: Border.all(color: _or, width: 3),
                    borderRadius: BorderRadius.circular(20)),
                child: Text(bouton,
                    style: const TextStyle(
                        fontSize: 16,
                        color: Color(0xFF1A5FB4),
                        fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dessinInterrupteur() {
    return Container(
      width: 300,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))
        ],
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text('Utiliser Assistance Monsieur Bricole',
                style: TextStyle(fontSize: 16)),
          ),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
                border: Border.all(color: _or, width: 3),
                borderRadius: BorderRadius.circular(20)),
            child: Container(
              width: 46,
              height: 26,
              decoration: BoxDecoration(
                  color: _vert, borderRadius: BorderRadius.circular(13)),
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.all(3),
              child: Container(
                width: 20,
                height: 20,
                decoration: const BoxDecoration(
                    color: Colors.white, shape: BoxShape.circle),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
