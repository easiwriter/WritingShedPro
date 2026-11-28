import assert from "node:assert/strict";
import test from "node:test";

import {
    buildTrialFunnelMetrics,
    TRIAL_FUNNEL_EVENTS,
    validateTrialFunnelEvent,
} from "../src/trial-funnel.mjs";

const now = 1_800_000_000_000;
const validBody = {
    trialID: "123e4567-e89b-42d3-a456-426614174000",
    event: "onboardingCompleted",
    occurredAt: now,
    appVersion: "21.0",
    platform: "iPadOS",
};

test("validates privacy-limited funnel events", () => {
    const result = validateTrialFunnelEvent(validBody, now);
    assert.deepEqual(result.value, {
        ...validBody,
        trialID: validBody.trialID.toLowerCase(),
    });
});

test("rejects unexpected data fields", () => {
    const result = validateTrialFunnelEvent(
        { ...validBody, filename: "private-draft.txt" },
        now
    );
    assert.equal(result.error, "Unexpected funnel event data");
});

test("rejects unknown events and platforms", () => {
    assert.equal(
        validateTrialFunnelEvent({ ...validBody, event: "openedDocument" }, now).error,
        "Invalid funnel event"
    );
    assert.equal(
        validateTrialFunnelEvent({ ...validBody, platform: "web" }, now).error,
        "Invalid platform"
    );
});

test("builds a stable funnel with zeroes for missing stages", () => {
    const metrics = buildTrialFunnelMetrics([
        { event_name: "onboardingViewed", participants: 7 },
        { event_name: "starterProjectCreated", participants: 3 },
    ]);

    assert.equal(metrics.length, TRIAL_FUNNEL_EVENTS.length);
    assert.deepEqual(metrics[0], { event: "onboardingViewed", participants: 7 });
    assert.deepEqual(
        metrics.find((metric) => metric.event === "starterProjectCreated"),
        { event: "starterProjectCreated", participants: 3 }
    );
    assert.deepEqual(
        metrics.find((metric) => metric.event === "purchaseStarted"),
        { event: "purchaseStarted", participants: 0 }
    );
});
