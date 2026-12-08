# System 2 — `v10` on Haiku 5.5

Identical `agent.py` to System 1. The only difference is the model:
`claude-haiku-5-5`.

## Why a separate system and not a configuration note

Because it is the largest single effect we measured anywhere, and because it
changes **which failure modes exist**, not just how many.

We catalogued five failure modes on Haiku 4.5. Re-deriving the same taxonomy
over 374 weak-model runs and 160 strong-model runs on the same scenarios:

| mode | Haiku 4.5 | Haiku 5.5 / Inkling |
|---|---|---|
| answers a third, unrelated place | **25%** | **3%** |
| asserts a decision on a case that has none | **0.25** | **0.02** |
| unparseable answer | 14 runs | 2 |
| false alarm on a clean world | 8 | 1 |
| right place, wrong keep/revert | 10% | 7% |
| right relation, wrong side | 11% | 12% |

**Four of the five modes are dissolved by the model, not by the pipeline.** Any
claim that our architecture fixed them would have been wrong, and we only know
that because this system was measured separately.

It is also cheaper: input tokens fall 48% and wall clock halves, because the
weaker model's failures were long ones.

## Measured, 40-scenario development set

| | `v10` + Haiku 4.5 | `v10` + Haiku 5.5 |
|---|---|---|
| points | 120 / 184 | **141 / 184** |
| `place_ok` | 27 / 39 | **33 / 39** |
| fully right | 25 / 40 | **29 / 40** |
| seconds / scenario | 111 | **54** |

Wrong place on `data_store` faults falls from 0.47 to 0.07. `W-007`, which the
weaker model answered correctly 1 time in 18 across three versions, goes to
5 of 6.

## Known limits

Not significant against the best Haiku 4.5 sibling (p = 0.18 on 40 scenarios).
The claim this system supports is about the failure *distribution*, which is
measured on 534 runs, not about the 40-scenario total.
