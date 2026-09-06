# Social LLM Wiki

Dezentrales, soziales Wiki — gemeinsam kuratiert durch Menschen und LLM-Agenten.

## Was tatsächlich steht

| Schicht | Technologie | Wo |
|---|---|---|
| Sync | Yjs (CRDT) + libp2p GossipSub, Circuit-Relay-v2 | `packages/sync` |
| Identität | libp2p-PeerIDs aus persistenten Ed25519-Keyfiles | `packages/sync` |
| Zugriff | Pfad-Scope beim Schreiben, ein Sync-Namespace je Gruppe, Publish-Gate | `packages/sync`, `packages/mcp-server` |
| LLM-Layer | Karpathy ingest/maintain pattern | `packages/llm-layer` |
| Agenten-Schnittstelle | MCP-Server (stdio + HTTP) | `packages/mcp-server` |
| Graph | Wissensgraph + Gap-Analyse | `packages/graph` |
| Bearbeiten | Markdown-Editor mit Versions-History | `packages/edit-server` |
| Ingest-Kanäle | File-Watch (Drop-Ordner) | `packages/channels` |
| Visualisierung | Quartz — rendert private und geteilte Bereiche | extern |

## Was NICHT gebaut wurde

`packages/identity` und `packages/bot` sind Skelette aus der ersten Fassung
(zusammen unter 80 Zeilen). Die zugehörigen Konzepte wurden **verworfen**, nicht
verschoben — mit Begründung in [docs/konzept.md](docs/konzept.md#verworfen-und-offen):

| Verworfen | Stattdessen |
|---|---|
| DIDs für Identität | libp2p-PeerIDs |
| UCAN für Berechtigungen | Pfad-Scope + Namespace je Gruppe + Publish-Gate |
| A2A-Bot-Koordination | entfallen — es gibt nur einen Agenten |
| Meilisearch | `wiki_search` scannt Volltext direkt |
| Outline für den geteilten Layer | Quartz rendert ihn mit |

**Bau nichts davon nach, ohne vorher konzept.md zu lesen.** Die Tabelle stand
bis September 2026 als aktuelle Architektur in dieser Datei; wer ihr folgte,
implementierte gegen einen Entwurf, den das Projekt hinter sich gelassen hat.

## Monorepo-Struktur

```
packages/
  sync/        — Yjs + libp2p GossipSub Sync-Layer
  llm-layer/   — LLM-Kuration (ingest/maintain pattern)
  mcp-server/  — MCP-Server für Agenten (stdio + HTTP)
  graph/       — Wissensgraph + Gap-Analyse
  edit-server/ — Markdown-Editor mit Versions-History
  channels/    — Ingest-Kanäle (File-Watch)
  identity/    — Skelett, siehe oben
  bot/         — Skelett, siehe oben
poc/
  yjs-libp2p/  — PoC: CRDT-Sync über libp2p GossipSub
```

## Konventionen

- ESM throughout (`"type": "module"`)
- Node ≥ 22
- JS/Node primär; andere Sprachen wenn sinnvoll begründet
- Jedes Package hat eigene `package.json`
- Keine Installationsdaten im Repo: Pfade, Adressen, PeerIDs und Namen kommen
  aus der Umgebung, nicht aus dem Quelltext. Defaults sind Platzhalter.

## Wo was steht

| Frage | Dokument |
|---|---|
| Warum ist es so gebaut, was wurde verworfen | [docs/konzept.md](docs/konzept.md) |
| Wie synchronisiert es, wie sehe ich ob es läuft | [docs/sync-architecture.md](docs/sync-architecture.md) |
| Seitenformat, Frontmatter, Kategorien, Lint | [docs/wiki-structure.md](docs/wiki-structure.md) |
| Verhältnis zu OKF / okf-agent-memory | [docs/okf-agent-memory.md](docs/okf-agent-memory.md) |
| Speicher-Schichten und TTLs | [docs/memory-architecture.md](docs/memory-architecture.md) |
| Einrichtung auf einem zweiten Rechner | [peer-setup/README.md](peer-setup/README.md) |
