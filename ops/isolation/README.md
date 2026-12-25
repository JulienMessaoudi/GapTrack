# P0.6 — Isolation entre entreprises

Depuis la racine du dépôt avec Bash et Docker, lancer `bash ops/isolation/run.sh`.
L’image PostgreSQL 17 doit être disponible ou téléchargeable. Le conteneur temporaire
n’a ni réseau, ni accès au dépôt, ni identifiants Supabase. Il utilise un socket Unix.
Le script s'arrête à la première assertion en échec. La base disparaît à la fin.
Ne jamais charger ces fichiers dans un projet Supabase.

## Ce qui est testé

- Deux entreprises A et B et huit profils fictifs. Chaque contrôle de visibilité
  compare le nombre et le groupe des audits, preuves, objets Storage, commentaires,
  affectations, revues et mentions. L’identité de session est conservée pendant
  les changements de profil. Les opérations métier tournent sous le rôle authenticated.
- Admin avec et sans MFA, refus de modification, affectation et suppression hors
  entreprise, lecteur, contributeur, propriétaire du service avec MFA.
- Suspension, mutation d’un membre de A vers B, suppression logique via la fonction
  d’administration et conservation des preuves de l’ancien membre. Corbeille puis restauration.
- Compte Solo individuel vers Team A, historique personnel et collaboration.
  Retour en Free, essai en cours puis expiré. L’expiration est simulée par la date
  du profil. La facturation et les webhooks ne sont pas exécutés.

## Portée et maintenance

`baseline.sql` est une photographie du 25 décembre 2026. Le dépôt ne contient pas
l’intégralité des migrations initiales. Le fichier reprend les expressions et rôles
de 65 politiques de pg_policies, les droits de table du rôle authenticated,
les fonctions privées nécessaires, le contrôle des affectations et la fonction
de suppression logique. Les tables sont des projections sans données ni contraintes
de production. Les interfaces auth.uid, auth.jwt, mfa_factors et storage.foldername
sont simulées. L’antivirus est désactivé dans la simulation.

Pour chaque changement de droits, comparer le modèle aux politiques, fonctions et
privilèges de la migration et actualiser la photographie dans la même PR avant
de conclure. La CI ne rejoue pas automatiquement les migrations et ne consulte
jamais le service en ligne. Un succès valide ce modèle uniquement.

À couvrir séparément dans une recette Supabase isolée avant mise en service client :
JWT et renouvellement réels, téléchargements et URLs signées, suppressions physiques
Auth et cascades, autres triggers et RPC, interface et sessions hors ligne, départ
du créateur d’un audit partagé et conservation de son historique selon le contrat.
