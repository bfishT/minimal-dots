import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import {
	apiFromEndpointTypes,
	baseUrlFromModelsUrl,
	buildModelEntry,
	DEFAULT_PRESET,
	guessProviderName,
	isValidProviderName,
	modelsEndpointCandidates,
	modelCount,
	prettyModelName,
	readConfig,
	removeModels,
	removeProvider,
	upsertProvider,
	writeConfig,
} from "./store.ts";

function tempConfig() {
	const dir = mkdtempSync(join(tmpdir(), "provider-manager-"));
	return join(dir, "models.json");
}

test("readConfig returns empty providers for missing file", () => {
	const config = readConfig(join(tmpdir(), "does-not-exist", "models.json"));
	assert.deepEqual(config, { providers: {} });
});

test("readConfig rejects invalid JSON", () => {
	const path = tempConfig();
	writeFileSync(path, "{ nope");
	assert.throws(() => readConfig(path));
});

test("writeConfig keeps a backup and writes stable JSON", () => {
	const path = tempConfig();
	writeFileSync(path, JSON.stringify({ providers: { a: { models: [{ id: "x" }] } } }, null, 2));
	const config = readConfig(path);
	upsertProvider(config, "b", { baseUrl: "https://b/v1", api: "openai-completions", models: [{ id: "m" }] });
	const backup = writeConfig(path, config);
	assert.ok(backup?.includes("models.json.bak."));
	assert.equal(readConfig(backup!).providers.a.models[0].id, "x");
	assert.ok(readFileSync(path, "utf-8").endsWith("\n"));
	assert.deepEqual(Object.keys(readConfig(path).providers), ["a", "b"]);
});

test("upsertProvider replaces a new provider and dedupes model ids", () => {
	const config: any = { providers: {} };
	const result = upsertProvider(config, "p", { api: "openai-completions", models: [{ id: "a" }, { id: "a" }, { id: "b" }] });
	assert.deepEqual(result.added, ["a", "a", "b"]);
	assert.equal(config.providers.p.models.length, 2);
	assert.equal(modelCount(config.providers.p), 2);
});

test("upsertProvider merges without dropping existing metadata", () => {
	const config: any = {
		providers: { p: { baseUrl: "https://old", api: "openai-completions", compat: { x: 1 }, models: [{ id: "a", name: "Old" }, { id: "b" }] } },
	};
	const result = upsertProvider(
		config,
		"p",
		{ baseUrl: "https://new", api: "openai-responses", models: [{ id: "a", name: "New" }, { id: "c" }] },
		{ merge: true },
	);
	assert.deepEqual(result.added, ["c"]);
	assert.equal(result.kept, 1);
	assert.equal(config.providers.p.baseUrl, "https://new");
	assert.deepEqual(config.providers.p.compat, { x: 1 });
	assert.deepEqual(
		config.providers.p.models.map((m: any) => [m.id, m.name]),
		[
			["a", "New"],
			["b", undefined],
			["c", undefined],
		],
	);
});

test("upsertProvider without merge replaces the model list", () => {
	const config: any = { providers: { p: { models: [{ id: "a" }, { id: "b" }] } } };
	upsertProvider(config, "p", { models: [{ id: "c" }] });
	assert.deepEqual(config.providers.p.models.map((m: any) => m.id), ["c"]);
});

test("removeProvider and removeModels", () => {
	const config: any = { providers: { p: { models: [{ id: "a" }, { id: "b" }] }, q: { models: [] } } };
	assert.equal(removeProvider(config, "missing"), false);
	assert.deepEqual(removeModels(config, "p", ["a"]), { removed: ["a"], remaining: 1, providerMissing: false });
	assert.deepEqual(removeModels(config, "nope", ["a"]), { removed: [], remaining: 0, providerMissing: true });
	assert.equal(removeProvider(config, "p"), true);
	assert.deepEqual(Object.keys(config.providers), ["q"]);
});

test("guessProviderName strips api/www prefixes", () => {
	assert.equal(guessProviderName("https://api.ilovetoken.top/v1"), "ilovetoken");
	assert.equal(guessProviderName("https://www.example.com"), "example");
	assert.equal(guessProviderName("http://localhost:11434/v1"), "localhost");
	assert.equal(guessProviderName("not a url"), "custom");
	assert.equal(guessProviderName("https://API.Example.COM"), "example");
});

test("provider name validation", () => {
	assert.equal(isValidProviderName("my-proxy_1"), true);
	assert.equal(isValidProviderName("-bad"), false);
	assert.equal(isValidProviderName("has space"), false);
});

test("prettyModelName is cosmetic but sane", () => {
	assert.equal(prettyModelName("gpt-6.1-sol"), "GPT 6.1 Sol");
	assert.equal(prettyModelName("deepseek-chat"), "Deepseek Chat");
	assert.equal(prettyModelName("qwen3.8-max"), "Qwen3.8 Max");
});

test("buildModelEntry applies preset, server context and display name", () => {
	const entry = buildModelEntry("gpt-5.2", DEFAULT_PRESET);
	assert.deepEqual(entry.input, ["text", "image"]);
	assert.equal(entry.reasoning, true);
	assert.equal(entry.contextWindow, 200000);
	assert.equal(entry.maxTokens, 32768);
	assert.equal(entry.name, "GPT 5.2");

	const withMeta = buildModelEntry("mystery-model", { ...DEFAULT_PRESET, reasoning: false, input: ["text"] }, {
		name: "Mystery",
		contextWindow: 1_000_000,
	});
	assert.equal(withMeta.name, "Mystery");
	assert.equal(withMeta.contextWindow, 1_000_000);
	assert.equal(withMeta.reasoning, false);
	assert.deepEqual(withMeta.input, ["text"]);
});

test("modelsEndpointCandidates handles /v1 suffixes and anthropic roots", () => {
	assert.deepEqual(modelsEndpointCandidates("https://a.com/v1", "openai-completions"), ["https://a.com/v1/models"]);
	assert.deepEqual(modelsEndpointCandidates("https://a.com/v1/", "openai-completions"), ["https://a.com/v1/models"]);
	assert.deepEqual(modelsEndpointCandidates("https://a.com/", "openai-responses"), ["https://a.com/models", "https://a.com/v1/models"]);
	assert.deepEqual(modelsEndpointCandidates("https://a.com", "anthropic-messages"), ["https://a.com/v1/models", "https://a.com/models"]);
});

test("baseUrlFromModelsUrl keeps the path that actually served /models", () => {
	// relay answers only on /v1/models, user typed the bare host
	assert.equal(baseUrlFromModelsUrl("https://api.omniakey.com/v1/models", "openai-completions"), "https://api.omniakey.com/v1");
	// relay answers on root /models
	assert.equal(baseUrlFromModelsUrl("https://totokens.cc/models", "openai-responses"), "https://totokens.cc");
	assert.equal(baseUrlFromModelsUrl("https://x.com/openai/v1/models", "openai-completions"), "https://x.com/openai/v1");
	// anthropic base must not keep /v1, Pi appends /v1/messages itself
	assert.equal(baseUrlFromModelsUrl("https://api.ilovetoken.top/v1/models", "anthropic-messages"), "https://api.ilovetoken.top");
	assert.equal(baseUrlFromModelsUrl("https://api.ilovetoken.top/models", "anthropic-messages"), "https://api.ilovetoken.top");
});

test("apiFromEndpointTypes maps relay hints", () => {
	assert.deepEqual(apiFromEndpointTypes(["openai", "openai-response", "anthropic", "gemini"]), [
		"openai-completions",
		"openai-responses",
		"anthropic-messages",
	]);
	assert.deepEqual(apiFromEndpointTypes(["gemini", "media-task"]), []);
	assert.deepEqual(apiFromEndpointTypes([]), []);
});
