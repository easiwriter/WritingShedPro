# Journal Import, Export, and Backup

Journals can import Day One data, export a readable document, and create a WSP backup.

## Importing from Day One

1. Open **Settings**.
2. Choose **Import Writing**.
3. Select a Day One JSON export ZIP, an expanded export folder, or its JSON file.

Writing Shed Pro automatically recognizes Day One and Journal-backup files.

Day One import preserves:

- Entry text
- Original local entry dates and times
- Entry ordering
- Supported Markdown formatting
- Available photos
- Dated entries contained in text-based PDF attachments

If an export contains entries from multiple years, Writing Shed Pro creates one Journal per represented year. Each uses the source Journal name, or the export filename without Day One's leading export date. The Journal year appears in the row subtitle instead of being appended to the name. Reimporting the same export skips entries already identified by their Day One UUID and does not overwrite entries edited in Writing Shed Pro.

Text-based Day One journal PDFs are split using their dated entry headings. Scanned PDFs that contain only page images cannot be imported as entries. Weather, location, tags, favourites, activity, video, audio, and other unsupported metadata are not imported. Missing photos and unavailable PDF attachments are reported without discarding the original JSON entry text.

## Exporting a Journal

Choose **Export Journal** from the Journal's Writing-list menu. You can:

- Export the complete Journal or a selected date range as DOCX
- Open the native PDF/print workflow
- Export a WSP Journal backup

Journal export assembles entries in chronological order. It retains rich text and images and uses the Journal's stylesheet and page setup.

## Page Setup, Headers, and Footers

Use **Page Setup** to configure paper, margins, headers, footers, and page breaks between entries. Timeline Page Preview and Print share the same rendering path, so the preview reflects the printed result.

## Journal Backup

A WSP Journal backup preserves Journal data for restoration in Writing Shed Pro. Use **Restore Journal Backup** from the add menu to restore it.

Journal backups and Day One JSON exports are separate formats:

- Use Day One import to migrate from Day One.
- Use WSP Journal backup to preserve and restore Writing Shed Pro Journals.

## Synchronization and Older Versions

Journal requires Writing Shed Pro 23.0 or later. Devices running earlier releases ignore Journal records. Update every device to version 23 or later before relying on Journal synchronization.
