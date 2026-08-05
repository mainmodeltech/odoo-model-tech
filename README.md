# Odoo Compta — model-technologie.com (déploiement Dokploy)

Odoo 17 Community + PostgreSQL, en Docker Compose, sur **3 environnements** :

| Env | Où | Branche | Fichiers utilisés |
|---|---|---|---|
| **Dev** | Ta machine (local) | n'importe laquelle | `docker-compose.yml` + `docker-compose.override.yml` + `.env` |
| **Staging** | App Dokploy #1, VPS Contabo | `develop` → `compta-staging.model-technologie.com` | `docker-compose.yml` + variables saisies dans l'UI Dokploy |
| **Prod** | App Dokploy #2, VPS Contabo | `main` → `compta.model-technologie.com` | `docker-compose.yml` + variables saisies dans l'UI Dokploy |

`docker-compose.override.yml` est fusionné **automatiquement** par `docker compose up`
dès qu'il est présent à côté de `docker-compose.yml` — inutile de passer `-f`. Dokploy,
lui, ne lit que `docker-compose.yml` (Compose Path défini dans son UI), donc ce fichier
override n'a **aucun effet** en staging/prod : pas besoin de le retirer avant de déployer.

Dokploy gère le reverse proxy (son propre Traefik), le TLS/Let's Encrypt et le
déploiement automatique sur push. Ce repo ne contient donc **ni Traefik, ni
GitHub Actions, ni config Cloudflare** — tout ça se règle dans l'UI Dokploy + Cloudflare DNS.

---

## Lancer en local (dev)

```bash
cp .env.example .env   # renseigne DB_PASSWORD et ODOO_MASTER_PASSWORD localement
docker compose up -d
```

- Odoo : http://localhost:8069
- Adminer : http://localhost:8080 (serveur `db`, user/password = ceux de `.env`)

`.env` n'est **jamais** commit (voir `.gitignore`) : c'est un secret propre à ta machine.
Staging et prod ne s'appuient pas sur ce fichier — leurs variables vivent uniquement
dans l'onglet **Environment** de chaque app Dokploy (§4).

---

## 0. Capacités Odoo Community pour ton besoin

| Besoin | Community ? | Comment |
|---|---|---|
| Produits digitaux (formations) | OUI | Module *Facturation*/*Ventes*, produits type « Service » |
| Ventes + factures | OUI | Module *Facturation* (`account`) |
| Fournisseurs | OUI | Contacts + factures fournisseurs |
| Dépenses | OUI | Factures fournisseurs / notes de frais (`hr_expense`) |
| États financiers (bilan, résultat) | OUI | Rapports comptables de base |
| Devise, taxes | OUI | Comptabilité > Configuration |
| Email via SMTP Gmail | OUI | Serveurs de messagerie sortants (587/STARTTLS) |
| **Synchro bancaire / Mobile Money automatique** | NON | *Enterprise only*. Community = **import CSV/OFX** de relevés + réconciliation (idem Wave/Orange Money : export -> import). |
| **MFA / 2FA (TOTP)** | OUI | Module `auth_totp` (core), voir §6 |

---

## 1. Structure du repo

```
odoo-compta/
├── docker-compose.yml           # Odoo + Postgres — utilisé tel quel par Dokploy (staging & prod)
├── docker-compose.override.yml  # surcouche LOCALE (dev) : ports + réseau, fusionnée auto par `docker compose`
├── config/odoo.conf             # config Odoo SANS secrets
├── addons/                      # modules OCA/custom (montés sur /mnt/extra-addons)
├── scripts/backup.sh            # sauvegarde DB + filestore
├── .env.example                 # référence des variables (dev local ET Dokploy staging/prod)
├── .env                         # secrets dev LOCAUX uniquement (gitignored, jamais commit)
└── docs/
```

Aucun secret n'est versionné : `.env` est gitignored en local, et pour staging/prod
les mots de passe se saisissent dans l'onglet **Environment** de chaque app Dokploy.

---

## 2. Génération du projet en local

```bash
cd odoo-compta
git init
git add .
git commit -m "chore: initial Odoo compta stack (Dokploy)"

git branch -M main
git checkout -b develop

git remote add origin git@github.com:model-technologie/odoo-compta.git
git push -u origin develop      # -> staging
git checkout main
git push -u origin main         # -> prod
```

Workflow : développe sur `develop` (staging), puis merge `develop -> main` pour la prod.

---

## 3. DNS Cloudflare

Deux enregistrements **A** vers l'IP de ton VPS Dokploy :

| Type | Nom | Contenu | Proxy |
|---|---|---|---|
| A | `compta` | `IP_VPS` | DNS only (gris) recommandé au début |
| A | `compta-staging` | `IP_VPS` | DNS only |

> Commence en **DNS only** : Dokploy/Let's Encrypt valide le certificat par challenge HTTP
> sans interférence du proxy Cloudflare. Une fois le HTTPS obtenu et stable, tu peux repasser
> en « Proxied » (nuage orange) avec SSL/TLS = **Full (strict)**.

---

## 4. Déploiement dans Dokploy

> Pré-requis : Dokploy déjà installé sur le VPS, et ton compte GitHub connecté dans
> Dokploy (Settings > Git > GitHub App) pour qu'il puisse cloner le repo et écouter les push.

### 4.1 Application STAGING

1. **Create Application** -> type **Docker Compose**.
2. **Provider Git** : sélectionne le repo `odoo-compta`, **branche `develop`**.
3. **Compose Path** : `docker-compose.yml`.
4. Onglet **Environment** — colle et remplis :
   ```
   DB_USER=odoo
   DB_PASSWORD=motdepasse_staging_fort
   ODOO_MASTER_PASSWORD=master_staging_fort
   ```
5. Onglet **Domains** — ajoute un domaine :
   - Host : `compta-staging.model-technologie.com`
   - Service : `odoo`  •  Port conteneur : **8069**
   - HTTPS : activé (Let's Encrypt).
6. (Websocket Odoo — chat/notifications live) ajoute un **2e Domain** :
   - Host : `compta-staging.model-technologie.com`, Path : `/websocket`
   - Service : `odoo`  •  Port : **8072**
7. **Deploy**. Dokploy build/pull et lance Odoo + Postgres.
8. Active l'**Auto Deploy** (webhook) pour que chaque push sur `develop` redéploie.

### 4.2 Application PROD

Répète en créant une **2e application** :
- Branche **`main`**, mêmes réglages, mais :
  - Environment avec des mots de passe **différents** (prod).
  - Domains : `compta.model-technologie.com` (port 8069) + `/websocket` (port 8072).
- Auto Deploy branché sur `main`.

> Résultat : push sur `develop` -> staging se met à jour ; merge sur `main` -> prod se met à jour.

### 4.3 Première initialisation Odoo

Va sur l'URL (staging d'abord) -> l'assistant Odoo apparaît :
- **Master Password** = la valeur `ODOO_MASTER_PASSWORD`.
- Crée la base : nom `compta`, langue FR, **pays Sénégal** (charge un plan comptable adapté),
  décoche les données de démo.

---

## 5. Sécuriser la prod après création de base

Une fois la base prod créée :
1. Édite `config/odoo.conf` -> `list_db = False`.
2. Commit sur `main` -> Dokploy redéploie -> le gestionnaire de bases est masqué.

---

## 6. Configuration fonctionnelle Odoo

**Modules** (Apps, retirer le filtre « Apps ») : *Facturation* (`account`), *Ventes*,
éventuellement *Notes de frais* (`hr_expense`).

**Devise & taxes** : Comptabilité > Configuration > Paramètres (devise XOF, TVA locale).

**États financiers** : Comptabilité > Rapports (Bilan, Compte de résultat, Grand livre).

**MFA (TOTP)** :
- Active la 2FA dans Paramètres > Général (ou installe `auth_totp` via Apps).
- Chaque user : Préférences > Sécurité du compte > Activer la 2FA (QR + Authy/Google Auth).
- Pour forcer à tous : ajoute le module OCA `auth_totp_mail_enforce` dans `addons/`.

**SMTP Gmail** :
- Google > Sécurité > Validation en 2 étapes > **Mot de passe d'application** (16 car.).
- Odoo > Paramètres > Technique > Serveurs de messagerie sortants :
  `smtp.gmail.com`, port **587**, **TLS (STARTTLS)**, user = adresse Gmail, password = mdp d'application.
- Contabo bloque le port 25 sortant, mais **587 fonctionne** -> OK.

**Banque & Mobile Money (import)** :
- Comptabilité > Configuration > Journaux : crée « Banque » et « Mobile Money ».
- Exporte tes relevés (banque OFX/CSV ; Wave/Orange Money CSV) -> Comptabilité > Import -> réconcilie.

---

## 7. Sauvegardes

Les conteneurs Dokploy ont des noms générés. Repère-les :
```bash
docker ps --format '{{.Names}}' | grep -E 'odoo|db'
```
Puis :
```bash
export DB_CONTAINER=compta-prod-db-1
export ODOO_CONTAINER=compta-prod-odoo-1
./scripts/backup.sh compta
```
Cron quotidien possible sur le VPS. Restauration via `/web/database/manager` (si `list_db`
temporairement réactivé) ou `pg_restore`.

> Dokploy propose aussi ses propres **Backups** (Postgres) + destinations S3 dans son UI :
> tu peux préférer cette voie native plutôt que le script.

---

## 8. Checklist sécurité prod

- [ ] `ODOO_MASTER_PASSWORD` fort et **différent** de staging.
- [ ] `list_db = False` après création de base (commit sur `main`).
- [ ] MFA activée sur tous les comptes admin.
- [ ] Cloudflare en Full (strict) une fois le HTTPS stable.
- [ ] Sauvegardes testées (restauration à blanc au moins une fois).
- [ ] Le vrai `.env` n'existe pas dans Git (valeurs uniquement dans Dokploy).
