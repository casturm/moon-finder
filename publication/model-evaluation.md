# Moon Journal model evaluation

## Model inventory

| Publishing task | Model assignment | Provisional rationale |
| --- | --- | --- |
| Editor decisions and research selection | GitHub Actions variable `MOON_MODEL` | A shared model keeps configuration and spending controls simple while the workflow is being measured. |
| Article drafting and revision | Same `MOON_MODEL` | Use the shared model until blind comparisons show whether another model materially improves the copy. |
| Independent factual review and evidence repair | Same `MOON_MODEL`, separate calls and prompts | A second pass checks the writer against evidence. Shared model errors may still carry over. |

The exact model IDs eligible under the checked-in pricing configuration are `gpt-6-luna` and `gpt-6.1-sol`. The latest settled calls in ledger commit `8b06bbb` requested `gpt-6-luna` on December 8, 2026 (Pacific time). That records actual usage at the time of the run. The workflow reads its current selection from a repository variable whose value is outside the checkout. Inspect `MOON_MODEL` under GitHub Actions variables or the requested `model` in a recent run artifact to identify the active model. The roles share the OpenAI Responses API with JSON mode.

The shared wrapper records requested and provider-reported model IDs, task, latency in milliseconds, outcome, and usage where returned in the existing `run.json` calls array. Latency covers the provider request and response read. Estimated USD uses the configured token rates, when rates and valid usage are present. A completed call means the response was decoded; editorial validation still runs separately. Ledger reservations and settlement remain the spending record.

## Run one frozen case manually

From the repository root, run the free offline plan:

```sh
python3 -m publication.model_eval
```

The case uses the committed October 25 eclipse article as frozen editorial evidence. The output records its SHA-256. This measures writing against the archived reference, with no live research or claim verification against original source pages.

For an authorized comparison, set `OPENAI_API_KEY` privately and review the rates in `publication/spending.json` before running:

```sh
python3 -m publication.model_eval \
  --candidates gpt-6-luna gpt-6.1-sol --judge gpt-6-luna \
  --seed 0 --spend-usd 0.10 --out /tmp/moon-eval-01
```

The paid invocation writes to a new local directory and uses a separate ledger. Each call reserves its conservative cost using the input bound, output limit and configured rates before sending. The run stops at the specified USD cap (maximum $0.10) or three API attempts, including failures. There are two writer calls and one judge call. Run caps apply per invocation, and actual billing depends on current provider rates. No workflow invokes this command.

## Calibrate before using the scores

1. Give reviewers only `blind-review.json`. The seed controls the assignment of A and B. Ask reviewers to score independently and fill in the human fields before opening the judge result or model key.
2. Compare the human scores and preference against `judge-score.json`, then unblind with `model-key.json`. Check grounding discrepancies and cases where good style masked weak support.
3. Treat one case as a smoke test. On a separately authorized run, swap position with a different seed and use a judge outside the candidate pair when a priced model is available. Agreement across diverse cases and independent human reviewers is needed before using the judge to guide model assignments.

Run the offline suite with `python3 -m unittest discover -s tests/publication -v`. It exercises the paid path with stubbed provider responses.
