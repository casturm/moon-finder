# Bounded Moon Journal editor

The editor receives a goal: prepare one worthwhile, original, well-supported evergreen Moon article for human review. After every result it chooses the next action. The application executes that action and returns feedback; it does not prescribe an obligatory sequence.

| Action | What happens | Code-enforced condition |
| --- | --- | --- |
| choose_topic | Editor selects an angle, or replaces a weak topic | At most two choices; citations must already be retrieved |
| research | Retrieve more evidence | Unvisited URLs only, drawn from the approved NASA catalog; bounded by the existing research limit |
| inspect | Show a complete saved source snapshot to the editor | Previously retrieved URL only; counts toward the decision/call limits, not the fetch limit |
| draft | Ask a writer to produce an article | A topic is required; all article/citation/duplicate checks apply |
| revise | Ask the writer to address explicit feedback | At most two revisions; prior check is invalidated |
| check | Make a fresh independent review call | Exact evidence quotes and every-paragraph coverage still required |
| submit | Prepare article.json for the existing human PR gate | Successful review of the exact current draft and evidence required |
| escalate | Ask a specific question requiring human input | Creates escalation.json; never produces article.json |

Editor decisions, writing and review are metered model calls. A normal first pass uses approximately six calls; a revise/recheck pass can use approximately ten. Not every action adds a model call beyond the editor decision: research retrieves a page and inspect reads saved evidence without a second model call. Twelve editor decisions, 20 model calls/day and run, two topic choices/revisions, three extra research fetches, 400,000 daily tokens and $0.20/day/run prevent open-ended loops. The total experiment limit remains $5. Existing calls in the UTC day still count. All limits are checked in code before paid requests; the model can see remaining calls and dollars but cannot change them.

Budget exhaustion or the decision ceiling triggers a deterministic escalation even if the model fails to ask. API errors with unresolved reservations and storage failures still stop the job, preserving accounting. There are no automatic retries of uncertain requests. An incomplete but accounted response can become feedback for a later editor decision, within the same limits.

A successful result creates the usual draft article PR. An escalation creates a draft PR containing publication/escalations/YYYY-MM-DD.json with the question, feedback and brief action history. The PR describes which kind of result it contains. No article is published from an escalation. Open article PRs and escalation PRs with safety stops or unrecognized records pause future daily generation. Ordinary editorial escalations do not block future proposals; the workflow reports their PR numbers. For an escalation, inspect the artifact and resolve the question by updating reviewed sources/configuration or deciding what should change, then close the escalation PR when resolved. PR comments are not automatically ingested; resuming the same run from a human reply is not yet implemented.

Artifacts include the latest draft/review, draft versions, evidence, each decision's arguments, concise reasons/results, spending ledger and run outcome. These are action summaries, not private chain-of-thought. Every draft or evidence change invalidates its previous passing check. There is no path for the editor to waive fact checking or human approval. Rejection and quote mismatch remain feedback to fix, not permission to lower the gate.

This is a small application-owned agent loop using JSON action decisions and deterministic tool dispatch, without an agent framework. Research is bounded retrieval from a curated NASA catalog, not unrestricted web search or live news discovery. The independent checker is still a model and can miss errors; the human PR review remains essential.

Validation: 63 offline tests cover successful and revised submissions, stale-check rejection, unapproved research, malformed decisions, topic/research limits, budget stops and API-error behavior. Both new catalog pages were fetched through the real retrieval code. No paid editor run has been executed. Review and merge this change before authorizing a live test.

## Style feedback and exhausted revisions

The reviewer reports blocking concerns in `issues` and advisory repetition, organization,
tone and wording feedback in `style_suggestions`. `passed` refers to blocking concerns.
Exact evidence quotes, paragraph coverage, citation validation and archive deduplication
remain mandatory. Missing style suggestions are accepted for older review fixtures;
malformed suggestions are rejected.

Every revision must follow a review, and invalidates that review. After the final allowed
revision, a fresh passing factual review submits the article directly for human PR review,
with remaining suggestions in `editorial_notes`. A current passing draft is also preserved
as an article proposal at the decision/call ceiling or if the editor tries to escalate.
An unchecked draft or unresolved blocking concern still escalates. Dollar, token, call
and revision limits are unchanged. No automatic merge or publication is added.

## Reading saved drafts

Download and unzip the proposal run artifact, then open `draft.html` in a browser.
It contains the latest writer output, readable paragraphs and clickable retrieved-source
links. `draft-NN.html` preserves individual versions alongside the JSON versions. Each
HTML file is self-contained and labeled **Unapproved draft**: creation does not mean
validation or fact checking passed. Consult review.json and escalation.json for outcomes.
The preview is saved immediately with draft.json, before validation, so later review,
budget or editor stops do not hide the draft. A rerun removes the latest draft.html
before starting, just as it removes draft.json. No preview is added to the live journal
or article PR, and no additional model call is made.

## PR #24 evidence follow-up

The checker accepts a faithful paraphrase that preserves the source's material meaning.
Contradictions, misleading claims and unsupported inferences block submission; numbers,
dates, mechanisms, scope, uncertainty and negation require particular care. Style remains
advisory. Evidence transcription and paragraph-citation errors are identified separately.

When a passing review has only quote or citation diagnostics, the next check reassesses
only affected claims against their paragraphs and cited source snapshots. It must explicitly
judge support and provide an exact contiguous source quote; the ordinary deterministic review
validation still applies. Similarity never grants approval. A rejected inference blocks the
draft. At most two check calls are allowed for an unchanged draft and selected evidence;
a further check escalates. Revising the draft or changing selected evidence requires a new
full review. The editor sees source excerpts and compact decision history; the writer and
checker still receive full selected snapshots. Existing spending limits and human review
remain in force. A model's support judgment can be wrong, so human review remains essential.

## PR #29 follow-up

The curated catalog includes directly relevant NASA crater and Earth-comparison sources. The editor can already fetch after drafting; it now sees remaining research capacity and prior factual objections, and is directed to obtain missing evidence and revise paragraph citations before repeating a failed explanation. An unchanged factual rejection prevents another paid check of that draft/evidence signature. Quote-only repair still works as before. Non-material wording concerns are advisory, while causal claims and exact evidence remain strict. All spending and revision limits remain unchanged.

The review queue distinguishes an escalation-only PR with a valid ordinary editorial record (no safety stop) from article proposals and safety/unknown records. API failures stop the run; the same-day branch recovery remains intact. No automatic merge, publication, or escalation closure occurs. Multiple ordinary escalations may remain open for human review.

## PR #42 evidence discovery follow-up

The December 20 editor first abandoned libration and then escalated a crater-formation
topic after three additional fetches. The editor saw only the opening 1,000 characters
of every saved source, even though writers and reviewers received full selected snapshots.
NASA's Moon Phases page has a section specifically about libration; the precise
December 20 artifact content has not been replayed, so this is a confirmed design
limitation, not proof of the historical failure's only cause.

- Prefer substantive HTML main content before applying the existing 18,000-character
  snapshot cap (fall back to visible page text when no substantive main exists).
- Instead of a prefix-only excerpt, show up to four separated, exact 1,200-character
  passages across each long source (topic/angle relevance once chosen), and explicitly
  mark incomplete previews. Short sources are complete.
- Automatically focus one full saved snapshot when selecting a topic or retrieving
  evidence. The editor can inspect another retrieved page without a network fetch.
  Inspection neither changes selected evidence nor invalidates an otherwise current review;
  a new fetch or topic change still invalidates it.
- Expand the reviewed NASA URL catalog from 10 to 18 pages, including direct crater
  ejecta evidence, formation, composition, regolith, moonquakes, viewing tips and
  Earthshine. Keep two core references and rotate three other seed pages by UTC date
  while still retrieving exactly five initial pages; all unvisited approved URLs
  remain available within the existing three-fetch limit.
- No unrestricted browsing, source-host exception, additional spend allowance, or
  validation relaxation. Longer editor context may use more tokens within the
  existing enforced limits. Source snapshots and exact review quotations are still
  preserved for human approval.

Validation: 123 offline tests (nine added), and rebuilding the existing 13-article
journal and title index produced no changes. The eight added URLs were checked as
HTML pages with NASA content via web retrieval; the exact redirect-rejecting Python
fetcher could not be tested live in the restricted local environment. No paid model
run or deployment has been authorized.
