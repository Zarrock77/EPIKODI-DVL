# Product name

Part of the [design documentation](README.md). Tasks #170 (names and vote) and #171 (check for
close existing brands) of user story #167.

## Decision

The product is called **DVL**, written in capitals, said « dé-vé-elle » in French and « dee-vee-el »
in English. « EpiKodi » stays the name of the brief and of the repository only: it reuses « Kodi »
and refers to Epitech, which the user story rules out.

Where the name appears: the logo and app icon, the window title and the app label (« DVL »), the
Android package label, the installers, the documentation. Proposal, to confirm: the phone app is
labelled « DVL Remote » when the two apps must be told apart; the media centre a phone connects to is shown by its device name
(« Salon » in the mockup), not by the product name.

## Criteria

| Criterion | DVL |
|---|---|
| No reuse of « Kodi », no reference to Epitech | Met |
| No close existing brand in the same field | See the check below: no media app or media trademark found so far, two points to watch |
| Easy to say and spell in French and English | Met: three letters, same spelling in both languages |
| Fits the chosen art direction | Met: short, works with the play-shaped « D » of the logo |
| Works as a short app label (about 12 characters at most) | Met: 3 characters |

The earlier shortlist (Braisette, Popkino, Bober and others, 9 Nov 2026) is dropped.

## Check for close brands (#171)

Searched on 16 November 2026 by Claude Code, from a web search engine and the GitHub API. The
trademark registers could not be queried from its environment: that row has to be done by a person.

| Where | Searched | Found | Verdict |
|---|---|---|---|
| EUIPO eSearch and INPI (classes 9 software, 41 entertainment) | « DVL » | _To do by a person_ (registers not reachable from the tool) | Open |
| US register (seen through a web search) | « DVL » video player | « DVL Digital Vision Laboratories », a US mark on video equipment ([Justia](https://trademark.justia.com/760/96/dvl-digital-vision-laboratories-76096401.html)) | Different full name and product; to look at again in the EUIPO search |
| Google Play, Microsoft Store (through web search) | « DVL » app, video, media player | No app named DVL in media or video; publishers with close codes only (« DVLOP », « DVS LLC ») | OK, to confirm by searching the stores directly |
| GitHub | `dvl media player` | 0 repository | OK |
| Web | « DVL » media player, streaming, media center | No media centre or player called DVL | OK |
| Domains | dvl.com, dvl.fr, dvl.app | Not checked (a three-letter domain is almost surely taken; the product does not need one) | Not needed |

Two points to watch, both about **VLC** (VideoLAN's media player):

- the letters: « DVL » and « VLC » share two letters out of three in a close order;
- the colour: the DVL logo is orange-red and VLC's cone is orange.

The shapes are different (a D holding a play triangle against a traffic cone), the field is the same.
We keep DVL, and keep the logo away from anything cone-shaped or striped, and from VLC's orange
`#FF8800`. If the EUIPO search shows a DVL mark in classes 9 or 41, the name is reconsidered.

## Vote

| Member | Choice |
|---|---|
| Stanislas | DVL |
| | |
| | |

**Result:** DVL, recorded on 16 November 2026. _The two other members fill in their row._
