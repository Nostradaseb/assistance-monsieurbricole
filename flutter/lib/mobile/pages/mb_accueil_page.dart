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
import 'server_page.dart' show ConnectionManager;

const _vert = Color(0xFF0D2A1F);
const _or = Color(0xFFD4A843);
const _beige = Color(0xFFF5F0E4);

enum _Etape { avis, controle, ecran, pret }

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Pas de fenêtre flottante (une autorisation de moins à donner).
    bind.mainSetLocalOption(key: kOptionDisableFloatingWindow, value: 'Y');
    _liens = uriLinkStream.listen((uri) => mbLienProfond(uri), onError: (_) {});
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
      final avis = sdk < 33 ||
          await AndroidPermissionManager.check(kAndroid13Notification);
      final relie = await mbRelie();
      final prenom = await bind.mainGetOption(key: 'mb-prenom');
      final id = await bind.mainGetMyId();
      if (!mounted) return;
      setState(() {
        _sdk = sdk;
        _avisOk = avis;
        _controleOk = etat?['input'] == true;
        _ecranOk = etat?['media'] == true;
        _relie = relie;
        _prenom = prenom;
        _id = id;
        _premierEtat = true;
      });
      // Une fois prêt, toute autorisation perdue plus tard (redémarrage, Android 14 qui
      // redemande le partage d'écran) rouvre son écran système toute seule.
      if (_etape == _Etape.pret) _dejaOuvert.clear();
      _ouvrirAuto();
    } catch (e) {
      debugPrint('MbAccueil._rafraichir: $e');
    }
  }

  _Etape get _etape {
    if (!_avisOk) return _Etape.avis;
    if (!_controleOk) return _Etape.controle;
    if (!_ecranOk) return _Etape.ecran;
    return _Etape.pret;
  }

  void _ouvrirAuto() {
    final e = _etape;
    if (e == _Etape.pret || _dejaOuvert.contains(e) || !_auPremierPlan) return;
    if (_auto?.isActive == true) return;
    // Le temps de lire l'explication et de voir le dessin.
    _auto = Timer(Duration(milliseconds: e == _Etape.avis ? 1200 : 3500), () {
      if (!mounted || !_auPremierPlan || _etape != e || _dejaOuvert.contains(e)) {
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
    return Scaffold(
      backgroundColor: _beige,
      appBar: AppBar(
        backgroundColor: _vert,
        foregroundColor: _or,
        centerTitle: true,
        title: GestureDetector(
          // Appui long sur le titre : écran complet d'origine (dépannage par Sébastien).
          onLongPress: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => HomePage())),
          child: const Text('Assistance Monsieur Bricole',
              style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      body: SafeArea(
        child: !_premierEtat
            ? const Center(child: CircularProgressIndicator(color: _vert))
            : _etape == _Etape.pret
                ? _pret()
                : _etapes(),
      ),
    );
  }

  // ---------------------------------------------------------------- étapes
  Widget _etapes() {
    final etape = _etape;
    final liste = <_Etape>[
      if (_sdk >= 33) _Etape.avis,
      _Etape.controle,
      _Etape.ecran,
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
    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Consumer<ServerModel>(
        builder: (context, serverModel, _) => SingleChildScrollView(
          controller: gFFI.serverModel.controller,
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
              const Text('Touchez Accepter quand on se connecte.',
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
              if (serverModel.clients.isNotEmpty) const ConnectionManager(),
              if (montrerId) ...[
                const SizedBox(height: 24),
                Text('Numéro de cet appareil : ${_formaterId(_id)}',
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(fontSize: 15, color: Colors.black45)),
              ],
            ],
          ),
        ),
      ),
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
