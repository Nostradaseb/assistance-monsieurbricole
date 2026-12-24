# Assistance Monsieur Bricole 1.5.5-mb5 (Android)

Correctifs Android après l'essai sur un vrai téléphone (Samsung S23 Ultra, Android 14, 2026-12-24).
Windows reste en 1.5.5-mb3. Mac : pas de nouvelle version.

## Demande d'aide toujours visible
- Avis « Demande d'aide : touchez Accepter » sur un canal à part, importance haute, sonnerie,
  visible sur l'écran verrouillé, en plein écran (full-screen intent), avec les boutons
  **Accepter** et **Refuser** directement dans l'avis.
- L'application se met elle-même au premier plan quand une demande arrive.
- L'écran de l'application montre la demande en attente avec un gros bouton Accepter / Refuser,
  par-dessus tout le reste (étapes comprises), même si l'interface a été recréée après la demande
  (la liste des demandes est relue dans le moteur à chaque ouverture et aux 2 secondes).
- Pendant une séance : bandeau « Aide en cours » avec un bouton Terminer.
- Android 14 : si le partage d'écran (à usage unique) a expiré depuis la séance précédente, il est
  redemandé dès que le client accepte, et l'image démarre aussitôt après « Démarrer maintenant ».

## Rester joignable la nuit
- Nouvelle étape au premier lancement (un toucher) : exemption d'optimisation de la batterie
  (« Autoriser l'exécution en arrière-plan »). Demandée une seule fois ; si refusée, un rappel
  discret reste sur l'écran « Prêt ». Le service reste au premier plan.

## Glissements
- Les glissements rapides venant du technicien sont tracés en entier et rejoués d'un seul geste
  (plus fiable pour faire défiler). Appui long puis déplacement : comportement d'origine.

Source : RustDesk 1.5.5 (AGPL-3.0), dépôt Nostradaseb/assistance-monsieurbricole, branche assistance-mobile.
