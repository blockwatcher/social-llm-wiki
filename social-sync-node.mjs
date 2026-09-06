// Social-branch P2P sync node. Bridges pages/social/ (Yjs CRDT) to peers via
// the libp2p relay. Same launcher for the host and for the peer — all
// config via env.
//
//   WIKI_SOCIAL_ROOT  parent of the group folder (wikiDir = <root>/<namespace>)
//   WIKI_NAMESPACE    the shared group = its own Yjs doc + GossipSub topic
//                     (each group under social/ is isolated). Default: alice-bob
//   WIKI_STATE_DIR    where Yjs binary state + the node identity live
//   WIKI_KEY_FILE     persisted Ed25519 identity (stable PeerID)
//   WIKI_RELAY        relay multiaddr (reservation)
//   WIKI_PEERS        comma-separated peer multiaddrs to dial (the peer dials the host).
//                     EMPTY IS NORMAL ON THE PI: it is the listener and holds the
//                     relay reservation. Do not read an empty value as "no peer
//                     configured" — the honest signal is who is subscribed to the
//                     topic, and that is in WIKI_STATUS_FILE.
//   WIKI_STATUS_FILE  where the node writes what it knows about its own
//                     connectivity (role, connected peers, topic subscribers,
//                     last update received FROM the group). Default:
//                     <WIKI_STATE_DIR>/status.json
//   WIKI_PAGES_ROOT   the wiki's whole pages/ tree; enables the publish gate that
//                     withholds a page whose [[wikilinks]] point at a page outside the
//                     group (it would dangle for peers and disclose a private page
//                     name). Defaults to the parent of WIKI_SOCIAL_ROOT, which is
//                     exactly pages/ in the standard layout. Set WIKI_PAGES_ROOT=off
//                     to publish unconditionally.
import { createWikiNode } from './packages/sync/src/wiki-node.js'
import { dirname, join } from 'node:path'

// No default: a relay address is deployment-specific infrastructure, not an
// example. Set WIKI_RELAY (see the unit files under docs/) or pass peers.
const RELAY = process.env.WIKI_RELAY || null
const namespace = process.env.WIKI_NAMESPACE || 'alice-bob'
const wikiRoot = process.env.WIKI_SOCIAL_ROOT || './wiki/pages/social'
const stateDir = process.env.WIKI_STATE_DIR || './.wiki-sync-state'
const keyFile = process.env.WIKI_KEY_FILE || join(stateDir, 'node-id.key')
const peers = (process.env.WIKI_PEERS || '').split(',').map(s => s.trim()).filter(Boolean)
const pagesRootEnv = process.env.WIKI_PAGES_ROOT
const pagesRoot = pagesRootEnv === 'off' ? null : (pagesRootEnv || dirname(wikiRoot))
const statusFile = process.env.WIKI_STATUS_FILE || join(stateDir, 'status.json')

const { node, status, stop } = await createWikiNode({
  wikiRoot, namespace, relay: RELAY, peers, stateDir, keyFile, pagesRoot, statusFile,
})
console.log(pagesRoot
  ? `publish gate active — private-page links checked against ${pagesRoot}`
  : 'publish gate OFF — pages are published unchecked')
console.log('social-sync node up — PeerID:', node.peerId.toString())
// Die Rolle beim Start nennen: ein Betreiber, der "peers: []" sieht, soll nicht
// raten muessen, ob das ein Konfigurationsfehler ist. Auf dem Host ist es keiner.
console.log(peers.length > 0
  ? `role: dialer — dials ${peers.length} peer(s)`
  : 'role: listener via relay — peers dial US; an empty WIKI_PEERS is correct here')
console.log('status file:', statusFile)
setTimeout(() => {
  const circ = node.getMultiaddrs().map(a => a.toString()).find(a => a.includes('p2p-circuit'))
  if (circ) console.log('circuit address (peers dial this):', circ)
}, 4000)

for (const sig of ['SIGTERM', 'SIGINT']) {
  process.on(sig, async () => { try { await stop() } finally { process.exit(0) } })
}
