import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const promptURL = new URL("../src/system-prompt.txt", import.meta.url);

test("includes Journal support guidance", async () => {
    const prompt = await readFile(promptURL, "utf8");

    assert.match(prompt, /Journals:/);
    assert.match(prompt, /Choose Add Writing > Journal/);
    assert.match(prompt, /Importing Journals from Day One:/);
    assert.match(prompt, /Journal Export and Backup:/);
    assert.match(prompt, /does not contain folders, files.*versions, submissions, or publications/);
});

test("describes version 24 purchases and preserves existing writing access", async () => {
    const prompt = await readFile(promptURL, "utf8");

    assert.match(prompt, /Create multiple Blank projects with unlimited files/);
    assert.match(prompt, /There is no core app trial or time limit/);
    assert.match(prompt, /Journal Studio, Poetry Studio, Fiction Studio, Drama Studio, and Prose Studio are separate one-time purchases/);
    assert.match(prompt, /WSP and Scrivener project imports/);
    assert.match(prompt, /Day One imports and WSP Journal backup restores/);
    assert.match(prompt, /Existing projects and Journals remain available to edit, print, and export without purchasing their Studio/);
    assert.match(prompt, /All-in Bundle or Full Access purchases unlock all five Studios/);
    assert.match(prompt, /Previous Writer purchases unlock their corresponding Studios/);
    assert.match(prompt, /Restore Purchases using the same Apple Account/);
    assert.match(prompt, /Separate subscription requiring at least one Studio, Full Access, or All-in Bundle/);
    assert.doesNotMatch(prompt, /Creation, import, and editing require an active trial/);
});
