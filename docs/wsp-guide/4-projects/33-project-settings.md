# Writing Settings

Every piece of writing has settings that control its behavior and appearance. This guide explains what you can configure and how.

## Accessing Writing Settings

Open writing settings via the **⋯ (ellipsis) button** in the toolbar when a piece of writing is open.

## Available Settings

### Writing Name

Change the writing's display name. Changes sync immediately across devices.

### Author Name

Set the author name for the writing. This is used in page headers and footers via the `{{Author}}` placeholder in your page setup template.

### Writing Details

Add a description or notes about the writing, such as:

- Synopsis or pitch
- Notes to yourself
- Writing goals or deadlines

### Date Information (Read-Only)

- **Created**: When the writing was first created
- **Modified**: When any content was last changed

## Writing Type (Read-Only)

The writing type is shown but cannot be changed after creation. This includes:

- Writing type (Prose, Poetry, Fiction, Drama)
- Fiction class (Novel, Verse Novel, or Short Fiction) for fiction writing

If you need a different writing type, create a new writing and move your content.

## Story Structure (Fiction and Drama)

For Fiction and Drama writing, you can change the story structure at any time:

1. Tap **⋯**
2. Tap **Story Structure**
3. Choose from:
   - **Freeform**: No predefined stages
   - **Three-Act**: 3 stages (Setup, Confrontation, Resolution)
   - **Monomyth (Vogler)**: 12 stages from *The Writer's Journey*

### Changing Structure

When you change the structure:

- Existing plot elements keep their stage assignments if the stage exists in the new structure
- Plot elements assigned to stages that don't exist in the new structure are moved to "Unassigned"
- Scene content is not affected

## Script Format (Drama Only)

For Drama writing, choose how scripts are formatted:

1. Tap **⋯**
2. Tap **Script Format**
3. Choose:
   - **Film/Screenplay**: Industry-standard screenplay format
   - **Stage Play**: Traditional stage script format

This affects how Drama Markup Language (DML) is rendered, not how you write it.

## Stylesheet

Each piece of writing has a stylesheet that defines text formatting.

1. Tap **⋯**
2. Tap **Stylesheet**

See [Stylesheet Editor](../11-advanced-features/102-stylesheet-editor.md) for details.

## Page Setup

Configure how pages are formatted for export and printing.

1. Tap **⋯**
2. Tap **Page Setup**

See [Page Setup](../11-advanced-features/103-page-setup.md) for details.

## Exporting a Writing

To export a piece of writing as a `.wsp` file:

1. Tap **⋯**
2. Tap **Export**
3. Choose a save location

The file is saved as `ProjectName.wsp`.

## Duplicating a Writing

To make a full copy of a piece of writing:

1. Tap **⋯** next to the writing in the writing list
2. Tap **Duplicate Writing**

Writing Shed Pro creates a complete duplicate with a new internal ID, so the copy is independent of the original.

If a piece of writing with the same name already exists, the duplicate is automatically renamed with a number suffix.

## Danger Zone

Some settings can cause data loss if used incorrectly.

### Delete Writing

- Permanently removes the writing and all its contents
- Cannot be undone
- Consider exporting first

### Clear Trash

- Permanently deletes all items in the writing's Trash folder
- Cannot be undone

## Settings That Sync

All writing settings sync across your devices via iCloud:

- Writing name and details
- Story structure
- Script format
- Stylesheet
- Page setup

## See Also

- [Writing Types Overview](31-project-types-overview.md)
- [Stylesheet Editor](../11-advanced-features/102-stylesheet-editor.md)
- [Page Setup](../11-advanced-features/103-page-setup.md)

---
