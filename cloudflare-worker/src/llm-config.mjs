export const DEFAULT_LLM_MODEL = "gpt-6-luna";

export function resolveLLMModel(env = {}) {
    const configuredModel = typeof env.LLM_MODEL === "string" ? env.LLM_MODEL.trim() : "";
    return configuredModel || DEFAULT_LLM_MODEL;
}

export function createChatCompletionBody({
    model,
    maxCompletionTokens,
    temperature,
    responseFormat,
    messages,
}) {
    const body = {
        model,
        reasoning_effort: "none",
        max_completion_tokens: maxCompletionTokens,
        temperature,
        messages,
    };

    if (responseFormat) {
        body.response_format = responseFormat;
    }

    return body;
}
