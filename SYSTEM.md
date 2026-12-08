# System 1 — `v10`: the triage stage, on Haiku 4.5

`agent.py` here is input version 10 running as `two-stage`, pinned to
`claude-haiku-4-5`.

## What it adds

A **triage** step runs before localization. It reads the incident ticket alone,
with no access to the repository, and may answer `no_fault` and stop.

## Why it is here

Not for accuracy. `v9` → `v10` is **p = 0.267** on 110 scenarios, which is the
same p we measure by testing `v10` against a rerun of itself: on the fault
worlds this change is indistinguishable from noise.

It is here because of what it makes **reachable**. Before triage, the pipeline
had no path to the answer `no_fault` — a clean system forced it to accuse
something. Measured on the four control worlds:

| | correct on controls |
|---|---|
| every pre-triage system (13 runs, 4 systems) | **0** — 10 `false_alarm`, 3 `needs_review` |
| `v10`, with triage | **4 / 4** |

That is a capability the earlier versions did not have at any score, and it
held on a held-out control (`W-000`) that `v10` had never been run on.

## Measured, 40-scenario development set

| | |
|---|---|
| points | 120 / 184 |
| `place_ok` | 27 / 39 |
| fully right | 25 / 40 |
| seconds / scenario | 111 |

## Known limits

The sibling spread at this setup is wide: three runs of this exact
configuration scored 120, 100 and 109 points, and 19 of the 40 scenarios
changed score at least once between them. Do not read a difference of under
about 20 points against this system as real.
