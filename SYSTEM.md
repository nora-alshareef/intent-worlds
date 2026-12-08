# System 3 — `v12`: the orientation stage, on Haiku 5.5

`agent.py` is input version 12: System 2 plus an **orient** stage between
localization and adjudication. Pinned to `claude-haiku-5-5`.

## What it adds

After a place has been found, `orient` asks one question about it, with the
team's decisions withheld so it can only decide a place and never a verdict:

> was this place changed, or was it always written this way while something
> else moved underneath it?

If it answers the second, the finding is replaced.

## Why it is here, stated honestly

**Not because it fixes the mode it was built for.** The pre-registered primary
metric was the `other_end` rate, and it **failed**: 0.83 → 1.00. What `orient`
actually did on the development set was fire 4 times in 40, correctly all 4
times, moving `place_ok` from 33 to 35 (p = 0.50).

It is here because of what happened when we ran the identical stage on the
weaker model:

| `orient` on | fires | precision | effect |
|---|---|---|---|
| Haiku 5.5 | 4 / 40 | **1.00** | +2 `place_ok` |
| Haiku 4.5 | 19 / 40 | **0.42** | **−9 `place_ok`, p = 0.022** |

**The same code, the same prompt, significantly worse on the weaker model.**
A self-check only helps a model that can tell when it cannot tell. We submit
this as a capability-gated structure, which is a finding about when to add a
stage at all — not as a general improvement.

## Measured

| | dev (40) | held-out block 1 (24) |
|---|---|---|
| points | 151 / 184 | 101 / 109 |
| `place_ok` | 35 / 39 | **23 / 23** |
| fully right | 31 / 40 | 21 / 24 |
| `orient` fired | 4 / 40 | **0 / 24** |
| seconds / scenario | 86 | 129 |

On the 39 scenarios every measured run shares, this is the highest-scoring
system we built: 81.7%, above a much larger model's 80.6%, at 86 s against
149 s.

## Known limits

Read the block-1 column. `orient` **never fired** on 24 unseen scenarios, so
that block carries no evidence about the stage. Pooled, it has now been active
on 4 of 64 strong-model scenarios and changed the outcome on 2. The localization
score of 23/23 is real but flattered: block 1 holds 3 `code` scenarios, and
`code` is where the remaining errors live.

**Never ship this on a weaker model.** That is not a caution, it is a measured
result.
