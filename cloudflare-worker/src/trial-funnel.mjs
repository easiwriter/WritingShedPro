const TRIAL_ID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const MAX_CLOCK_SKEW_MS = 5 * 60 * 1000;
const MAX_APP_VERSION_LENGTH = 40;
const ALLOWED_KEYS = new Set(["trialID", "event", "occurredAt", "appVersion", "platform"]);

export const TRIAL_FUNNEL_EVENTS = [
    "onboardingViewed",
    "onboardingGuideOpened",
    "onboardingCompleted",
    "onboardingSkipped",
    "starterProjectCreated",
    "returnedDay2",
    "returnedDay7",
    "paywallViewed",
    "purchaseStarted",
    "purchaseCancelled",
    "purchasePending",
    "purchaseFailed",
    "fullAccessPurchased",
];

const eventSet = new Set(TRIAL_FUNNEL_EVENTS);
const platformSet = new Set(["iOS", "iPadOS", "macOS"]);

export function validateTrialFunnelEvent(body, now = Date.now()) {
    if (!body || typeof body !== "object" || Array.isArray(body)) {
        return { error: "Invalid funnel event" };
    }
    if (Object.keys(body).some((key) => !ALLOWED_KEYS.has(key))) {
        return { error: "Unexpected funnel event data" };
    }

    const trialID = typeof body.trialID === "string" ? body.trialID.trim() : "";
    const event = typeof body.event === "string" ? body.event.trim() : "";
    const occurredAt = Number(body.occurredAt);
    const appVersion = typeof body.appVersion === "string" ? body.appVersion.trim() : "";
    const platform = typeof body.platform === "string" ? body.platform.trim() : "";

    if (!TRIAL_ID_PATTERN.test(trialID)) {
        return { error: "Invalid trialID" };
    }
    if (!eventSet.has(event)) {
        return { error: "Invalid funnel event" };
    }
    if (!Number.isFinite(occurredAt) || occurredAt <= 0 || occurredAt > now + MAX_CLOCK_SKEW_MS) {
        return { error: "Invalid funnel event date" };
    }
    if (!appVersion || appVersion.length > MAX_APP_VERSION_LENGTH) {
        return { error: "Invalid app version" };
    }
    if (!platformSet.has(platform)) {
        return { error: "Invalid platform" };
    }

    return {
        value: {
            trialID: trialID.toLowerCase(),
            event,
            occurredAt: Math.trunc(occurredAt),
            appVersion,
            platform,
        },
    };
}

export function buildTrialFunnelMetrics(rows) {
    const counts = new Map(
        (rows || []).map((row) => [row.event_name, Number(row.participants) || 0])
    );
    return TRIAL_FUNNEL_EVENTS.map((event) => ({
        event,
        participants: counts.get(event) || 0,
    }));
}
