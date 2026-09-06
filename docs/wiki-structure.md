# Wiki Folder Structure

Where things go, and the conventions that keep the wiki navigable for both a human
and the agent curating it.

The authoritative page format lives in the wiki itself, at `SCHEMA.md` — it is what
the agent reads before every ingest. This document explains the layout and the rules
that are easy to get wrong. For the system as a whole, see [konzept.md](konzept.md).

**Stand: 2026-08-11.**

---

## Layout

```
wiki/
  SCHEMA.md            page format + ingest rules (authoritative)
  wiki-index.md        every page, one line each
  log.md               change log, newest first
  _sources/            raw ingested material — immutable after ingest
  inbox/               short-term memory, not yet curated
    lint/  notes/  projekte/  sessions/
  pages/               curated pages
    bildung/  daten/  personen/  projekte/  reisen/
    technik/  urlaub/  wissen/
    social/            shared areas, one folder per group
      alice-bob/
```

There are **no per-person namespaces**. One person owns this wiki; the shared parts
live under `pages/social/<group>/`, and each group is its own sync namespace.

Only `pages/social/` is synchronized to peers. `_sources/`, `inbox/`, and the private
categories under `pages/` never leave the machine.

---

## Categories

`pages/<category>/` groups by subject, not by type:

| Category | What goes there |
|---|---|
| `technik/` | Technology concepts, tools, research areas |
| `wissen/` | General knowledge that is not a project or a tool |
| `projekte/` | Software projects, experiments, builds |
| `personen/` | People and the context around them |
| `reisen/` | Trips, day trips, conferences |
| `urlaub/` | Holidays, destinations, travel profile |
| `bildung/` | Education, courses, universities |
| `daten/` | Curated data collections — not projects |
| `social/` | Shared areas, one subfolder per group |

The set is not sacred, but adding a category means the agent has to learn when to use
it. Prefer an existing one unless a topic genuinely has nowhere to go.

---

## Naming

**Filenames must be unique across the whole wiki.** `wiki-index.md` and `wiki-lint.py`
address pages by filename stem, not by path. Two pages named `uebersicht.md` in
different folders collide, and one silently drops out of the index — this has happened.

Prefix instead of nesting the ambiguity away: `weather-station-overview.md`, not
`weather-station/overview.md`. `wiki_write_page` rejects a slug already taken and
suggests a more specific one; the weekly lint reports collisions that got in another way.

Slugs are lowercase, digits and hyphens. Dates are ISO 8601. Tags are lowercase and
hyphenated (`machine-learning`, `raspberry-pi`).

---

## Frontmatter

Every page carries frontmatter. The exact template is in `SCHEMA.md`; the parts that
break things when done wrong:

**Quote anything with YAML-reserved characters.** A value starting with `@`, or
containing `:`, em-dashes, or brackets, must be double-quoted. An unquoted
`author: @alice` once blocked the Quartz rebuild for days, and the error message
pointed at the wrong line.

```yaml
---
title: "Weather Station — Sensor Calibration"   # em-dash → quoted
author: "@alice"                          # leading @ → quoted
category: technik
tags: [sensors, calibration]
updated: 2026-08-11
---
```

Pages in a shared group additionally carry `category: social`, `group: "<group>"`, and
a `contributors` list that accumulates everyone who has edited the page.

**`sources:`** lists the `_sources/` files a page was distilled from — this
wiki's provenance field, and the direct counterpart of the same key in
[OKF v0.2](okf-agent-memory.md). The weekly lint reports `_sources/` files that
no page references, so material that was ingested and then forgotten surfaces
instead of rotting.

**`stale_after:` is deliberately not adopted.** OKF uses it to declare when a
statement should be re-checked. It was considered on 2026-09-06 and deferred:
across ~400 pages it would be a field nobody maintains, and an unmaintained
freshness marker is worse than none — it claims currency it cannot back. The
places where decay actually matters got explicit state instead (`status` above,
`zustand`/`letzte-pruefung` on device pages). Revisit if those prove too
coarse.

---

### Project pages: `status`

Pages under `pages/projekte/` carry a lifecycle field. Four values, because
they have four different consequences — not one:

```yaml
status: in-entwicklung   # in-entwicklung | betrieb | abgeschlossen | ruhend
```

| Value | Meaning | What follows from it |
|---|---|---|
| `in-entwicklung` | still being built | **the only watched state** — a reminder after 28 days without progress |
| `betrieb` | built, now in use | being old is the *normal* state here; never reported |
| `abgeschlossen` | one-off, finished for good | never comes up again |
| `ruhend` | started and left lying | visible, but no nagging |

The distinction that forced this: a car that was bought and is now driven is
not the same as a birthday check that happened and is over — but both look
identical to a date-based check. **`in-entwicklung` beats `betrieb` as long as
something is still being built**: an optimiser that runs in production while
one control path is still open stays in development.

**Why a file timestamp cannot replace this.** A `projects.md` in the private
tree listed three February projects under "Active" in September while the whole
year's actual work was missing. The file itself was young — it had been
appended to in August — and passed every structural check. What had decayed was
the *entry*, not the file. Currency is not something a checker can derive; it
has to be stated.

---

### Shared pages: `vertrauen` and `abstimmung`

Pages under `pages/social/` carry two extra fields. They exist because the
shared area has a property the private tree does not: **four writers, two of
them models** (two humans and their agents). Without them, nothing on the page
says whether a statement was checked by a person or produced by a model — and
on a claim about a standard or a port, that is not a detail.

```yaml
vertrauen: verified     # generated | verified
abstimmung: entwurf     # entwurf | abgestimmt | ueberholt
```

`vertrauen` is the trust tier, `abstimmung` says whether the parties have
actually agreed on the content. They are independent: a page can be
`verified` (a human wrote it) and still `entwurf` (the other side has not seen
it).

**Why not `status:`, which is what [OKF v0.2] calls this field?** Because
`status:` is already the project lifecycle on `pages/projekte/`
(`in-entwicklung` / `betrieb` / `abgeschlossen` / `ruhend`), and one key with
two meanings is a trap for every reader. The **values** follow OKF, so aligning
later is a rename and not a re-assessment.

`wiki_write_page` sets both on every write, defaulting to `generated` /
`entwurf`, and deliberately does **not** carry them over from the previous
version: unlike `created` or `tags`, they are claims about the content that is
being written. A verification that never saw the new text does not hold, and
neither does an agreement about a paragraph that has since changed.

A page marked `abgestimmt` with only one entry in `contributors` is not an
agreement but a self-confirmation; the weekly lint reports it.

[OKF v0.2]: https://github.com/okf-memory/okf-agent-memory

## Wikilinks

`[[Page Name]]` is a link, and links are what the graph analysis runs on. The target
must match a filename without `.md`, or a title that slugifies to one.

Two rules with teeth:

- **Link deliberately.** Wikilinks are the edges of the knowledge graph. Gap analysis
  is only as useful as the linking is honest — a page linked to nothing is invisible to it.
- **Never link from a shared page to a private one.** The shared page reaches every peer
  of its group, where such a link both dangles and discloses the private page's name.
  Name the page in plain text instead. This is enforced in three places; see
  [konzept.md](konzept.md).

---

## The Graph Tools

Two MCP tools read the link structure rather than the text:

- **`wiki_graph`** — page count, link count, clusters, orphans, bridge pages.
- **`wiki_gaps`** — clusters that are *not* connected to each other, each with a
  research prompt, plus orphans, dangling links, and structural lint issues.

The idea behind `wiki_gaps` (the InfraNodus approach) is that the interesting questions
live between clusters, not inside them. Two well-developed areas with no link between
them are either genuinely unrelated or an unasked question.

These are analysis tools, not a folder structure — there is no `gaps/` or `output/`
directory. What comes out of them lands in ordinary pages, or in the weekly lint drop.

---

## The Weekly Lint

`wiki-lint.py` runs Sundays at 09:00 and drops a report the agent reads and turns into
concrete suggestions. It checks, among other things:

- broken wikilinks and missing `_sources/` references
- filename collisions
- private links inside shared groups
- drift between `wiki-index.md` and the actual pages
- slug/title mismatches, orphaned and weakly-linked pages, stale pages
- consolidation candidates — pages that are topically close but never cross-linked

Since 2026-09-06 it also checks the state fields described above:

- **project pages** without a `status`, and `in-entwicklung` pages with no
  progress for 28 days
- **shared pages** with a missing or unknown `vertrauen`/`abstimmung`, and pages
  marked `abgestimmt` that have only one `contributor` — that is a
  self-confirmation, not an agreement
- **sync liveness** for the shared branch, read from the node's own
  [`status.json`](sync-architecture.md#observability--statusjson) rather than
  inferred from the outside

### Why the state fields made the lint usable

The stale check reported **248 of 399 pages** as out of date — 62 %. At that
rate it was rated low priority and read by nobody, because it could not tell
"rightly old" from "left lying": a page about a finished project *should* be
old, and a holiday from 2018 will never be updated again.

The state fields let it stay quiet where age is meaningless. What is left is a
short list where age actually says something. The consolidation candidates
remain the part worth acting on: they are where the wiki accumulates knowledge
without connecting it.
