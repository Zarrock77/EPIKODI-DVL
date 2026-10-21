# CLAUDE.md

Projet scolaire : un media center de salon (inspiré de Kodi) avec une application mobile
télécommande. Sujet « EpiKodi », groupe de 3, du 19/10/2026 à fin janvier 2027. Le dépôt n'est pas
encore créé : les commandes et chemins marqués **TBD** sont à fixer en sprint S0.

## Règles non négociables (viennent du sujet)

- **Nom du produit** : propre au groupe (TBD). Ne jamais écrire « Kodi » ni « Epitech » dans le produit,
  son interface, son logo ou ses paquets. « EpiKodi » ne désigne que le sujet.
- **Lecture** : toujours via libmpv (`media_kit`). Jamais `<video>`, jamais le lecteur d'un navigateur
  ou d'une WebView.
- **Mobile** : Flutter natif. Pas de PWA, Ionic, Capacitor, Cordova ni simple WebView.
- **Extensions** : système conçu par le groupe. Ne pas réutiliser le mécanisme d'extensions d'un
  navigateur ou d'un framework. Une extension ne dispose que des permissions qu'elle déclare.
- **Contenus légaux uniquement** : médias libres de droits ou sous licence libre, aucune extension de
  piratage. Les API externes (TMDB, MusicBrainz…) sont utilisées selon leurs conditions, avec attribution.
- **Aucun secret** (clé d'API comprise) dans le dépôt ni dans l'historique. Utiliser `.env` (ignoré)
  et `.env.example` documenté ; les secrets de CI vont dans les secrets GitHub.
- **Accessibilité WCAG 2.2 AA** : à traiter dans chaque PR, jamais en lot final (voir plus bas).

## Architecture

Décisions détaillées dans `docs/adr/` (0001 stack, 0002 architecture).

```
Démon (Python, FastAPI, SQLite)  <-- HTTP + WebSocket -->  App desktop (Flutter) : UI + lecteur media_kit
                                                      \--> App mobile (Flutter)  : télécommande
```

- Le **démon** est l'unique autorité : médiathèque, profils, reprise de lecture, extensions, API.
  Il annonce sa présence en mDNS. Les clients n'ont pas d'état métier durable.
- L'**app desktop** est le lecteur : elle s'enregistre comme tel sur un canal WebSocket, reçoit les
  ordres et remonte la position. Le **mobile** n'a aucun lecteur, il envoie ses ordres au démon.
- Le démon fournit pour chaque média une **URL jouable** (chemin local, ou route de streaming
  HTTP `Range` pour les sources réseau).
- Authentification : jeton local pour l'app desktop, appairage (code ou QR) puis jeton d'appareil
  pour le mobile. Seuls `GET /health` et l'appairage sont ouverts.
- Extensions : sous-processus du démon, JSON-RPC, permissions vérifiées à chaque appel,
  timeout et quotas. Une extension défaillante est arrêtée sans arrêter le démon.
- **Contrat** : l'OpenAPI de FastAPI fait foi. `packages/api_client` est **généré**, ne jamais
  l'éditer à la main.

## Structure prévue (TBD)

```
daemon/             FastAPI : médiathèque, extensions, API, mDNS
apps/desktop/       Flutter : UI de salon + lecteur
apps/mobile/        Flutter : télécommande
packages/api_client/  client Dart généré depuis l'OpenAPI
extensions/         les 3 extensions livrées + exemples
docs/               ADR, doc utilisateur, doc technique, guide des extensions
```

## Commandes

Aucune n'existe encore. À fournir en S0 et à documenter dans le README : installation en une commande,
lancement avec la médiathèque de démo, tests en une commande, génération du client API.
Ne pas inventer de commande : vérifier qu'elle existe avant de la citer.

## Conventions

- **Documentation et commentaires de code en français**, partout la même langue (exigence du sujet).
- **Commits** : Conventional Commits. Pas de ligne `Co-Authored-By` mentionnant une IA ; l'usage de
  l'IA est déclaré dans le README (outils et usages).
- **Branches** : `main` protégée, une branche par issue, une PR par issue, relue avant merge.
  Stratégie détaillée à documenter dans `CONTRIBUTING.md`.
- **Tests** : les appels aux API externes sont toujours simulés (mocks), les tests passent sans
  connexion. Couvrir au minimum : reconnaissance des noms de fichiers (avec cas difficiles),
  scan incrémental, reprise de lecture, contrôle parental, cycle de vie des extensions, API de
  contrôle, et la logique + l'interface de l'app mobile.
- **Accessibilité dans chaque PR** : renseigner `Semantics` (rôle, nom, état) sur tout widget
  interactif, focus clavier visible, contraste 4,5:1, aucune information portée par la seule
  couleur, animations désactivables. Mobile : zones tactiles ≥ 48 dp.
- **Mode hors-ligne** : le produit reste utilisable sans internet et quand une API externe ne répond pas.
- **Pas de code mort** ni de fichiers orphelins. Linter et formateur automatiques (pre-commit ou CI).

## Périmètre : choix de réduction (capacité ≈ 100 j-h pour ≈ 165 j-h demandés)

À appliquer sauf décision contraire du groupe : un seul protocole réseau (WebDAV si SMB pose problème),
mobile sur Android uniquement, un thème complet plus un thème de couleurs, une extension à UI riche,
podcasts et paroles minimalistes, aucun bonus.

## Prototype S0 (critères de réussite)

1. `media_kit` joue une vidéo 4K en plein écran avec une superposition en Flutter.
2. Orca (ou NVDA) annonce le focus dans une liste, ou la synthèse vocale intégrée le fait.
3. Le desktop lance le démon, s'y connecte et démarre une lecture.
4. Le mobile découvre le démon par mDNS.
5. Le démon est empaquetable (PyInstaller ou équivalent) sur les deux OS.

Si 1 ou 2 échoue durablement : remplacer seulement le client desktop par Qt/QML + libmpv (ADR 0001).

## À ne pas faire

- Ne pas ajouter de dépendance pour quelques lignes de code.
- Ne pas contourner l'API depuis un client (pas d'accès direct à SQLite ou aux fichiers de la médiathèque).
- Ne pas committer de médias : la médiathèque de démo est téléchargée par script avec la licence de chaque média.
- Ne pas modifier `packages/api_client` à la main.

## Références

- Sujet : `EpiKodi_FR.pdf` (12 pages). Soutenance : démo en conditions de salon pilotée au téléphone,
  installation d'une extension en direct, parcours accessible, questions sur le code.
- Chaque membre doit pouvoir expliquer n'importe quelle partie du code (y compris le code généré par IA).
