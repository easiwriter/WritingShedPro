import assert from "node:assert/strict";
import test from "node:test";
import {
    createChatCompletionBody,
    DEFAULT_LLM_MODEL,
    resolveLLMModel,
} from "../src/llm-config.mjs";

test("uses GPT-6 Luna by default and supports an environment override", () => {
    assert.equal(DEFAULT_LLM_MODEL, "gpt-6-luna");
    assert.equal(resolveLLMModel({}), "gpt-6-luna");
    assert.equal(resolveLLMModel({ LLM_MODEL: " gpt-6.2-sol " }), "gpt-6.2-sol");
});

test("builds a GPT-6-compatible Chat Completions request", () => {
    const body = createChatCompletionBody({
        model: "gpt-6-luna",
        maxCompletionTokens: 7000,
        temperature: 0,
        responseFormat: { type: "json_object" },
        messages: [{ role: "user", content: "Return JSON." }],
    });

    assert.deepEqual(body, {
        model: "gpt-6-luna",
        reasoning_effort: "none",
        max_completion_tokens: 7000,
        temperature: 0,
        messages: [{ role: "user", content: "Return JSON." }],
        response_format: { type: "json_object" },
    });
    assert.equal("max_tokens" in body, false);
    assert.equal("seed" in body, false);
});
