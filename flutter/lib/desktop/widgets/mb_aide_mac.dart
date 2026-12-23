// Assistance Monsieur Bricole (Mac) : écran d'aide avec un dessin pour les deux autorisations
// que macOS exige du client (Accessibilité, Enregistrement de l'écran), puis « Prêt. ».

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../common/mb_jeton.dart';
import '../../models/platform_model.dart';

const _vert = Color(0xFF0D2A1F);
const _or = Color(0xFFD4A843);
const _beige = Color(0xFFF5F0E4);
const _nomApp = 'MonsieurBricoleSupport';

bool _ouvert = false;

/// À appeler au démarrage de la fenêtre principale (Mac seulement).
Future<void> mbDemarrageMac(BuildContext context) async {
  await mbLirePressePapiers();
  final ecran = bind.mainIsCanScreenRecording(prompt: false);
  final acces = bind.mainIsProcessTrusted(prompt: false);
  if (ecran && acces) return;
  if (_ouvert || !context.mounted) return;
  _ouvert = true;
  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Dialog(
      backgroundColor: _beige,
      insetPadding: EdgeInsets.all(24),
      child: _AideMac(),
    ),
  );
  _ouvert = false;
}

class _AideMac extends StatefulWidget {
  const _AideMac();

  @override
  State<_AideMac> createState() => _AideMacState();
}

class _AideMacState extends State<_AideMac> {
  Timer? _t;
  bool _ecran = false;
  bool _acces = false;
  String _relie = '';

  @override
  void initState() {
    super.initState();
    _lire();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _lire());
  }

  Future<void> _lireLiaison() async {
    if (await bind.mainGetOption(key: 'mb-relie') != 'Y') return;
    final p = await bind.mainGetOption(key: 'mb-prenom');
    final t = p.isNotEmpty ? 'Relié au compte de $p' : 'Relié à votre compte';
    if (mounted && t != _relie) setState(() => _relie = t);
  }

  void _lire() {
    _lireLiaison();
    final e = bind.mainIsCanScreenRecording(prompt: false);
    final a = bind.mainIsProcessTrusted(prompt: false);
    if (mounted && (e != _ecran || a != _acces)) {
      setState(() {
        _ecran = e;
        _acces = a;
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pret = _ecran && _acces;
    final etapeAcces = !_acces;
    final titre = pret
        ? 'Prêt.'
        : etapeAcces
            ? 'Étape 1 sur 2 : Accessibilité'
            : 'Étape 2 sur 2 : Enregistrement de l’écran';
    final rubrique = etapeAcces ? 'Accessibilité' : 'Enregistrement de l’écran';
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titre,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 26, fontWeight: FontWeight.bold, color: _vert)),
            const SizedBox(height: 14),
            if (pret) ...[
              const Text(
                  'Sébastien ou Octet peut vous aider.\nCliquez Accepter quand on se connecte.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, height: 1.4)),
              if (_relie.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(_relie,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, color: _vert)),
              ],
              const SizedBox(height: 22),
              _bouton('Fermer', () => Navigator.of(context).pop()),
            ] else ...[
              Text(
                '1. Cliquez « Ouvrir les réglages ».\n'
                '2. Dans « $rubrique », activez l’interrupteur à côté de « $_nomApp ».\n'
                '3. Si le Mac le demande, entrez votre mot de passe.'
                '${etapeAcces ? '' : '\n4. Si le Mac propose « Quitter et rouvrir », acceptez.'}',
                style: const TextStyle(fontSize: 17, height: 1.45),
              ),
              const SizedBox(height: 18),
              FittedBox(
                child: SizedBox(
                  width: 520,
                  height: 250,
                  child: CustomPaint(painter: _DessinReglages(rubrique)),
                ),
              ),
              const SizedBox(height: 18),
              _bouton('Ouvrir les réglages', () {
                if (etapeAcces) {
                  bind.mainIsProcessTrusted(prompt: true);
                  launchUrl(Uri.parse(
                      'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility'));
                } else {
                  bind.mainIsCanScreenRecording(prompt: true);
                  launchUrl(Uri.parse(
                      'x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture'));
                }
              }),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Plus tard', style: TextStyle(color: Colors.black54)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _bouton(String texte, VoidCallback f) => SizedBox(
        height: 54,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
              backgroundColor: _vert,
              foregroundColor: _or,
              shape:
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          onPressed: f,
          child: Text(texte,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        ),
      );
}

/// Dessin d'une fenêtre « Réglages Système » : barre latérale, rubrique, ligne de l'app et
/// interrupteur entouré d'or.
class _DessinReglages extends CustomPainter {
  final String rubrique;
  _DessinReglages(this.rubrique);

  void _texte(Canvas c, String t, Offset o, double taille,
      {Color couleur = Colors.black87, FontWeight poids = FontWeight.normal}) {
    final tp = TextPainter(
        text: TextSpan(
            text: t,
            style: TextStyle(fontSize: taille, color: couleur, fontWeight: poids)),
        textDirection: TextDirection.ltr)
      ..layout(maxWidth: 400);
    tp.paint(c, o);
  }

  @override
  void paint(Canvas c, Size s) {
    final r = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(12));
    c.drawRRect(r, Paint()..color = Colors.white);
    c.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.black26
          ..strokeWidth = 1.5);
    // Pastilles de fenêtre
    for (var i = 0; i < 3; i++) {
      c.drawCircle(Offset(18.0 + i * 18, 16), 6,
          Paint()..color = [Colors.redAccent, Colors.amber, Colors.green][i]);
    }
    // Barre latérale
    c.drawRect(const Rect.fromLTWH(0, 32, 160, 218),
        Paint()..color = const Color(0xFFEDEDED));
    _texte(c, 'Réglages Système', const Offset(14, 40), 12, couleur: Colors.black54);
    final sel = RRect.fromRectAndRadius(
        const Rect.fromLTWH(8, 120, 144, 26), const Radius.circular(6));
    c.drawRRect(sel, Paint()..color = const Color(0xFF1A73E8));
    _texte(c, 'Wi-Fi', const Offset(18, 70), 13);
    _texte(c, 'Général', const Offset(18, 96), 13);
    _texte(c, 'Confidentialité et\nsécurité', const Offset(18, 122), 11,
        couleur: Colors.white, poids: FontWeight.w600);
    _texte(c, 'Bureau et Dock', const Offset(18, 162), 13);
    // Contenu
    _texte(c, rubrique, const Offset(180, 44), 18, poids: FontWeight.bold);
    final ligne = RRect.fromRectAndRadius(
        const Rect.fromLTWH(180, 100, 320, 44), const Radius.circular(8));
    c.drawRRect(ligne, Paint()..color = const Color(0xFFF4F4F4));
    // Icône de l'app
    c.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(190, 108, 28, 28), const Radius.circular(6)),
        Paint()..color = _vert);
    _texte(c, 'MB', const Offset(193, 114), 12, couleur: _or, poids: FontWeight.bold);
    _texte(c, _nomApp, const Offset(228, 112), 14);
    // Interrupteur activé
    final inter = RRect.fromRectAndRadius(
        const Rect.fromLTWH(444, 110, 42, 24), const Radius.circular(12));
    c.drawRRect(inter, Paint()..color = const Color(0xFF1A73E8));
    c.drawCircle(const Offset(474, 122), 10, Paint()..color = Colors.white);
    // Cercle doré + flèche
    c.drawCircle(
        const Offset(465, 122),
        30,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = _or
          ..strokeWidth = 4);
    final fleche = Paint()
      ..color = _or
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    c.drawLine(const Offset(465, 215), const Offset(465, 158), fleche);
    c.drawLine(const Offset(465, 158), const Offset(452, 172), fleche);
    c.drawLine(const Offset(465, 158), const Offset(478, 172), fleche);
    _texte(c, 'Activez ici', const Offset(330, 200), 16, couleur: _vert, poids: FontWeight.bold);
  }

  @override
  bool shouldRepaint(covariant _DessinReglages old) => old.rubrique != rubrique;
}
