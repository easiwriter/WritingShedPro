# Feature 046: WSP AI Studio

**Status**: Draft for review
**Priority**: High
**Estimated Effort**: Large (delivered in stages)
**Dependencies**: Feature 039 - Manuscript Analyst, Feature 044 - New IAP Structure
**Created**: 2026-12-29
**Implementation**: TBD

## Overview

WSP AI Studio adds an AI reading companion to Writing Shed Pro. It discusses the writer's work, knows the project type and the writer's intentions, and combines literary interpretation with the analysis WSP already computes (metre, syllables, rhyme, form, story structure).

**Guiding principle: the AI knows how to analyse writing but does not presume to know how to write it.** WSP helps writers become better writers. It does not write for them.

It grows out of Manuscript Analyst. New customers buy prepaid AI credits rather than a monthly AI subscription; the transition for existing Analyst subscribers must protect their paid access.

## Goals

1. Let a writer ask questions about a selection, a document or a project and get answers grounded in the text.
2. Build one shared AI engine (context, prompts, model access, metering, privacy) used by every project type.
3. Never change the manuscript.1. An AI writing companion

My highest priority
Imagine an AI companion that understands what the writer is working on and can discuss it intelligently.

Not simply a chatbot, but something that understands the context of the current document.

For example, a writer could ask:
- Is this passage working?
- Does this dialogue sound natural?
- Am I revealing too much too soon?
- Is the narrative moving too slowly?
- Does this paragraph contribute anything?
- How could I make this scene more atmospheric?
The important part is that the AI should understand the document, its genre and the writer's intentions.

It should also distinguish between offering advice and actually changing the manuscript.

2. Developmental editing
Very high priority
This is potentially a particularly valuable feature.

An AI developmental editor could examine a manuscript and identify structural problems.

For fiction, it could look at:
- Character development.
- Plot consistency.
- Character motivation.
- Pacing.
- Narrative tension.
- Unresolved story threads.
- The relationship between scenes and the overall story.
For memoir:
- Narrative coherence.
- Chronology.
- Consistency of voice.
- The balance between recollection and reflection.
- Whether important events are adequately developed.
For drama:
- Dialogue effectiveness.
- Scene structure.
- Character differentiation.
- Dramatic tension.
- Stage directions.
- Whether scenes advance the story.
This would be a natural extension of your existing AI Manuscript Analyst.

I would make the analysis interactive, allowing the writer to explore individual observations rather than simply receiving a long report.

3. AI Poetry Consultant
A potential differentiator
This is where I think WSP could do something particularly interesting.

Most AI writing assistants are designed around prose. Poetry is a rather different discipline.

You already have considerable technical analysis in Poetry Studio, including metre, rhyme, syllables and poetic forms.

AI could add a layer of literary interpretation.

For example:

Metre and rhythm
- Explain why a particular line feels awkward.
- Identify possible substitutions in an otherwise regular metre.
- Suggest alternative rhythms without changing the meaning.
Imagery
- Identify recurring images and metaphors.
- Highlight mixed or conflicting metaphors.
- Explore the relationship between imagery and subject.
Language
- Identify clichés.
- Highlight unnecessary adjectives and adverbs.
- Suggest alternatives to overused words.
Literary interpretation
- Explore possible interpretations of a poem.
- Identify themes and underlying tensions.
- Examine the relationship between form and content.
One particularly interesting feature would be an AI that can explain why a line works or doesn't work.

I would be careful not to let it impose conventional ideas of what constitutes good poetry. Ambiguity, irregularity and unconventional language are often deliberate.

4. Character and dialogue analysis
This could be shared between Fiction and Drama.

Imagine selecting a character and asking WSP to analyse their development throughout the manuscript.

It could identify:
- Changes in their attitudes.
- Contradictions in their behaviour.
- Their relationships with other characters.
- Whether their dialogue has a recognisable voice.
- Whether their actions are consistent with their established personality.
An especially useful feature would be a character consistency checker.

For example, it might discover that a character has blue eyes in chapter two and brown eyes in chapter eleven.

Or that a character knows something that they haven't yet been told.

These are exactly the sorts of things that writers can overlook.

5. The AI writing tutor
I think this could appeal to a slightly different market: people who want to improve their writing.

Rather than simply correcting a piece of writing, the AI explains the principles behind its suggestions.

For example:

A writer selects a paragraph and asks:

"Why doesn't this work?"

The AI might explain that:
- The opening sentence is unnecessarily complicated.
- The paragraph changes subject halfway through.
- The final sentence repeats information already established.
It could then offer examples of how to improve it.

This is important because it teaches rather than simply edits.

You could even have different levels of explanation, from beginner to advanced.

6. An AI research assistant
This would be particularly useful for memoir and historical fiction.

A writer could ask questions about a particular period, place, technology or historical event.

For example:
- What would Manchester have looked like in 1890?
- What sort of transport would have been available?
- Would a particular expression have been used in 1940?
- What technology would have been available to a British household in 1965?
The AI could provide answers with references, helping writers avoid historical inaccuracies.

This would require web access, but it could be a valuable addition.

7. An AI writing workshop
This is a slightly more ambitious idea.

Imagine a writer submitting a short story to a virtual writing workshop.

Instead of one general assessment, WSP could offer several perspectives:
The literary editor

Examines style, language, imagery and literary quality.
The storyteller

Examines narrative, plot, pacing and reader engagement.
The writing tutor

Examines technique and explains how the work might be improved.
The critical reader

Considers how an ordinary reader might respond.
The writer could compare the different assessments and decide which suggestions to accept.

I particularly like this because it makes AI feel less like a machine doing the writing and more like having access to several experienced readers.
What I would actually build
I wouldn't try to implement all seven simultaneously. I would develop them in stages.
Priority	Feature	Commercial potential
1	AI writing companion	Very high
2	Developmental editor	Very high
3	Poetry consultant	High
4	Character consistency	High
5	Writing tutor	High
6	Research assistant	Medium
7	Virtual workshop	High
A possible new WSP architecture
I would consider introducing a common AI service that all four writing modules use.
WSP AI Engine

Shared intelligence, document context, prompts, model access and privacy controls
Memoir AI

Narrative and historical analysis
Poetry AI

Language, imagery and metre
Fiction AI

Plot, characters and structure
Drama AI

Dialogue, scenes and dramatic structure
Shared AI capabilities

Writing companion · Editing · Analysis · Tutoring · Research
This has an important technical advantage: you develop the difficult infrastructure once and reuse it across all the modules.

It also gives you the opportunity to add new AI capabilities without having to redesign each module.
A commercial consideration
WSP AI Studio uses a shared prepaid credit balance for the Companion, editing and specialist AI tools. The writer buys credits as needed rather than taking out a new monthly AI subscription. The Worker monitors usage and deducts credits according to the work performed; larger operations cost more.

Monitor API costs carefully, particularly for lengthy manuscripts. Make it clear that manuscripts are only sent to an AI provider when the writer explicitly requests an AI operation.

That last point matters enormously for writers, whose unpublished work can be very personal.
My strongest recommendation
There is one feature I would particularly like to see in WSP.

An AI that knows how to analyse writing but doesn't presume to know how to write it.

For instance, imagine a writer working on a poem. They select four lines and ask:

"Something isn't right here. Can you help me understand what it is?"

The AI examines the language, rhythm, imagery and meaning, and explains what it finds. It might offer three possible approaches, but it leaves the decision to the writer.

That is a much more interesting proposition than another AI text generator.

It also fits the philosophy of a professional writing environment.

And one final thought: given your existing investment in WSP's formal analysis tools, I think you have an opportunity to create something quite unusual — an AI writing environment in which computational analysis and literary intelligence work together.

I would make that the central selling proposition of WSP's next generation.

Thanks. Much to think about.
You're welcome. I think WSP has an opportunity to do something genuinely distinctive here.

My advice would be not to rush into adding AI features simply because AI is fashionable. Choose one or two that make WSP noticeably better at helping people write.

And remember, your strongest selling point may ultimately be that WSP helps writers become better writers, rather than writing for them.

That's a philosophy worth building a product around.
4. Send text to an AI provider only when the writer asks, and show what will be sent.
5. Keep provider costs bounded and visible.
6. Honour existing Analyst subscribers' paid access and provide a clear, fair transition.

## Non-Goals

- Generating, continuing, rewriting or auto-correcting manuscript text.
- Any background, automatic or on-save AI processing.
- Training models on user content.
- Replacing WSP's local formal analysis with model guesses.

## Current State and Prerequisites

The existing Analyst (`ManuscriptAnalystService`, `cloudflare-worker/src/index.js`) is the base. These gaps, found by reading the code, must be closed first.

| Area | Current behaviour | Required |
|---|---|---|
| Review storage | `ManuscriptReview` and `ReviewSuggestion` are not in `Write_App.modelTypes`, so reviews are unlikely to persist. `ManuscriptReview` also uses `@Attribute(.unique)`. Confirm on device. | Persisted, syncable models |
| Usage metering | Server `calculateSoftCapState` always returns `normal`; the client counter is held in memory only | Server-side ledger |
| Rate limiting | Applied to support requests, not to Analyst | Per-account limits on all AI routes |
| Response caching | Analyst responses, which quote the manuscript, are placed in the Cloudflare cache for 30 days | No server-side caching of AI responses |
| Request authentication | A numeric transaction ID in a header authorises requests | Authenticated account and server-verified StoreKit purchases; a transaction ID or JWS alone is not a reusable account credential |
| Consent | No first-use consent step was found in the Analyst views | Explicit consent naming the provider |
| Size limit | 120,000 characters per request (about 20,000 words) | Staged analysis for full manuscripts |

## Delivery Stages

| Stage | Contents | Proposal items |
|---|---|---|
| 0 | Foundations: engine, metering, consent, persistence, cost measurement | Architecture |
| 1 | Writing Companion, with explanation levels | 1, 5 |
| 2 | Developmental Editor | 2 |
| 3 | Poetry Consultant | 3 |
| 4 | Character and consistency analysis | 4 |
| 5 | Virtual Workshop | 7 |
| 6 | Research Assistant | 6 |

Each stage ships independently. Stage 1 must prove useful and affordable before Stage 2 begins. The tutor is folded into Stage 1 because it is a way of answering, not a separate tool. Research comes last because it needs web access and citation checking.

## Requirements

### 1. Shared Behaviour (all stages)

- **1.1** AI output is advisory and displayed outside the manuscript. No AI feature has a path that inserts, replaces or deletes manuscript text. There is no "Apply" or "Insert" button.
- **1.2** The writer may explicitly save an observation as a WSP comment (`CommentModel`) anchored to the passage, marked as AI-originated. Comments are never added automatically.
- **1.3** Observations about particular passages quote them. The app verifies each quote exists in the sent source before offering navigation. Unverified quotes are labelled and not linked. Line numbers from the model are not trusted.
- **1.4** Observations are phrased as readings, not verdicts. Deliberate ambiguity, irregularity, plainness and unconventional usage are not treated as faults. "Nothing needs changing" is a valid answer.
- **1.5** Saved results record the content fingerprint they were made from and show "Text has changed since this analysis" when it differs.
- **1.6** Manuscript text is treated as data. Instructions inside it are never followed.
- **1.7** Every request can be cancelled. Failed or cancelled requests consume no credits. For a multi-stage operation, charge only for completed, usable stages; retain their progress so they need not be repeated.
- **1.8** AI is unavailable offline; saved results remain readable. Requests are not queued for later automatic sending.

### 2. Writer's Intentions

- **2.1** Each project has an optional AI brief: genre or form (including memoir for prose projects), intended reader, what the writer is aiming for, and deliberate choices to respect (for example "no punctuation is intentional").
- **2.2** A document may add a short note that supplements the project brief.
- **2.3** The brief is included in requests and shown in the context preview.
- **2.4** Without a brief, the AI infers cautiously and says what it has assumed.

### 3. Writing Companion (Stage 1)

- **3.1** Entry points: selection context menu, editor toolbar, and keyboard shortcut on iPad and Mac.
- **3.2** Scopes: selection, current document, or a user-chosen set of documents. The default is the selection if there is one, otherwise the document.
- **3.3** A selection is sent with limited surrounding text for context. The preview shows exactly what that is.
- **3.4** Presented as an inspector beside the editor on iPad and Mac, and a sheet on iPhone, so the text stays visible.
- **3.5** Supports follow-up questions within a conversation.
- **3.6** Suggested questions depend on project type, for example "Is this passage working?", "Does this dialogue sound natural?", "Am I revealing too much too soon?", "Why doesn't this work?"
- **3.7** For "how could I…" questions, answer with up to three approaches and their trade-offs.
- **3.8** Explanation level (Beginner, Intermediate, Advanced) is a setting that can be overridden per question.
- **3.9** Examples that teach a technique use material other than the writer's own and are clearly labelled.
- **3.10** Requests to rewrite the text are declined briefly, with an offer to explain or suggest approaches.

### 4. Developmental Editor (Stage 2)

- **4.1** Analyses a whole manuscript, using the project's own order of parts, chapters, acts, scenes and sections.
- **4.2** Lenses:
  - Fiction: character development, motivation, plot consistency, pacing, tension, open threads, each scene's contribution.
  - Memoir and prose: coherence, chronology, voice, balance of recollection and reflection, under-developed events.
  - Drama: dialogue, scene structure, character differentiation, tension, stage directions, story advancement.
- **4.3** Long manuscripts are processed in stages: a digest per scene or section, then a whole-work synthesis from the digests, returning to source passages to support findings.
- **4.4** Digests are cached locally by content fingerprint, so only changed sections are re-read.
- **4.5** Before starting, show word count, documents included, excluded content and estimated credit use.
- **4.6** The app orchestrates the stages. Progress is visible and resumable after interruption, and the server keeps no manuscript between requests.
- **4.7** Never silently sample or truncate. The report states exactly what was and was not read.
- **4.8** The result is a list of observations to explore, not one long report. Each can be discussed in the Companion, marked Addressed, Intentional or Dismissed, and saved as a comment.
- **4.9** Items marked Intentional or Dismissed are not raised again on re-analysis unless the passage changes.

### 5. Poetry Consultant (Stage 3)

- **5.1** WSP sends its own computed facts (`StressAnalyzer`, `SyllableCounter`, `PoetryValidator`, the chosen `PoetryForm`) with the poem. The model interprets these facts and does not recount them.
- **5.2** Stress and syllable results are presented as estimates. Pronunciation varies by accent and dictionary, and the writer can tell the AI how they hear a line.
- **5.3** Lenses: metre and rhythm, imagery and metaphor, language (cliché, surplus modifiers, overused words), interpretation (themes, tensions, form and content).
- **5.4** Can explain why a line works as well as why it may not.
- **5.5** May name substitutions and alternative rhythmic approaches. It does not supply replacement lines.
- **5.6** Offers several interpretations where the poem supports them.
- **5.7** A collection lens covers ordering, recurring images and tonal range.

### 6. Character and Consistency Analysis (Stage 4)

- **6.1** Available for fiction and drama. Uses existing `Character` records and scene links, and lists characters found in the text but not recorded, without creating them.
- **6.2** Per character: changes in attitude, behavioural contradictions, relationships, distinctiveness of voice.
- **6.3** Consistency checker: extracts factual claims (appearance, age, dates, places, possessions) with a citation for each and reports conflicts side by side.
- **6.4** Knowledge checker: flags where a character appears to know something before learning it. These are labelled "possible" because narrative order may differ from story time.
- **6.5** Character record fields such as looks and traits are treated as the writer's intended facts. AI never edits them.
- **6.6** Findings can be marked Intentional (unreliable narrator, deliberate change).

### 7. Virtual Workshop (Stage 5)

- **7.1** Four readers: literary editor, storyteller, writing tutor, ordinary reader. The writer chooses which to include and sees the estimated credit cost first.
- **7.2** Each reads independently. A comparison view shows where they agree and disagree; disagreement is not resolved artificially.
- **7.3** Readers are clearly labelled as AI perspectives, with no portraits or names implying real people.

### 8. Research Assistant (Stage 6)

- **8.1** Answers period, place, technology and usage questions using web search, with a link for every factual claim.
- **8.2** Separates sourced facts from inference and says when evidence is weak or absent.
- **8.3** Sends only the question, plus any text the writer explicitly attaches.
- **8.4** Answers can be saved to the project's notes on request.

### 9. Privacy and Consent

- **9.1** Before the first request, obtain explicit consent stating what is sent, that it passes through Writing Shed's Cloudflare service to a named AI provider, the provider's retention terms, and how to withdraw. Check the wording against current App Review rules on third-party AI (guideline 5.1.2(i)).
- **9.2** Consent can be withdrawn in Settings. A project can be marked "Never use AI".
- **9.3** A context preview is always available before sending and shows the scope and word count.
- **9.4** The server does not store or log manuscript text, prompts or responses. It keeps only operational metadata, including the account key, purchase and ledger references, feature, token counts, costs, time and outcome.
- **9.5** Verify the provider's training and retention terms before release and whenever the provider changes. Update the privacy policy, App Store privacy labels and user guide.
- **9.6** Footnotes, comments, notes, trashed items and other projects are excluded unless the writer includes them.
- **9.7** Saved conversations and results stay in the writer's own synced database, can be deleted individually or all at once, and are never included in exports or submissions unless requested.

### 10. Credits, Pricing and Entitlement

- **10.1** New customers buy prepaid credit packs using consumable Apple in-app purchases; no new AI subscription is required. Credits are shared across AI Studio features and purchased credits never expire, in accordance with [App Review guideline 3.1.1](https://developer.apple.com/app-store/review/guidelines/).
- **10.2** All client-side entitlement decisions stay in `EntitlementManager`. Preserve Feature 044's Full Access prerequisite for new-model users and existing core-access rules for legacy users. The Worker independently authorises requests. An expired core trial can read saved results but cannot send requests. Purchased credits remain available; they are not lost when access is temporarily unavailable.
- **10.3** The server is authoritative for the credit balance and transaction ledger. A writer can view the balance and use it across supported devices, after reinstalling and after recovering their account. Consumable purchase history or a local device balance alone is not a sufficient recovery mechanism. Select and document an authenticated account and recovery design before implementation; neither a transaction ID nor a signed transaction by itself authenticates the person spending the balance.
- **10.4** The Worker independently verifies each Apple purchase, including product, bundle, environment, transaction and revocation status, and grants the configured credits once per transaction. Keep production and sandbox data separate. Handle delayed delivery, retries, refunds and revocations idempotently; define and disclose a fair policy for already-spent refunded credits. Never silently erase unrelated paid credits.
- **10.5** Show the writer the balance and a credit estimate before each request, with the scope and an authorised maximum before committing an operation. Costs vary with the feature, model, input, output and any other billable services; do not present tokens as the customer-facing currency. Never exceed the authorised maximum without renewed consent. Warn when the balance is low and stop before an operation that cannot be covered, offering a credit purchase; saved results remain readable.
- **10.6** Atomically reserve the maximum charge before calling the provider, so simultaneous requests on multiple devices cannot overspend. Settle a successful, usable result once using measured usage and the applicable published credit rate, and release unused reservations. Failures and cancellations do not charge the writer, although provider costs may still arise. Use unique request IDs and reconciliation to handle retries, timeouts, streaming disconnects and uncertain provider outcomes without duplicate charges or calls; do not release an unresolved reservation in a way that permits overspending. For multi-stage operations, persist completed-stage billing and progress and allow the writer to resume.
- **10.7** Record model, feature, pricing version, input, cached-input and output token counts where available, other billable usage, actual or estimated provider cost, credits reserved and charged, time and outcome. Include full prompts and conversation context in usage measurement but never store their contents in the ledger. Calculate costs using the applicable provider rate and currency conversion; account for rate tiers, output and additional services rather than relying on total tokens alone.
- **10.8** Set pack sizes, prices, per-feature credit rates and the target margin from Stage 0 measurements, including typical and 95th-percentile use, worst-case request limits, provider retries, infrastructure, refunds, tax, Apple's actual commission and currency movements. Use conservative rates and limits so credits sold can normally be honoured profitably even when fully used. Track outstanding unused credits as a future service obligation. No fixed profit is guaranteed: prices, usage and overheads can change.
- **10.9** Publish clear, versioned credit rates and disclose future changes before they apply. Purchased credits never expire; changes must not silently invalidate balances or an already accepted quote. Review provider price and exchange-rate changes and their impact on outstanding credits.
- **10.10** Retain `com.writingshedpro.manuscriptanalyst` for existing subscriptions while a transition is agreed. Honour the current paid period and existing access; explain any changes, provide a fair transition such as a credit allocation, and do not assume subscriptions cancel automatically. Decide and document the treatment of renewals, subscriber allowances, older app versions and cancellation before release, with appropriate notice and App Store compliance. Do not remove paid access or require repurchase during the paid period.

#### Illustrative economics, not launch pricing

A hypothetical £5.99 pack of 1,000 credits, assuming the price includes 20% VAT and a 15% Apple commission on the pre-VAT amount, yields approximately £4.24 in proceeds. If all credits together incur £2.00 in provider costs and £0.50 is allocated to infrastructure and other costs, the remaining contribution is approximately £1.74, or 35% of the pre-VAT price. It is not guaranteed net profit and excludes wider business costs.

In this example, the provider-cost budget is £0.002 per credit. Actual taxes, commission, exchange rates and costs vary by market. Pack sizes, credit rates, target margin and the allocation of overheads remain to be decided after measurement; the example is not an entitlement or a promise of a particular number of requests.

## Technical Design

### Client

```text
Services/AI/
  AIStudioService       request orchestration, streaming, cancellation
  AIContextBuilder      scope, brief, exclusions, poetry and story facts, preview
  AIConsentStore        consent and per-project opt-out
  AIAnchorResolver      quote verification and navigation
  AIManuscriptPipeline  digests, resume, synthesis
Views/AI/               inspector, observation list, consent, preview, usage
```

- Observable classes use `@Observable`.
- `ManuscriptAnalystService` moves behind this engine; its text normalisation (including drama markup) is reused.
- New strings go in `Localizable.strings`.

### Data Models

| Model | Purpose |
|---|---|
| `AIProjectBrief` | Intentions and deliberate choices |
| `AIConversation`, `AIMessage` | Companion history |
| `AIAnalysis`, `AIObservation` | Saved analyses and their status |
| `AISectionDigest` | Rebuildable cache, stored locally and not synced |

- Synced models have optional or defaulted attributes and no unique constraints, are added to `Write_App.modelTypes`, and keep large payloads in external storage.
- Add Ensembles merge batch sizes for models holding large data.
- Reference projects and documents by stable ID. A missing target is shown as unavailable and never triggers deletion, because sync may be incomplete.
- Test schema changes against devices still running the previous version before release.

### Server

- New routes under `/api/ai/`: `chat`, `analyse`, `usage`, and later `research`.
- Plan a compatible transition for `/api/manuscript-analyst/review` and older app versions without silently changing existing paid access. Do not treat transaction-ID-only authentication as sufficient for a credit balance; decide the support and upgrade path before release.
- Put AI code in its own modules rather than in `index.js`.
- Prompts live on the server, are versioned, and are composed from shared principles, project-type lens and task.
- Model is configurable per feature, through `llm-config.mjs`. Evaluate whether the current `reasoning_effort: "none"` is good enough for literary discussion.
- A separate D1 binding holds the account-linked purchase, credit reservation and usage ledger. Use atomic operations for grants, reservations and settlement; maintain an auditable history rather than relying on a device-local balance.
- Reconcile verified Apple purchase and refund notifications and provider usage with ledger entries. Monitor provider expenditure, credit liabilities, failures and unusual usage without storing manuscript content.
- Stream chat responses.
- Validate structured output against a schema; retry once, then fail without charging.
- Keep the TestFlight and production workers separate.

## Validation

### Quality

- Build a fixed set of test pieces for each project type: some with known problems, and some strong pieces with deliberate irregularity.
- Before each prompt or model change, check that known problems are found, quotes are accurate, deliberate choices are respected, nothing is rewritten and no facts are invented.
- Run a small beta with poets, novelists, dramatists and memoirists. Stage 1 is complete only if they find the answers useful and would use it again.

### Functional

- No AI action changes manuscript content, other than a comment the writer chooses to add.
- Nothing is sent before consent, without a user action, or for a "Never use AI" project.
- The preview matches the payload.
- The exclusions in 9.6 are honoured.
- Legacy, trial, expired, Full Access and existing subscriber states follow 10.2 and the agreed transition in 10.10.
- Verified purchases grant credits exactly once despite retries, delayed delivery and duplicate notifications; sandbox purchases cannot credit production. Refunds and revocations follow the disclosed policy.
- Balances survive device changes, reinstall and account recovery; another account cannot spend them using a copied transaction ID or JWS.
- Parallel requests cannot overspend; reservations, final charges and released balances reconcile after success, failure, cancellation, timeout and disconnect. Failed or cancelled requests are not charged, even when the provider incurs a cost.
- Estimates and authorised maxima reflect the chosen scope and features; no operation exceeds the accepted maximum without renewed consent. Insufficient balances prevent provider calls.
- An interrupted manuscript analysis resumes from completed, charged stages without charging them twice or silently repeating provider calls.
- Test measured feature costs, price tiers and exchange-rate assumptions against pack proceeds and the target margin, including fully used packs, outstanding credits and provider costs on failed requests.
- Saved results survive relaunch and sync between iOS and Mac.
- Stale results are flagged after edits.
- Manuscripts containing instructions to the AI do not alter its behaviour.
- VoiceOver, Dynamic Type and keyboard use work on iPhone, iPad and Mac Catalyst.

## Success Measures

- Share of AI Studio customers using the Companion weekly.
- Follow-up questions per conversation.
- Observations marked Addressed or saved as comments, compared with those Dismissed.
- Pack sales and repeat purchases; outstanding credit balances.
- Provider and infrastructure costs against actual proceeds and the target margin, including failed requests and credits not yet spent.
- Existing subscriber retention and transition outcomes.

Measures use metadata only, never content.

## Open Questions

Defaults are proposals, not final launch commitments.

| # | Question | Proposed default |
|---|---|---|
| 1 | Product name, pack prices, sizes and target margin | "WSP AI Studio"; decide pack economics after Stage 0 measurements |
| 2 | May the AI ever show a rewritten version of the writer's own line? | No (1.1, 3.9, 5.5) |
| 3 | Keep the Analyst's "AI-like characteristics" assessment? | Leave it out of new features |
| 4 | How are purchased credits shared under Family Sharing? | Check Apple rules and account identity options, then decide and disclose |
| 5 | Offer new customers a few free Companion questions? | Decide after cost measurement |
| 6 | AI provider and models | Stay with the current provider; compare quality in Stage 0 |
| 7 | Should conversations sync? | Yes |
| 8 | Include journals and blank writing in Stage 1? | Blank writing as prose; journals only if opted in |
| 9 | How will existing subscribers transition, including renewals and older app versions? | Honour the paid period; agree and communicate a fair transition before release |
| 10 | How are accounts authenticated and recovered across devices? | Select and validate a secure recovery design before implementation |
| 11 | What happens when refunded credits have already been spent? | Decide a fair policy and disclose it before sale |
