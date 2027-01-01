# Export Options

Writing Shed Pro offers multiple ways to export your work for sharing, submission, and printing. This guide provides an overview of export options.

## Available Export Formats

| Format | Best For | Features Preserved |
|--------|----------|-------------------|
| **PDF** | Submissions, sharing, print | All formatting, pagination, footnotes |
| **RTF** | Editor collaboration | Most formatting, editable |
| **EPUB** | eBook readers and Kindle delivery | Reflowable text, headings, images, cover, author metadata |
| **Markdown** | Plain text with structure | Headings, bold, italic, links |
| **Plain Text** | Maximum compatibility | Text only, no formatting |
| **WSP** | Backup, sharing, device transfer | Complete project archive |
| **Print** | Physical copies | All formatting via printing |

## Accessing Export

### From a Single File
1. Open the file
2. Tap the share/export button (or menu)
3. Select your format
4. Configure options
5. Export

### From a Collection
1. Open the collection
2. Tap the share/export button
3. All files in the collection export together
4. Choose format and options

### From a Submission
1. Open the submission
2. Export includes all submitted files
3. Same format options apply

### Manuscript Export (Fiction)
1. From your fiction project, access Manuscript
2. Export the assembled manuscript
3. All chapters/scenes combined

## Manuscript Export by Project Type

Prose, Poetry, Fiction, and Drama projects support manuscript export — the process of assembling files into a single document. Blank projects can export individual files or a project archive, but do not have manuscript assembly. Journals have their own export options. How manuscript files are combined differs by type:

| Project Type | Assembly Model | Details |
|-------------|----------------|---------|
| **Prose** | Section-based | Files ordered by section, then by file order within each section |
| **Poetry** | Flat | Poems in display order, formatting preserved |
| **Fiction** | Chapter-based | Chapters → Scenes (Novel/Verse Novel) or flat scenes (Short Fiction) |
| **Drama** | Act-based | Acts → Scenes, with DML rendered to script format |

For type-specific details:
- [Prose Manuscript and Export](../6-prose-features/54-manuscript-and-export.md)
- [Poetry Manuscript and Export](../7-poetry-features/66-manuscript-and-export.md)
- [Fiction Manuscript Formatting](../8-fiction-features/74-manuscript-formatting.md)
- [Drama Manuscript and Export](../9-drama-features/85-manuscript-and-export.md)

For the overall manuscript structure (front matter, back matter), see [Manuscript Structure](../4-projects/36-manuscript-structure.md).

## Export Workflow

### 1. Prepare Your Content
- Review and proofread
- Check pagination view
- Verify formatting

### 2. Check Page Setup
- Paper size
- Margins
- Headers/footers
- Orientation

### 3. Choose Format
- PDF for fixed appearance
- RTF for editability
- EPUB for eBook readers and Kindle delivery
- Print for paper copies

### 4. Configure Options
- Page range (all or selection)
- Include footnotes
- Include comments (usually no)

### 5. Export
- Save to Files
- Share via email, AirDrop, etc.
- Print directly

## What Gets Exported

### Always Included
- Text content
- Paragraph styles
- Character formatting (bold, italic, etc.)
- Images
- Footnotes

### Optional
- Comments (usually excluded)
- Track changes (if applicable)
- Bookmarks/links

### Never Included
- Internal notes
- Draft metadata
- Version history

## Export Best Practices

### For Submissions
1. Check submission guidelines
2. Use PDF unless RTF requested
3. Verify word count
4. Review the exported file

### For Collaboration
1. RTF allows editing
2. Include comments if reviewing
3. Communicate format expectations

### For Printing
1. Preview before printing
2. Check paper size matches page setup
3. Consider paper and ink quality

### For Backup
1. Export regularly
2. Keep copies of important work
3. Multiple formats for redundancy

## EPUB Export

EPUB is a reflowable eBook format. Readers can change the font, text size, line spacing, and screen orientation, so page breaks and line endings may differ from the manuscript and PDF views.

EPUB is available for a full manuscript export. Writing Shed Pro combines the files included in your manuscript and preserves headings, character formatting, images, footnotes, and eBook navigation. The export also uses the project author and includes the manuscript cover when one has been configured.

### Exporting an EPUB

1. Open the project and go to **Manuscript**
2. Review which files are included and arrange them in the required reading order
3. Tap **Share** or **Export**
4. Select **EPUB (eBook)**
5. Save the `.epub` file to Files, iCloud Drive, or another location
6. Open the exported EPUB in an eBook reader and check its contents, navigation, images, and cover

Because EPUB layout adapts to each reader and screen, use PDF instead when exact page layout is required.

### Sending an EPUB to a Kindle

Amazon converts EPUB files delivered through **Send to Kindle** into a Kindle-compatible personal document. The simplest method works from iPhone, iPad, Mac, or any computer with a web browser:

1. Export the manuscript as EPUB and save it somewhere you can find it
2. In a web browser, open [Send to Kindle](https://www.amazon.com/sendtokindle)
3. Sign in with the same Amazon account used by the Kindle device or Kindle app
4. Upload the `.epub` file and complete the send
5. Connect the Kindle to Wi-Fi
6. Open its Library and sync if the document does not appear automatically
7. Tap the document to download and open it

On iPhone or iPad, you can also send the file from the share sheet:

1. Open the Files app and locate the exported `.epub` file
2. Touch and hold the file, then tap **Share**
3. Select **Kindle** (tap **More** if Kindle is not visible)
4. Confirm the title and author, enable **Add to your library** if offered, and tap **Send**
5. Sync the destination Kindle or Kindle app

The Kindle app must be installed and signed in for its share-sheet action to appear. Delivery can take a few minutes. If the book does not appear, confirm that the sending service and receiving device use the same Amazon account, then sync the Library again.

> Do not copy the EPUB directly to a Kindle over USB. Kindle devices do not read EPUB files directly; use Send to Kindle so Amazon can convert the file.

## WSP Project Export and Import

The `.wsp` format is Writing Shed Pro's native project archive — a single JSON file containing your entire project.

### What's Included

| Data | Included |
|------|----------|
| All files and their content | ✅ |
| All file versions | ✅ |
| Formatted text (rich text) | ✅ |
| Comments and footnotes | ✅ |
| Folder structure | ✅ |
| Project settings and metadata | ✅ |
| Publications and submissions | ✅ |
| Poetry collections | ✅ |
| Fiction structure (books, chapters, acts, scenes) | ✅ |
| Characters and locations | ✅ |
| Prose sections | ✅ |
| Workflow status for each file | ✅ |

### What's Not Included

| Data | Reason |
|------|--------|
| Stylesheets | Imported writing uses the device's stylesheets |
| Reference entries (notes, glossary, index, etc.) | Regenerated from in-text markers |
| Trash contents | Excluded from export |
| Undo history | Session-only data |

### Exporting a Project

1. From the project list, tap the project's **⋯** menu
2. Select **Export**
3. A save dialog appears with the filename `ProjectName.wsp`
4. Choose a destination (Files, iCloud Drive, etc.)
5. Tap **Save**

### Importing a WSP File

1. Tap **Settings** (⚙️) on the project list
2. Tap **Import**
3. Select the `.wsp` file from your device or iCloud Drive
4. The project is added to your project list

Importing a project with the same name as an existing writing creates a separate copy — it does not overwrite or merge.

See [Creating Projects](../4-projects/32-creating-projects.md) for more about importing.

## Troubleshooting Export

### Export Takes Too Long
- Large files with many images
- Complex formatting
- Try reducing image quality/count

### Formatting Looks Wrong
- Check page setup settings
- Review in pagination view first
- Verify font availability

### File Won't Open Elsewhere
- PDF should open anywhere
- RTF may need Word-compatible app
- Check file isn't corrupted

## See Also
- [PDF Export](92-pdf-export.md)
- [RTF Export](93-rtf-export.md)
- [Markdown Import and Export](96-markdown-import-export.md)
- [Printing](94-printing.md)
- [Page Setup](../11-advanced-features/103-page-setup.md)
- [Creating Projects](../4-projects/32-creating-projects.md) — importing WSP files

---
