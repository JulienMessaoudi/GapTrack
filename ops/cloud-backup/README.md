# GapTrack — sauvegardes cloud et reprise

## Périmètre et coûts

Les copies sont stockées dans le projet Supabase **GapTrack Backups** à Paris. Le projet source est à Londres. Le compte Supabase et les quotas restent communs à l’organisation. Le compte technique ne peut ni remplacer une archive ni la supprimer pendant 31 jours. Un administrateur de l’infrastructure conserve ses droits. Il ne s’agit donc pas d’un stockage immuable certifié.

Le dépôt est public. Utiliser uniquement le runner standard GitHub Actions et les plans gratuits. Ne pas activer de facturation, de stockage Actions supplémentaire ou de runner payant. Les copies transitent en clair dans la mémoire et le dossier temporaire du runner pendant la tâche. Vérifier les exigences de localisation des clients avant d’activer ce traitement. Les binaires ne sont ni publiés comme artefacts ni ajoutés au dépôt.

Chaque exécution conserve les schémas PostgreSQL public et private, incluant la corbeille, et tous les objets du bucket gaptrack-evidence, y compris les archives. Le manifeste relie les objets à leurs chemins et contient leurs empreintes SHA-256. Le dump et l’inventaire partagent un snapshot PostgreSQL. Une seconde lecture de l’inventaire interrompt le transfert si le stockage a changé.

Sont exclus les comptes et secrets Supabase Auth, les facteurs MFA, les politiques et paramètres du service Storage, les quarantaines, les données IndexedDB des navigateurs, les clés et l’historique Git. Prévoir séparément la reprise des identités et des références auth.users. Un projet vierge nécessite une préparation de ses schémas et des utilisateurs. La restauration des identités ne doit pas créer de correspondance automatique par e-mail.

Une copie par date UTC, maximum 16 Mio chiffrés, 128 Mio décompressés et 560 Mio pour le coffre. Le plafond de 560 Mio ne réserve pas de quota aux autres usages. La rétention conserve la nouvelle copie vérifiée et au moins les 31 précédentes si disponibles. Le nettoyage ne concerne que les anciennes copies de plus de 31 jours. Toute erreur de taille ou de quota interrompt la tâche. Contrôler aussi les quotas gratuits de stockage et de transferts. Une restauration doit respecter les demandes de suppression intervenues depuis la copie.

## Activation après revue et fusion

1. Dans le projet **GapTrack Backups** uniquement, désactiver les inscriptions publiques. Dans Authentication → Users, créer et confirmer un utilisateur technique dédié avec une adresse sous votre contrôle et un mot de passe unique généré par un gestionnaire. Copier son UUID. Le bucket est déjà installé. Ne jamais exécuter le SQL de vault-only sur la production.
2. Dans le SQL Editor du projet **GapTrack Backups**, remplacer le champ ci-dessous par son UUID et exécuter une fois.

```sql
insert into private.backup_writer(user_id) values ('UUID_DU_COMPTE_TECHNIQUE'::uuid);
```

3. Sur Windows, ouvrir Git Bash en dehors du dépôt et de tout dossier synchronisé. Générer la clé sur votre machine. Choisir une phrase de passe forte et distincte. Sauvegarder la clé privée et la phrase de passe dans deux emplacements protégés distincts. La perte de la clé rend les copies irrécupérables. Ne jamais communiquer cette clé au support, dans un chat, dans Git ou dans Actions.

```bash
umask 077
mkdir "$HOME/gaptrack-recovery" && cd "$HOME/gaptrack-recovery" || exit 1
MSYS_NO_PATHCONV=1 openssl req -x509 -newkey rsa:4096 -sha256 -days 1825 -subj "/CN=GapTrack-Backup" -keyout recovery.key -out recipient.pem
openssl x509 -in recipient.pem -noout -fingerprint -sha256 -dates
```

4. Sur GitHub → Settings → Environments, créer **gaptrack-backups**. Limiter les déploiements à la branche main. Protéger les modifications du workflow et des fichiers ops/cloud-backup par revue. Ne pas exiger d’approbation manuelle quotidienne si le lancement doit rester automatique. Ajouter les secrets d’environnement suivants, sans guillemets. Le certificat public commence par BEGIN CERTIFICATE.

| Nom | Valeur |
|---|---|
| SOURCE_POOLER_HOST | Hôte seul du Session pooler du projet GapTrack dans Connect, format aws-0-eu-west-2.pooler.supabase.com ou variante numérique correspondante. Port 5432 |
| SOURCE_DB_PASSWORD | Mot de passe de la base PostgreSQL source pour le rôle postgres, sans encodage URL |
| SOURCE_CA_PEM | Certificat CA de la base Supabase si nécessaire, ajouté aux racines système. Garder la vérification TLS activée |
| SOURCE_STORAGE_KEY | Clé serveur dédiée du projet source, type sb_secret_ ou ancienne service_role. Elle dispose de privilèges étendus |
| VAULT_PUBLISHABLE_KEY | Clé publiable du projet GapTrack Backups |
| VAULT_EMAIL | Adresse du compte technique du coffre |
| VAULT_PASSWORD | Mot de passe du compte technique du coffre |
| BACKUP_CERT_PEM | Contenu complet du certificat public recipient.pem. Jamais recovery.key |

5. Dans Settings → Secrets and variables → Actions → Variables, créer la variable de dépôt GAPTRACK_BACKUPS_ENABLED avec la valeur true. Sans cette variable, le traitement reste ignoré. Dans Actions → GapTrack encrypted backups → Run workflow, sélectionner main. Vérifier la réussite du job, la date, le nombre de preuves et le SHA-256 affiché. Vérifier également l’objet v1/AAAA-MM-JJ.cms dans Storage du coffre.
6. La tâche est ensuite prévue chaque jour à 02 h 37 UTC. Une seconde exécution le même jour ne remplace jamais une archive. Activer les notifications d’échecs GitHub Actions. Vérifier que la dernière copie a moins de 26 h et que le workflow reste actif, notamment après 60 jours sans activité GitHub. Les offres gratuites ne garantissent pas la disponibilité. En cas d’arrêt, corriger la cause et relancer sans supprimer la dernière copie saine.

## Vérification et restauration

Sur une machine de confiance avec Python 3.11+, OpenSSL 3 et les outils PostgreSQL 17, télécharger une archive dans un dossier de récupération protégé hors du dépôt. Comparer son empreinte avec le journal conservé. Ne jamais exécuter un dump inconnu sur la production. Dans Git Bash, adapter les chemins.

```bash
cd "$HOME/gaptrack-recovery"
openssl dgst -sha256 copie.cms
python /c/dev/gaptrack/ops/cloud-backup/backup.py --restore copie.cms recovery.key verified
pg_restore --list verified/database.dump
```

Le déchiffrement demande la phrase de passe. Le programme contrôle l’authentification AES-GCM, le manifeste et chaque empreinte avant de livrer le dossier verified. Le dossier doit être absent au départ. Son contenu est confidentiel et déchiffré.

Pour une restauration complète, préparer une base isolée compatible Supabase, avec les extensions, rôles, fonctions et identités Auth correspondantes. Vérifier les références et le droit d’accès aux données historiques. Utiliser un fichier de service libpq nommé gaptrack_recovery **réservé à la recette**. Examiner la liste du dump avant de restaurer. La sélection des schémas peut inclure CREATE SCHEMA public et private. Dans une base de recette déjà initialisée, utiliser pg_restore --list pour préparer une liste de restauration et --use-list pour omettre uniquement les créations de schémas déjà présents. Ne supprimer aucun schéma existant. La commande suivante suppose que les schémas à créer sont absents.

```bash
pg_restore --exit-on-error --single-transaction --no-owner --no-acl --dbname="service=gaptrack_recovery" verified/database.dump
```

Réappliquer les droits à partir de migrations revues avant tout accès applicatif. Pour les fichiers, créer un bucket privé gaptrack-evidence vide dans un projet de recette distinct. Fournir sa clé serveur dans STAGING_STORAGE_KEY via un gestionnaire de secrets. L’outil refuse les identifiants des deux projets existants et tout bucket non vide.

```bash
python /c/dev/gaptrack/ops/cloud-backup/recover.py verified IDENTIFIANT_PROJET_RECETTE
```

Ce dernier test nécessite une destination de recette disponible. Ne pas souscrire de troisième projet payant. La vérification hors ligne des fichiers reste possible. Si un transfert est interrompu, conserver la recette partielle pour diagnostic et repartir dans un espace vide. Tester au moins chaque trimestre la restauration, les droits par organisation, la corbeille, les nombres d’objets et les empreintes. Consigner le délai réel. Aucun basculement automatique en production.

## Arrêt

Mettre GAPTRACK_BACKUPS_ENABLED à false, désactiver le workflow et révoquer les secrets dédiés. Conserver les clés privées associées aux archives existantes. Renouveler le certificat avant expiration. Pour suspendre les accès du robot, supprimer uniquement son autorisation dans private.backup_writer sur le coffre.
