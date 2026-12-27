// Excalibur : l'accueil à tuiles (OP 2026-12-27, « on garde l'esprit de Merlin »).
//
// Les tuiles viennent du site (/app/accueil.json, écrit dans src/excalibur.js du portail) : une nouvelle
// fonction du site arrive dans l'app sans publier de version. Sans Internet, ou si la réponse est
// invalide, l'app garde la dernière liste reçue, sinon celle d'ici.
//
// Usage : au plus un envoi par jour, totaux anonymes seulement (voir la politique de confidentialité).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import '../../common.dart';
import '../../models/platform_model.dart';
import '../../models/state_model.dart';

const mbNuit = Color(0xFF0A0E1A);
const mbOr = Color(0xFFD4A843);
const mbBeige = Color(0xFFF5F0E4);
const _bleu = Color(0xFF1A2D5E);
const _site = 'https://www.monsieurbricole.net';

const mbTitre = TextStyle(
    fontFamily: 'Cinzel',
    fontVariations: [FontVariation('wght', 700)],
    fontWeight: FontWeight.w700);

const _icones = <String, IconData>{
  'compte': Icons.account_circle_rounded,
  'boutique': Icons.storefront_rounded,
  'services': Icons.build_circle_rounded,
  'centre': Icons.view_in_ar_rounded,
  'octet': Icons.smart_toy_rounded,
  'coffre': Icons.handyman_rounded,
  'grimoire': Icons.auto_stories_rounded,
  'discovery': Icons.travel_explore_rounded,
  'aide': Icons.support_agent_rounded,
  // En réserve pour de futures tuiles
  'encan': Icons.gavel_rounded,
  'blogue': Icons.article_rounded,
  'jeux': Icons.sports_esports_rounded,
  'livre': Icons.menu_book_rounded,
  'ciel': Icons.nights_stay_rounded,
  'epicerie': Icons.shopping_basket_rounded,
  'cadeau': Icons.card_giftcard_rounded,
  'evenement': Icons.event_rounded,
  'musique': Icons.music_note_rounded,
  'photo': Icons.photo_camera_rounded,
  'telephone': Icons.phone_rounded,
  'etoile': Icons.star_rounded,
};

class MbTuile {
  final String id, titre, sous, chemin, icone;
  final bool large;
  const MbTuile(this.id, this.titre, this.sous, this.chemin,
      {String? icone, this.large = false})
      : icone = icone ?? id;

  /// null = tuile invalide (on n'ouvre jamais autre chose qu'une page de notre site).
  static MbTuile? lire(dynamic d) {
    if (d is! Map) return null;
    final id = '${d['id'] ?? ''}', titre = '${d['titre'] ?? ''}';
    final chemin = '${d['chemin'] ?? ''}';
    if (!RegExp(r'^[a-z0-9-]{1,20}$').hasMatch(id) ||
        titre.isEmpty ||
        titre.length > 30) return null;
    if (id != 'aide' && !mbCheminSur(chemin)) return null;
    return MbTuile(id, titre, '${d['sous'] ?? ''}', chemin,
        icone: '${d['icone'] ?? id}', large: d['large'] == true);
  }
}

bool mbCheminSur(String c) => RegExp(r'^/(?!/)[\w\-./?=&%#]*$').hasMatch(c);

const _parDefaut = <MbTuile>[
  MbTuile('compte', 'Mon compte', 'Commandes, abonnement, crédits', '/compte',
      large: true),
  MbTuile('boutique', 'Boutique', 'Outils, pièces, trouvailles', '/boutique'),
  MbTuile('services', 'Services', 'Réparation, informatique', '/circuit'),
  MbTuile('centre', 'Centre 3D', 'Le centre d’achat du Cercle', '/centre'),
  MbTuile('octet', 'Octet', 'Posez votre question', '/support?octet=1'),
  MbTuile('coffre', 'Coffre à outils', 'Calculateurs gratuits', '/coffre'),
  MbTuile('grimoire', 'Le Grimoire', 'Aperçu du livre du savoir', '/grimoire'),
  MbTuile('discovery', 'Discovery', 'La science dans la cour', '/discovery'),
  MbTuile('aide', 'Aide à distance', '', ''),
];

/// Liste lue du JSON du site ; null si elle est inutilisable.
List<MbTuile>? mbLireTuiles(String corps) {
  try {
    final d = jsonDecode(corps);
    if (d is! Map || d['schema'] != 1 || d['tuiles'] is! List) return null;
    final l = <MbTuile>[];
    for (final x in d['tuiles'] as List) {
      final t = MbTuile.lire(x);
      if (t != null && !l.any((y) => y.id == t.id)) l.add(t);
    }
    // L'aide à distance fait partie de l'app elle-même : jamais retirée par le site.
    if (!l.any((t) => t.id == 'aide')) l.add(_parDefaut.last);
    return l.length < 4 ? null : l;
  } catch (_) {
    return null;
  }
}

class MbTuiles extends StatefulWidget {
  final bool aidePrete;
  final VoidCallback ouvrirAide;
  const MbTuiles({Key? key, required this.aidePrete, required this.ouvrirAide})
      : super(key: key);

  @override
  State<MbTuiles> createState() => _MbTuilesState();
}

class _MbTuilesState extends State<MbTuiles> with WidgetsBindingObserver {
  List<MbTuile> _tuiles = _parDefaut;
  String _annonce = '', _annonceChemin = '';
  DateTime? _lu;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appliquer(bind.mainGetLocalOption(key: 'mb-accueil'));
    _actualiser();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _actualiser();
  }

  void _appliquer(String corps) {
    if (corps.isEmpty) return;
    final l = mbLireTuiles(corps);
    if (l == null) return;
    final a = (jsonDecode(corps) as Map)['annonce'];
    final texte = a is Map ? '${a['texte'] ?? ''}' : '';
    final chemin = a is Map ? '${a['chemin'] ?? ''}' : '';
    _tuiles = l;
    _annonce = texte.length <= 120 && mbCheminSur(chemin) ? texte : '';
    _annonceChemin = chemin;
  }

  Future<void> _actualiser() async {
    final m = DateTime.now();
    if (_lu != null && m.difference(_lu!).inMinutes < 30) return;
    _lu = m;
    unawaited(_envoyerUsage());
    unawaited(brandCheckUpdate());
    try {
      final r = await http
          .get(Uri.parse('$_site/app/accueil.json'))
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return;
      final corps = utf8.decode(r.bodyBytes);
      if (mbLireTuiles(corps) == null) return;
      await bind.mainSetLocalOption(key: 'mb-accueil', value: corps);
      if (mounted) setState(() => _appliquer(corps));
    } catch (e) {
      _lu = null; // pas d'Internet : on réessaie au prochain retour dans l'app
      debugPrint('MbTuiles._actualiser: $e');
    }
  }

  // ------------------------------------------------------------ usage anonyme
  Map<String, dynamic> _compteurs() {
    try {
      return Map<String, dynamic>.from(
          jsonDecode(bind.mainGetLocalOption(key: 'mb-usage')) as Map);
    } catch (_) {
      return {};
    }
  }

  void _compter(String id) {
    final c = _compteurs();
    c[id] = ((c[id] as int?) ?? 0) + 1;
    bind.mainSetLocalOption(key: 'mb-usage', value: jsonEncode(c));
  }

  Future<void> _envoyerUsage() async {
    final jour = DateTime.now().toIso8601String().substring(0, 10);
    if (bind.mainGetLocalOption(key: 'mb-usage-jour') == jour) return;
    try {
      final etat =
          await gFFI.invokeMethodWithResult<Map<dynamic, dynamic>>('mb_etat');
      final envoyes = _compteurs();
      final r = await http
          .post(Uri.parse('$_site/api/app/usage'),
              headers: {'content-type': 'application/json'},
              body: jsonEncode({
                'v': kBrandBuild,
                'premier':
                    bind.mainGetLocalOption(key: 'mb-usage-jour').isEmpty,
                'essai': etat?['emulateur'] == true,
                't': envoyes,
              }))
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 204) return;
      await bind.mainSetLocalOption(key: 'mb-usage-jour', value: jour);
      // On retire seulement ce qui vient d'être envoyé
      final c = _compteurs();
      envoyes.forEach((k, n) {
        final reste = ((c[k] as int?) ?? 0) - (n as int);
        reste > 0 ? c[k] = reste : c.remove(k);
      });
      await bind.mainSetLocalOption(key: 'mb-usage', value: jsonEncode(c));
    } catch (e) {
      debugPrint('MbTuiles._envoyerUsage: $e');
    }
  }

  // ------------------------------------------------------------ affichage
  void _web(String chemin, String titre) => gFFI
      .invokeMethod('mb_web', {'url': '$_site$chemin', 'titre': titre});

  void _toucher(MbTuile t) {
    _compter(t.id);
    t.id == 'aide' ? widget.ouvrirAide() : _web(t.chemin, t.titre);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      Image.asset('assets/excalibur_fond.jpg',
          fit: BoxFit.cover, alignment: Alignment.bottomCenter),
      LayoutBuilder(builder: (context, c) {
        final colonnes = c.maxWidth > 600 ? 3 : 2;
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 22),
          children: [
            Obx(() => stateGlobal.updateUrl.value.isEmpty
                ? const SizedBox.shrink()
                : _bandeau(Icons.system_update_rounded,
                    'Une nouvelle version est prête. Touchez pour l’installer.',
                    () => _web('/application', 'Mise à jour'))),
            if (_annonce.isNotEmpty)
              _bandeau(Icons.auto_awesome_rounded, _annonce,
                  () => _web(_annonceChemin, 'Excalibur')),
            ..._rangees(colonnes),
          ],
        );
      }),
    ]);
  }

  Widget _bandeau(IconData icone, String texte, VoidCallback action) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: mbOr,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: action,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Icon(icone, color: _bleu, size: 28),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(texte,
                        style: const TextStyle(
                            color: _bleu,
                            fontSize: 16,
                            fontWeight: FontWeight.w700))),
              ]),
            ),
          ),
        ),
      );

  // Rangées de hauteur libre : les textes agrandis par le téléphone ne débordent jamais.
  List<Widget> _rangees(int colonnes) {
    final sortie = <Widget>[];
    var rang = <MbTuile>[];
    void vider() {
      if (rang.isEmpty) return;
      final l = rang;
      rang = [];
      sortie.add(Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < l.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: _carte(l[i])),
            ],
          ]),
        ),
      ));
    }

    for (final t in _tuiles) {
      if (t.large) {
        vider();
        rang.add(t);
        vider();
      } else {
        rang.add(t);
        if (rang.length == colonnes) vider();
      }
    }
    vider();
    return sortie;
  }

  Widget _carte(MbTuile t) {
    final aide = t.id == 'aide';
    final sous =
        aide ? (widget.aidePrete ? 'Prêt' : 'À préparer (1 minute)') : t.sous;
    final icone = Icon(_icones[t.icone] ?? Icons.star_rounded,
        size: t.large ? 46 : 42, color: mbOr);
    final textes = [
      Text(t.titre,
          textAlign: t.large ? TextAlign.left : TextAlign.center,
          style: mbTitre.copyWith(
              fontSize: t.large ? 21 : 17, height: 1.15, color: mbBeige)),
      const SizedBox(height: 4),
      Text(sous,
          textAlign: t.large ? TextAlign.left : TextAlign.center,
          style: const TextStyle(fontSize: 14, color: Color(0xFFD5D9E8))),
    ];
    return Material(
      color: const Color(0xD9101A3A),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xA6D4A843), width: 1.2)),
      child: InkWell(
        key: ValueKey('mb-tuile-${t.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: () => _toucher(t),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: t.large ? 18 : 10, vertical: t.large ? 14 : 15),
          child: t.large
              ? Row(children: [
                  icone,
                  const SizedBox(width: 16),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: textes)),
                  const Icon(Icons.chevron_right_rounded,
                      color: mbOr, size: 30),
                ])
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [icone, const SizedBox(height: 8), ...textes]),
        ),
      ),
    );
  }
}
