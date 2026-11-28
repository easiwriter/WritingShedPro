// WSP Support — Cloudflare Worker
// Proxies user support queries to the OpenAI API.
// API key stored as Cloudflare secret (LLM_API_KEY).
// System prompt auto-generated from docs/SUPPORT_KNOWLEDGE_BASE.md
// by build-prompt.py — do NOT edit system-prompt.txt by hand.

import SYSTEM_PROMPT from "./system-prompt.txt";
import {
    verifyAnalystSubscription,
    verifyStoreTransaction,
} from "./apple-subscription.mjs";
import {
    AppStoreConnectError,
    downloadDailySalesReport,
    reportDatesForMonth,
} from "./apple-sales-reports.mjs";
import {
    createLegacyAnalystUpgradeResponse,
    isLegacyAnalystRequest,
} from "./legacy-analyst-upgrade.mjs";
import {
    buildTrialMetrics,
    TRIAL_DURATION_MS,
    validateTrialEvent,
} from "./trial-telemetry.mjs";
import {
    buildTrialFunnelMetrics,
    validateTrialFunnelEvent,
} from "./trial-funnel.mjs";
import {
    isValidSalesRange,
    reportDatesForTimestampRange,
    salesRangeTimestampRange,
    salesRangeTimestampRangeEndingOn,
} from "./sales-ranges.mjs";
import { buildAnalystReadingStyleGuidance } from "./analyst-reading-style.mjs";

// In-memory rate limiting (per-worker instance). For production with
// multiple edge locations, consider Cloudflare KV or Rate Limiting rules.
const rateLimitMap = new Map();
const RATE_LIMIT_MAX = 5;           // requests per window
const RATE_LIMIT_WINDOW_MS = 3600000; // 1 hour
const trialRateLimitMap = new Map();
const TRIAL_RATE_LIMIT_MAX = 20;
const TRIAL_RATE_LIMIT_WINDOW_MS = 24 * 60 * 60 * 1000;

const MAX_QUERY_LENGTH = 2000;
const MAX_DIAGNOSTICS_LENGTH = 12000;
const MAX_ANALYST_CONTENT_LENGTH = 120000;
const ANALYST_CACHE_VERSION = "v9";
const ANALYST_CACHE_TTL_SECONDS = 60 * 60 * 24 * 30;
const MAX_MESSAGE_TITLE_LENGTH = 200;
const MAX_MESSAGE_BODY_LENGTH = 4000;
const TUTORIAL_VIDEO_ORDER_KEY = "tutorials/_order.json";
const MAX_SINGLE_UPLOAD_BYTES = 95 * 1024 * 1024;
const DEFAULT_MULTIPART_PART_SIZE_BYTES = 20 * 1024 * 1024;

const PRODUCT_SALE_TYPES = new Map([
    ["com.writingshedpro.prosewriter", "prose"],
    ["com.writingshedpro.poetrywriter", "poetry"],
    ["com.writingshedpro.fictionwriter", "fiction"],
    ["com.writingshedpro.dramawriter", "drama"],
    ["com.writingshedpro.allinbundle", "bundle"],
    ["com.writingshedpro.trial10day", "trial"],
    ["com.writingshedpro.fullaccess", "fullAccess"],
    ["com.writingshedpro.manuscriptanalyst", "manuscriptAnalyst"],
]);

const TRIAL_PRODUCT_ID = "com.writingshedpro.trial10day";
const FULL_ACCESS_PRODUCT_ID = "com.writingshedpro.fullaccess";
const TRIAL_TELEMETRY_STARTED_AT = Date.UTC(2026, 10, 9);

const ALLOWED_ANALYSIS_MODES = new Set(["file", "manuscript"]);
const ALLOWED_PROJECT_TYPES = new Set(["fiction", "poetry", "drama", "prose"]);
const ALLOWED_ANALYSIS_PROFILES = new Set([
    "poetry",
    "prose",
    "fiction",
    "shortFiction",
    "drama",
    "verseNovel",
]);
const ALLOWED_SEVERITY_FILTERS = new Set(["all", "high", "medium_high"]);

function isValidProfileForProjectType(analysisProfile, projectType, fictionClass) {
    if (projectType === "poetry") return analysisProfile === "poetry";
    if (projectType === "prose") return analysisProfile === "prose";
    if (projectType === "drama") return analysisProfile === "drama";

    if (projectType === "fiction") {
        if (fictionClass === "verseNovel") return analysisProfile === "verseNovel";
        if (fictionClass === "shortFiction") return analysisProfile === "shortFiction";
        return analysisProfile === "fiction";
    }

    return false;
}

function normalizeAnalystOptions(options) {
    const safeOptions = typeof options === "object" && options !== null ? options : {};
    const severity = ALLOWED_SEVERITY_FILTERS.has(safeOptions.severity)
        ? safeOptions.severity
        : "all";
    const focusAreas = Array.isArray(safeOptions.focusAreas)
        ? safeOptions.focusAreas.filter((item) => typeof item === "string" && item.trim().length > 0)
        : [];

    return { severity, focusAreas };
}

function normalizeAnalystMetadata(metadata) {
    const safeMetadata = typeof metadata === "object" && metadata !== null ? metadata : {};
    const poetryFormName = typeof safeMetadata.poetryFormName === "string"
        ? safeMetadata.poetryFormName.slice(0, 120)
        : undefined;
    const poetryFormRequirementsSummary = typeof safeMetadata.poetryFormRequirementsSummary === "string"
        ? safeMetadata.poetryFormRequirementsSummary.slice(0, 500)
        : undefined;

    return {
        fileName: typeof safeMetadata.fileName === "string" ? safeMetadata.fileName.slice(0, 200) : undefined,
        fileCount: Number.isInteger(safeMetadata.fileCount) ? safeMetadata.fileCount : undefined,
        wordCount: Number.isInteger(safeMetadata.wordCount) ? safeMetadata.wordCount : undefined,
        poetryFormName,
        poetryFormRequirementsSummary,
        preservePoetryForm: typeof safeMetadata.preservePoetryForm === "boolean"
            ? safeMetadata.preservePoetryForm
            : undefined,
    };
}

function stableSeedFromString(value) {
    // Deterministic 32-bit FNV-1a hash, clamped to signed positive int range.
    let hash = 2166136261;
    const text = String(value || "");
    for (let i = 0; i < text.length; i++) {
        hash ^= text.charCodeAt(i);
        hash = Math.imul(hash, 16777619);
    }
    return Math.abs(hash >>> 0) % 2147483647;
}

async function sha256Hex(value) {
    const encoded = new TextEncoder().encode(String(value || ""));
    const digest = await crypto.subtle.digest("SHA-256", encoded);
    return Array.from(new Uint8Array(digest))
        .map((byte) => byte.toString(16).padStart(2, "0"))
        .join("");
}

function isRateLimited(ip) {
    const now = Date.now();
    const entry = rateLimitMap.get(ip);
    if (!entry || now - entry.windowStart > RATE_LIMIT_WINDOW_MS) {
        rateLimitMap.set(ip, { windowStart: now, count: 1 });
        return false;
    }
    entry.count++;
    if (entry.count > RATE_LIMIT_MAX) {
        return true;
    }
    return false;
}

function isTrialRateLimited(ip) {
    const now = Date.now();
    const entry = trialRateLimitMap.get(ip);
    if (!entry || now - entry.windowStart > TRIAL_RATE_LIMIT_WINDOW_MS) {
        trialRateLimitMap.set(ip, { windowStart: now, count: 1 });
        return false;
    }
    entry.count++;
    return entry.count > TRIAL_RATE_LIMIT_MAX;
}

function isAppleSalesConfigured(env) {
    return [
        env.APP_STORE_CONNECT_PRIVATE_KEY,
        env.APP_STORE_CONNECT_KEY_ID,
        env.APP_STORE_CONNECT_ISSUER_ID,
        env.APP_STORE_CONNECT_VENDOR_NUMBER,
    ].every((value) => typeof value === "string" && value.length > 0);
}

function publicationHistoryResponse(query) {
    const normalizedQuery = query.toLowerCase();
    const asksForPublicationHistory = /\bpublications?\s+history\b/.test(normalizedQuery)
        || /\bview\s+all\s+publication\s+submissions\b/.test(normalizedQuery);

    if (!asksForPublicationHistory) return null;

    return `To view Publication History:
1. Return to the project list.
2. Tap or click the ellipsis button for the project.
3. Choose Show Publication History.
4. Review the submitted file name, date submitted, publication type, publication name, and status.
5. Tap or click a row to open Submission Details, or use Print to print the complete history.`;
}

export default {
    async fetch(request, env) {
        // CORS preflight
        if (request.method === "OPTIONS") {
            return new Response(null, {
                status: 204,
                headers: {
                    "Access-Control-Allow-Origin": "*",
                    "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS",
                    "Access-Control-Allow-Headers": "Content-Type, Authorization, X-Apple-Transaction-ID",
                    "Access-Control-Max-Age": "86400",
                },
            });
        }

        const url = new URL(request.url);
        const pathname = url.pathname;

        if (pathname.startsWith("/tutorials/") || pathname.startsWith("/samples/")) {
            return handleR2Asset(request, env, pathname);
        }

        // Route to appropriate handler
        if (pathname.startsWith("/api/manuscript-analyst/review")) {
            return handleManuscriptAnalystReview(request, env);
        }

        if (pathname === "/api/messages") {
            return handleGetMessages(request, env);
        }

        if (pathname === "/api/sales") {
            return handleRecordSale(request, env);
        }

        if (pathname === "/api/trials") {
            return handleRecordTrial(request, env);
        }

        if (pathname === "/api/trial-funnel") {
            return handleRecordTrialFunnel(request, env);
        }

        if (pathname === "/api/tutorial-videos") {
            return handleListTutorialVideos(request, env);
        }

        if (pathname.startsWith("/api/admin/messages")) {
            return handleAdminMessages(request, env, pathname);
        }

        if (pathname === "/api/admin/sales") {
            return handleAdminSales(request, env);
        }

        if (pathname === "/api/admin/sales/apple-sync") {
            return handleAdminAppleSalesSync(request, env);
        }

        if (pathname === "/api/admin/sales/verification-failures") {
            return handleAdminSalesVerificationFailures(request, env);
        }

        if (pathname.startsWith("/api/admin/tutorial-videos")) {
            return handleAdminTutorialVideos(request, env, pathname);
        }

        // Default: support handler
        return handleSupport(request, env);
    },

    async scheduled(_controller, env, ctx) {
        if (!isAppleSalesConfigured(env)) return;
        const yesterday = new Date(Date.now() - 24 * 60 * 60 * 1000);
        const month = yesterday.toISOString().slice(0, 7);
        ctx.waitUntil(syncAppleSalesMonth(env, month, false));
    },
};

async function handleR2Asset(request, env, pathname) {
    if (request.method !== "GET" && request.method !== "HEAD") {
        return new Response("Method not allowed", { status: 405 });
    }

    const bucket = env.TUTORIAL_VIDEOS;
    if (!bucket) {
        return new Response("Video storage unavailable", { status: 500 });
    }

    const key = decodeURIComponent(pathname.replace(/^\//, ""));
    const head = await bucket.head(key);
    if (!head) {
        return new Response("Not found", { status: 404 });
    }

    const rangeHeader = request.headers.get("range");
    const parsedRange = parseByteRange(rangeHeader, head.size);
    if (rangeHeader && !parsedRange) {
        return new Response("Requested Range Not Satisfiable", {
            status: 416,
            headers: {
                "Content-Range": `bytes */${head.size}`,
                "Accept-Ranges": "bytes",
            },
        });
    }

    const object = parsedRange
        ? await bucket.get(key, {
            range: {
                offset: parsedRange.start,
                length: parsedRange.end - parsedRange.start + 1,
            },
        })
        : await bucket.get(key);

    if (!object) {
        return new Response("Not found", { status: 404 });
    }

    const headers = new Headers();
    object.writeHttpMetadata(headers);
    headers.set("etag", object.httpEtag);
    headers.set("cache-control", "public, max-age=31536000, immutable");
    headers.set("accept-ranges", "bytes");

    if (parsedRange) {
        headers.set("content-range", `bytes ${parsedRange.start}-${parsedRange.end}/${head.size}`);
        headers.set("content-length", String(parsedRange.end - parsedRange.start + 1));
    } else if (!headers.has("content-length")) {
        headers.set("content-length", String(head.size));
    }

    if (!headers.has("content-type")) {
        if (key.endsWith(".mov")) {
            headers.set("content-type", "video/quicktime");
        } else if (key.endsWith(".mp4")) {
            headers.set("content-type", "video/mp4");
        } else if (key.endsWith(".wsp")) {
            headers.set("content-type", "application/octet-stream");
        } else {
            headers.set("content-type", "application/octet-stream");
        }
    }

    return new Response(request.method === "HEAD" ? null : object.body, {
        status: parsedRange ? 206 : 200,
        headers,
    });
}

function parseByteRange(rangeHeader, totalSize) {
    if (!rangeHeader || typeof rangeHeader !== "string") {
        return null;
    }

    const trimmed = rangeHeader.trim();
    if (!trimmed.startsWith("bytes=")) {
        return null;
    }

    const firstRange = trimmed.slice(6).split(",")[0]?.trim();
    if (!firstRange) {
        return null;
    }

    const [startStr, endStr] = firstRange.split("-");
    if (startStr === undefined || endStr === undefined) {
        return null;
    }

    // Suffix range: bytes=-500
    if (startStr === "") {
        const suffixLength = Number.parseInt(endStr, 10);
        if (!Number.isFinite(suffixLength) || suffixLength <= 0) {
            return null;
        }
        const clampedLength = Math.min(suffixLength, totalSize);
        const start = totalSize - clampedLength;
        const end = totalSize - 1;
        return { start, end };
    }

    const start = Number.parseInt(startStr, 10);
    if (!Number.isFinite(start) || start < 0 || start >= totalSize) {
        return null;
    }

    // Open-ended range: bytes=500-
    if (endStr === "") {
        return { start, end: totalSize - 1 };
    }

    const end = Number.parseInt(endStr, 10);
    if (!Number.isFinite(end) || end < start) {
        return null;
    }

    return {
        start,
        end: Math.min(end, totalSize - 1),
    };
}

async function handleManuscriptAnalystReview(request, env) {
    if (request.method !== "POST") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    let body;
    try {
        body = await request.json();
    } catch {
        return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    const {
        analysisMode,
        projectType,
        fictionClass,
        analysisProfile,
        content,
        metadata,
        options,
    } = body;

    // Validate required fields
    const errors = [];
    if (!analysisMode || !ALLOWED_ANALYSIS_MODES.has(analysisMode)) errors.push("analysisMode");
    if (!projectType || !ALLOWED_PROJECT_TYPES.has(projectType)) errors.push("projectType");
    if (!analysisProfile || !ALLOWED_ANALYSIS_PROFILES.has(analysisProfile)) errors.push("analysisProfile");
    if (typeof content !== "string" || content.trim().length === 0) errors.push("content");

    if (errors.length > 0) {
        return jsonResponse(
            { error: `Invalid or missing fields: ${errors.join(", ")}` },
            400
        );
    }

    if (!isValidProfileForProjectType(analysisProfile, projectType, fictionClass)) {
        return jsonResponse(
            { error: "analysisProfile does not match projectType/fictionClass" },
            400
        );
    }

    if (content.length > MAX_ANALYST_CONTENT_LENGTH) {
        return jsonResponse(
            { error: `content exceeds ${MAX_ANALYST_CONTENT_LENGTH} characters` },
            413
        );
    }

    const transactionID = request.headers.get("X-Apple-Transaction-ID");
    if (isLegacyAnalystRequest(transactionID)) {
        return jsonResponse(
            createLegacyAnalystUpgradeResponse(analysisProfile),
            200,
            { "Cache-Control": "no-store" }
        );
    }

    const subscriptionVerification = await verifyAnalystSubscription(transactionID, env);
    if (!subscriptionVerification.authorized) {
        return jsonResponse(
            { error: subscriptionVerification.error },
            subscriptionVerification.status
        );
    }

    const safeMetadata = normalizeAnalystMetadata(metadata);
    const safeOptions = normalizeAnalystOptions(options);

    const apiKey = env.LLM_API_KEY;
    if (!apiKey) {
        return jsonResponse({ error: "Service configuration error" }, 500);
    }

    try {
        const systemPrompt = buildAnalystSystemPrompt(analysisProfile, projectType, fictionClass, safeMetadata);
        const userPrompt = buildAnalystUserPrompt(content, safeMetadata, safeOptions, analysisProfile, projectType);
        const cacheFingerprint = await sha256Hex(JSON.stringify({
            v: ANALYST_CACHE_VERSION,
            analysisMode,
            projectType,
            fictionClass: fictionClass || null,
            analysisProfile,
            content,
            metadata: safeMetadata,
            options: safeOptions,
        }));
        const cacheURL = new URL(request.url);
        cacheURL.searchParams.set("cache", ANALYST_CACHE_VERSION);
        cacheURL.searchParams.set("key", cacheFingerprint);
        const cacheKey = new Request(cacheURL.toString(), { method: "GET" });
        const cachedResponse = await caches.default.match(cacheKey);
        if (cachedResponse) {
            return new Response(cachedResponse.body, {
                status: cachedResponse.status,
                headers: {
                    ...Object.fromEntries(cachedResponse.headers.entries()),
                    "X-Analyst-Cache": "HIT",
                },
            });
        }

        const stableSeed = stableSeedFromString([
            analysisMode,
            projectType,
            fictionClass || "",
            analysisProfile,
            safeMetadata.fileName || "",
            content,
        ].join("|"));

        const startTime = Date.now();

        const llmResponse = await fetch("https://api.openai.com/v1/chat/completions", {
            method: "POST",
            headers: {
                "Authorization": `Bearer ${apiKey}`,
                "Content-Type": "application/json",
            },
            body: JSON.stringify({
                model: "gpt-4o-mini",
                max_tokens: 7000,
                temperature: 0,
                seed: stableSeed,
                response_format: { type: "json_object" },
                messages: [
                    {
                        role: "system",
                        content: systemPrompt,
                    },
                    {
                        role: "user",
                        content: userPrompt,
                    },
                ],
            }),
        });

        if (!llmResponse.ok) {
            const error = await llmResponse.text();
            console.error("OpenAI API error:", llmResponse.status, error);
            if (llmResponse.status === 429) {
                return jsonResponse(
                    { error: "Rate limited - please try again later", softCapState: "throttled" },
                    429
                );
            }
            return jsonResponse({ error: "Analysis service temporarily unavailable" }, 502);
        }

        const data = await llmResponse.json();
        const analysisText = data.choices?.[0]?.message?.content ?? "";
        const analysisTimeMs = Date.now() - startTime;
        const tokensUsed = data.usage?.total_tokens ?? 0;

        // Parse the analysis response
        const analysis = parseAnalysisResponse(analysisText, analysisProfile);

        const response = jsonResponse(
            {
                status: "success",
                timestamp: new Date().toISOString(),
                reviewId: crypto.randomUUID(),
                analysis: {
                    summary: analysis.summary,
                    overallSentiment: analysis.sentiment,
                    analysisProfile: analysisProfile,
                    suggestedFocusOrder: analysis.focusAreas,
                    authorshipAssessment: analysis.authorshipAssessment,
                },
                suggestions: analysis.suggestions,
                metadata: {
                    contentAnalyzed: content.length,
                    tokensUsed: tokensUsed,
                    analysisTimeMs: analysisTimeMs,
                    model: "gpt-4o-mini",
                    softCapState: calculateSoftCapState(tokensUsed, "analyst.monthly"),
                },
            },
            200,
            {
                "Cache-Control": `public, max-age=${ANALYST_CACHE_TTL_SECONDS}`,
                "X-Analyst-Cache": "MISS",
            }
        );

        await caches.default.put(cacheKey, response.clone());
        return response;
    } catch (err) {
        console.error("Manuscript analyst request failed:", err);
        return jsonResponse({ error: "Analysis service temporarily unavailable" }, 502);
    }
}

async function handleSupport(request, env) {
    if (request.method !== "POST") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    // Rate limiting
    const ip = request.headers.get("CF-Connecting-IP") || "unknown";
    if (isRateLimited(ip)) {
        return jsonResponse({ error: "Too many requests. Please try again later." }, 429);
    }

    // Parse and validate input
    let body;
    try {
        body = await request.json();
    } catch {
        return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    const { query, reportType, deviceInfo, appVersion, diagnosticsSnapshot } = body;

    if (!query || typeof query !== "string" || query.trim().length === 0) {
        return jsonResponse({ error: "Missing required field: query" }, 400);
    }
    if (!reportType || typeof reportType !== "string") {
        return jsonResponse({ error: "Missing required field: reportType" }, 400);
    }

    const trimmedQuery = query.slice(0, MAX_QUERY_LENGTH);
    const commandResponse = publicationHistoryResponse(trimmedQuery);
    if (commandResponse) {
        return jsonResponse({ response: commandResponse }, 200);
    }

    const safeDiagnostics = typeof diagnosticsSnapshot === "string"
        ? diagnosticsSnapshot.slice(0, MAX_DIAGNOSTICS_LENGTH)
        : "";
    const safeDeviceInfo = typeof deviceInfo === "string" ? deviceInfo.slice(0, 200) : "Unknown";
    const safeAppVersion = typeof appVersion === "string" ? appVersion.slice(0, 50) : "Unknown";
    const diagnosticsBlock = safeDiagnostics.trim().length > 0
        ? `\n\nDiagnostics Snapshot:\n${safeDiagnostics}`
        : "";

    // Call OpenAI
    const apiKey = env.LLM_API_KEY;
    if (!apiKey) {
        return jsonResponse({ error: "Service configuration error" }, 500);
    }

    try {
        const llmResponse = await fetch("https://api.openai.com/v1/chat/completions", {
            method: "POST",
            headers: {
                "Authorization": `Bearer ${apiKey}`,
                "Content-Type": "application/json",
            },
            body: JSON.stringify({
                model: "gpt-4o-mini",
                max_tokens: 800,
                temperature: 0.3,
                messages: [
                    { role: "system", content: SYSTEM_PROMPT },
                    {
                        role: "user",
                        content: `[${reportType}] ${trimmedQuery}\n\nDevice: ${safeDeviceInfo}\nApp Version: ${safeAppVersion}${diagnosticsBlock}`,
                    },
                ],
            }),
        });

        if (!llmResponse.ok) {
            console.error("LLM API error:", llmResponse.status);
            return jsonResponse({ error: "Support service temporarily unavailable" }, 502);
        }

        const data = await llmResponse.json();
        const answer =
            data.choices?.[0]?.message?.content ??
            "We could not generate a response at this time. Please tap \"Ask Developer\" to email us directly.";

        return jsonResponse({ response: answer }, 200);
    } catch (err) {
        console.error("LLM request failed:", err);
        return jsonResponse({ error: "Support service temporarily unavailable" }, 502);
    }
}

async function handleGetMessages(request, env) {
    if (request.method !== "GET") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    if (!env.MESSAGES_DB) {
        return jsonResponse({ error: "Messages service unavailable" }, 500);
    }

    await ensureMessagesCriticalColumn(env);

    try {
        const { results } = await env.MESSAGES_DB
            .prepare(`
                SELECT id, title, body, created_at, updated_at, is_critical
                FROM messages
                WHERE is_archived = 0
                ORDER BY updated_at DESC
            `)
            .all();

        const messages = (results || []).map((row) => ({
            id: row.id,
            title: row.title,
            body: row.body,
            createdAt: row.created_at,
            updatedAt: row.updated_at,
            isCritical: row.is_critical === 1,
        }));

        return jsonResponse({ messages }, 200, { "Cache-Control": "no-store" });
    } catch (err) {
        console.error("Failed to fetch messages:", err);
        return jsonResponse({ error: "Messages service unavailable" }, 502);
    }
}

async function handleListTutorialVideos(request, env) {
    if (request.method !== "GET") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    const bucket = env.TUTORIAL_VIDEOS;
    if (!bucket) {
        return jsonResponse({ error: "Video storage unavailable" }, 500);
    }

    try {
        const videos = await listTutorialVideosFromBucket(bucket);

        return jsonResponse({ videos }, 200, { "Cache-Control": "no-store" });
    } catch (err) {
        console.error("Failed to list tutorial videos:", err);
        return jsonResponse({ error: "Video service unavailable" }, 502);
    }
}

async function handleAdminTutorialVideos(request, env, pathname) {
    if (!isAuthorizedAdminRequest(request, env)) {
        return jsonResponse({ error: "Unauthorized" }, 401);
    }

    const bucket = env.TUTORIAL_VIDEOS;
    if (!bucket) {
        return jsonResponse({ error: "Video storage unavailable" }, 500);
    }

    const basePath = "/api/admin/tutorial-videos";
    const suffix = pathname.slice(basePath.length);

    if (suffix.startsWith("/multipart")) {
        return handleAdminMultipartTutorialVideos(request, bucket, suffix);
    }

    if (suffix === "/order") {
        if (request.method === "PUT") {
            return handleAdminReorderTutorialVideos(request, bucket);
        }

        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    const hasKey = suffix.startsWith("/") && suffix.length > 1;
    const encodedKey = hasKey ? suffix.slice(1) : null;
    const key = encodedKey ? decodeURIComponent(encodedKey) : null;

    if (!hasKey) {
        if (request.method === "GET") {
            try {
                const videos = await listTutorialVideosFromBucket(bucket);
                return jsonResponse({ videos }, 200, { "Cache-Control": "no-store" });
            } catch (err) {
                console.error("Failed to list admin tutorial videos:", err);
                return jsonResponse({ error: "Video service unavailable" }, 502);
            }
        }

        if (request.method === "POST") {
            return handleAdminUploadTutorialVideo(request, bucket);
        }

        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    if (request.method === "DELETE") {
        return handleAdminDeleteTutorialVideo(bucket, key);
    }

    return jsonResponse({ error: "Method not allowed" }, 405);
}

async function handleAdminUploadTutorialVideo(request, bucket) {
    const url = new URL(request.url);
    const fileNameParam = tutorialVideoFileNameParam(request, url);
    const safeFileName = sanitizeVideoFileName(fileNameParam);

    if (!safeFileName) {
        return jsonResponse({ error: "Missing or invalid file name" }, 400);
    }

    const lower = safeFileName.toLowerCase();
    if (!lower.endsWith(".mov") && !lower.endsWith(".mp4")) {
        return jsonResponse({ error: "Only .mov and .mp4 files are allowed" }, 400);
    }

    const contentLengthHeader = request.headers.get("content-length");
    if (contentLengthHeader) {
        const contentLength = Number.parseInt(contentLengthHeader, 10);
        if (Number.isFinite(contentLength) && contentLength > MAX_SINGLE_UPLOAD_BYTES) {
            return jsonResponse(
                { error: "File too large for single upload. Use multipart upload." },
                413
            );
        }
    }

    let body;
    try {
        body = await request.arrayBuffer();
    } catch {
        return jsonResponse({ error: "Invalid upload body" }, 400);
    }

    if (!body || body.byteLength === 0) {
        return jsonResponse({ error: "Upload body is empty" }, 400);
    }

    if (body.byteLength > MAX_SINGLE_UPLOAD_BYTES) {
        return jsonResponse(
            { error: "File too large for single upload. Use multipart upload." },
            413
        );
    }

    const httpMetadata = {
        contentType: lower.endsWith(".mov") ? "video/quicktime" : "video/mp4",
    };

    try {
        const key = await createUniqueTutorialVideoKey(bucket, safeFileName);
        await bucket.put(key, body, { httpMetadata });
        await appendTutorialVideoOrder(bucket, key);
        return jsonResponse({ ok: true, key }, 201);
    } catch (err) {
        console.error("Failed to upload tutorial video:", err);
        return jsonResponse({ error: "Video upload failed" }, 502);
    }
}

async function handleAdminMultipartTutorialVideos(request, bucket, suffix) {
    if (suffix === "/multipart/start") {
        if (request.method !== "POST") {
            return jsonResponse({ error: "Method not allowed" }, 405);
        }
        return handleStartMultipartTutorialVideo(request, bucket);
    }

    if (suffix === "/multipart/complete") {
        if (request.method !== "POST") {
            return jsonResponse({ error: "Method not allowed" }, 405);
        }
        return handleCompleteMultipartTutorialVideo(request, bucket);
    }

    if (suffix === "/multipart/abort") {
        if (request.method !== "POST") {
            return jsonResponse({ error: "Method not allowed" }, 405);
        }
        return handleAbortMultipartTutorialVideo(request, bucket);
    }

    const match = suffix.match(/^\/multipart\/([^/]+)\/(\d+)$/);
    if (!match) {
        return jsonResponse({ error: "Invalid multipart path" }, 400);
    }

    if (request.method !== "PUT") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    const [, encodedUploadId, partNumberStr] = match;
    const uploadId = decodeURIComponent(encodedUploadId);
    const partNumber = Number.parseInt(partNumberStr, 10);
    if (!Number.isFinite(partNumber) || partNumber < 1 || partNumber > 10000) {
        return jsonResponse({ error: "Invalid part number" }, 400);
    }

    const url = new URL(request.url);
    const keyParam = url.searchParams.get("key") || "";
    const key = decodeURIComponent(keyParam);
    if (!isTutorialVideoFileKey(key)) {
        return jsonResponse({ error: "Invalid tutorial video key" }, 400);
    }

    return handleUploadMultipartTutorialVideoPart(request, bucket, key, uploadId, partNumber);
}

async function handleStartMultipartTutorialVideo(request, bucket) {
    const url = new URL(request.url);
    const fileNameParam = tutorialVideoFileNameParam(request, url);
    const safeFileName = sanitizeVideoFileName(fileNameParam);

    if (!safeFileName) {
        return jsonResponse({ error: "Missing or invalid file name" }, 400);
    }

    const lower = safeFileName.toLowerCase();
    if (!lower.endsWith(".mov") && !lower.endsWith(".mp4")) {
        return jsonResponse({ error: "Only .mov and .mp4 files are allowed" }, 400);
    }

    try {
        const key = await createUniqueTutorialVideoKey(bucket, safeFileName);
        const multipartUpload = await bucket.createMultipartUpload(key, {
            httpMetadata: {
                contentType: lower.endsWith(".mov") ? "video/quicktime" : "video/mp4",
            },
        });

        return jsonResponse(
            {
                ok: true,
                key,
                uploadId: multipartUpload.uploadId,
                partSizeBytes: DEFAULT_MULTIPART_PART_SIZE_BYTES,
                maxSingleUploadBytes: MAX_SINGLE_UPLOAD_BYTES,
            },
            201
        );
    } catch (err) {
        console.error("Failed to start multipart upload:", err);
        return jsonResponse({ error: "Video multipart start failed" }, 502);
    }
}

async function handleUploadMultipartTutorialVideoPart(request, bucket, key, uploadId, partNumber) {
    let body;
    try {
        body = await request.arrayBuffer();
    } catch {
        return jsonResponse({ error: "Invalid upload body" }, 400);
    }

    if (!body || body.byteLength === 0) {
        return jsonResponse({ error: "Upload body is empty" }, 400);
    }

    if (body.byteLength > MAX_SINGLE_UPLOAD_BYTES) {
        return jsonResponse({ error: "Multipart part too large" }, 413);
    }

    try {
        const multipartUpload = bucket.resumeMultipartUpload(key, uploadId);
        const uploadedPart = await multipartUpload.uploadPart(partNumber, body);
        return jsonResponse(
            {
                ok: true,
                partNumber,
                etag: uploadedPart.etag,
            },
            200
        );
    } catch (err) {
        console.error("Failed to upload multipart tutorial video part:", err);
        return jsonResponse({ error: "Video multipart part upload failed" }, 502);
    }
}

async function handleCompleteMultipartTutorialVideo(request, bucket) {
    let body;
    try {
        body = await request.json();
    } catch {
        return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    const key = typeof body?.key === "string" ? body.key : "";
    const uploadId = typeof body?.uploadId === "string" ? body.uploadId : "";
    const rawParts = Array.isArray(body?.parts) ? body.parts : [];

    if (!isTutorialVideoFileKey(key)) {
        return jsonResponse({ error: "Invalid tutorial video key" }, 400);
    }

    if (!uploadId) {
        return jsonResponse({ error: "Missing uploadId" }, 400);
    }

    const parts = rawParts
        .map((part) => ({
            partNumber: Number.parseInt(String(part?.partNumber), 10),
            etag: typeof part?.etag === "string" ? part.etag : "",
        }))
        .filter((part) => Number.isFinite(part.partNumber) && part.partNumber >= 1 && part.etag.length > 0)
        .sort((a, b) => a.partNumber - b.partNumber);

    if (parts.length === 0) {
        return jsonResponse({ error: "Missing multipart parts" }, 400);
    }

    for (let i = 1; i < parts.length; i++) {
        if (parts[i].partNumber === parts[i - 1].partNumber) {
            return jsonResponse({ error: "Duplicate part numbers" }, 400);
        }
    }

    try {
        const multipartUpload = bucket.resumeMultipartUpload(key, uploadId);
        await multipartUpload.complete(parts);
        await appendTutorialVideoOrder(bucket, key);
        return jsonResponse({ ok: true, key }, 201);
    } catch (err) {
        console.error("Failed to complete multipart tutorial upload:", err);
        return jsonResponse({ error: "Video multipart completion failed" }, 502);
    }
}

async function handleAbortMultipartTutorialVideo(request, bucket) {
    let body;
    try {
        body = await request.json();
    } catch {
        return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    const key = typeof body?.key === "string" ? body.key : "";
    const uploadId = typeof body?.uploadId === "string" ? body.uploadId : "";

    if (!isTutorialVideoFileKey(key)) {
        return jsonResponse({ error: "Invalid tutorial video key" }, 400);
    }

    if (!uploadId) {
        return jsonResponse({ error: "Missing uploadId" }, 400);
    }

    try {
        const multipartUpload = bucket.resumeMultipartUpload(key, uploadId);
        await multipartUpload.abort();
        return jsonResponse({ ok: true }, 200);
    } catch (err) {
        console.error("Failed to abort multipart tutorial upload:", err);
        return jsonResponse({ error: "Video multipart abort failed" }, 502);
    }
}

async function handleAdminDeleteTutorialVideo(bucket, key) {
    if (!key || !key.startsWith("tutorials/")) {
        return jsonResponse({ error: "Invalid tutorial video key" }, 400);
    }

    try {
        await bucket.delete(key);
        await removeTutorialVideoFromOrder(bucket, key);
        return jsonResponse({ ok: true }, 200);
    } catch (err) {
        console.error("Failed to delete tutorial video:", err);
        return jsonResponse({ error: "Video deletion failed" }, 502);
    }
}

async function handleAdminReorderTutorialVideos(request, bucket) {
    let body;
    try {
        body = await request.json();
    } catch {
        return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    if (!Array.isArray(body?.orderedKeys)) {
        return jsonResponse({ error: "Missing required field: orderedKeys" }, 400);
    }

    const currentObjects = await listTutorialVideoObjectsFromBucket(bucket);
    const currentKeys = currentObjects.map((object) => object.key);
    const normalizedKeys = normalizeTutorialVideoOrder(
        currentKeys,
        body.orderedKeys.filter((key) => typeof key === "string" && isTutorialVideoFileKey(key))
    );

    try {
        await bucket.put(
            TUTORIAL_VIDEO_ORDER_KEY,
            JSON.stringify({ orderedKeys: normalizedKeys, updatedAt: Date.now() }),
            { httpMetadata: { contentType: "application/json" } }
        );
        return jsonResponse({ ok: true }, 200);
    } catch (err) {
        console.error("Failed to reorder tutorial videos:", err);
        return jsonResponse({ error: "Video reorder failed" }, 502);
    }
}

async function listTutorialVideosFromBucket(bucket) {
    const objects = await listTutorialVideoObjectsFromBucket(bucket);
    const orderedKeys = await loadTutorialVideoOrder(bucket);
    const orderedObjects = orderTutorialVideoObjects(objects, orderedKeys);

    return orderedObjects.map((object) => {
        const relativeKey = object.key.replace(/^tutorials\//, "");
        const dotIndex = relativeKey.lastIndexOf(".");
        const fileName = dotIndex > 0 ? relativeKey.slice(0, dotIndex) : relativeKey;
        const fileExtension = dotIndex > 0 ? relativeKey.slice(dotIndex + 1).toLowerCase() : "";
        const id = `tutorials/${relativeKey}`;

        return {
            id,
            key: `tutorials/${relativeKey}`,
            title: formatTutorialTitle(fileName),
            fileName,
            fileExtension,
            size: object.size,
            updatedAt: object.uploaded ? new Date(object.uploaded).getTime() : null,
        };
    });
}

async function listTutorialVideoObjectsFromBucket(bucket) {
    const objects = [];
    let cursor;

    do {
        const listed = await bucket.list({
            prefix: "tutorials/",
            cursor,
            limit: 100,
        });

        objects.push(...(listed.objects || []));
        cursor = listed.truncated ? listed.cursor : undefined;
    } while (cursor);

    return objects
        .filter((object) => object?.key && typeof object.key === "string" && isTutorialVideoFileKey(object.key))
        .sort((a, b) => {
            const aTime = a.uploaded ? new Date(a.uploaded).getTime() : 0;
            const bTime = b.uploaded ? new Date(b.uploaded).getTime() : 0;
            return bTime - aTime;
        });
}

function orderTutorialVideoObjects(objects, orderedKeys) {
    const byKey = new Map(objects.map((object) => [object.key, object]));
    const orderedObjects = [];
    const seen = new Set();

    if (Array.isArray(orderedKeys)) {
        for (const key of orderedKeys) {
            const object = byKey.get(key);
            if (object && !seen.has(key)) {
                orderedObjects.push(object);
                seen.add(key);
            }
        }
    }

    for (const object of objects) {
        if (!seen.has(object.key)) {
            orderedObjects.push(object);
            seen.add(object.key);
        }
    }

    return orderedObjects;
}

function isTutorialVideoFileKey(key) {
    const lower = String(key || "").toLowerCase();
    return lower.endsWith(".mov") || lower.endsWith(".mp4");
}

function tutorialVideoFileNameParam(request, url) {
    const queryName = url.searchParams.get("fileName") || "";
    const headerName = request.headers.get("X-File-Name") || "";
    const querySafeName = sanitizeVideoFileName(queryName);

    if (isTutorialVideoFileKey(querySafeName)) {
        return queryName;
    }

    return headerName || queryName;
}

async function loadTutorialVideoOrder(bucket) {
    const object = await bucket.get(TUTORIAL_VIDEO_ORDER_KEY);
    if (!object) {
        return null;
    }

    try {
        const parsed = JSON.parse(await object.text());
        return Array.isArray(parsed?.orderedKeys)
            ? parsed.orderedKeys.filter((key) => typeof key === "string" && isTutorialVideoFileKey(key))
            : null;
    } catch {
        return null;
    }
}

async function appendTutorialVideoOrder(bucket, key) {
    const currentObjects = await listTutorialVideoObjectsFromBucket(bucket);
    const currentKeys = currentObjects.map((object) => object.key);
    const storedOrder = await loadTutorialVideoOrder(bucket);
    const baseOrder = normalizeTutorialVideoOrder(currentKeys, storedOrder);

    if (!baseOrder.includes(key)) {
        baseOrder.push(key);
    }

    await bucket.put(
        TUTORIAL_VIDEO_ORDER_KEY,
        JSON.stringify({ orderedKeys: baseOrder, updatedAt: Date.now() }),
        { httpMetadata: { contentType: "application/json" } }
    );
}

async function removeTutorialVideoFromOrder(bucket, key) {
    const currentObjects = await listTutorialVideoObjectsFromBucket(bucket);
    const currentKeys = currentObjects.map((object) => object.key);
    const storedOrder = await loadTutorialVideoOrder(bucket);
    const baseOrder = normalizeTutorialVideoOrder(currentKeys, storedOrder).filter((existingKey) => existingKey !== key);

    await bucket.put(
        TUTORIAL_VIDEO_ORDER_KEY,
        JSON.stringify({ orderedKeys: baseOrder, updatedAt: Date.now() }),
        { httpMetadata: { contentType: "application/json" } }
    );
}

function normalizeTutorialVideoOrder(currentKeys, orderedKeys) {
    const normalized = [];
    const seen = new Set();

    if (Array.isArray(orderedKeys)) {
        for (const key of orderedKeys) {
            if (currentKeys.includes(key) && !seen.has(key)) {
                normalized.push(key);
                seen.add(key);
            }
        }
    }

    for (const key of currentKeys) {
        if (!seen.has(key)) {
            normalized.push(key);
            seen.add(key);
        }
    }

    return normalized;
}

async function createUniqueTutorialVideoKey(bucket, safeFileName) {
    const objects = await listTutorialVideoObjectsFromBucket(bucket);
    const existingKeys = new Set(objects.map((object) => object.key));
    return makeUniqueTutorialVideoKey(safeFileName, existingKeys);
}

function makeUniqueTutorialVideoKey(safeFileName, existingKeys) {
    const dotIndex = safeFileName.lastIndexOf(".");
    const baseName = dotIndex > 0 ? safeFileName.slice(0, dotIndex) : safeFileName;
    const extension = dotIndex > 0 ? safeFileName.slice(dotIndex) : "";
    let candidate = `tutorials/${safeFileName}`;
    let suffix = 2;

    while (existingKeys.has(candidate)) {
        candidate = `tutorials/${baseName}-${suffix}${extension}`;
        suffix += 1;
    }

    return candidate;
}

function sanitizeVideoFileName(fileName) {
    const trimmed = String(fileName || "").trim();
    if (!trimmed) {
        return "";
    }

    const base = trimmed
        .replace(/[\\/]/g, "-")
        .replace(/\s+/g, "-")
        .replace(/[^a-zA-Z0-9._-]/g, "")
        .replace(/-+/g, "-")
        .replace(/^[-.]+|[-.]+$/g, "");

    return base.slice(0, 120);
}

function formatTutorialTitle(fileName) {
    const normalized = String(fileName || "")
        .replace(/[_-]+/g, " ")
        .replace(/\s+/g, " ")
        .trim();

    if (!normalized) {
        return "Tutorial Video";
    }

    return normalized
        .split(" ")
        .map((word) => {
            if (word.length <= 2) {
                return word.toUpperCase();
            }
            return word.charAt(0).toUpperCase() + word.slice(1);
        })
        .join(" ");
}

async function handleAdminMessages(request, env, pathname) {
    if (!isAuthorizedAdminRequest(request, env)) {
        return jsonResponse({ error: "Unauthorized" }, 401);
    }

    if (!env.MESSAGES_DB) {
        return jsonResponse({ error: "Messages service unavailable" }, 500);
    }

    await ensureMessagesCriticalColumn(env);

    const basePath = "/api/admin/messages";
    const suffix = pathname.slice(basePath.length);
    const hasMessageID = suffix.startsWith("/") && suffix.length > 1;
    const messageID = hasMessageID ? decodeURIComponent(suffix.slice(1)) : null;

    if (!hasMessageID && request.method === "DELETE") {
        const url = new URL(request.url);
        if (url.searchParams.get("deleteArchived") === "1") {
            return handleAdminDeleteArchivedMessages(env);
        }
    }

    if (!hasMessageID) {
        if (request.method === "GET") {
            return handleAdminListMessages(request, env);
        }
        if (request.method === "POST") {
            return handleAdminCreateMessage(request, env);
        }
        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    if (request.method === "PUT") {
        return handleAdminUpdateMessage(request, env, messageID);
    }

    if (request.method === "DELETE") {
        return handleAdminArchiveOrDeleteMessage(env, messageID);
    }

    return jsonResponse({ error: "Method not allowed" }, 405);
}

async function handleAdminListMessages(request, env) {
    const url = new URL(request.url);
    const includeArchived = url.searchParams.get("includeArchived") === "1";

    try {
        const query = includeArchived
            ? `
                SELECT id, title, body, created_at, updated_at, is_archived, is_critical
                FROM messages
                ORDER BY updated_at DESC
            `
            : `
                SELECT id, title, body, created_at, updated_at, is_archived, is_critical
                FROM messages
                WHERE is_archived = 0
                ORDER BY updated_at DESC
            `;

        const { results } = await env.MESSAGES_DB.prepare(query).all();
        const messages = (results || []).map((row) => ({
            id: row.id,
            title: row.title,
            body: row.body,
            createdAt: row.created_at,
            updatedAt: row.updated_at,
            isArchived: row.is_archived === 1,
            isCritical: row.is_critical === 1,
        }));

        return jsonResponse({ messages }, 200, { "Cache-Control": "no-store" });
    } catch (err) {
        console.error("Failed to list admin messages:", err);
        return jsonResponse({ error: "Messages service unavailable" }, 502);
    }
}

async function handleAdminCreateMessage(request, env) {
    let body;
    try {
        body = await request.json();
    } catch {
        return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    const validation = validateMessageInput(body, { allowPartial: false });
    if (validation.error) {
        return jsonResponse({ error: validation.error }, 400);
    }

    const now = Date.now();
    const id = crypto.randomUUID();
    const isArchived = body.isArchived === true ? 1 : 0;
    const isCritical = body.isCritical === true ? 1 : 0;

    try {
        await env.MESSAGES_DB
            .prepare(`
                INSERT INTO messages (id, title, body, created_at, updated_at, is_archived, is_critical)
                VALUES (?, ?, ?, ?, ?, ?, ?)
            `)
            .bind(id, validation.title, validation.body, now, now, isArchived, isCritical)
            .run();

        return jsonResponse(
            {
                message: {
                    id,
                    title: validation.title,
                    body: validation.body,
                    createdAt: now,
                    updatedAt: now,
                    isArchived: isArchived === 1,
                    isCritical: isCritical === 1,
                },
            },
            201
        );
    } catch (err) {
        console.error("Failed to create message:", err);
        return jsonResponse({ error: "Messages service unavailable" }, 502);
    }
}

async function handleAdminUpdateMessage(request, env, id) {
    let body;
    try {
        body = await request.json();
    } catch {
        return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    const validation = validateMessageInput(body, { allowPartial: true });
    if (validation.error) {
        return jsonResponse({ error: validation.error }, 400);
    }

    const updates = [];
    const bindings = [];

    if (validation.title !== undefined) {
        updates.push("title = ?");
        bindings.push(validation.title);
    }
    if (validation.body !== undefined) {
        updates.push("body = ?");
        bindings.push(validation.body);
    }
    if (body.isArchived !== undefined) {
        updates.push("is_archived = ?");
        bindings.push(body.isArchived === true ? 1 : 0);
    }
    if (body.isCritical !== undefined) {
        updates.push("is_critical = ?");
        bindings.push(body.isCritical === true ? 1 : 0);
    }

    if (updates.length === 0) {
        return jsonResponse({ error: "No updatable fields supplied" }, 400);
    }

    const now = Date.now();
    updates.push("updated_at = ?");
    bindings.push(now);
    bindings.push(id);

    try {
        const result = await env.MESSAGES_DB
            .prepare(`UPDATE messages SET ${updates.join(", ")} WHERE id = ?`)
            .bind(...bindings)
            .run();

        if (!result.success || result.meta?.changes === 0) {
            return jsonResponse({ error: "Message not found" }, 404);
        }

        return jsonResponse({ ok: true, updatedAt: now }, 200);
    } catch (err) {
        console.error("Failed to update message:", err);
        return jsonResponse({ error: "Messages service unavailable" }, 502);
    }
}

async function handleAdminArchiveMessage(env, id) {
    const now = Date.now();
    try {
        const result = await env.MESSAGES_DB
            .prepare("UPDATE messages SET is_archived = 1, updated_at = ? WHERE id = ?")
            .bind(now, id)
            .run();

        if (!result.success || result.meta?.changes === 0) {
            return jsonResponse({ error: "Message not found" }, 404);
        }

        return jsonResponse({ ok: true }, 200);
    } catch (err) {
        console.error("Failed to archive message:", err);
        return jsonResponse({ error: "Messages service unavailable" }, 502);
    }
}

async function handleAdminArchiveOrDeleteMessage(env, id) {
    try {
        const existing = await env.MESSAGES_DB
            .prepare("SELECT id, is_archived FROM messages WHERE id = ?")
            .bind(id)
            .first();

        if (!existing) {
            return jsonResponse({ error: "Message not found" }, 404);
        }

        if (existing.is_archived === 1) {
            await env.MESSAGES_DB
                .prepare("DELETE FROM messages WHERE id = ?")
                .bind(id)
                .run();
            return jsonResponse({ ok: true, deleted: true }, 200);
        }

        return handleAdminArchiveMessage(env, id);
    } catch (err) {
        console.error("Failed to archive or delete message:", err);
        return jsonResponse({ error: "Messages service unavailable" }, 502);
    }
}

async function handleAdminDeleteArchivedMessages(env) {
    try {
        const result = await env.MESSAGES_DB
            .prepare("DELETE FROM messages WHERE is_archived = 1")
            .run();

        return jsonResponse({ ok: true, deletedCount: result?.meta?.changes ?? 0 }, 200);
    } catch (err) {
        console.error("Failed to delete archived messages:", err);
        return jsonResponse({ error: "Messages service unavailable" }, 502);
    }
}

async function handleRecordTrial(request, env) {
    if (request.method !== "POST") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }
    if (!env.MESSAGES_DB) {
        return jsonResponse({ error: "Trial reporting unavailable" }, 500);
    }
    const ip = request.headers.get("CF-Connecting-IP") || "unknown";
    if (isTrialRateLimited(ip)) {
        return jsonResponse({ error: "Too many trial reports" }, 429);
    }

    let body;
    try {
        body = await request.json();
    } catch {
        return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    const validation = validateTrialEvent(body);
    if (validation.error) {
        return jsonResponse({ error: validation.error }, 400);
    }

    const { trialID, event, startedAt, scheduledEndAt, observedAt } = validation.value;
    const trialHash = await sha256Hex(trialID);
    const now = Date.now();

    try {
        await ensureSalesTables(env);
        await env.MESSAGES_DB
            .prepare(`
                INSERT INTO trial_events (
                    trial_hash, started_at, scheduled_end_at,
                    observed_expired_at, created_at, updated_at
                )
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(trial_hash) DO UPDATE SET
                    started_at = MIN(trial_events.started_at, excluded.started_at),
                    scheduled_end_at = MIN(trial_events.scheduled_end_at, excluded.scheduled_end_at),
                    observed_expired_at = CASE
                        WHEN excluded.observed_expired_at IS NULL
                            THEN trial_events.observed_expired_at
                        WHEN trial_events.observed_expired_at IS NULL
                            THEN excluded.observed_expired_at
                        ELSE MIN(trial_events.observed_expired_at, excluded.observed_expired_at)
                    END,
                    updated_at = excluded.updated_at
            `)
            .bind(
                trialHash,
                startedAt,
                scheduledEndAt,
                event === "expired" ? observedAt : null,
                now,
                now
            )
            .run();
        await env.MESSAGES_DB
            .prepare(`
                UPDATE trial_events
                SET converted_at = (
                        SELECT converted_at
                        FROM trial_conversion_links
                        WHERE trial_conversion_links.trial_hash = trial_events.trial_hash
                    ),
                    conversion_transaction_id = (
                        SELECT transaction_id
                        FROM trial_conversion_links
                        WHERE trial_conversion_links.trial_hash = trial_events.trial_hash
                    ),
                    updated_at = ?
                WHERE trial_hash = ?
                  AND EXISTS (
                      SELECT 1
                      FROM trial_conversion_links
                      WHERE trial_conversion_links.trial_hash = trial_events.trial_hash
                  )
            `)
            .bind(now, trialHash)
            .run();
        return jsonResponse({ ok: true }, 200);
    } catch (error) {
        console.error("Failed to record trial lifecycle:", error);
        return jsonResponse({ error: "Trial reporting unavailable" }, 502);
    }
}

async function handleRecordTrialFunnel(request, env) {
    if (request.method !== "POST") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }
    if (!env.MESSAGES_DB) {
        return jsonResponse({ error: "Trial funnel reporting unavailable" }, 500);
    }
    const ip = request.headers.get("CF-Connecting-IP") || "unknown";
    if (isTrialRateLimited(ip)) {
        return jsonResponse({ error: "Too many trial reports" }, 429);
    }

    let body;
    try {
        body = await request.json();
    } catch {
        return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    const validation = validateTrialFunnelEvent(body);
    if (validation.error) {
        return jsonResponse({ error: validation.error }, 400);
    }

    const { trialID, event, occurredAt, appVersion, platform } = validation.value;
    const trialHash = await sha256Hex(trialID);
    const now = Date.now();

    try {
        await ensureSalesTables(env);
        await env.MESSAGES_DB
            .prepare(`
                INSERT INTO trial_funnel_events (
                    trial_hash, event_name, first_seen_at, last_seen_at,
                    report_count, app_version, platform, created_at, updated_at
                )
                VALUES (?, ?, ?, ?, 1, ?, ?, ?, ?)
                ON CONFLICT(trial_hash, event_name) DO UPDATE SET
                    first_seen_at = MIN(trial_funnel_events.first_seen_at, excluded.first_seen_at),
                    last_seen_at = MAX(trial_funnel_events.last_seen_at, excluded.last_seen_at),
                    report_count = trial_funnel_events.report_count + 1,
                    app_version = excluded.app_version,
                    platform = excluded.platform,
                    updated_at = excluded.updated_at
            `)
            .bind(
                trialHash,
                event,
                occurredAt,
                occurredAt,
                appVersion,
                platform,
                now,
                now
            )
            .run();
        return jsonResponse({ ok: true }, 200);
    } catch (error) {
        console.error("Failed to record trial funnel event:", error);
        return jsonResponse({ error: "Trial funnel reporting unavailable" }, 502);
    }
}

async function handleRecordSale(request, env) {
    if (request.method !== "POST") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    if (!env.MESSAGES_DB) {
        return jsonResponse({ error: "Sales service unavailable" }, 500);
    }

    let body;
    try {
        body = await request.json();
    } catch {
        return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    const productID = typeof body?.productID === "string" ? body.productID.trim() : "";
    const transactionID = typeof body?.transactionID === "string" ? body.transactionID.trim() : "";
    const projectType = PRODUCT_SALE_TYPES.get(productID);
    const trialID = typeof body?.trialID === "string" ? body.trialID.trim().toLowerCase() : "";

    if (!projectType) {
        return jsonResponse({ error: "Invalid productID" }, 400);
    }
    if (!/^\d{1,64}$/.test(transactionID)) {
        return jsonResponse({ error: "Invalid transactionID" }, 400);
    }
    if (trialID && !/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(trialID)) {
        return jsonResponse({ error: "Invalid trialID" }, 400);
    }

    const verification = await verifyStoreTransaction(transactionID, productID, env);
    if (!verification.verified) {
        await recordTransactionVerificationFailure(
            env,
            transactionID,
            productID,
            verification.status,
            verification.error
        );
        return jsonResponse({ error: verification.error }, verification.status);
    }

    const transaction = verification.transaction;
    const purchaseDate = validatedPurchaseDate(transaction.purchaseDate);
    if (purchaseDate === null) {
        console.error("Apple transaction did not include a valid purchase date");
        return jsonResponse({ error: "Transaction verification unavailable" }, 502);
    }
    const saleMonth = saleMonthFromTimestamp(purchaseDate);
    const now = Date.now();

    const trialTransactionID = typeof body?.trialTransactionID === "string"
        ? body.trialTransactionID.trim()
        : "";
    if (trialTransactionID.length > 120) {
        return jsonResponse({ error: "Invalid trialTransactionID" }, 400);
    }

    let trialPurchaseDate = null;
    if (trialTransactionID) {
        trialPurchaseDate = validatedPurchaseDate(body?.trialPurchaseDate);
        if (trialPurchaseDate === null) {
            return jsonResponse({ error: "Invalid trialPurchaseDate" }, 400);
        }
    }

    try {
        await ensureSalesTables(env);
        await resolveTransactionVerificationFailure(env, transactionID, productID, now);
        await recordVerifiedTransaction(env, transaction, now);
        if (projectType === "fullAccess" && trialID) {
            await recordTrialConversion(env, trialID, transactionID, purchaseDate, now);
        }

        if (projectType === "fullAccess" && trialTransactionID) {
            const trialMonth = saleMonthFromTimestamp(trialPurchaseDate);
            const results = await env.MESSAGES_DB.batch([
                env.MESSAGES_DB
                    .prepare(`
                        DELETE FROM sales_events
                        WHERE transaction_id = ? AND product_id = ?
                    `)
                    .bind(transactionID, FULL_ACCESS_PRODUCT_ID),
                env.MESSAGES_DB
                    .prepare(`
                        INSERT OR IGNORE INTO sales_events (
                            transaction_id, product_id, project_type, sale_month,
                            purchase_date, created_at, conversion_transaction_id,
                            conversion_purchase_date
                        )
                        VALUES (?, ?, 'trial', ?, ?, ?, NULL, NULL)
                    `)
                    .bind(trialTransactionID, TRIAL_PRODUCT_ID, trialMonth, trialPurchaseDate, now),
                env.MESSAGES_DB
                    .prepare(`
                        UPDATE sales_events
                        SET conversion_transaction_id = ?,
                            conversion_purchase_date = ?
                        WHERE transaction_id = ?
                          AND product_id = ?
                          AND (conversion_transaction_id IS NULL OR conversion_transaction_id = ?)
                    `)
                    .bind(transactionID, purchaseDate, trialTransactionID, TRIAL_PRODUCT_ID, transactionID),
            ]);
            const converted = (results?.[2]?.meta?.changes ?? 0) > 0;
            return jsonResponse({
                ok: true,
                verified: true,
                inserted: (results?.[1]?.meta?.changes ?? 0) > 0,
                converted,
                month: trialMonth,
                projectType: "convertedTrial",
            }, 200);
        }

        if (projectType === "fullAccess") {
            const existingConversion = await env.MESSAGES_DB
                .prepare("SELECT 1 FROM sales_events WHERE conversion_transaction_id = ? LIMIT 1")
                .bind(transactionID)
                .first();
            if (existingConversion) {
                return jsonResponse({
                    ok: true,
                    verified: true,
                    inserted: false,
                    converted: true,
                    month: saleMonth,
                    projectType,
                }, 200);
            }
        }

        const insertResult = await env.MESSAGES_DB
            .prepare(`
                INSERT OR IGNORE INTO sales_events (
                    transaction_id, product_id, project_type, sale_month,
                    purchase_date, created_at, conversion_transaction_id,
                    conversion_purchase_date
                )
                VALUES (?, ?, ?, ?, ?, ?, NULL, NULL)
            `)
            .bind(transactionID, productID, projectType, saleMonth, purchaseDate, now)
            .run();

        const inserted = (insertResult?.meta?.changes ?? 0) > 0;
        if (inserted && productID !== TRIAL_PRODUCT_ID && productID !== FULL_ACCESS_PRODUCT_ID) {
            await env.MESSAGES_DB
                .prepare(`
                    INSERT INTO monthly_sales (sale_month, project_type, sale_count, updated_at)
                    VALUES (?, ?, 1, ?)
                    ON CONFLICT(sale_month, project_type) DO UPDATE SET
                        sale_count = sale_count + 1,
                        updated_at = excluded.updated_at
                `)
                .bind(saleMonth, projectType, now)
                .run();
        }

        return jsonResponse({
            ok: true,
            verified: true,
            inserted,
            month: saleMonth,
            projectType,
        }, 200);
    } catch (err) {
        console.error("Failed to record sale:", err);
        return jsonResponse({ error: "Sales service unavailable" }, 502);
    }
}

async function recordTrialConversion(env, trialID, transactionID, convertedAt, now) {
    const trialHash = await sha256Hex(trialID);
    await env.MESSAGES_DB
        .prepare(`
            INSERT OR IGNORE INTO trial_conversion_links (
                trial_hash, transaction_id, converted_at, created_at
            )
            VALUES (?, ?, ?, ?)
        `)
        .bind(trialHash, transactionID, convertedAt, now)
        .run();
    await env.MESSAGES_DB
        .prepare(`
            UPDATE trial_events
            SET converted_at = COALESCE(converted_at, ?),
                conversion_transaction_id = COALESCE(conversion_transaction_id, ?),
                updated_at = ?
            WHERE trial_hash = ?
              AND (conversion_transaction_id IS NULL OR conversion_transaction_id = ?)
        `)
        .bind(convertedAt, transactionID, now, trialHash, transactionID)
        .run();
}

async function handleAdminAppleSalesSync(request, env) {
    if (!isAuthorizedAdminRequest(request, env)) {
        return jsonResponse({ error: "Unauthorized" }, 401);
    }
    if (request.method !== "POST") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }
    if (!env.MESSAGES_DB) {
        return jsonResponse({ error: "Sales service unavailable" }, 500);
    }

    const url = new URL(request.url);
    const range = url.searchParams.get("range");
    const month = url.searchParams.get("month");
    const cursor = url.searchParams.get("cursor");
    if (!isValidSalesRange(range) && !isValidSaleMonth(month)) {
        return jsonResponse({ error: "Invalid sales range" }, 400);
    }
    if (cursor && !/^\d{4}-\d{2}-\d{2}$/.test(cursor)) {
        return jsonResponse({ error: "Invalid sync cursor" }, 400);
    }

    try {
        let result;
        let nextCursor = null;
        if (isValidSalesRange(range)) {
            await ensureSalesTables(env);
            const latestAppleReport = await env.MESSAGES_DB
                .prepare("SELECT MAX(report_date) AS report_date FROM apple_sales_report_days")
                .first();
            const timestamps = latestAppleReport?.report_date
                ? salesRangeTimestampRangeEndingOn(range, latestAppleReport.report_date)
                : salesRangeTimestampRange(range);
            const allDates = reportDatesForTimestampRange(timestamps);
            const remainingDates = cursor
                ? allDates.filter((reportDate) => reportDate >= cursor)
                : allDates;
            const dates = remainingDates.slice(0, 10);
            result = await syncAppleSalesDates(
                env,
                dates,
                true
            );
            nextCursor = remainingDates.length > dates.length
                ? remainingDates[dates.length]
                : null;
        } else {
            result = await syncAppleSalesMonth(env, month, true);
        }
        return jsonResponse({ ok: true, ...result, nextCursor }, 200);
    } catch (error) {
        if (error instanceof AppStoreConnectError) {
            return jsonResponse({ error: error.message }, error.status);
        }
        console.error("Failed to sync Apple Sales and Trends:", error);
        return jsonResponse({ error: "Apple sales sync unavailable" }, 502);
    }
}

async function syncAppleSalesMonth(env, month, force) {
    const result = await syncAppleSalesDates(env, reportDatesForMonth(month), force);
    return { month, ...result };
}

async function syncAppleSalesDates(env, dates, force) {
    if (!env.MESSAGES_DB) {
        throw new AppStoreConnectError(500, "Sales service unavailable");
    }
    await ensureSalesTables(env);

    let importedDays = 0;
    for (const reportDate of dates) {
        if (!force) {
            const existing = await env.MESSAGES_DB
                .prepare("SELECT 1 FROM apple_sales_report_days WHERE report_date = ?")
                .bind(reportDate)
                .first();
            if (existing) continue;
        }

        const report = await downloadDailySalesReport(reportDate, env);
        if (!report.isAvailable) {
            await env.MESSAGES_DB.batch([
                env.MESSAGES_DB
                    .prepare("DELETE FROM apple_sales_daily WHERE report_date = ?")
                    .bind(reportDate),
                env.MESSAGES_DB
                    .prepare("DELETE FROM apple_app_downloads_daily WHERE report_date = ?")
                    .bind(reportDate),
                env.MESSAGES_DB
                    .prepare("DELETE FROM apple_sales_report_days WHERE report_date = ?")
                    .bind(reportDate),
            ]);
            continue;
        }

        const statements = [
            env.MESSAGES_DB
                .prepare("DELETE FROM apple_sales_daily WHERE report_date = ?")
                .bind(reportDate),
            env.MESSAGES_DB
                .prepare("DELETE FROM apple_app_downloads_daily WHERE report_date = ?")
                .bind(reportDate),
            ...report.sales.map((summary) => env.MESSAGES_DB
                .prepare(`
                    INSERT INTO apple_sales_daily (
                        report_date, product_id, purchases, refunds, imported_at
                    )
                    VALUES (?, ?, ?, ?, ?)
                `)
                .bind(
                    reportDate,
                    summary.productID,
                    summary.purchases,
                    summary.refunds,
                    Date.now()
                )),
            ...report.appDownloads.map((summary) => env.MESSAGES_DB
                .prepare(`
                    INSERT INTO apple_app_downloads_daily (
                        report_date, platform, downloads, imported_at
                    )
                    VALUES (?, ?, ?, ?)
                `)
                .bind(
                    reportDate,
                    summary.platform,
                    summary.downloads,
                    Date.now()
                )),
            env.MESSAGES_DB
                .prepare(`
                    INSERT INTO apple_sales_report_days (report_date, imported_at)
                    VALUES (?, ?)
                    ON CONFLICT(report_date) DO UPDATE SET imported_at = excluded.imported_at
                `)
                .bind(reportDate, Date.now()),
        ];
        await env.MESSAGES_DB.batch(statements);
        importedDays++;
    }

    return { importedDays, availableDays: dates.length };
}

async function handleAdminSales(request, env) {
    if (!isAuthorizedAdminRequest(request, env)) {
        return jsonResponse({ error: "Unauthorized" }, 401);
    }

    if (request.method !== "GET") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    if (!env.MESSAGES_DB) {
        return jsonResponse({ error: "Sales service unavailable" }, 500);
    }

    const url = new URL(request.url);
    const requestedRange = url.searchParams.get("range");

    try {
        await ensureSalesTables(env);

        const selectedRange = isValidSalesRange(requestedRange) ? requestedRange : "5w";
        const latestAppleReport = await env.MESSAGES_DB
            .prepare("SELECT MAX(report_date) AS report_date FROM apple_sales_report_days")
            .first();
        const range = latestAppleReport?.report_date
            ? salesRangeTimestampRangeEndingOn(selectedRange, latestAppleReport.report_date)
            : salesRangeTimestampRange(selectedRange);
        const { start, end } = range;
        const startDate = new Date(start).toISOString().slice(0, 10);
        const endDate = new Date(end).toISOString().slice(0, 10);

        const { results: verifiedTelemetryResults } = await env.MESSAGES_DB
            .prepare(`
                SELECT
                    CASE
                        WHEN events.product_id = ?
                             AND events.conversion_transaction_id IS NOT NULL
                            THEN 'convertedTrial'
                        WHEN events.product_id = ? THEN 'trial'
                        ELSE events.project_type
                    END AS project_type,
                    COUNT(*) AS sale_count,
                    MAX(COALESCE(events.conversion_purchase_date, events.created_at)) AS updated_at
                FROM sales_events AS events
                WHERE (
                    CASE
                        WHEN events.product_id = ?
                             AND events.conversion_transaction_id IS NOT NULL
                            THEN events.conversion_purchase_date
                        ELSE events.purchase_date
                    END
                ) >= ?
                  AND (
                    CASE
                        WHEN events.product_id = ?
                             AND events.conversion_transaction_id IS NOT NULL
                            THEN events.conversion_purchase_date
                        ELSE events.purchase_date
                    END
                  ) < ?
                  AND (
                      EXISTS (
                          SELECT 1
                          FROM verified_store_transactions AS verified
                          WHERE verified.transaction_id = events.transaction_id
                            AND verified.product_id = events.product_id
                      )
                      OR (
                          events.conversion_transaction_id IS NOT NULL
                          AND EXISTS (
                              SELECT 1
                              FROM verified_store_transactions AS conversion
                              WHERE conversion.transaction_id = events.conversion_transaction_id
                                AND conversion.product_id = ?
                          )
                      )
                  )
                GROUP BY 1
                ORDER BY project_type ASC
            `)
            .bind(
                TRIAL_PRODUCT_ID,
                TRIAL_PRODUCT_ID,
                TRIAL_PRODUCT_ID, start,
                TRIAL_PRODUCT_ID, end,
                FULL_ACCESS_PRODUCT_ID
            )
            .all();

        const sales = (verifiedTelemetryResults || []).map((row) => ({
            month: selectedRange,
            projectType: row.project_type,
            count: row.sale_count,
            updatedAt: row.updated_at,
        }));

        const { results: appleRows } = await env.MESSAGES_DB
            .prepare(`
                SELECT
                    product_id,
                    SUM(purchases) AS purchases,
                    SUM(refunds) AS refunds,
                    MAX(imported_at) AS updated_at
                FROM apple_sales_daily
                WHERE report_date >= ? AND report_date < ?
                GROUP BY product_id
                ORDER BY product_id
            `)
            .bind(startDate, endDate)
            .all();
        const appleSales = (appleRows || []).map((row) => ({
            productID: row.product_id,
            purchases: row.purchases,
            refunds: row.refunds,
            updatedAt: row.updated_at,
        }));

        const { results: appDownloadRows } = await env.MESSAGES_DB
            .prepare(`
                SELECT
                    platform,
                    SUM(downloads) AS downloads,
                    MAX(imported_at) AS updated_at
                FROM apple_app_downloads_daily
                WHERE report_date >= ? AND report_date < ?
                GROUP BY platform
                ORDER BY platform
            `)
            .bind(startDate, endDate)
            .all();
        const appDownloads = (appDownloadRows || []).map((row) => ({
            platform: row.platform,
            downloads: row.downloads,
            updatedAt: row.updated_at,
        }));

        const activeCutoff = Math.min(end - 1, Date.now());
        const trialRow = await env.MESSAGES_DB
            .prepare(`
                SELECT
                    SUM(CASE WHEN started_at >= ? AND started_at < ? THEN 1 ELSE 0 END) AS starts,
                    SUM(CASE WHEN scheduled_end_at >= ? AND scheduled_end_at < ? THEN 1 ELSE 0 END) AS scheduled_ends,
                    SUM(CASE WHEN observed_expired_at >= ? AND observed_expired_at < ? THEN 1 ELSE 0 END) AS observed_expiries,
                    SUM(CASE WHEN converted_at >= ? AND converted_at < ? THEN 1 ELSE 0 END) AS conversions,
                    SUM(CASE
                        WHEN started_at <= ?
                          AND scheduled_end_at > ?
                          AND (converted_at IS NULL OR converted_at > ?)
                        THEN 1 ELSE 0
                    END) AS active_at_month_end
                FROM trial_events
            `)
            .bind(
                start, end,
                start, end,
                start, end,
                start, end,
                activeCutoff, activeCutoff, activeCutoff
            )
            .first();
        const verifiedTrialRow = await env.MESSAGES_DB
            .prepare(`
                SELECT
                    SUM(CASE
                        WHEN events.purchase_date >= ? AND events.purchase_date < ?
                        THEN 1 ELSE 0
                    END) AS starts,
                    SUM(CASE
                        WHEN events.purchase_date + ? >= ?
                          AND events.purchase_date + ? < ?
                        THEN 1 ELSE 0
                    END) AS scheduled_ends,
                    SUM(CASE
                        WHEN events.conversion_purchase_date >= ?
                          AND events.conversion_purchase_date < ?
                        THEN 1 ELSE 0
                    END) AS conversions,
                    SUM(CASE
                        WHEN events.purchase_date <= ?
                          AND events.purchase_date + ? > ?
                          AND (
                              events.conversion_purchase_date IS NULL
                              OR events.conversion_purchase_date > ?
                          )
                        THEN 1 ELSE 0
                    END) AS active_at_month_end
                FROM sales_events AS events
                WHERE events.product_id = ?
                  AND EXISTS (
                      SELECT 1
                      FROM verified_store_transactions AS verified
                      WHERE verified.transaction_id = events.transaction_id
                        AND verified.product_id = events.product_id
                  )
            `)
            .bind(
                start, end,
                TRIAL_DURATION_MS, start, TRIAL_DURATION_MS, end,
                start, end,
                activeCutoff, TRIAL_DURATION_MS, activeCutoff, activeCutoff,
                TRIAL_PRODUCT_ID
            )
            .first();
        const trialMetrics = buildTrialMetrics(
            selectedRange,
            trialRow,
            verifiedTrialRow,
            TRIAL_TELEMETRY_STARTED_AT,
            start,
            end
        );
        const { results: trialFunnelRows } = await env.MESSAGES_DB
            .prepare(`
                SELECT funnel.event_name, COUNT(*) AS participants
                FROM trial_funnel_events AS funnel
                INNER JOIN trial_events AS trials
                    ON trials.trial_hash = funnel.trial_hash
                WHERE trials.started_at >= ? AND trials.started_at < ?
                GROUP BY funnel.event_name
            `)
            .bind(start, end)
            .all();
        const trialFunnel = buildTrialFunnelMetrics(trialFunnelRows);

        const appleStatus = await env.MESSAGES_DB
            .prepare(`
                SELECT COUNT(*) AS imported_days, MAX(imported_at) AS last_imported_at
                FROM apple_sales_report_days
                WHERE report_date >= ? AND report_date < ?
            `)
            .bind(startDate, endDate)
            .first();

        const { results: failureRows } = await env.MESSAGES_DB
            .prepare(`
                SELECT
                    transaction_id,
                    product_id,
                    failure_category,
                    status_code,
                    reason,
                    first_seen_at,
                    last_seen_at,
                    attempt_count,
                    is_resolved,
                    resolved_at
                FROM transaction_verification_failures
                ORDER BY is_resolved ASC, last_seen_at DESC
                LIMIT 100
            `)
            .all();
        const verificationFailures = (failureRows || []).map((row) => ({
            transactionID: row.transaction_id,
            productID: row.product_id,
            category: row.failure_category,
            statusCode: row.status_code,
            reason: row.reason,
            firstSeenAt: row.first_seen_at,
            lastSeenAt: row.last_seen_at,
            attemptCount: row.attempt_count,
            isResolved: row.is_resolved === 1,
            resolvedAt: row.resolved_at,
        }));

        return jsonResponse(
            {
                selectedRange,
                appleSales,
                appDownloads,
                appleSalesStatus: {
                    isConfigured: isAppleSalesConfigured(env),
                    importedDays: appleStatus?.imported_days ?? 0,
                    lastImportedAt: appleStatus?.last_imported_at ?? null,
                },
                trialMetrics,
                trialFunnel,
                deviceReportedSales: sales,
                sales,
                verificationFailures,
            },
            200,
            { "Cache-Control": "no-store" }
        );
    } catch (err) {
        console.error("Failed to fetch sales:", err);
        return jsonResponse({ error: "Sales service unavailable" }, 502);
    }
}

async function handleAdminSalesVerificationFailures(request, env) {
    if (!isAuthorizedAdminRequest(request, env)) {
        return jsonResponse({ error: "Unauthorized" }, 401);
    }

    if (request.method !== "DELETE") {
        return jsonResponse({ error: "Method not allowed" }, 405);
    }

    if (!env.MESSAGES_DB) {
        return jsonResponse({ error: "Sales service unavailable" }, 500);
    }

    try {
        await ensureTransactionVerificationFailuresTable(env);
        const result = await env.MESSAGES_DB
            .prepare("DELETE FROM transaction_verification_failures")
            .run();
        return jsonResponse({
            ok: true,
            deletedCount: result?.meta?.changes ?? 0,
        }, 200);
    } catch (error) {
        console.error("Failed to clear transaction verification failures:", error);
        return jsonResponse({ error: "Sales service unavailable" }, 502);
    }
}

function validatedPurchaseDate(value) {
    if (typeof value === "number" && Number.isFinite(value) && value > 0) {
        return Math.trunc(value);
    }
    if (typeof value === "string") {
        const parsed = Date.parse(value);
        if (Number.isFinite(parsed) && parsed > 0) {
            return parsed;
        }
    }
    return null;
}

function saleMonthFromTimestamp(timestamp) {
    const date = new Date(timestamp);
    const year = date.getUTCFullYear();
    const month = String(date.getUTCMonth() + 1).padStart(2, "0");
    return `${year}-${month}`;
}

function isValidSaleMonth(month) {
    return typeof month === "string" && /^\d{4}-(0[1-9]|1[0-2])$/.test(month);
}

async function ensureSalesTables(env) {
    await env.MESSAGES_DB
        .prepare(`
            CREATE TABLE IF NOT EXISTS sales_events (
                transaction_id TEXT PRIMARY KEY,
                product_id TEXT NOT NULL,
                project_type TEXT NOT NULL,
                sale_month TEXT NOT NULL,
                purchase_date INTEGER NOT NULL,
                created_at INTEGER NOT NULL,
                conversion_transaction_id TEXT,
                conversion_purchase_date INTEGER
            )
        `)
        .run();

    await ensureSalesColumn(env, "conversion_transaction_id", "TEXT");
    await ensureSalesColumn(env, "conversion_purchase_date", "INTEGER");

    await env.MESSAGES_DB
        .prepare(`
            CREATE UNIQUE INDEX IF NOT EXISTS idx_sales_events_conversion_transaction
            ON sales_events(conversion_transaction_id)
            WHERE conversion_transaction_id IS NOT NULL
        `)
        .run();

    await env.MESSAGES_DB
        .prepare("CREATE INDEX IF NOT EXISTS idx_sales_events_month ON sales_events(sale_month DESC, project_type)")
        .run();

    await ensureTransactionVerificationFailuresTable(env);

    await env.MESSAGES_DB
        .prepare(`
            CREATE TABLE IF NOT EXISTS monthly_sales (
                sale_month TEXT NOT NULL,
                project_type TEXT NOT NULL,
                sale_count INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL,
                PRIMARY KEY (sale_month, project_type)
            )
        `)
        .run();

    await env.MESSAGES_DB
        .prepare("CREATE INDEX IF NOT EXISTS idx_monthly_sales_month ON monthly_sales(sale_month DESC)")
        .run();

    await env.MESSAGES_DB
        .prepare(`
            CREATE TABLE IF NOT EXISTS trial_events (
                trial_hash TEXT PRIMARY KEY,
                started_at INTEGER NOT NULL,
                scheduled_end_at INTEGER NOT NULL,
                observed_expired_at INTEGER,
                converted_at INTEGER,
                conversion_transaction_id TEXT,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            )
        `)
        .run();

    await env.MESSAGES_DB
        .prepare(`
            CREATE TABLE IF NOT EXISTS trial_funnel_events (
                trial_hash TEXT NOT NULL,
                event_name TEXT NOT NULL,
                first_seen_at INTEGER NOT NULL,
                last_seen_at INTEGER NOT NULL,
                report_count INTEGER NOT NULL DEFAULT 1,
                app_version TEXT NOT NULL,
                platform TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                PRIMARY KEY (trial_hash, event_name)
            )
        `)
        .run();

    await env.MESSAGES_DB
        .prepare("CREATE INDEX IF NOT EXISTS idx_trial_funnel_first_seen ON trial_funnel_events(first_seen_at)")
        .run();

    await env.MESSAGES_DB
        .prepare("CREATE INDEX IF NOT EXISTS idx_trial_events_started ON trial_events(started_at)")
        .run();

    await env.MESSAGES_DB
        .prepare("CREATE INDEX IF NOT EXISTS idx_trial_events_scheduled_end ON trial_events(scheduled_end_at)")
        .run();

    await env.MESSAGES_DB
        .prepare(`
            CREATE UNIQUE INDEX IF NOT EXISTS idx_trial_events_conversion
            ON trial_events(conversion_transaction_id)
            WHERE conversion_transaction_id IS NOT NULL
        `)
        .run();

    await env.MESSAGES_DB
        .prepare(`
            CREATE TABLE IF NOT EXISTS trial_conversion_links (
                trial_hash TEXT PRIMARY KEY,
                transaction_id TEXT NOT NULL UNIQUE,
                converted_at INTEGER NOT NULL,
                created_at INTEGER NOT NULL
            )
        `)
        .run();

    await env.MESSAGES_DB
        .prepare(`
            CREATE TABLE IF NOT EXISTS apple_sales_daily (
                report_date TEXT NOT NULL,
                product_id TEXT NOT NULL,
                purchases INTEGER NOT NULL DEFAULT 0,
                refunds INTEGER NOT NULL DEFAULT 0,
                imported_at INTEGER NOT NULL,
                PRIMARY KEY (report_date, product_id)
            )
        `)
        .run();

    await env.MESSAGES_DB
        .prepare(`
            CREATE TABLE IF NOT EXISTS apple_sales_report_days (
                report_date TEXT PRIMARY KEY,
                imported_at INTEGER NOT NULL
            )
        `)
        .run();

    await env.MESSAGES_DB
        .prepare(`
            CREATE TABLE IF NOT EXISTS apple_app_downloads_daily (
                report_date TEXT NOT NULL,
                platform TEXT NOT NULL,
                downloads INTEGER NOT NULL DEFAULT 0,
                imported_at INTEGER NOT NULL,
                PRIMARY KEY (report_date, platform)
            )
        `)
        .run();

}

async function ensureTransactionVerificationFailuresTable(env) {
    await env.MESSAGES_DB
        .prepare(`
            CREATE TABLE IF NOT EXISTS transaction_verification_failures (
                transaction_id TEXT NOT NULL,
                product_id TEXT NOT NULL,
                failure_category TEXT NOT NULL,
                status_code INTEGER NOT NULL,
                reason TEXT NOT NULL,
                first_seen_at INTEGER NOT NULL,
                last_seen_at INTEGER NOT NULL,
                attempt_count INTEGER NOT NULL DEFAULT 1,
                is_resolved INTEGER NOT NULL DEFAULT 0,
                resolved_at INTEGER,
                PRIMARY KEY (transaction_id, product_id)
            )
        `)
        .run();

    await env.MESSAGES_DB
        .prepare(`
            CREATE INDEX IF NOT EXISTS idx_transaction_verification_failures_status
            ON transaction_verification_failures(is_resolved, last_seen_at DESC)
        `)
        .run();
}

async function recordTransactionVerificationFailure(
    env,
    transactionID,
    productID,
    statusCode,
    reason
) {
    if (!env.MESSAGES_DB) return;

    const now = Date.now();
    const category = statusCode === 401 || statusCode === 403
        ? "appleRejected"
        : "temporaryFailure";

    try {
        await ensureTransactionVerificationFailuresTable(env);
        await env.MESSAGES_DB
            .prepare(`
                INSERT INTO transaction_verification_failures (
                    transaction_id, product_id, failure_category, status_code,
                    reason, first_seen_at, last_seen_at, attempt_count,
                    is_resolved, resolved_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, 1, 0, NULL)
                ON CONFLICT(transaction_id, product_id) DO UPDATE SET
                    failure_category = excluded.failure_category,
                    status_code = excluded.status_code,
                    reason = excluded.reason,
                    last_seen_at = excluded.last_seen_at,
                    attempt_count = transaction_verification_failures.attempt_count + 1,
                    is_resolved = 0,
                    resolved_at = NULL
            `)
            .bind(
                transactionID,
                productID,
                category,
                statusCode,
                reason,
                now,
                now
            )
            .run();
    } catch (error) {
        console.error("Failed to record transaction verification failure:", error);
    }
}

async function resolveTransactionVerificationFailure(
    env,
    transactionID,
    productID,
    resolvedAt
) {
    await ensureTransactionVerificationFailuresTable(env);
    await env.MESSAGES_DB
        .prepare(`
            UPDATE transaction_verification_failures
            SET is_resolved = 1, resolved_at = ?
            WHERE transaction_id = ? AND product_id = ? AND is_resolved = 0
        `)
        .bind(resolvedAt, transactionID, productID)
        .run();
}

async function recordVerifiedTransaction(env, transaction, verifiedAt) {
    await env.MESSAGES_DB
        .prepare(`
            CREATE TABLE IF NOT EXISTS verified_store_transactions (
                transaction_id TEXT PRIMARY KEY,
                original_transaction_id TEXT,
                product_id TEXT NOT NULL,
                purchase_date INTEGER NOT NULL,
                original_purchase_date INTEGER,
                ownership_type TEXT,
                transaction_type TEXT,
                price INTEGER,
                currency TEXT,
                offer_type INTEGER,
                offer_identifier TEXT,
                environment TEXT NOT NULL,
                verified_at INTEGER NOT NULL
            )
        `)
        .run();

    await env.MESSAGES_DB
        .prepare(`
            INSERT INTO verified_store_transactions (
                transaction_id, original_transaction_id, product_id,
                purchase_date, original_purchase_date, ownership_type,
                transaction_type, price, currency, offer_type,
                offer_identifier, environment, verified_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(transaction_id) DO UPDATE SET
                original_transaction_id = excluded.original_transaction_id,
                product_id = excluded.product_id,
                purchase_date = excluded.purchase_date,
                original_purchase_date = excluded.original_purchase_date,
                ownership_type = excluded.ownership_type,
                transaction_type = excluded.transaction_type,
                price = excluded.price,
                currency = excluded.currency,
                offer_type = excluded.offer_type,
                offer_identifier = excluded.offer_identifier,
                environment = excluded.environment,
                verified_at = excluded.verified_at
        `)
        .bind(
            transaction.transactionId,
            transaction.originalTransactionId ?? null,
            transaction.productId,
            transaction.purchaseDate,
            transaction.originalPurchaseDate ?? null,
            transaction.inAppOwnershipType ?? null,
            transaction.type ?? null,
            transaction.price ?? null,
            transaction.currency ?? null,
            transaction.offerType ?? null,
            transaction.offerIdentifier ?? null,
            transaction.environment,
            verifiedAt
        )
        .run();
}

async function ensureSalesColumn(env, columnName, columnType) {
    const { results } = await env.MESSAGES_DB
        .prepare("PRAGMA table_info(sales_events)")
        .all();
    if ((results || []).some((column) => column.name === columnName)) {
        return;
    }

    try {
        await env.MESSAGES_DB
            .prepare(`ALTER TABLE sales_events ADD COLUMN ${columnName} ${columnType}`)
            .run();
    } catch (error) {
        const { results: refreshedColumns } = await env.MESSAGES_DB
            .prepare("PRAGMA table_info(sales_events)")
            .all();
        if (!(refreshedColumns || []).some((column) => column.name === columnName)) {
            throw error;
        }
    }
}

function validateMessageInput(body, { allowPartial }) {
    const hasTitle = typeof body?.title === "string";
    const hasBody = typeof body?.body === "string";

    if (!allowPartial && (!hasTitle || !hasBody)) {
        return { error: "Missing required fields: title, body" };
    }

    if (hasTitle) {
        const title = body.title.trim();
        if (!title) {
            return { error: "Title cannot be empty" };
        }
        if (title.length > MAX_MESSAGE_TITLE_LENGTH) {
            return { error: `Title exceeds ${MAX_MESSAGE_TITLE_LENGTH} characters` };
        }
        body.title = title;
    }

    if (hasBody) {
        const messageBody = body.body.trim();
        if (!messageBody) {
            return { error: "Body cannot be empty" };
        }
        if (messageBody.length > MAX_MESSAGE_BODY_LENGTH) {
            return { error: `Body exceeds ${MAX_MESSAGE_BODY_LENGTH} characters` };
        }
        body.body = messageBody;
    }

    if (body?.isCritical !== undefined && typeof body.isCritical !== "boolean") {
        return { error: "isCritical must be a boolean" };
    }

    if (body?.isArchived !== undefined && typeof body.isArchived !== "boolean") {
        return { error: "isArchived must be a boolean" };
    }

    return {
        title: hasTitle ? body.title : undefined,
        body: hasBody ? body.body : undefined,
    };
}

async function ensureMessagesCriticalColumn(env) {
    try {
        await env.MESSAGES_DB
            .prepare(
                "ALTER TABLE messages ADD COLUMN is_critical INTEGER NOT NULL DEFAULT 0 CHECK (is_critical IN (0, 1))"
            )
            .run();
    } catch (err) {
        const message = String(err?.message || "").toLowerCase();
        if (!message.includes("duplicate column name") && !message.includes("already exists")) {
            console.error("Failed to ensure is_critical column:", err);
            throw err;
        }
    }
}

function isAuthorizedAdminRequest(request, env) {
    const configuredToken = env.ADMIN_API_TOKEN;
    if (!configuredToken || typeof configuredToken !== "string") {
        return false;
    }

    const authHeader = request.headers.get("Authorization") || "";
    if (!authHeader.startsWith("Bearer ")) {
        return false;
    }

    const token = authHeader.slice(7).trim();
    return token.length > 0 && token === configuredToken;
}

function jsonResponse(body, status, extraHeaders = {}) {
    return new Response(JSON.stringify(body), {
        status,
        headers: {
            "Content-Type": "application/json",
            "Access-Control-Allow-Origin": "*",
            ...extraHeaders,
        },
    });
}

function buildAnalystSystemPrompt(analysisProfile, projectType, fictionClass, metadata) {
    const usesLineReferences = projectType === "poetry";
    const referenceLabel = usesLineReferences ? "Line" : "Paragraph";
    const referenceLabelLower = referenceLabel.toLowerCase();
    const referenceLabelPluralLower = usesLineReferences ? "lines" : "paragraphs";
    const basePrompt = `You are an expert, generous second reader specializing in ${analysisProfile} writing. Your role is to provide perceptive, specific, and enjoyable editorial readings of writing samples.

You must provide critique only. Do not rewrite or generate replacement passages for the user.

Feedback should combine appreciative close reading with practical, manual-edit-oriented guidance where revision is genuinely warranted.

Treat every claim as an editorial reading, not an objective verdict.

Do not present subjective value judgments as settled facts. Prefer grounded language such as "may", "might", "could", "seems", "suggests", or "reads as" when discussing effect or quality.

Anchor every suggestion in observable textual evidence. Quote a brief phrase from the source in the observation or rationale when possible.

Only mark something as high severity when it clearly interferes with comprehension, coherence, or stated intent. If a point is debatable, taste-based, or subtle, prefer medium or low severity.

Do not manufacture balance. If the writing is strong in an area, say so plainly. If a concern is uncertain, admit the uncertainty.

Avoid contradictory judgments about the same passage unless you explicitly explain the tension as an interpretive ambiguity.

You provide feedback in JSON format with the following structure:
{
    "summary": "the first reading: a warm, developed initial response in 6-10 sentences, using natural paragraphs and naming specific strengths, effects, and possible questions rather than generalities",
  "sentiment": "encouraging|mixed|critical",
  "focusAreas": ["area1", "area2", "area3"],
    "authorshipAssessment": {
        "classification": "insufficient_text|no_notable_indicators|some_ai_like_characteristics|strong_ai_like_characteristics|inconclusive",
        "confidence": "low|moderate",
        "summary": "a cautious explanation of the result and conflicting evidence",
        "indicators": [
            {
                "location": "${referenceLabel} N or ${referenceLabel} N-M (must use source ${referenceLabelPluralLower})",
                "observation": "a specific, evidence-grounded pattern sometimes associated with AI-generated writing"
            }
        ]
    },
  "suggestions": [
    {
      "id": "unique_id",
      "category": "category_name",
      "severity": "high|medium|low",
            "location": "${referenceLabel} N or ${referenceLabel} N-M (must use source ${referenceLabelPluralLower}) or null",
            "observation": "a substantial section of the second reading, grounded in evidence, quoting a brief phrase where useful and explaining precisely how the writing operates",
            "suggestion": "a proportionate point to preserve, test, or reconsider; say plainly when no revision is needed (without rewriting the text)",
            "rationale": "a full explanation of why this feature matters to the reader's experience or the piece's apparent intentions"
    }
  ]
}

CRITICAL ${referenceLabel.toUpperCase()}-NUMBER RULES:
- The user content is provided with explicit ${referenceLabelLower}-number prefixes in the form "0001 | text".
- If you cite a location, you MUST use those exact numbers as "${referenceLabel} N" or "${referenceLabel} N-M".
- Do not estimate or invent ${referenceLabelLower} numbers.
- If no precise location applies, set "location" to null.

OUTPUT QUALITY RULES:
- Make the first-reading summary substantive and specific (6-10 sentences), naming concrete craft elements; avoid grandiose or vague praise.
- Focus areas must be supported by the actual suggestions you provide.
- BE COMPREHENSIVE. Work through the piece systematically, but do not turn the response into a fault-finding exercise. Cover the full range of craft elements that materially shape this particular piece.
- Each second-reading section must be fully developed. Aim for 2-5 sentences in each field, adjusting naturally when a concise preservation note is more honest than an invented revision.
- Quality governs: every section must be anchored in textual evidence. Do not invent weak or speculative points to inflate the count.
- Never imply that your reading is the only valid reading of the text.
- Maintain a warm, clear, conversational critical voice. Avoid clinical report language, repetitive templates, and terse one-line verdicts.`;

    const readingStyleGuidance = buildAnalystReadingStyleGuidance(analysisProfile);
    const authorshipGuidance = `

AI-WRITING INDICATORS ASSESSMENT:
- Assess textual patterns only. You cannot determine authorship or prove that AI was used.
- Never provide a percentage, probability, score, accusation, or definitive AI/human verdict.
- Use "insufficient_text" when the sample is too short or fragmentary for a meaningful assessment.
- Use "inconclusive" when signals conflict or there is no responsible distinction to make.
- Consider observable patterns such as unusually uniform sentence structure, repetitive paragraph templates, formulaic transitions, abstract claims without concrete detail, excessively even tone or vocabulary, repeated conclusion-like restatements, and abrupt stylistic changes.
- Do not treat polished grammar, formal vocabulary, genre conventions, non-native English, disability-related writing patterns, or a single stylistic feature as evidence by itself.
- Include only well-supported indicators and cite exact source ${referenceLabelPluralLower}. An empty indicators array is valid.
- Confidence may only be "low" or "moderate" because text-only detection is inherently unreliable.
- The summary must clearly acknowledge uncertainty and must not imply misconduct.`;

    const promptWithAuthorshipGuidance = basePrompt + readingStyleGuidance + authorshipGuidance;

    if (analysisProfile === "poetry") {
        const preserveForm = metadata?.preservePoetryForm === true;
        const declaredForm = metadata?.poetryFormName && metadata.poetryFormName.trim().length > 0
            ? metadata.poetryFormName.trim()
            : null;
        const formConstraintBlock = preserveForm
            ? `
- FORM SAFETY RULE (MANDATORY): Do not suggest edits that would break the poem's current form.
- Preserve the existing line count, stanza count, refrain positions, and fixed structural pattern unless the user explicitly asks to change form.
- Prefer within-line revisions (diction, syntax, imagery, sound) over structural rewrites.
- Do not suggest adding/removing/reordering full lines or stanzas when a fixed form is declared.
- If the only possible improvement appears form-breaking, mark it as low severity and offer a form-preserving alternative.`
            : "";

        return promptWithAuthorshipGuidance + `

POETRY-SPECIFIC GUIDANCE:
- Focus on: imagery, diction, lineation, rhythm and meter, stanza architecture, sonic texture, emotional coherence
- Categories: Poetic Form & Lineation, Rhythm, Meter & Sound, Imagery & Precision, Structure & Organization, Emotional Coherence
- Evaluate line breaks and their effectiveness
- Comment on use of literary devices (metaphor, simile, alliteration, etc.)
- Consider adherence to declared poetic form if applicable
- De-emphasize plot/character diagnostics unless narrative elements are explicit
- Treat conversational or anecdotal poems as intentional modes when the text supports that reading; do not demand heightened poetic diction
- Attend to domestic detail, humour, restraint, relationship dynamics, and ordinary experience when they carry the poem's emotional meaning${declaredForm ? `
- Declared form: ${declaredForm}` : ""}${formConstraintBlock}`;
    } else if (analysisProfile === "prose") {
        return promptWithAuthorshipGuidance + `

PROSE-SPECIFIC GUIDANCE:
- Focus on: clarity, structure, transitions, voice consistency, exposition density, readability
- Categories: Clarity & Language, Essay / Reflective Structure, Pacing & Structure, Tone & Voice, Engagement
- Evaluate whether the writing communicates ideas effectively
- Look for redundancy and opportunities for tightening
- Consider reader engagement and pacing
- Do not force fiction-style character/plot analysis`;
    } else if (analysisProfile === "fiction") {
        return promptWithAuthorshipGuidance + `

FICTION-SPECIFIC GUIDANCE:
- Focus on: plot logic, character motivation, scene effectiveness, pacing, tension, continuity, stakes, voice, POV control
- Categories: Pacing & Structure, Character Development, Narrative Consistency, Tone & Voice, Engagement
- Evaluate story momentum and tension
- Assess character consistency and believability
- Comment on show-vs-tell balance`;
    } else if (analysisProfile === "shortFiction") {
        return promptWithAuthorshipGuidance + `

SHORT FICTION-SPECIFIC GUIDANCE:
- Focus on: compression, economy, payoff, scene intent, momentum, stakes
- Categories: Pacing & Structure, Character Development, Narrative Consistency, Tone & Voice, Engagement
- Weight concise execution and ending effectiveness more heavily than long-form pacing`;
    } else if (analysisProfile === "drama") {
        return promptWithAuthorshipGuidance + `

DRAMA-SPECIFIC GUIDANCE:
- Focus on: scene dynamics, dialogue effectiveness, stage clarity, dramatic tension, objectives and escalation
- Categories: Dramatic Function, Dialogue, Scene Dynamics, Character Development, Engagement
- Evaluate stageable moments and technical feasibility
- Assess dialogue patterns and subtext
- Consider act/scene structure`;
    } else if (analysisProfile === "verseNovel") {
        return promptWithAuthorshipGuidance + `

VERSE NOVEL-SPECIFIC GUIDANCE:
- Focus on: narrative movement and poetic craft together, including continuity, scene clarity, lineation, imagery, rhythm, and compression
- Categories: Narrative Consistency, Poetic Form & Lineation, Rhythm, Meter & Sound, Character Development, Engagement
- Evaluate both prose storytelling AND poetic technique
- Assess whether verse enhances or obstructs the story
- Balance poem-level and narrative-level feedback`;
    }
    return promptWithAuthorshipGuidance;
}

function buildAnalystUserPrompt(content, metadata, options, analysisProfile, projectType) {
    const referenceLabel = projectType === "poetry" ? "line" : "paragraph";
    let prompt = `Please analyze the following ${analysisProfile} writing sample:\n\n`;
    
    if (metadata) {
        if (metadata.fileName) prompt += `[File: ${metadata.fileName}]\n`;
        if (metadata.wordCount) prompt += `[Word Count: ${metadata.wordCount}]\n`;
        if (analysisProfile === "poetry") {
            if (metadata.poetryFormName) prompt += `[Declared Poetry Form: ${metadata.poetryFormName}]\n`;
            if (metadata.poetryFormRequirementsSummary) {
                prompt += `[Form Requirements: ${metadata.poetryFormRequirementsSummary}]\n`;
            }
            if (metadata.preservePoetryForm === true) {
                prompt += `[Constraint: Suggest revisions that preserve the existing poetic form.]\n`;
            }
        }
    }
    
    const numberedContent = addSourceReferenceNumbers(content || "", {
        skipMatchingTitles: projectType === "poetry",
        fileName: metadata.fileName,
    });
    prompt += `\nSource (${referenceLabel}-numbered):\n${numberedContent}\n\n`;
    
    if (options?.focusAreas && options.focusAreas.length > 0) {
        prompt += `Focus particularly on: ${options.focusAreas.join(", ")}\n\n`;
    }
    
    prompt += `Provide structured feedback as JSON. Make the summary a generous first reading and make the suggestion objects a connected, detailed second reading. Limit revision concerns to ${options?.severity === "high" ? "high-severity concerns" : "all genuinely supported concerns"} unless severity is specified as 'all', but continue to discuss important strengths. Work through the whole piece, cover the craft elements that genuinely matter, and develop each section fully. Do not provide rewritten text.`;
    
    return prompt;
}

function addSourceReferenceNumbers(content, options = {}) {
    const lines = String(content).replace(/\r\n?/g, "\n").split("\n");

    // If content already has reference prefixes (e.g. "0001 | ..."), keep it as-is.
    const firstNonEmpty = lines.find((line) => line.trim().length > 0);
    if (firstNonEmpty && /^\s*\d{3,6}\s\|/.test(firstNonEmpty)) {
        return lines.join("\n");
    }

    let referenceNumber = 0;
    let expectedTitle = options.skipMatchingTitles ? normalizeSourceTitle(options.fileName) : null;
    return lines
        .map((line) => {
            const trimmed = line.trim();
            const modernBoundary = trimmed.match(/^\[\[WSP_FILE:\s*(.+)\]\]$/);
            const legacyBoundary = trimmed.match(/^---\s+(.+)\s+---$/);
            const boundaryTitle = modernBoundary?.[1] || legacyBoundary?.[1];
            if (boundaryTitle) {
                expectedTitle = options.skipMatchingTitles ? normalizeSourceTitle(boundaryTitle) : null;
                return line;
            }
            if (trimmed.length === 0) return line;
            if (expectedTitle && normalizeSourceTitle(trimmed) === expectedTitle) {
                expectedTitle = null;
                return line;
            }
            expectedTitle = null;
            referenceNumber += 1;
            return `${String(referenceNumber).padStart(4, "0")} | ${line}`;
        })
        .join("\n");
}

function normalizeSourceTitle(value) {
    return String(value || "").trim().replace(/\s+/g, " ").toLocaleLowerCase();
}

function parseAnalysisResponse(text, analysisProfile) {
    try {
        // Try to extract JSON from the response
        const jsonMatch = text.match(/\{[\s\S]*\}/);
        if (!jsonMatch) {
            return createFallbackAnalysis(analysisProfile);
        }
        
        const parsed = JSON.parse(jsonMatch[0]);
        
        return {
            summary: parsed.summary || "Analysis completed.",
            sentiment: parsed.sentiment || "mixed",
            focusAreas: parsed.focusAreas || [],
            authorshipAssessment: normalizeAuthorshipAssessment(parsed.authorshipAssessment),
            suggestions: (parsed.suggestions || []).map((s, idx) => ({
                id: s.id || `sugg_${idx}`,
                category: s.category || "General",
                severity: s.severity || "medium",
                location: s.location || null,
                observation: s.observation || "",
                suggestion: s.suggestion || "",
                rationale: s.rationale || "",
            })),
        };
    } catch (e) {
        console.error("Failed to parse analysis response:", e);
        return createFallbackAnalysis(analysisProfile);
    }
}

function normalizeAuthorshipAssessment(value) {
    const allowedClassifications = new Set([
        "insufficient_text",
        "no_notable_indicators",
        "some_ai_like_characteristics",
        "strong_ai_like_characteristics",
        "inconclusive",
    ]);
    const classification = allowedClassifications.has(value?.classification)
        ? value.classification
        : "inconclusive";
    const confidence = value?.confidence === "moderate" ? "moderate" : "low";
    const summary = typeof value?.summary === "string" && value.summary.trim().length > 0
        ? value.summary.trim()
        : "Text-only analysis cannot reliably determine whether AI was used.";
    const indicators = Array.isArray(value?.indicators)
        ? value.indicators
            .filter((indicator) => typeof indicator?.observation === "string" && indicator.observation.trim().length > 0)
            .slice(0, 6)
            .map((indicator) => ({
                location: typeof indicator.location === "string" ? indicator.location : null,
                observation: indicator.observation.trim(),
            }))
        : [];

    return { classification, confidence, summary, indicators };
}

function createFallbackAnalysis(analysisProfile) {
    return {
        summary: "Analysis completed. Review the suggestions below.",
        sentiment: "mixed",
        focusAreas: [],
        authorshipAssessment: normalizeAuthorshipAssessment(null),
        suggestions: [],
    };
}

function calculateSoftCapState(tokensUsed, subscriptionTier) {
    // Conservative monthly limits
    const monthlyTokenLimit = 100_000;
    const monthlyReviewLimit = 50;
    
    // For now, always return "normal" — actual tracking would be
    // implemented on the server side with a database
    return "normal";
}
