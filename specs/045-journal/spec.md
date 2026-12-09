# Feature 045: Journal Writing Type

**Status**: Planning
**Priority**: Medium
**Estimated Effort**: Large
**Dependencies**: Feature 036 - Project Folder Revamp, Feature 044 - New IAP Structure
**Created**: 2026-12-08

## Overview

Journal is a new top-level writing experience alongside Prose, Poetry, Fiction, Drama, and Blank. It is a year-bound, date-centric diary in the spirit of Day One: entries are identified by the date they belong to, not by a user-chosen title, and navigation uses a timeline and calendar rather than a folder hierarchy.

Structurally, a Journal is modeled on the simplicity of Blank writing but is persisted separately from `Project`, `Folder`, `TextFile`, and `Version`. This ensures versions of WSP earlier than 23.0 ignore Journal records instead of decoding them as Prose projects. A Journal directly owns a flat collection of rich-text `JournalEntry` records with no folder hierarchy. Entries reuse the standard editing experience, styles, and images, but have **no versions, no submissions, and no footnotes**.

A journal can be exported as a whole — all entries assembled chronologically into a single document — as PDF (via print) or DOCX.

Existing Day One journals can be imported from Day One's JSON export format, including entry dates, text, and embedded photos.

Journal creation and editing require an active trial, Full Access, or qualifying legacy access. After a trial expires, Journals remain readable but mutation requires an upgrade.

## Goals

1. Provide a low-friction daily writing space with a "today first" workflow: open the journal, write today's entry.
2. Keep entries date-identified: the entry date is the title; no file naming decisions.
3. Navigate by calendar: a month grid showing which days have entries, with backdating supported.
4. Make past writing easy to browse through a newest-first Timeline and Calendar.
5. Keep the feature surface deliberately small: no versions, no submissions, no footnotes, no conversion to other types.
6. Support per-journal export (PDF/print and DOCX) of all entries in chronological order.
7. Import existing Day One journals from JSON without losing entry dates, text, or available photos.
8. Follow the standard Writing entitlement model: Journal creation and mutation require active trial/paid access, while export and print remain gated by the entitlement layer.

## Non-Goals

- Entry metadata beyond date (no location, weather, tags, or favourites).
- Reminders, streaks, or writing prompts.
- Markdown/EPUB/plain-text export (PDF and DOCX only in v1).
- Converting a Journal to another writing type, or another type to Journal.
- Importing Scrivener or Writing Shed legacy projects as Journals.
- Importing Day One CSV exports (JSON is the supported Day One interchange format in v1).
- Per-entry export (existing single-file export paths may still work, but are not a goal).
- Comments on Journal entries; the existing comment model belongs to versioned project files.

## Requirements

### 1. Data Model

- Do **not** add Journal to `ProjectType`. Add separate SwiftData `@Model` entities for `Journal` and `JournalEntry` so pre-v23 clients do not query or present them as ordinary projects/files.
- `Journal` contains CloudKit-compatible attributes with defaults or optional values: `id`, `name`, `author`, `year`, `creationDate`, `modifiedDate`, `isTrashed`, `deletedDate`, and any style/page-setup references required for editing and export.
- `Journal` owns an optional `[JournalEntry]` relationship with cascade deletion. `JournalEntry` has an optional inverse `journal` relationship.
- `JournalEntry` contains `id`, `entryDate`, `createdDate`, `modifiedDate`, plain-text content, rich-text serialization fields, undo/redo data, and `importSourceIdentifier`. It must not relate to `Project`, `Folder`, `TextFile`, `Version`, `Submission`, or publication models.
- All Journal and JournalEntry attributes must be optional or have explicit defaults, and neither model may use `@Attribute(.unique)`.
- `entryDate` records the day the entry belongs to:
  - `entryDate` records the local calendar date and time the entry belongs to; calendar grouping and year restrictions compare its calendar components.
  - `createdDate`/`modifiedDate` record when the entry was actually created/edited.
- `importSourceIdentifier` is optional. Day One imports store a namespaced source UUID such as `dayone:<uuid>` so repeated imports can detect duplicates.
- Multiple entries may exist for the same `entryDate`. Within a day, entries order by `createdDate`.
- `JournalEntry` has no persisted user-editable title. Its computed display name is derived from `entryDate` (localized medium date, e.g. "8 December 2026") plus a disambiguating suffix when a day has multiple entries (e.g. "8 December 2026 (2)").
- Rich-text storage must use the same synchronization safeguards and source-text fingerprinting as `Version`, extracted into shared serialization helpers rather than duplicating divergent logic.

### 2. Journal Creation and Storage

- The main `+` button opens Add Writing directly; import actions remain in Settings.
- The Add Writing flow offers Journal alongside the existing project types in the same dialog, but creates a `Journal` rather than a `Project`.
- Selecting Journal displays a required year field defaulted to the current year and accepts years from 1 through 9999. Multiple Journals may use the same year, but their names remain distinct.
- A Journal's Timeline, Calendar, statistics, entry creation/date changes, and exports are restricted to its stored year.
- A legacy Journal with no stored year derives it from the calendar year containing the most active entries, preferring the later year when counts tie, and persists that result when opened.
- Creating a Journal inserts only the Journal record. Entries relate directly to it; no `ProjectTemplateService`, `Folder`, Manuscript, Front/Back Matter, Research, Submission, publication, or Trash-folder records are created.
- Journal deletion uses the existing top-level trash/restore UX while operating on `Journal.isTrashed` and `deletedDate`. Permanent deletion cascades to its entries.

### 3. Entry Creation and Dating

- The journal view always offers a primary "Today's Entry" action:
  - If no entry exists for today, it creates one dated today and opens it in the editor.
  - If one or more entries exist for today, it opens the most recent one; a secondary action creates an additional entry for today.
- Selecting any day in the Journal year's calendar allows creating an entry for that day.
- An existing entry's date can be changed within the Journal year; the entry moves to the new day and its name is regenerated.
- Entry creation is never blocked by file-count limits, but is still subject to Journal-specific trial-expiry mutation authorization under the new IAP model.

### 4. Views

#### 4.1 Journal Root View

- Selecting a `Journal` routes to a new `JournalView`; it does not pass through `ProjectDetailView`.
- Active Journals appear as ordinary rows in the main Writing list, with `Journal <year>` as their subtitle rather than in a separate Journal section.
- Journals and other Writing types form one combined list governed by the same name, creation-date, modified-date, and user-order sorting controls.
- Each Journal row has an ellipsis menu for Show Journal Details, Page Setup, whole-Journal Search and Replace, whole-Journal spelling, Select Stylesheet, and Export Journal. Journal Details contains Journal metadata including an editable author.
- Journals use the same list deletion choices and Deleted Writing restore/permanent-delete workflow as other Writing items.
- `JournalView` has three sections/tabs ordered **Timeline**, **Calendar** (default), and **Statistics**.
- `JournalView` does not display an edit button or ellipsis menu in any tab. New entries are created from the selected day in Calendar, while Journal-level actions remain in the Writing-list row menu.

#### 4.2 Timeline

- Timeline is a newest-first list of every active entry in the Journal year.
- Each row shows the entry date/time, a text preview, and up to three image previews, and opens the entry editor when selected. Day One imports preserve the source entry's local date and time.
- Timeline alone displays actions for whole-Journal search and replace, page preview, printing all entries in the Journal year, and editing enabled page headers and footers. Page preview uses the same year-bound content, page setup, headers, and footers as printing. Page Setup can place each entry on a new page. The header/footer picker calls the title token Writing Name while continuing to render legacy Project Name tokens. Search results retain the newest-first Timeline structure, showing each matching entry's date/time, match-centered text preview with visible highlights, and match count.

#### 4.3 Calendar Month Grid

- A month grid is the primary date navigation. Days that have at least one entry are visually marked with a filled background.
- Chevrons move between months without leaving the Journal year; the month title returns to the current month mapped into that year.
- Tapping a day shows that day's entries (count, first-line preview, creation time) and a "New Entry" action for that day.
- Tapping an entry opens `JournalEntryEditorView`, which uses the standard editor components without creating a `TextFile` or `Version`.
- The grid must use the user's current calendar and locale (first weekday, month names).

#### 4.4 Journal Statistics

- Statistics treat the content as a Journal, not as a manuscript or one generic corpus.
- Show journal-relevant measures: total entries, days with entries, current-month entries and words, current-year entries and words, and lifetime words.
- Statistics must group by `entryDate` using the user's calendar and must not invoke manuscript assembly or Manuscript Analyst.

### 5. Editor Restrictions

Journal entries use the core standard writing experience: paragraph styles, rich-text formatting, numbered and bulleted lists, selection-safe image insertion, selected-image property editing and deletion, undo/redo, zoom, and invisibles. Selecting an image and pressing Delete or Backspace removes it through the Journal undo stack. The entry menu exposes Insert Image and Check Document Spelling rather than separate Photos and Files commands. Each entry editor has a magnifier for search and replace within that entry. Whole-Journal search/replace remains available from Timeline and the Writing-list menu, while whole-Journal spelling remains available from the Writing-list menu. Journal entries do not expose line numbers. The editor binds directly to `JournalEntry` content and reuses the standard editor components without creating project entities:

- **No versions**: `JournalEntry` stores its content directly and never creates a `Version`; the editor and context menus do not expose version creation, browsing, or comparison.
- **No footnotes**: footnote insertion UI is hidden/disabled; no `FootnoteAttachment` can be added to a journal entry.
- **No submissions/collections**: journal entries must not appear in submission or collection file pickers, and no submission-related actions appear on journal entries.
- **No workflow status**: Draft/Ready/Submitted/etc. status UI is hidden for journal entries.
- **Recoverable deletion**: deleting an entry marks it as trashed and returns to the Journal; deleted entries remain available from the Journal menu for restoration.

### 6. Per-Journal Export

- The Journal's Writing-list row menu offers **Export Journal…** with two formats: **PDF (Print)** and **DOCX**.
- Timeline's print action sends every active entry in the Journal year to the system print dialog and applies the Journal's page setup, headers, footers, title, and author.
- Export assembles all entries in ascending chronological order (`entryDate`, then `createdDate` within a day) into one document:
  - Each entry is preceded by a date heading (localized long date). When a day has multiple entries, the heading appears once per day and subsequent entries that day are separated by a divider.
  - Entry content is exported with full rich text and images, using the project `StyleSheet`.
  - Page break between months for PDF; a heading per month is acceptable instead if simpler.
- An optional date-range filter (from/to) narrows which entries are included; the default is the whole journal.
- PDF goes through `PrintService` (standard print/preview flow); DOCX through `DOCXExportService`.
- Add centralized `canExportJournal()` and `canPrintJournal()` checks to `EntitlementManager`; individual views must not implement their own gating logic.

### 7. Day One JSON Import

#### 7.1 Entry Point and Source Format

- The single **Import Writing…** action recognizes ordinary Writing imports, Journal backups, and Day One sources without separate Journal-specific commands.
- Accept either:
  - a Day One JSON export archive (`.zip`) containing the journal JSON and referenced media; or
  - a raw Day One `.json` export, with media imported when referenced files are available alongside it.
- CSV is not supported in v1.
- The importer must validate that the selected source has a recognizable Day One journal/entry structure before creating persistent records. Unsupported or malformed input shows an actionable error and creates no partial Journal.
- If an export contains more than one source journal, show a selection list and create one WSP Journal per selected Day One journal. Each new Journal uses the source journal name, with the normal unique-name disambiguation when needed.
- Split each selected source journal by calendar year and create one WSP Journal per represented year. Prefer the source Journal name; otherwise use the selected filename without its extension or leading Day One export-date prefix. Split Journals keep the same name and rely on the Journal year subtitle for disambiguation rather than appending the year to the name. Preflight entitlements for every resulting Journal before inserting any records.

#### 7.2 Field Mapping

- Map each Day One entry to one `JournalEntry`:
  - Day One creation date and time zone → `entryDate`, using the source entry's local calendar day.
  - Day One creation timestamp → `createdDate`.
  - Day One modified timestamp, when present → `modifiedDate`.
  - Day One entry UUID → `importSourceIdentifier` as `dayone:<uuid>`.
  - Day One text/Markdown → the WSP attributed entry body, preserving paragraphs, emphasis, headings, lists, and links where supported.
  - Referenced Day One photos → inline WSP image attachments at their corresponding positions where the export supplies placement; otherwise append them after the entry text in source order.
- Generate the WSP entry name from `entryDate` after import, using the same same-day disambiguation rules as native entries. Day One entry titles do not become editable WSP titles.
- Preserve the source creation time so multiple entries on one day retain their original ordering.
- Metadata that Journal does not support in v1 — tags, location, weather, favourites, activity, device information, and writing prompts — is ignored and counted in the import summary; it must not be silently inserted into the entry text.
- Missing or unreadable photo files do not discard the entry. Import the text, record a warning for each missing asset, and report the total when import completes.

#### 7.3 Duplicate Handling and Atomicity

- Before import, compare namespaced Day One UUIDs against existing `importSourceIdentifier` values.
- A repeated source entry is skipped by default, not duplicated or used to overwrite an edited WSP entry. The completion summary reports how many entries were skipped.
- Entries without a usable source UUID are deduplicated conservatively by source journal plus exact creation timestamp; uncertain matches are imported rather than risking data loss.
- Build and validate the import off-model first, then insert the Journal, entries, and attachments as one logical operation. A fatal parsing/storage failure rolls back the new Journal and all records created by that import.
- Cancellation before the save completes leaves no partial Journal.
- On success, show a summary containing journals created, entries imported, duplicates skipped, photos imported, missing photos, and unsupported metadata encountered.

#### 7.4 Import Entitlements

- Importing a Day One journal counts as creating a Journal:
  - Importing Journals requires active trial/paid mutation access.
  - For a multi-journal export, entitlement checks occur before import and must cover the number of Journals selected; do not partially import only the free portion.
- Entry count is unlimited and never invokes the ordinary free-tier file limit.
- Import availability and mutation authorization are decided through `EntitlementManager`; the import UI must not duplicate entitlement logic.

### 8. Entitlements

- Mirror the Blank writing policy in `EntitlementPolicy` (all decisions centralized in the entitlement layer, per Feature 044):
  - `canCreateJournal(existingCount:coreAccessState:)` — requires `coreAccessState.allowsCoreMutations`.
  - Entry creation inside a Journal is never limited by free-tier file counts.
  - Add Journal-specific mutation authorization rather than passing a synthetic `ProjectType`; new-model trial-expiry rules still apply.
- Journal creation, mutation, import, export, and print capabilities map to Full Access through centralized entitlement policy, while preserving the one-free-Journal rule.
- Upgrade prompts triggered from journal limits reuse the existing upgrade prompt flow with journal-specific copy.

### 9. Exclusions From Existing Flows

- Journals do not appear in `ProjectType.allCases`, `BlankWritingConversionSheet`, or `ScrivenerImportSheet`. Day One import is the only external import path that creates Journals in v1.
- WSP JSON backup export/import (`JSONExportService`/`JSONImportService`) must round-trip journals, including `entryDate` and `importSourceIdentifier`; it remains distinct from the Day One JSON importer.
- Manuscript assembly, manuscript analysis, and index/TOC generation do not apply to journals.
- Global search includes journal entries; results open the entry in the journal context.

### 10. Compatibility and Sync Safety

- **Version boundary**: Journal ships in WSP 23.0. Because `Journal` and `JournalEntry` are new entities rather than `Project`/`TextFile` variants, pre-v23 clients do not query, display, edit, or delete Journal records. They must not receive placeholder `Project`, `Folder`, `TextFile`, or `Version` records for Journal content.
- Verify this behavior against the actual sync engine using one v23 client and one pre-v23 client before release. If the sync engine cannot safely ignore unknown entities, Journal persistence must be isolated in a separate store/sync scope rather than weakening the requirement.
- A v23 client must tolerate Journal records and relationships arriving separately. Missing entries or a nil inverse relationship may represent incomplete sync and must never trigger cleanup or deletion.
- **CloudKit rules** (per project conventions): `entryDate` is optional with no unique constraint; no cleanup or migration may delete or re-date entries based on missing relationships or nil `entryDate`. If an entry in a journal has a nil `entryDate`, display it under its `createdDate` day and log a warning; never delete it.
- Calendar day computation must be stable across time zones: group by calendar day components, not by UTC timestamps.

### 11. Localization

- All new user-facing strings use `NSLocalizedString` with entries added to `Resources/en.lproj/Localizable.strings` under a `// MARK: - Journal` section (e.g., `journal.todaysEntry`, `journal.newEntryForDay`, `journal.timeline`, `journal.export`, `journal.importDayOne`, import-summary strings, and empty-state strings).
- User-facing copy says "Journal" and "entry"; "Writing" terminology conventions apply where the generic project noun is used.

### 12. User Guide

- Add a Journal chapter, including Day One JSON export/import instructions and supported-field limitations, to the user guide sources and regenerate with `python3 build_guide.py && python3 split_guide.py`.

## Acceptance Criteria

1. Creating a Journal produces one `Journal` record with directly related `JournalEntry` records and no `Project`, `Folder`, `TextFile`, or `Version` records.
2. "Today's Entry" creates/opens today's entry; a second invocation the same day opens the existing entry rather than duplicating it.
3. The calendar grid marks days with entries, supports month navigation, and allows creating entries on past and future days.
4. A day can hold multiple entries; names disambiguate automatically; renaming is not offered.
5. Timeline lists all active entries newest-first and opens the selected entry.
6. Journal entries expose no version, footnote, submission, or workflow-status UI anywhere (editor, context menus, pickers).
7. Export Journal produces one chronologically ordered PDF or DOCX with date headings, honoring an optional date range, and respects entitlement gating.
8. A valid Day One JSON archive imports its source journal name, entry text, dates, ordering, and available photos, creating one year-bound Journal per represented calendar year.
9. Reimporting the same Day One data skips entries already identified by source UUID and never overwrites WSP edits.
10. Invalid input or a fatal/cancelled import leaves no partial Journal; recoverable missing photos produce warnings without losing entry text.
11. Journals cannot be created, imported, or edited after trial expiry without Full Access; existing Journals remain readable.
12. Journals round-trip through WSP JSON backup/restore with entry dates and import source identifiers intact.
13. All new strings exist in `Localizable.strings`; no raw keys appear at runtime.
14. A pre-v23 client syncing the same account does not display Journal content as Prose or expose Journal records for editing.
15. Journal statistics report entry/day and month/year/lifetime word measures without invoking manuscript features.
16. Add Writing requires a Journal year, the Writing-list subtitle displays that year, and Journal navigation and entry dates cannot leave it.
