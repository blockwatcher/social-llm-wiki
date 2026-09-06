# Social LLM Wiki — Konzept und Stand

Persönliches Wiki, kuratiert von einem LLM-Agenten, mit geteilten Bereichen,
die sich konfliktfrei per CRDT zwischen mehreren Rechnern abgleichen — ohne
zentralen Server.

**Stand: 2026-09-06.** Dieses Dokument beschreibt, was *gebaut ist und läuft*.
Was aus der ursprünglichen Vision nicht umgesetzt wurde, steht am Ende unter
[Verworfen und offen](#verworfen-und-offen) — bewusst als solches markiert,
statt als Plan getarnt.

---

## Das Wiki

**Die maßgebliche Wiki liegt unter `nanoclaw/groups/main/memory/wiki/`** — nicht
im `wiki/`-Verzeichnis dieses Repos. Das ist die häufigste Fehlerquelle: MCP-Server,
Edit-Server und Quartz zeigen alle auf den nanoclaw-Baum. Wer `WIKI_ROOT` vergisst,
schreibt in einen toten Baum, und die Notizen tauchen nie auf.

```
wiki/
  SCHEMA.md            Regeln: Seitenformat, Ingest-Disziplin, Frontmatter
  wiki-index.md        alle Seiten, je eine Zeile
  log.md               Änderungsprotokoll, neueste zuerst
  _sources/            Rohmaterial, nach Ingest unveränderlich
  inbox/               Kurzzeitgedächtnis: lint, notes, projekte, sessions
  pages/               kuratierte Seiten (derzeit 293)
    bildung/ daten/ personen/ projekte/ reisen/ technik/ urlaub/ wissen/
    social/            geteilte Bereiche → siehe unten
```

Zwei Dinge, die man wissen muss, bevor man Seiten anlegt:

- **Dateinamen müssen wiki-weit eindeutig sein.** Index und Lint adressieren
  Seiten über den Dateinamen-Stamm, nicht über den Pfad. Zwei `uebersicht.md` in
  verschiedenen Ordnern kollidieren, und eine fällt still aus dem Index.
- **YAML im Frontmatter quoten,** sobald Sonderzeichen vorkommen (`@`, `:`,
  Gedankenstriche). Eine unquotierte Zeile kippt den Quartz-Build.

---

## Geteilte Bereiche

Unter `pages/social/` liegen die gemeinsam bearbeiteten Bereiche. `social/` ist
nur der Sammelordner — **jeder Bereich darunter ist eine eigene Gruppe und ein
eigener Sync-Namespace** mit eigenem Yjs-Dokument, eigenem GossipSub-Topic und
eigenem Peer-Kreis. Gruppen sind damit gegeneinander isoliert, und der private
Teil des Wikis bleibt außen vor.

```
pages/social/
  alice-bob/        erste Gruppe
    route-planner/
    weather-station/
```

Eine neue Gruppe = ein neuer Ordner + ein Sync-Node mit passendem
`WIKI_NAMESPACE`. Keine Änderung am Code.

### Verweise auf private Seiten

Eine geteilte Seite erreicht jeden Peer der Gruppe. Ein `[[Wikilink]]` auf eine
Seite außerhalb der Gruppe tut deshalb zwei unerwünschte Dinge: er zeigt beim
Peer ins Leere, und er verrät den Namen der privaten Seite. **Solche Verweise
gehören als Klartext in den Fließtext**, nicht in doppelte Klammern.

Die Regel wird an drei Stellen durchgesetzt, weil nicht alle Schreiber denselben
Weg nehmen:

| Stelle | Wann | Wen deckt sie ab |
|---|---|---|
| `wiki_write_page` (MCP) | beim Schreiben | MCP-Clients |
| Publish-Gate im Sync-Node | beim Veröffentlichen | **alle** Schreiber |
| `wiki-lint.py` | sonntags | alle, nachträglich |

Das Gate ist die eigentliche Garantie: eine Seite mit privatem Link wandert gar
nicht erst ins Yjs-Dokument. Die lokale Datei bleibt unangetastet, und war die
Seite vorher schon veröffentlicht, behalten die Peers die letzte saubere Fassung.
Zurückgehaltene Seiten stehen in `<stateDir>/blocked-<namespace>.json`.

Ein Link, der *nirgends* auflöst, geht durch — er nennt keine existierende Seite.

---

## Sync

Yjs als CRDT, libp2p 3.x als Transport, GossipSub zur Verteilung. Topic pro
Namespace: `social-llm-wiki/v1/<namespace>`.

Weil beide Seiten hinter NAT sitzen, läuft die Verbindung über einen
**Circuit-Relay** (libp2p circuit-relay-v2) auf einem Cloud-Server. Der Relay
vermittelt nicht nur, er trägt auch den Datenverkehr — sein Default-Limit
(~128 KB / 2 min) ist dafür abgeschaltet, was bei Wiki-Textmengen unkritisch ist.

Jeder Node hat eine **stabile Ed25519-Identität** aus einer Keyfile, seine PeerID
bleibt also über Neustarts gleich. Peers verbinden sich, indem sie die
Circuit-Adresse des anderen wählen — der Relay selbst gossippt nicht.

Der Node bringt drei Eigenschaften mit, die im Betrieb wichtiger sind als der
Sync selbst:

- **Publish-Gate** — siehe oben.
- **Löschweitergabe.** Eine gelöschte Datei verschwindet auch beim Peer.
  Löschungen werden nach einer Karenzzeit bestätigt (ein Speichervorgang, der die
  Datei kurz entfernt, gilt nicht als Löschung), und ein Löschen bei gestopptem
  Dienst wird beim Start abgeglichen. Ausnahme: leeres Verzeichnis neben
  nicht-leerem State ⇒ wiederherstellen, nicht bei allen Peers löschen.
- **Reconnect mit Backoff.** Relay- und Peer-Verbindungen werden überwacht und
  neu aufgebaut (5s, verdoppelnd bis 5min). Ohne das lief der Node nach einem
  Verbindungsabbruch weiter, ohne zu senden und ohne etwas zu melden.

---

## Die LLM-Schicht

Kuratiert wird nach dem Karpathy-Muster, ausgeführt von einem Agenten mit
Dateizugriff auf den Wiki-Baum (in der Referenz-Installation ein NanoClaw-Agent):

- **`wiki ingest <slug> "<titel>"`** — Rohmaterial nach `_sources/`, daraus eine
  neue Seite oder eine datierte Ergänzung an einer bestehenden; Index und Log
  werden mitgezogen. Schreibt in die **privaten** `pages/<kategorie>/`.
- **`wiki query "<thema>"`** — findet vorhandenes Wissen, über Index und grep.
- **`wiki lint`** — Konsistenzprüfung.

Der Agent hat **keinen MCP-Zugriff** — er arbeitet direkt auf den Dateien, da
ihm der Wiki-Baum ohnehin gemountet ist. Für den geteilten Bereich legt er
Seiten deshalb als Datei an, nicht über `wiki ingest`.

Wöchentlich läuft ein Lint als systemd-Timer und legt einen Report ab, den der
Agent liest und in konkrete Vorschläge übersetzt. (Das Skript gehört zur
Installation, nicht zu diesem Repo — in der Referenz-Installation liegt es unter
`setup/wiki-lint/`.) Der
Lint prüft unter anderem gebrochene Wikilinks, Namens-Kollisionen, Privatlinks im
geteilten Bereich, Index-Drift und Konsolidierungs-Kandidaten (welche Seiten
thematisch zusammengehören, aber nicht verlinkt sind).

Die Inbox (`inbox/`) ist Kurzzeitgedächtnis: Notizen aus externen Sessions landen
dort mit `promoted: false` und werden bei Gelegenheit in kuratierte Seiten
gefaltet.

---

## Zugänge

| Dienst | Adresse | Was |
|---|---|---|
| MCP (stdio) | pro Session gestartet | Wiki als Werkzeug in Claude Code |
| MCP (HTTP) | `:8787/mcp` | dasselbe über LAN, `wiki-mcp.service` |
| Edit-Server | `:7800` | Seiten im Browser bearbeiten |
| Quartz | `:8080` | gerenderte Wiki, read-only |

Der MCP-Server bietet sieben Werkzeuge: `wiki_list`, `wiki_read`, `wiki_search`,
`wiki_write_inbox`, `wiki_write_page`, `wiki_graph`, `wiki_gaps`. Konfiguriert
wird er über Umgebungsvariablen — `WIKI_ROOT` (Pflicht in der Praxis),
`WIKI_AUTHOR` (wer schreibt; sonst wird falsch signiert), `WIKI_SHARED_GROUPS`
(welche geteilten Gruppen dieser Server bedienen darf).

Die HTTP-Variante hört auf allen Interfaces und verlangt seit 2026-08-11 einen
**Bearer-Token** (`WIKI_HTTP_TOKEN`, gesetzt in der systemd-Unit). Die Prüfung sitzt
vor jeder Route, auch vor `/health` — das gab vorher unauthentifiziert den
`wikiRoot`-Pfad preis. Ohne gesetzten Token bleibt der Server offen — das ist der Auslieferungszustand
und für alles jenseits von Loopback zu wenig.

Clients schicken `Authorization: Bearer <token>`. Betroffen sind nur HTTP-Clients —
wer den Server per stdio startet (die lokale `.mcp.json`, das Setup des Peers), braucht
keinen Token.

### Dienste

Welche Einheiten eine Installation braucht, und welche optional sind. Eine
Zustandsangabe steht hier bewusst nicht — die gilt immer nur für eine Maschine
und veraltet, sobald sie geschrieben ist. Was tatsächlich läuft, sagt
`systemctl --user list-units` bzw. `systemctl list-units`, und beim Sync-Node
seine eigene `status.json`.

| Unit | Wofür | Vorlage | Nötig? |
|---|---|---|---|
| `wiki-social-sync.service` | P2P-Sync des geteilten Bereichs | im Repo | für geteilte Bereiche |
| `wiki-mcp.service` | MCP über HTTP im LAN | selbst schreiben | nur für entfernte Clients; per stdio braucht es keinen Dienst |
| `wiki-edit-server.service` | Bearbeiten im Browser | selbst schreiben | optional |
| `wiki-review.service` + `.timer` | LLM-Review der Inbox | im Repo | optional |
| `wiki-file-watch.service` | Drop-Ordner-Kanal | im Repo | optional |
| Quartz-Rebuild | Web-Ansicht neu bauen | — | optional, siehe `peer-setup/quickstart/QUARTZ.md` |

**Die beiden User-Dienste sind eine Stolperfalle.** `wiki-social-sync` und
`wiki-mcp` laufen typischerweise als `--user`-Einheiten, weil sie unter der
Kennung arbeiten müssen, der das Wiki gehört. Sie tauchen in `systemctl
list-units` **ohne** `--user` nicht auf — wer dort nachsieht und nichts findet,
schließt leicht auf einen Ausfall, den es nicht gibt.

---

## Verworfen und offen

Die ursprüngliche Fassung dieses Dokuments (Mai 2026) beschrieb einen deutlich
größeren Entwurf. Was davon nicht gebaut wurde und warum:

| Geplant | Stand |
|---|---|
| **DIDs** für Identität | Ersetzt durch libp2p-PeerIDs aus persistenten Keyfiles. Genügt für einen kleinen, bekannten Peer-Kreis. |
| **UCAN** für Berechtigungen | Nicht gebaut. Zugriff regeln stattdessen: Pfad-Scope beim Schreiben, ein Sync-Namespace je Gruppe, das Publish-Gate. |
| **Meilisearch** | Nicht gebaut. `wiki_search` scannt Volltext direkt — bei einigen hundert Seiten ausreichend (~290 zum Zeitpunkt der Entscheidung). |
| **Outline** für den geteilten Layer | Nicht gebaut. Quartz rendert den geteilten Bereich mit. |
| **A2A-Bot-Koordination** | Entfallen — es gibt nur einen Agenten. Der zweite Bot der Vision existiert nicht. |
| **Matrix** als Interface | Nicht gebaut. Der Agent wird über den Chat-Kanal angesprochen, den seine Installation ohnehin nutzt. |
| **`review/`-Staging-Schicht** | Nicht gebaut. Promotion läuft über `promoted: false` im Frontmatter plus Kuration. |
| **Schema-Hierarchie** (`geo/track`, `media/photo`, …) und Geo-Channels | Nicht gebaut. Die Inbox hat vier Channels: `lint`, `notes`, `projekte`, `sessions`. |
| **Namespaces `@person/` und `groups/`** | Anders gelöst: Kategorien unter `pages/`, geteilte Bereiche unter `pages/social/<gruppe>/`. |

Offene Punkte, die tatsächlich anstehen:

- **Sichtbarkeit des Syncs.** Nach einem Schreibvorgang gibt es keine Antwort auf
  „ist das beim anderen angekommen, ist er überhaupt online". Ein
  `wiki_sync_status` bräuchte einen Status-Endpoint am Sync-Node.
- **Umbenennen und Löschen über den MCP.** Beides geht nur über das Dateisystem;
  für einen entfernten Peer also gar nicht.
- **Mehr als eine geteilte Gruppe.** Das Modell trägt es, ausprobiert ist es nicht.
