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
