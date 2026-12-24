# Déploiement de l’analyse des preuves

La migration crée un espace privé et fixe le plafond à 10 Mio. Le commutateur est initialement désactivé. Tant que ce réglage reste désactivé, les documents suivent le parcours historique sans analyse. Ne pas annoncer une protection antivirus avant la recette complète.

## Installer le service

1. Provisionner un hôte Linux administré, Docker et le module Compose. Prévoir de la mémoire pour le rechargement des signatures de ClamAV (viser 4 à 8 Go de RAM). Choisir une région autorisée pour le traitement des preuves. Préparer un sous-domaine DNS avec son adresse IP, sans proxy enregistrant les corps des requêtes.
2. Depuis le répertoire `infra/evidence-scan`, créer un fichier local réservé à l’administrateur. N’envoyer aucune clé dans le dépôt ou les tickets.

```sh
umask 077
test ! -e .env && printf 'SCAN_HOST=%s\nSCAN_TOKEN=%s\n' 'scan.example.org' "$(openssl rand -hex 32)" > .env
```

3. Remplacer le domaine fictif dans ce fichier. Examiner et figer les images par empreinte avant déploiement durable. Ouvrir seulement les ports HTTP et HTTPS pour Caddy, en plus de l’administration restreinte. Ne jamais publier les ports 3310 ou 8080. Le proxy HTTPS est joignable par Supabase et exige un jeton sur chaque analyse. Ce déploiement ne constitue pas un VPN.
4. Lancer les commandes suivantes. Attendre la mise à jour des signatures et vérifier les limites de décompression. Activer les alertes sur les archives et documents chiffrés et les limites dépassées dans la configuration ClamAV du serveur avant recette.

```sh
docker compose config --quiet
docker compose pull
docker compose up -d
docker compose exec clamav clamdscan --version
docker compose exec scanner python -B -c "import sys; sys.path.insert(0,'/app'); import scanner; print(scanner.scan(b'GapTrack verification','txt'))"
```

Le dernier contrôle doit répondre `clean`. Le service exige des signatures de moins de 48 heures. Superviser les mises à jour, les indisponibilités, l’espace disque, les temps de réponse et les quotas d’envoi. Ne jamais journaliser de contenu ni les en-têtes d’autorisation.

5. Dans les secrets des fonctions Supabase, définir `SCAN_TOKEN` avec la même valeur et `SCAN_URL` avec l’URL complète `https://votre-domaine/scan`. Le serveur ClamAV n’a besoin d’aucune clé Supabase. Garder la vérification JWT de la fonction activée.

## Recette et activation

- Déployer la migration, la fonction et le client sur un projet de recette. Configurer l’origine de recette dans la liste des origines de la fonction. Utiliser uniquement des comptes de test.
- Exécuter `python3 -m unittest -v` dans ce dossier et `node --experimental-strip-types test-edge.mjs` avec Node 24. Ces tests simulent le moteur et le stockage. Le test SQL est transactionnel.
- Activer le commutateur sur le projet de recette. Déposer puis dupliquer un fichier texte inoffensif. Tester le rejet d’un document de format incohérent, le fichier officiel de test antivirus EICAR dans un environnement contrôlé, la panne moteur et la séparation des comptes. Confirmer que le téléchargement d’un ancien document fonctionne et que l’écriture directe dans le stockage final est interdite. Vérifier également l’absence d’accès client à la quarantaine.
- Après validation, publier le client en production puis activer le même commutateur. Les anciens onglets devront être rechargés.

```sql
update private.evidence_scan_settings set enabled = true where singleton;
select public.gaptrack_scan_enabled();
```

## Conservation et incidents

Les preuves déjà déposées et les documents conservés exclusivement en local ne sont pas analysés. Les formats cloud admis sont PDF, PNG, JPEG, TXT ou CSV UTF-8 et DOCX, XLSX, PPTX sans macros. Les contrôles de format sont préliminaires. Un verdict antivirus ne garantit pas l’innocuité absolue du contenu.

Une analyse échouée exige un nouvel envoi manuel. Les objets refusés ou en attente sont inaccessibles aux clients. Une purge de 100 objets de plus de 24 heures est lancée à chaque nouveau dépôt autorisé. Planifier aussi un POST horaire vers `/functions/v1/gaptrack-scan-evidence/purge` depuis une tâche serveur de confiance avec le jeton service_role Supabase du projet en Bearer. Ne jamais le confier au conteneur d’analyse. Surveiller la purge, car sans tâche planifiée la conservation peut dépasser 24 heures. Traiter les suppressions de compte en purgeant également le préfixe utilisateur de quarantaine via l’API Storage.

En cas de panne, laisser le commutateur actif pour refuser les nouveaux envois. Rétablir ClamAV puis demander un nouvel envoi. Un retour à `enabled=false` réautorise les dépôts directs sans analyse et nécessite une décision explicite de sécurité. Le script de retour arrière complet exige le rétablissement du client précédent et une quarantaine vide.
