# Assistance Monsieur Bricole 1.5.5-mb4 (Android et Mac)

Première version pour téléphone Android et pour Mac. Windows reste en 1.5.5-mb3.

## Android (Assistance-MonsieurBricole.apk)
- Application « Assistance Monsieur Bricole », icône MB, nom de paquet net.monsieurbricole.assistance.
- Serveur de rendez-vous, relais et clé publique de Monsieur Bricole intégrés : rien à configurer.
- Premier lancement en 3 étapes guidées, avec dessins : avis (Android 13+), contrôle (accessibilité,
  liste Accessibilité ouverte avec l'app en évidence, retour automatique dès l'activation),
  partage de l'écran ; chaque écran système s'ouvre tout seul (redemandé seul s'il est perdu).
- Aide intégrée pour l'interrupteur grisé d'Android 13+ (« Autoriser les paramètres restreints »).
- Liaison automatique au compte du client : jeton « MB-AIDE:<jeton> » lu dans le presse-papiers ou
  lien mbaide://lier?jeton=<jeton> ; envoi de l'ID au site (/support/inscription, plateforme android).
- Écran final : « Prêt. Sébastien ou Octet peut vous aider. Touchez Accepter quand on se connecte. »
- Chaque séance doit être acceptée sur le téléphone (mode « clic »).
- Appui long sur le titre : écran complet RustDesk d'origine (dépannage).

## Mac (Assistance-MonsieurBricole-Mac-*.dmg)
- Application MonsieurBricoleSupport, préréglée sur le serveur de Monsieur Bricole.
- Écran d'aide avec dessin pour Accessibilité et Enregistrement de l'écran, puis « Prêt. ».
- Même liaison au compte (presse-papiers ou mbaide://), plateforme macos.
- Non signée par Apple (pas de compte développeur) : au premier lancement, clic droit → Ouvrir,
  ou Réglages Système → Confidentialité et sécurité → « Ouvrir quand même ».

## Commun
- Inscription : la boucle renvoie l'inscription quand un nouveau jeton arrive (nouveau mot de passe
  permanent, mot de passe jamais affiché).
- Vérification des mises à jour : la plus haute version -mbN qui a un fichier pour cette plateforme.

Source : RustDesk 1.5.5 (AGPL-3.0), dépôt Nostradaseb/assistance-monsieurbricole, branche assistance-mobile.
