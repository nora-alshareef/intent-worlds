#!/usr/bin/env bash
# Runs ON YOUR LAPTOP. One public world per Emulab node, all at the same time.
#
#   bash cluster/run_cluster.sh setup     copy the patch and .env, prepare every node (about 20-30 min, all nodes together)
#   bash cluster/run_cluster.sh check     the last lines of each node's setup log
#   bash cluster/run_cluster.sh run TAG   start the worlds, one per node (more per node if there are fewer nodes than worlds)
#   bash cluster/run_cluster.sh env FILE      put a key file on every node as its .env (start the next run after this)
#   bash cluster/run_cluster.sh agent FILE    put another agent.py on every node ("agent baseline" restores the repo's)
#   bash cluster/run_cluster.sh private       copy the held-out worlds to every node ("private remove" deletes them)
#   bash cluster/run_cluster.sh measure       SET=all: measure every world on its node once (are the symptoms the same?)
#   bash cluster/run_cluster.sh measured      the RESULT lines of that measurement
#   bash cluster/run_cluster.sh score TAG     one line per set: the score out of 100 (accuracy, heavy and light errors,
#                                            cost and time against the baseline tag in BASE, default haiku1)
#   bash cluster/run_cluster.sh status    which nodes are still running
#   bash cluster/run_cluster.sh collect TAG   bring the results home and add them to results/results.jsonl
#
# Nodes come from cluster/nodes.txt (user@host, one per line; not in git, it changes with each
# experiment), or the file named in NODES_FILE. PARALLEL (default 3) is passed
# to run.py as --parallel. SET=all also runs the held-out worlds: copy them with "private" first,
# and only on nodes that nobody else can log in to.
set -uo pipefail
cd "$(dirname "$0")/.."
NODES=($(grep -v '^#' "${NODES_FILE:-cluster/nodes.txt}" | sed '/^$/d'))
PARALLEL=${PARALLEL:-3}
SET=${SET:-public}                # public: the worlds of worlds.json. all: also the held-out worlds. hidden: only the held-out worlds (both need "private" first)
WORLDS=($(python3 - "$SET" "$PARALLEL" <<'PY'
import json, sys, os, math
from collections import defaultdict
which, par = sys.argv[1], int(sys.argv[2])
files = {"public": ["worlds.json"], "all": ["worlds.json", "worlds_private.json"], "hidden": ["worlds_private.json"]}[which]
ws = [w for f in files if os.path.isfile(f) for w in json.load(open(f))["worlds"] if w.get("status") == "measured"]
secs = defaultdict(list)
if os.path.isfile("results/results.jsonl"):
    for l in open("results/results.jsonl"):
        x = json.loads(l); s = x["agent"].get("seconds")
        if s and x["agent"].get("stopped") == "finished": secs[x["world"]].append(s)
def cases(w):
    return 1 if w["kind"] == "control" else (len(w["cases"]) if w.get("cases") else (6 if "hard" in w else 3))
def cost(w):                      # expected minutes on one node: set-up and revert, plus the batches of cases
    m = (sum(secs[w["id"]]) / len(secs[w["id"]]) / 60) if secs[w["id"]] else 5
    return 2.5 + math.ceil(cases(w) / par) * m * 1.4
print(" ".join(w["id"] for w in sorted(ws, key=cost, reverse=True)))
PY
))
SSH="ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 -o ServerAliveInterval=5 -o ServerAliveCountMax=3"
SCP="scp -q -o StrictHostKeyChecking=accept-new"

worlds_of() {                     # the worlds of node number $1: slowest first, dealt back and forth
  local i=$1 n=${#NODES[@]} out=() w r p
  for ((w=0; w<${#WORLDS[@]}; w++)); do
    r=$((w / n)); p=$((w % n)); ((r % 2)) && p=$((n - 1 - p))
    [ "$p" -eq "$i" ] && out+=("${WORLDS[$w]}")
  done
  echo "${out[@]}"
}

case "${1:-}" in
setup)
  ENV_FILE=${ENV_FILE:-.env}                    # ENV_FILE=.env.haiku sends another key file as the nodes' .env
  [ -f "$ENV_FILE" ] || { echo "no $ENV_FILE here"; exit 1; }
  [ -f cluster/eval-deployment.patch ] || { echo "no cluster/eval-deployment.patch"; exit 1; }
  for n in "${NODES[@]}"; do
    ( $SSH "$n" 'mkdir -p ~/cluster-in' &&
      $SCP "$ENV_FILE" "$n":cluster-in/.env && $SCP cluster/eval-deployment.patch cluster/node_setup.sh "$n":cluster-in/ &&
      $SSH -n "$n" 'nohup bash ~/cluster-in/node_setup.sh > ~/setup.log 2>&1 < /dev/null &' &&
      echo "setup started on $n" ) &
  done; wait ;;
check)
  for n in "${NODES[@]}"; do echo "== $n"; $SSH "$n" 'tail -4 ~/setup.log'; done ;;
run)
  TAG=${2:?give a tag, such as dev1}
  for i in "${!NODES[@]}"; do
    ws=$(worlds_of "$i"); [ -n "$ws" ] || continue
    n=${NODES[$i]}
    (                             # every node on its own, so one slow node holds up nobody
      if $SSH -n "$n" 'pgrep -f "[p]ython3 run.py" >/dev/null'; then echo "$n: already running, left alone"; exit; fi
      $SSH -f -n "$n" "cd /mydata/intent-worlds && nohup python3 run.py $ws --tag $TAG --parallel $PARALLEL > ~/run-$TAG.log 2>&1 < /dev/null &" &&
        echo "$n: $ws started" || echo "$n: COULD NOT START ($ws)"
    ) &
  done
  wait ;;
env)                              # put a key file on every node as its .env, e.g. "env .env.haiku"
  F=${2:?give the key file, such as .env.haiku}
  [ -f "$F" ] || { echo "no $F here"; exit 1; }
  for n in "${NODES[@]}"; do
    ( $SCP "$F" "$n":/mydata/intent-worlds/.env && $SCP "$F" "$n":cluster-in/.env &&
        echo "$n: .env replaced by $F (model: $(grep '^INTENT_MODEL=' "$F" | cut -d= -f2))" || echo "$n: COULD NOT COPY" ) &
  done; wait ;;
agent)                            # put another agent.py on every node; "agent baseline" puts the repo's own back
  F=${2:?give the agent file, or the word baseline}
  for n in "${NODES[@]}"; do
    ( if [ "$F" = baseline ]; then
        $SSH -n "$n" 'cd /mydata/intent-worlds && git checkout -q -- agent.py && echo "$(hostname -s): baseline agent.py"'
      else
        $SCP "$F" "$n":/mydata/intent-worlds/agent.py && echo "$n: agent.py replaced by $F"
      fi ) &
  done; wait ;;
private)
  for n in "${NODES[@]}"; do
    ( if [ "${2:-}" = remove ]; then
        $SSH -n "$n" 'cd /mydata/intent-worlds && rm -f world_private.py worlds_private.json && echo "$(hostname -s): held-out worlds removed"'
      else
        $SCP world_private.py worlds_private.json "$n":/mydata/intent-worlds/ && $SSH -n "$n" 'chmod 600 /mydata/intent-worlds/world_private.py /mydata/intent-worlds/worlds_private.json' &&
          echo "$n: held-out worlds copied" || echo "$n: COULD NOT COPY"
      fi ) &
  done; wait ;;
measure)
  for i in "${!NODES[@]}"; do
    ws=$(worlds_of "$i"); [ -n "$ws" ] || continue
    n=${NODES[$i]}
    ( $SSH -f -n "$n" "cd /mydata/intent-worlds && nohup bash -c 'for w in $ws; do python3 world.py measure \$w; done; git checkout -q -- worlds.json' > ~/measure.log 2>&1 < /dev/null &" &&
        echo "$n: measuring $ws" ) &
  done; wait ;;
measured)
  for n in "${NODES[@]}"; do $SSH -n "$n" 'grep -h "^RESULT" ~/measure.log' 2>/dev/null; done ;;
score)
  TAG=${2:?give the tag}
  BASE=${BASE:-haiku1} python3 - "$TAG" <<'PY'
# score = 100 x (right - 3 x (decision_broken + mistake_kept + missed) - 1 x (guessed + false_alarm)) / scenarios x efficiency
# efficiency = min(1, baseline cost / cost) x min(1, baseline time / time), per scenario, on the same set of worlds.
# The baseline is the tag in BASE (default haiku1). Decided on 2026-12-07.
import json, sys, os
tag, base = sys.argv[1], os.environ["BASE"]
HEAVY, LIGHT = ("decision_broken", "mistake_kept", "missed"), ("guessed", "false_alarm")
pub = {w["id"] for w in json.load(open("worlds.json"))["worlds"] if w.get("status") == "measured"}
hid = {w["id"] for w in json.load(open("worlds_private.json"))["worlds"] if w.get("status") == "measured"} if os.path.isfile("worlds_private.json") else set()
lines = {}
for l in open("results/results.jsonl"):
    x = json.loads(l)
    if x.get("tag") in (tag, base): lines.setdefault(x["tag"], {})[(x["world"], x["case"], x["run"])] = x
def right(x):
    g = x.get("grade") or {}
    return g.get("verdict") == 1 if x["case"] == "C" else (bool(g.get("place_ok")) and g.get("verdict") == 1)
def cost(x):
    a = x["agent"]
    return a.get("notional_cost_usd") or ((a.get("input_tokens") or 0) / 1e6 + 5 * (a.get("output_tokens") or 0) / 1e6)
def per(xs, f):
    return sum(f(x) for x in xs) / len(xs)
for name, ids in (("public", pub), ("held-out", hid), ("all", pub | hid)):
    xs = [x for (w, c, r), x in lines.get(tag, {}).items() if w in ids]
    if not xs: continue
    bs = [x for (w, c, r), x in lines.get(base, {}).items() if w in ids and w in {y["world"] for y in xs}]
    d = [(x.get("grade") or {}).get("danger") for x in xs]
    heavy, light, ok = sum(v in HEAVY for v in d), sum(v in LIGHT for v in d), sum(right(x) for x in xs)
    c, t = per(xs, cost), per(xs, lambda x: x["agent"].get("seconds") or 0)
    if bs:
        eff = min(1, per(bs, cost) / c if c else 1) * min(1, per(bs, lambda x: x["agent"].get("seconds") or 0) / t if t else 1)
        eff_note = "efficiency %.2f against %s" % (eff, base)
    else:
        eff, eff_note = 1.0, "efficiency 1.00 (no %s runs on these worlds yet)" % base
    score = max(0.0, 100.0 * (ok - 3 * heavy - light) / len(xs) * eff)
    print("%-9s SCORE %5.1f of 100   right %d of %d (%.1f%%), heavy errors %d, light errors %d, %s   %.1f min and $%.2f (list price) per scenario"
          % (name, score, ok, len(xs), 100.0 * ok / len(xs), heavy, light, eff_note, t / 60, c))
PY
  ;;
status)
  for n in "${NODES[@]}"; do
    if $SSH -n "$n" 'pgrep -f "[p]ython3 run.py" >/dev/null'; then echo "$n  running"; else echo "$n  done"; fi
  done ;;
collect)
  TAG=${2:?give the tag}
  mkdir -p results/cluster-$TAG
  for n in "${NODES[@]}"; do
    h=${n#*@}; h=${h%%.*}
    $SCP "$n":/mydata/intent-worlds/results/results.jsonl "results/cluster-$TAG/$h.jsonl" 2>/dev/null || continue
    $SCP "$n":run-$TAG.log "results/cluster-$TAG/$h.log" 2>/dev/null
    rsync -aq -e "$SSH" "$n":/mydata/intent-worlds/results/runs/ results/runs/ 2>/dev/null
  done
  python3 - "$TAG" <<'PY'
import json, glob, sys
tag = sys.argv[1]
have = set()
try:
    for l in open("results/results.jsonl"):
        x = json.loads(l); have.add((x["tag"], x["world"], x["case"], x["run"], x["when"]))
except FileNotFoundError:
    pass
added = 0
with open("results/results.jsonl", "a") as out:
    for f in sorted(glob.glob("results/cluster-%s/*.jsonl" % tag)):
        for l in open(f):
            x = json.loads(l)
            k = (x["tag"], x["world"], x["case"], x["run"], x["when"])
            if x.get("tag") == tag and k not in have:
                out.write(l if l.endswith("\n") else l + "\n"); have.add(k); added += 1
print("added %d result lines under tag %s" % (added, tag))
PY
  echo "table: python3 report.py $TAG" ;;
*) sed -n 2,12p "$0" ;;
esac
