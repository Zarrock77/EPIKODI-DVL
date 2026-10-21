# ADR 0001 : Stack technique du media center

- **Statut** : accepté, sous réserve du prototype S0 (voir « Critères de bascule »)
- **Date** : 2026-10-21
- **Décideurs** : le groupe (à compléter avec les noms)

## Contexte

Le projet est un media center de salon avec une télécommande mobile (voir `CLAUDE.md`).
Contraintes qui pèsent sur le choix :

- Application de bureau sur Linux et sur un second OS (Windows ou macOS), en plein écran.
- Lecture par une vraie bibliothèque (libmpv, VLC, GStreamer), jamais le lecteur d'un navigateur,
  même dans Electron ou Tauri.
- Interface « 10 pieds », entièrement navigable aux flèches, Entrée et Retour.
- Accessibilité WCAG 2.2 AA, évaluée (audit + déclaration).
- Priorités du groupe : fluidité de l'interface, puis RAM/CPU. L'apprentissage d'une nouvelle
  techno n'est pas un frein.
- Capacité : 3 personnes, environ 3 jours par semaine, soit environ 100 j-h utiles
  pour un sujet estimé à environ 157 j-h. Il faut réduire le coût de développement.
- Compétences des membres du groupe : à confirmer (TBD).

## Options envisagées

Notes de 1 à 5, estimations de l'équipe, non mesurées.

| Critère | Flutter | Qt/QML + C++ | Avalonia (C#) | Electron | Tauri |
|---|---|---|---|---|---|
| Accessibilité (Orca, NVDA) | 3 | 5 | 3 | 4 | 3 |
| Fluidité de l'UI | 4 | 5 | 4 | 3 | 2 |
| Lecture via vraie bibliothèque | 4 (`media_kit`, libmpv) | 5 | 3 | 2 | 2 |
| RAM / CPU | 4 | 5 | 4 | 1 | 4 |
| Coût de dev avec code partagé desktop + mobile | 5 | 2 | 2 | 4 | 3 |
| Packaging 2 OS | 4 | 3 | 4 | 4 | 4 |

Écartées d'emblée : WPF, WinUI et .NET MAUI desktop (pas de Linux) ; moteurs de jeu et Rust
« immédiat » (Godot, egui, Iced : accessibilité à reconstruire à la main) ; toute UI web, car
la règle de lecture oblige à sortir la vidéo de la webview.

## Décision

| Pièce | Choix |
|---|---|
| App desktop | **Flutter** (Linux + Windows ou macOS), lecture via **`media_kit` (libmpv)** |
| App mobile | **Flutter**, une seule plateforme : Android |
| Démon / API | **Python, FastAPI**, SQLite |
| Contrat d'interface | **OpenAPI**, généré par FastAPI ; client Dart généré |

Raison principale : la capacité est le premier risque. Flutter pour le desktop et le mobile permet
de partager les composants et le client d'API, et il satisfait la règle de lecture (libmpv via
`media_kit`). Qt aurait été meilleur sur l'accessibilité, mais son coût (C++, second langage pour le
mobile, aucun code partagé) n'est pas tenable à ce budget.

Le choix de FastAPI (voir l'ADR 0002 pour l'architecture) apporte `guessit` (reconnaissance des
noms), `mutagen` (tags audio), `zeroconf` (mDNS) et une documentation OpenAPI automatique.

## Conséquences

Positives :
- Un seul framework pour deux applications, donc moins de code et un seul outillage de test.
- Rendu GPU, bonne fluidité attendue.
- La doc de l'API de contrôle sort de l'OpenAPI.

Négatives :
- **Accessibilité sous Linux moins mûre que Qt** : `Semantics` à renseigner dans chaque PR,
  test Orca dès S0, synthèse vocale intégrée comme repli (acceptée par le sujet).
- Deux langages (Dart, Python) et deux chaînes de CI.
- Packaging du démon Python à embarquer dans l'installeur des deux OS (voir ADR 0002).
- Bibliothèques SMB faibles côté Dart : si besoin, choisir WebDAV (ADR sur le protocole réseau).

## Critères de bascule (prototype S0)

Le prototype dure au plus une semaine. Si l'un de ces critères échoue durablement, seul le client
desktop est remplacé par Qt/QML + libmpv (le démon et le mobile restent inchangés grâce à l'API) :

1. `media_kit` joue une vidéo 4K en plein écran avec une superposition (OSD) en Flutter.
2. Orca (Linux) ou NVDA (Windows) annonce correctement le focus dans une liste de films,
   ou la synthèse vocale intégrée fait ce travail.
3. Le client desktop se connecte au démon et lance une lecture.

## Décisions liées

- ADR 0002 : architecture démon + clients et emplacement de la lecture.
- ADR à venir : protocole de l'API, appairage, extensions, données, packaging du démon,
  protocole réseau de médias.
