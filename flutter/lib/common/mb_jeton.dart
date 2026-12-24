// Assistance Monsieur Bricole : liaison de l'app au compte du client (OP 2026-12-23).
//
// Le portail donne au client un jeton à usage unique de deux façons :
//  - dans le presse-papiers, « MB-AIDE:<jeton> », copié au moment où il touche « Télécharger » ;
//  - par le lien profond mbaide://lier?jeton=<jeton> (bouton « Ouvrir l'aide »).
// L'app range le jeton dans l'option « mb-jeton ». La boucle Rust mb_inscription (src/common.rs)
// l'envoie au site avec l'ID de l'appareil et note « mb-jeton-envoye », « mb-relie », « mb-prenom ».

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/platform_model.dart';

const kMbPrefixeJeton = 'MB-AIDE:';
const kMbSchema = 'mbaide';
final _reJeton = RegExp(r'^[A-Za-z0-9_-]{20,60}$');

Future<bool> mbEnregistrerJeton(String brut) async {
  var j = brut.trim();
  if (j.startsWith(kMbPrefixeJeton)) j = j.substring(kMbPrefixeJeton.length);
  if (!_reJeton.hasMatch(j)) return false;
  try {
    if (await bind.mainGetOption(key: 'mb-jeton-envoye') == j) return true;
    await bind.mainSetOption(key: 'mb-jeton', value: j);
    return true;
  } catch (e) {
    debugPrint('mbEnregistrerJeton: $e');
    return false;
  }
}

/// Lit « MB-AIDE:<jeton> » dans le presse-papiers, puis l'efface (jeton personnel).
Future<bool> mbLirePressePapiers() async {
  try {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = (d?.text ?? '').trim();
    if (!t.startsWith(kMbPrefixeJeton)) return false;
    final ok = await mbEnregistrerJeton(t);
    if (ok) await Clipboard.setData(const ClipboardData(text: ''));
    return ok;
  } catch (e) {
    debugPrint('mbLirePressePapiers: $e');
    return false;
  }
}

/// mbaide://lier?jeton=… ; vrai si le lien est le nôtre (même si le jeton est invalide).
bool mbLienProfond(Uri? uri) {
  if (uri == null || uri.scheme != kMbSchema) return false;
  // mbaide://centre?jeton=… = retour de la connexion Google au centre : traité côté Android.
  if (uri.host == 'centre') return true;
  final j = uri.queryParameters['jeton'] ?? '';
  mbEnregistrerJeton(j);
  return true;
}

Future<bool> mbRelie() async {
  try {
    return await bind.mainGetOption(key: 'mb-relie') == 'Y';
  } catch (_) {
    return false;
  }
}
