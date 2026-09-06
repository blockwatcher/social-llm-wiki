# Comparison: okf-agent-memory

<https://github.com/okf-memory/okf-agent-memory> — a Git-native persistent
knowledge system for AI agents, pure Go, implementing Google OKF v0.2.

Written 2026-09-06, after two of its ideas were adopted into the private memory
tree this project's MCP server is mapped onto. This note records what carries
over to the **shared** side and what does not.

## They are not competitors

|  | okf-agent-memory | Social LLM Wiki |
|---|---|---|
| Writers | **one** (one agent, one human) | **four** (two humans + their agents) |
| Replication | Git | P2P (libp2p), Yjs CRDT |
| Focus | retrieval + conformance (BM25, `validate`) | collaboration + graph (gap detection, A2A) |
| Trust model | `status: generated\|verified`, `sources` | `author` + `contributors` |
| Interface | CLI + MCP over stdio | MCP server, edit server, Quartz |

They solve different layers of the same problem. OKF defines **what a unit of
knowledge looks like and how much you trust it**; this project defines **how
several parties write to it at once**. OKF's storage contract could sit *under*
the collaboration layer rather than replace it.

That is why the Go binary is the least interesting part here — **the format is
the transferable one.**

## What transfers

### Trust tiers become necessary, not optional

In a single-writer memory, `generated` vs `verified` is a convenience: one
agent writes, one human reads, provenance is obvious. In a shared branch it is
load-bearing — two of the four writers are language models, and a page about a
standard or a port carries claims a reader has to weigh.

Adopted as `vertrauen: generated|verified` on `pages/social/`, with
`abstimmung: entwurf|abgestimmt|ueberholt` beside it for whether the parties
have actually agreed. See [wiki-structure.md](wiki-structure.md#shared-pages-vertrauen-and-abstimmung)
for why the key is not called `status`.

### Git is the foundation here, not a convenience

OKF is git-native as a **core design decision**, and the shared case shows why.
The P2P layer replicates *files*, not commits: each side's history is its own,
or absent. When two versions of a page disagree there is no common ancestor to
reason about — just two file states, and a CRDT merge that is correct at the
character level and silent about intent.

This is not an argument to replace the CRDT with Git. It is an argument that
**one of the two has to carry provenance across the wire**, and today neither
does. Options, in increasing order of work:

1. Each peer keeps a local Git repo over its `pages/social/` copy — cheap,
   gives every side a revertible history, but the histories stay disjoint.
2. Attribution rides *in* the CRDT (Yjs supports per-update origin), so a merge
   can say who wrote which run of text.
3. The shared branch replicates as a Git repo and the CRDT handles only live
   editing — closest to OKF, biggest change.

Option 1 exists incidentally as of 2026-09-06 on the host, because the whole
memory tree became a Git repo that day. That is a one-sided accident, not a
design — worth knowing before mistaking it for a solution.

### What does not transfer

**BM25 retrieval.** OKF's sub-millisecond lexical search answers "find me the
concept"; this project's graph tools answer "what is missing and what should be
linked". Different questions. At the current size (~400 pages) neither the
performance nor the ranking argument applies.

**The `knowledge/` layout.** This wiki is already mapped onto an existing tree
with its own conventions (`pages/<category>/`, `_sources/`, `inbox/<channel>/`)
and a renderer that depends on it.

## The lesson that was not about the format

Adopting the ideas above produced a mistake worth recording, because it is the
failure mode this project is most exposed to.

An external checker was written to answer "is the shared sync alive?" It read
`WIKI_PEERS` from the systemd unit and reported **"no peer configured"** — a
confident, wrong answer against a correct setup, because the listener is
*supposed* to have an empty peer list. The real signal (who is subscribed to
the group topic) lived inside the node and was never exposed.

The fix was not a better heuristic but removing the need for one: the node now
publishes what it knows ([status.json](sync-architecture.md#observability--statusjson)).

The general form: **when an observer has to infer a system's state from the
outside, the inference will eventually be confidently wrong.** In a shared,
asynchronous system that is worse than in a local one, because "the other side
is quiet" and "the other side was never there" produce identical evidence — and
one of them is fine while the other means the collaboration silently does not
exist.
