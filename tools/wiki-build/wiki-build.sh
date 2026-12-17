#!/usr/bin/env bash
# wiki-build.sh — ein Quartz-Rebuild, der nie eine funktionierende Ansicht zerstört.
#
# Ersetzt den nackten `npx quartz build`. Drei Schichten, jede gegen einen Ausfall,
# den es in der Praxis gab (siehe README.md):
#
#   1. No-op-Guard     — nichts geändert, nichts gebaut.
#   2. Guard auf Kopie — gebaut wird aus einem Staging-Abzug; Seiten mit kaputtem
#                        YAML-Frontmatter degradieren dort zu sichtbaren Stubs,
#                        statt den ganzen Build zu killen.
#   3. Atomarer Build  — in ein Temp-Verzeichnis bauen, nur bei Erfolg umschwenken.
#
# Konfiguration ausschließlich über Umgebungsvariablen — keine Pfade im Skript:
#
#   WIKI_SOURCE   (Pflicht)  Markdown-Baum, der gerendert wird
#   QUARTZ_DIR    (Pflicht)  Quartz-Checkout (dort entsteht public/)
#   WIKI_BUILD_STATE         Zustandsablage. Default: $XDG_STATE_HOME/wiki-build
#   WIKI_BUILD_EXCLUDE       rsync-Ausschluss, mehrfach per Komma.
#                            Default: .history/ (Verlaufsordner des Edit-Servers)
#   QUARTZ_CONCURRENCY       Parse-Threads (`quartz build -c`). Ungesetzt = Quartz
#                            entscheidet (bis 4). Jeder Thread ist ein eigener
#                            V8-Heap im selben Prozess, der Parse-Lauf ist damit
#                            die Speicherspitze des Builds. Auf einem 8-GB-Pi mit
#                            vier Kernen und 859 Seiten gemessen: 4 Threads
#                            3039 MB Peak / 59 s, 2 Threads 2136 MB Peak / 58 s —
#                            knapp ein GB Ersparnis ohne Zeitverlust. Auf kleinen
#                            Maschinen niedriger setzen, sonst holt der OOM-Killer
#                            den Build. Ob die Threads Zeit bringen, haengt an
#                            Kernen und Grundlast: nachmessen, nicht schaetzen.
#
# Aufruf:  WIKI_SOURCE=~/wiki QUARTZ_DIR=~/quartz ./wiki-build.sh [--force]

set -uo pipefail

log() { echo "[wiki-build] $*"; }
die() { echo "[wiki-build] FEHLER: $*" >&2; exit 2; }

: "${WIKI_SOURCE:?WIKI_SOURCE ist nicht gesetzt (Markdown-Baum)}"
: "${QUARTZ_DIR:?QUARTZ_DIR ist nicht gesetzt (Quartz-Checkout)}"

WIKI="${WIKI_SOURCE%/}"
QUARTZ="${QUARTZ_DIR%/}"
STATE="${WIKI_BUILD_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/wiki-build}"
STAGING="$STATE/content"
QUARANTINE="$STATE/quarantine"
STAMP="$STATE/last-build-hash"
GUARD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/frontmatter_guard.py"

[[ -d "$WIKI"   ]] || die "WIKI_SOURCE existiert nicht: $WIKI"
[[ -d "$QUARTZ" ]] || die "QUARTZ_DIR existiert nicht: $QUARTZ"
[[ -f "$GUARD"  ]] || die "frontmatter_guard.py fehlt neben diesem Skript"
command -v rsync   >/dev/null || die "rsync fehlt"
command -v python3 >/dev/null || die "python3 fehlt"
python3 -c 'import yaml' 2>/dev/null || die "python3-yaml (pyyaml) fehlt"

mkdir -p "$STATE" "$QUARANTINE"

RSYNC_EXCLUDES=()
FIND_PRUNE=()
IFS=',' read -ra _ex <<< "${WIKI_BUILD_EXCLUDE:-.history/}"
for e in "${_ex[@]}"; do
  [[ -n "$e" ]] || continue
  RSYNC_EXCLUDES+=(--exclude "$e")
  # Derselbe Ausschluss für find: mit Schrägstrich am Ende ein Verzeichnis,
  # sonst ein Namensmuster. Ohne das würde der Hash unter .history/ mitzählen,
  # was rsync gar nicht erst ins Staging kopiert.
  if [[ "$e" == */ ]]; then FIND_PRUNE+=(-name "${e%/}" -prune -o)
  else                      FIND_PRUNE+=(-name "$e" -prune -o); fi
done

# ── Sperre: nur ein Lauf zur Zeit ────────────────────────────────────────────
# Staging-Kopie und public.new sind feste Pfade. Zwei gleichzeitige Läufe — der
# Dienst und ein Handaufruf — schreiben ineinander, und der zweite Tausch schiebt
# ein halbes public/ über das fertige: am 17.12.2026 blieb nur tags/ übrig, die
# Ansicht lieferte 404 bis zum nächsten Build. Der zweite Lauf WARTET, statt
# abzubrechen: danach rechnet er den Hash neu und steigt über den No-op-Guard
# aus, wenn der erste schon alles gebaut hat.
# Die Sperre hängt am Dateideskriptor und endet mit dem Prozess — auch bei
# SIGTERM oder SIGKILL, es bleibt keine Lock-Datei zum Aufräumen. Der Nachhol-
# Durchlauf (exec "$0") öffnet sie neu und bekommt sie sofort wieder.
exec 9>"$STATE/build.lock" || die "Sperrdatei $STATE/build.lock nicht schreibbar"
if ! flock -n 9; then
  log "ein anderer Build läuft — warte auf dessen Ende"
  flock 9 || die "Sperre nicht erhalten"
fi

# ── Schicht 1: No-op-Guard ───────────────────────────────────────────────────
# Hash über Inhalt UND Pfade, damit Umbenennungen und Löschungen zählen.
#
# ALLE Dateien, nicht nur *.md. Vorher deckte der Hash `-name '*.md'` ab, und
# eine allein hinzugefügte Beilage — SVG, PDF, ODS unter files/ — erschien
# damit nie in der Ansicht: der Watcher feuert auf jede Datei, der Guard sah
# einen unveränderten Hash und stieg mit "keine Änderung" aus. Kein Fehler,
# keine Meldung, die Datei fehlte einfach. Aufgefallen am 18.08.2026, als das
# Datenwörterbuch nur deshalb ausgeliefert wurde, weil im selben Zug auch
# Markdown geändert wurde.
quellhash() {
  find "$WIKI" "${FIND_PRUNE[@]}" -type f -exec sha1sum {} + | sort | sha1sum | cut -d' ' -f1
}
HASH=$(quellhash)
if [[ "${1:-}" != "--force" && -f "$STAMP" && "$(cat "$STAMP")" == "$HASH" && -d "$QUARTZ/public" ]]; then
  log "keine Änderung — Build übersprungen"
  exit 0
fi

# ── Schicht 2: Staging + Frontmatter-Guard ───────────────────────────────────
if ! rsync -a --delete "${RSYNC_EXCLUDES[@]}" "$WIKI/" "$STAGING/"; then
  die "Staging-Kopie fehlgeschlagen — Build abgebrochen, bisherige Ansicht bleibt"
fi

REPORT=$(python3 "$GUARD" --source "$WIKI" --staging "$STAGING" --quarantine "$QUARANTINE" 2>&1)
if [[ $? -ne 0 ]]; then
  # Der Guard soll nie der Grund sein, dass nicht gebaut wird.
  log "WARNUNG: Guard fehlgeschlagen, baue ungeprüft weiter:"
  echo "$REPORT" | head -5 >&2
else
  echo "$REPORT" > "$STATE/last-guard-report.json"
  SUMMARY=$(echo "$REPORT" | python3 -c "
import json,sys
d=json.load(sys.stdin)
r,i=len(d['repaired']),len(d['isolated'])
print(f'{r} repariert, {i} isoliert' if r or i else '')" 2>/dev/null)
  [[ -n "$SUMMARY" ]] && log "Guard: $SUMMARY"
fi

# Der Guard darf die Quelle repariert haben — dann ist der gebaute Stand ein anderer
# als der, mit dem wir gestartet sind. Ab hier zählt dieser: er geht in den Stempel und
# in den Nachhol-Vergleich. Sonst gilt die eigene Reparatur als Fremdänderung und löst
# einen zweiten, vollständig überflüssigen Build aus.
HASH=$(quellhash)

# ── Schicht 3: Atomarer Build ────────────────────────────────────────────────
cd "$QUARTZ" || die "$QUARTZ nicht erreichbar"
rm -rf public.new

# Leer, wenn ungesetzt: dann bleibt der Aufruf exakt der bisherige.
QUARTZ_ARGS=()
[[ -n "${QUARTZ_CONCURRENCY:-}" ]] && QUARTZ_ARGS+=(-c "$QUARTZ_CONCURRENCY")

if npx quartz build -d "$STAGING" -o public.new "${QUARTZ_ARGS[@]}"; then
  # Stempel INS Ergebnis: so lässt sich von außen prüfen, ob das Ausgelieferte zum
  # Gebauten gehört — gegen die stille Divergenz, bei der ein Dienst ein anderes
  # Verzeichnis baut als serviert wird und nichts fehlschlägt.
  python3 - "$QUARTZ/public.new/.build-stamp.json" "$HASH" "$WIKI" <<'PY'
import json, sys
from datetime import datetime, timezone
path, content_hash, source = sys.argv[1:4]
json.dump({'built_at': datetime.now(timezone.utc).isoformat(),
           'content_hash': content_hash,
           'source': source}, open(path, 'w'), indent=2)
PY
  rm -rf public.old
  [[ -d public ]] && mv public public.old
  mv public.new public
  echo "$HASH" > "$STAMP"
  rm -rf public.old
  log "Build OK"

  # Während des Builds geschriebene Änderungen nachziehen. Wird der Build von einem
  # Watcher per `systemctl start` angestoßen, blockiert der Aufruf bei einem oneshot
  # bis zum Ende — der Watcher nimmt in der Zeit keine Ereignisse entgegen, und eine
  # dabei geschriebene Änderung würde nie gebaut.
  AFTER=$(quellhash)
  PASS="${WIKI_BUILD_PASS:-1}"
  if [[ "$AFTER" != "$HASH" && "$PASS" -lt 3 ]]; then
    log "Quelle hat sich während des Builds geändert — Durchlauf $((PASS + 1))"
    WIKI_BUILD_PASS=$((PASS + 1)) exec "$0" "$@"
  elif [[ "$AFTER" != "$HASH" ]]; then
    log "WARNUNG: Quelle ändert sich schneller als der Build läuft — aufgegeben" >&2
  fi
  exit 0
else
  rm -rf public.new
  log "BUILD FEHLGESCHLAGEN — die bisherige Ansicht bleibt aktiv" >&2
  exit 1
fi
