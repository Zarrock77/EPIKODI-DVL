# ADR 0002 : Architecture démon + clients, et emplacement de la lecture

- **Statut** : accepté, sous réserve du prototype S0
- **Date** : 2026-10-21
- **Décideurs** : le groupe (à compléter avec les noms)
- **Dépend de** : ADR 0001 (stack)

## Contexte

Le sujet demande que le media center « expose une API sur le réseau local (HTTP / WebSocket) »
et pilotable depuis une application mobile. Il n'impose pas de découpage interne : une
application monolithique qui contient l'API, ou une API séparée à laquelle l'app de salon se
connecte, sont toutes deux conformes.

Le groupe a choisi la seconde option : l'app desktop est un client de l'API, comme le mobile.
La difficulté est la lecture vidéo : `media_kit` dessine la vidéo comme un widget dans la fenêtre
Flutter, alors qu'un démon n'a pas de fenêtre.

## Options envisagées

| Option | Principe | Avantages | Inconvénients |
|---|---|---|---|
| Monolithe | L'API est un module de l'app desktop | Un seul exécutable, lecture simple | Deux chemins (appel direct pour l'UI, API pour le mobile), plantage de l'UI = arrêt de tout |
| **Démon + clients** | Un démon expose tout par API, desktop et mobile s'y connectent | Un seul chemin pour les clients, noyau testable seul, API éprouvée en permanence | Deux processus, authentification locale, environ +6 à 10 j-h |
| mpv dans le démon | Le démon lance mpv dans sa propre fenêtre | Lecture indépendante de l'UI | UI et vidéo séparées, OSD et accessibilité à bricoler |

## Décision

**Démon + clients**, avec la lecture côté app desktop.

```
Démon (Python, FastAPI)  <-- HTTP + WebSocket -->  App desktop (Flutter)  : UI + lecteur media_kit
  médiathèque, SQLite                         \--> App mobile (Flutter)   : télécommande
  profils, reprise, parental
  extensions (sous-processus)
  annonce mDNS
```

Règles d'architecture :

1. **Le démon est l'unique autorité** sur la médiathèque, les profils, l'état de lecture et les
   extensions. Les clients ne gardent aucun état métier durable.
2. **L'app desktop est le lecteur.** Elle s'enregistre auprès du démon comme « lecteur » sur un
   canal WebSocket dédié. Le démon lui envoie les ordres (`play`, `pause`, `seek`, `volume`,
   choix de piste audio et de sous-titres), et elle remonte la position et l'état. Le mobile ne
   lit rien : il envoie ses ordres au démon, qui les relaie au lecteur.
3. **Le démon résout une URL jouable** pour chaque média : le chemin local si le fichier est
   sur la machine, sinon une route de streaming HTTP avec en-têtes `Range` servie par le démon
   (sources réseau). Le lecteur n'accède jamais directement à un partage réseau.
4. **Authentification** : tout appel est authentifié, sauf `GET /health` et la route d'appairage.
   - L'app desktop reçoit un jeton local généré au lancement du démon (transmis par variable
     d'environnement ou entrée standard, jamais écrit en clair sur disque).
   - Le mobile passe par l'appairage (code affiché à l'écran ou QR code), puis reçoit un jeton
     d'appareil révocable.
5. **Cycle de vie** : l'app desktop lance le démon comme processus enfant et l'arrête à la
   fermeture. Un démon déjà actif est réutilisé (détection par `GET /health`). Le détail du
   packaging fera l'objet d'une ADR ultérieure.
6. **Contrat** : l'OpenAPI généré par FastAPI est la source de vérité. Le paquet
   `packages/api_client` (client Dart) est **généré**, jamais modifié à la main.
7. **Sans le lecteur** (app desktop fermée), le mobile peut parcourir la médiathèque mais
   pas lancer de lecture.

## Conséquences

Positives :
- L'API de contrôle est utilisée par les deux clients dès le premier jour, donc testée en continu.
- Le démon se teste seul par son API, ce qui répond aux exigences de tests du sujet.
- Le client desktop est remplaçable (plan B Qt de l'ADR 0001) sans toucher au démon.

Négatives :
- Coût estimé de +6 à 10 j-h (protocole, cycle de vie, erreurs réseau locales) : le périmètre
  sera réduit en conséquence (voir `CLAUDE.md`, section périmètre).
- Packaging : un binaire Python à embarquer dans l'installeur des deux OS.
- Latence supplémentaire sur chaque action de l'UI, à mesurer.
- Pas de lecture sans l'app desktop, acceptable pour un media center de salon.

## À valider au prototype S0

- Le démon se lance depuis l'app desktop et s'arrête proprement.
- Le streaming `Range` suffit à `media_kit` pour avancer et reculer dans un fichier.
- Les commandes du mobile arrivent au lecteur en moins de 200 ms sur le réseau local (cible à mesurer).
- Le démon est empaquetable (PyInstaller ou équivalent) avec `zeroconf` et SQLite sur les deux OS.

## Décisions liées

- ADR 0001 : stack technique.
- ADR à venir : protocole de l'API (REST + WebSocket, événements), appairage et authentification,
  extensions (sous-processus, permissions), données (SQLite, cache d'images), packaging et cycle de
  vie du démon, protocole réseau de médias (SMB ou WebDAV).
