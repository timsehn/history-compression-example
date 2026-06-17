#!/bin/bash
#
# dolt-disk-space-demo.sh
#
# Shows how a long, churny commit history bloats a Dolt database on disk, and
# how `dolt rebase` (to squash history) followed by `dolt gc --full` reclaims
# that space. A normal `dolt gc` won't do it -- only `--full` collects the old
# generation. This rewrites history and is destructive; push to a remote first
# if you want to keep the old commits around.
#
# Requires: dolt (https://github.com/dolthub/dolt). No network needed.
#
set -euo pipefail

# Everything happens in a throwaway directory so we never touch your real data.
TMPROOT="${TMPDIR:-/tmp}"; TMPROOT="${TMPROOT%/}"   # strip any trailing slash
DEMO_DIR="$(mktemp -d "$TMPROOT/dolt-disk-space.XXXXXX")"
export DOLT_ROOT_PATH="$DEMO_DIR/dolt-home"   # isolate dolt config from your machine
export NO_COLOR=1
mkdir -p "$DOLT_ROOT_PATH"

COMMITS=20          # how many history-bloating rewrites to make
ROWS=500            # rows in the table

size() { du -sh .dolt/noms | cut -f1; }
rule() { printf '\n=== %s ===\n' "$1"; }
run()  { printf '$ %s\n' "$*"; "$@"; }   # echo a command, then run it

cd "$DEMO_DIR"
dolt config --global --add user.name  "Disk Space Demo" >/dev/null 2>&1 || true
dolt config --global --add user.email "demo@dolthub.com" >/dev/null 2>&1 || true

rule "1. Create a database"
dolt init
# A numbers table just gives us a row source to bulk-insert against.
VALS=$(seq 1 "$ROWS" | sed 's/.*/(&)/' | paste -sd, -)
dolt sql -q "create table nums (n int primary key)"
dolt sql -q "insert into nums values $VALS"
# Each payload is ~256 bytes of high-entropy data so the history can't just be
# compressed away -- this mimics a table whose rows really do change every commit.
PAYLOAD="concat(md5(rand()),md5(rand()),md5(rand()),md5(rand()),md5(rand()),md5(rand()),md5(rand()),md5(rand()))"
dolt sql -q "create table data (id int primary key, payload longtext)"
dolt sql -q "insert into data select n, $PAYLOAD from nums"
dolt add .
dolt commit -m "initial load of $ROWS rows"

rule "2. Churn the table over $COMMITS commits"
echo "Rewriting every row, $COMMITS times, committing each pass..."
for i in $(seq 1 "$COMMITS"); do
  dolt sql -q "update data set payload = $PAYLOAD"
  dolt commit -a -m "bulk rewrite $i" >/dev/null
done
echo "History is now $(dolt log --oneline | wc -l | tr -d ' ') commits deep."
echo "On-disk chunk store: $(size)"

rule "3. A full gc can't help yet"
echo "Every one of those commits is still reachable, so nothing is garbage."
run dolt gc --full
echo "On-disk chunk store: $(size)   <- barely moves; the history is still here"

rule "4. Squash the history with 'dolt rebase'"
echo "Collapse every commit after the first into a single commit."
ROOT=$(dolt log --oneline | tail -1 | awk '{print $1}')
dolt sql <<SQL
call dolt_rebase('-i', '$ROOT');
update dolt_rebase set action = 'squash' where rebase_order > 1;
call dolt_rebase('--continue');
SQL
echo "History is now $(dolt log --oneline | wc -l | tr -d ' ') commits deep."
echo "On-disk chunk store: $(size)   <- still big: the old chunks are now orphaned"

rule "5. A normal gc still won't reclaim it"
echo "Dolt's gc is generational. A default gc only collects the new generation,"
echo "so the squashed-away history -- already in the old generation -- survives."
run dolt gc
echo "On-disk chunk store: $(size)   <- still big; old-gen orphans are untouched"

rule "6. Reclaim the space with a full gc"
echo "'--full' collects the old generation too, dropping the orphaned history."
run dolt gc --full
echo "On-disk chunk store: $(size)   <- space reclaimed"

rule "Demo directory"
echo "$DEMO_DIR"
echo "Delete it with:  rm -rf \"$DEMO_DIR\""
