# Social-Wiki — Peer-Setup

Gemeinsames Bearbeiten eures Wiki-Bereichs **alice-bob** (Themen frei — u. a.
Weather Station und Route Planner, aber alles Weitere genauso), direkt aus Claude
Code. Dein Rechner hält einen **lokalen Spiegel**; Änderungen synchronisieren sich
per P2P (libp2p CRDT) über den Relay auf einem Cloud-Server mit dem Host.
Kein Cloud-Konto, kein Token, keine Domain — nur libp2p (Noise-verschlüsselt).

Synchronisiert wird **nur euer Bereich** `pages/social/alice-bob/`. Die private
Wiki des Hosts (und alles andere) bleibt außen vor. `social/` ist dabei nur der
Sammelordner für geteilte Bereiche — jeder Bereich (z. B. `alice-bob`) ist ein
eigener, isolierter Sync-Namespace.

## Voraussetzungen
- Node ≥ 22
- Zugriff auf das Repo `github.com/blockwatcher/social-llm-wiki` (der Repo-Eigentümer muss vorher `git push`en)

## Einrichtung (einmalig)

```bash
git clone https://github.com/blockwatcher/social-llm-wiki.git
cd social-llm-wiki
npm install

# Spiegel-Verzeichnis anlegen (hier lebt deine Kopie des geteilten Bereichs)
mkdir -p ~/wiki-social/pages/social/alice-bob
```

## Sync-Node starten

Der Node verbindet sich zum Relay, wählt darüber den Host an und spiegelt `pages/social/alice-bob/`:

```bash
WIKI_SOCIAL_ROOT=~/wiki-social/pages/social \
WIKI_NAMESPACE=alice-bob \
WIKI_STATE_DIR=~/.local/state/wiki-social \
WIKI_PEERS=<Circuit-Adresse des Hosts> \
node social-sync-node.mjs
```

**Woher die Circuit-Adresse kommt.** Sie gehört dem Host, nicht dir — frag ihn
danach. Er findet sie an zwei Stellen:

- beim Start seines Nodes im Log:
  `circuit address (peers dial this): /ip4/…/p2p-circuit/p2p/…`
- jederzeit in seiner Statusdatei (`<WIKI_STATE_DIR>/status.json`), im Feld
  `addresses` der Eintrag mit `/p2p-circuit/`

Sie ist **eine** zusammenhängende Zeichenkette und muss exakt übernommen
werden — sie hat diesen Aufbau:

```
/ip4/<Relay-IP>/tcp/4001/p2p/<Relay-PeerID>/p2p-circuit/p2p/<Host-PeerID>
```

| Teil | Bedeutung |
|---|---|
| `/ip4/<Relay-IP>/tcp/4001/p2p/<Relay-PeerID>` | der öffentliche Relay, über den ihr euch findet |
| `/p2p-circuit` | „und zwar über diesen Relay hinweg" |
| `/p2p/<Host-PeerID>` | der Node des Hosts, den du erreichen willst |

Die drei Platzhalter musst du nicht einzeln zusammensetzen — der Host gibt dir
die fertige Zeile.

Beim ersten Start erzeugt er deine stabile Identität (`~/.local/state/wiki-social/node-id.key`)
und zieht die vorhandenen Seiten vom Host. Danach erscheinen sie unter
`~/wiki-social/pages/social/alice-bob/`.

Lass den Node laufen, während du arbeitest (eigenes Terminal, oder als
systemd-User-Dienst — Vorlage: `wiki-social-sync.service` im Repo-Wurzelverzeichnis,
sie enthält die Erklärung zu WIKI_RELAY gegen WIKI_PEERS).

## Bearbeiten aus Claude Code

Trag den Wiki-MCP in deine Claude-Code-`.mcp.json` ein (Pfade an dein System anpassen):

```json
{
  "mcpServers": {
    "wiki": {
      "command": "node",
      "args": ["/ABSOLUTER/PFAD/social-llm-wiki/packages/mcp-server/src/index.js"],
      "env": {
        "WIKI_ROOT": "/ABSOLUTER/PFAD/wiki-social",
        "WIKI_AUTHOR": "@bob",
        "WIKI_SHARED_GROUPS": "alice-bob"
      }
    }
  }
}
```

`WIKI_AUTHOR` signiert deine Änderungen als `@bob`, ohne dass du (oder das
Modell) den Autor bei jedem Aufruf mitgeben musst. `WIKI_SHARED_GROUPS` sagt
dem Server, in welche Gruppe unter `pages/social/` geschrieben werden darf —
ohne den Eintrag greift ein Platzhalter-Default, und du schreibst am geteilten
Bereich vorbei.

Damit hast du in Claude Code sieben Tools. Die vier, die du im Alltag brauchst:

- `wiki_read` / `wiki_search` / `wiki_list` — Seiten lesen/suchen
- **`wiki_write_page`** — Seite im geteilten Bereich anlegen/ändern. Parameter:
  `slug`, `title`, `content` (Markdown-Body ohne Frontmatter), optional `folder`
  (Unterordner zum Sortieren, z. B. `weather-station`, `route-planner` oder ein neues
  Thema wie `notizen`), optional `tags`. `author` brauchst du dank `WIKI_AUTHOR`
  nur, wenn du ausnahmsweise für jemand anderen schreibst.

  Zwei weitere optionale Angaben beschreiben nicht die Seite, sondern **wie
  belastbar sie ist**:

  | Parameter | Vorgabe | Bedeutung |
  |---|---|---|
  | `vertrauen` | `generated` | `verified` nur, wenn ein Mensch **genau diesen** Inhalt geprüft hat |
  | `abstimmung` | `entwurf` | `abgestimmt` erst, wenn ihr euch tatsächlich einig seid |

  Beide werden bei jeder Änderung **neu gesetzt** und nicht aus der alten
  Fassung übernommen — eine Prüfung, die den neuen Text nie gesehen hat, gilt
  nicht mehr. Eine als `abgestimmt` markierte Seite mit nur einem Beitragenden
  meldet das wöchentliche Lint als Selbstbestätigung.

  Der `slug` muss **wiki-weit eindeutig** sein — der Index adressiert Seiten über
  den Dateinamen, nicht über den Pfad. Zwei `uebersicht.md` in verschiedenen Ordnern
  kollidieren, deshalb lehnt das Tool einen schon vergebenen Slug ab und schlägt
  einen spezifischeren vor (`weather-station-uebersicht` statt `uebersicht`).

Die übrigen drei brauchst du selten, sie sind aber da:

- `wiki_graph` / `wiki_gaps` — Wissensgraph und Lücken-Analyse über den Bestand
- `wiki_write_inbox` — Rohmaterial in die Inbox legen, statt eine fertige Seite
  zu schreiben. Landet **nicht** im geteilten Bereich und synchronisiert nicht.

`wiki_list` und `wiki_search` geben Pfade relativ zur Wiki-Wurzel zurück — du
kannst sie unverändert an `wiki_read` weiterreichen.

### Wikilinks nur innerhalb der Gruppe

Eine geteilte Seite landet bei allen Peers der Gruppe. Ein `[[Wikilink]]` auf eine
Seite außerhalb des Gruppenordners geht deshalb bei den anderen ins Leere und gibt
zugleich den Seitennamen preis — `wiki_write_page` lehnt solche Links ab und nennt
die betroffene Seite. Verweise auf private Seiten gehören als **Klartext** in den
Text, nicht in doppelte Klammern. Zeigt ein Link auf eine Seite, die es noch gar
nicht gibt, wird die Seite geschrieben und der Link nur als Hinweis gemeldet.

`wiki_write_page` schreibt nach `~/wiki-social/pages/social/alice-bob/[<folder>/]<slug>.md`
— genau das Verzeichnis, das der Sync-Node beobachtet. Deine Änderung landet also
automatisch beim Host (und umgekehrt). `contributors` sammelt beide Autoren.

## Wichtig
- Geteilt wird **nur** `pages/social/alice-bob/` — nach Belieben mit Unterordnern
  pro Thema. Leg nichts Privates dort ab.
- Der Schreib-Scope ist hart auf diesen Bereich begrenzt — andere Pfade lehnt das
  Tool ab.
- Bei „Verbindung steht, aber nichts synct": in `status.json` nachsehen. Ist
  `topicSubscribers` leer, seid ihr nicht verbunden — dann stimmt meist die
  `WIKI_PEERS`-Adresse nicht exakt oder der Node des Hosts läuft nicht.

## Referenz

Die beiden PeerIDs und die Relay-Adresse sind pro Installation verschieden und
stehen deshalb nicht hier — sie stecken alle drei in der Circuit-Adresse, die
du oben vom Host bekommst.

| | |
|---|---|
| Namespace | `alice-bob` (muss auf beiden Seiten gleich sein) |
| GossipSub-Topic | `social-llm-wiki/v1/alice-bob` (ergibt sich aus dem Namespace) |
| Geteilter Pfad | `pages/social/alice-bob/` |

Ob die Verbindung wirklich steht, sagt dir deine eigene `status.json`:
`topicSubscribers` enthält den Host, sobald ihr euch gefunden habt — eine leere
Liste heißt, dass ihr euch noch nicht seht, auch wenn der Node läuft.
