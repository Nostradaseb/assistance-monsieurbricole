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
  'gym': Icons.fitness_center_rounded,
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

// Tuiles peintes livrées dans l'app (assets/tuile_<id>.jpg). Une tuile ajoutée plus tard par le site
// peut donner son image (« image », sur notre site) ; sans image, elle garde son icône dorée.
const _peintes = {
  'aide', 'boutique', 'centre', 'coffre', 'compte', 'cuisine', 'discovery', //
  'encan', 'grimoire', 'jeux', 'lecture', 'octet', 'services'
};

class MbTuile {
  final String id, titre, sous, chemin, icone, image;
  final bool large;
  const MbTuile(this.id, this.titre, this.sous, this.chemin,
      {String? icone, this.large = false, this.image = ''})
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
        icone: '${d['icone'] ?? id}',
        large: d['large'] == true,
        image: RegExp(r'^/app/tuiles/[a-z0-9-]{1,30}\.jpg$')
                .hasMatch('${d['image'] ?? ''}')
            ? '${d['image']}'
            : '');
  }
}

bool mbCheminSur(String c) => RegExp(r'^/(?!/)[\w\-./?=&%#]*$').hasMatch(c);

const _parDefaut = <MbTuile>[
  MbTuile('centre', 'Centre 3D', 'Visitez nos boutiques', '/centre',
      large: true),
  MbTuile('avatars', 'Parler à l’équipe du Cercle',
      'Cuisine, bricolage, livres, ordinateur…', '/avatars',
      icone: 'octet', large: true, image: '/app/tuiles/avatars.jpg'),
  MbTuile('boutique', 'Boutique', 'Outils, pièces, trouvailles', '/boutique'),
  MbTuile('jeux', 'Jeux', 'Toc, cartes et dés', '/arcade#jouer'),
  MbTuile('cuisine', 'La Cuisine', 'Repas et liste d’épicerie', '/cuisine',
      icone: 'epicerie'),
  MbTuile('gym', 'Le Gym', 'Votre coach, votre plan', '/gym/coach',
      icone: 'gym', image: '/app/tuiles/gym.jpg'),
  MbTuile('lecture', 'Lire', 'Des livres gratuits', '/librairie/lire',
      icone: 'livre'),
  MbTuile('coffre', 'Coffre à outils', 'Calculateurs gratuits', '/coffre'),
  MbTuile('grimoire', 'Le Grimoire', 'Le livre du savoir', '/grimoire'),
  MbTuile('discovery', 'Discovery', 'La science dans la cour', '/discovery'),
  MbTuile('services', 'Services', 'Maison, techno, animaux', '/services'),
  MbTuile('aide', 'Aide à distance', '', ''),
  MbTuile('compte', 'Mon compte', 'Commandes, abonnement, crédits', '/compte',
      large: true),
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
    if (!l.any((t) => t.id == 'aide')) l.add(_parDefaut.firstWhere((t) => t.id == 'aide'));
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
          fit: BoxFit.cover, alignment: Alignment.topCenter),
      LayoutBuilder(builder: (context, c) {
        final colonnes = c.maxWidth > 600 ? 3 : 2;
        return ListView(
          padding: const EdgeInsets.only(bottom: 22),
          children: [
            _entete(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Obx(() => stateGlobal.updateUrl.value.isEmpty
                      ? const SizedBox.shrink()
                      : _bandeau(
                          Icons.system_update_rounded,
                          'Une nouvelle version est prête. Touchez pour l’installer.',
                          () => _web('/application', 'Mise à jour'))),
                  if (_annonce.isNotEmpty)
                    _bandeau(Icons.auto_awesome_rounded, _annonce,
                        () => _web(_annonceChemin, 'Excalibur')),
                  ..._rangees(colonnes),
                ],
              ),
            ),
          ],
        );
      }),
    ]);
  }

  // L'épée dans la pierre, qui se fond dans le ciel derrière les tuiles.
  Widget _entete() => SizedBox(
        height: 200,
        child: Stack(fit: StackFit.expand, children: [
          ExcludeSemantics(
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, .62, 1],
                colors: [Colors.white, Colors.white, Colors.transparent],
              ).createShader(r),
              child: Image.asset('assets/excalibur_fond.jpg',
                  fit: BoxFit.cover, alignment: const Alignment(0, .52)),
            ),
          ),
          Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Text('On va où?',
                  style: mbTitre.copyWith(
                      fontSize: 27,
                      color: mbBeige,
                      shadows: const [
                        Shadow(blurRadius: 14, color: Colors.black)
                      ])),
            ),
          ),
        ]),
      );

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

  Widget _dorure(MbTuile t) => Align(
      alignment: Alignment.topLeft,
      child: Padding(
          padding: const EdgeInsets.all(14),
          child: Icon(_icones[t.icone] ?? Icons.star_rounded,
              size: 44, color: mbOr)));

  Widget _image(MbTuile t) => _peintes.contains(t.id)
      ? Image.asset('assets/tuile_${t.id}.jpg',
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => _dorure(t))
      : t.image.isNotEmpty
          ? Image.network('$_site${t.image}',
              fit: BoxFit.cover, errorBuilder: (_, __, ___) => _dorure(t))
          : _dorure(t);

  Widget _carte(MbTuile t) {
    final sous = t.id == 'aide'
        ? (widget.aidePrete ? 'Prêt' : 'Touchez, on vous aide')
        : t.sous;
    final forme = BorderRadius.circular(18);
    // La première grande tuile est la vedette ; les autres grandes restent basses.
    final vedette = t.large && _tuiles.first.id == t.id;
    return Material(
      color: const Color(0xFF101A3A),
      borderRadius: forme,
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Positioned.fill(child: ExcludeSemantics(child: _image(t))),
        // Voile : le texte reste lisible sur la peinture
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [.3, .6, 1],
                colors: [
                  Color(0x000A0E1A),
                  Color(0xA60A0E1A),
                  Color(0xF20A0E1A)
                ],
              ),
            ),
          ),
        ),
        InkWell(
          key: ValueKey('mb-tuile-${t.id}'),
          borderRadius: forme,
          onTap: () => _toucher(t),
          child: Container(
            constraints: BoxConstraints(
                minHeight: vedette
                    ? 196
                    : t.large
                        ? 112
                        : 164),
            padding: const EdgeInsets.fromLTRB(13, 60, 10, 12),
            decoration: BoxDecoration(
                borderRadius: forme,
                border: Border.all(color: const Color(0xA6D4A843), width: 1.2)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t.titre,
                    style: mbTitre.copyWith(
                        fontSize: vedette
                            ? 25
                            : t.large
                                ? 21
                                : 17.5,
                        height: 1.15,
                        color: mbBeige)),
                const SizedBox(height: 3),
                Text(sous,
                    style: TextStyle(
                        fontSize: vedette ? 16 : 14,
                        color: const Color(0xFFE3E6F0))),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}
