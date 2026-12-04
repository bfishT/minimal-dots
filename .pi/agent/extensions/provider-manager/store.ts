/**
 * models.json read/write helpers + model discovery for the provider-manager extension.
 */

import { copyFileSync, existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";

export type ApiType = "openai-completions" | "openai-responses" | "anthropic-messages";

export interface ModelEntry {
	id: string;
	name?: string;
	reasoning?: boolean;
	input?: ("text" | "image")[];
	contextWindow?: number;
	maxTokens?: number;
	[k: string]: unknown;
}

export interface ProviderEntry {
	name?: string;
	baseUrl?: string;
	api?: string;
	apiKey?: string;
	compat?: Record<string, unknown>;
	models?: ModelEntry[];
	[k: string]: unknown;
}

export interface ModelsConfig {
	providers: Record<string, ProviderEntry>;
	[k: string]: unknown;
}

export interface ModelPreset {
	key: string;
	reasoning: boolean;
	input: ("text" | "image")[];
	contextWindow: number;
	maxTokens: number;
}

export const DEFAULT_PRESET: ModelPreset = {
	key: "generic",
	reasoning: true,
	input: ["text", "image"],
	contextWindow: 200000,
	maxTokens: 32768,
};

export const API_LABELS: Record<ApiType, string> = {
	"openai-completions": "OpenAI Chat Completions (/chat/completions)",
	"openai-responses": "OpenAI Responses (/responses)",
	"anthropic-messages": "Anthropic Messages (/v1/messages)",
};

// ---------------------------------------------------------------- models.json

export function modelsJsonPath(agentDir: string): string {
	return join(agentDir, "models.json");
}

export function emptyConfig(): ModelsConfig {
	return { providers: {} };
}

/** Read models.json. Returns an empty config when the file is missing. Throws on invalid JSON. */
export function readConfig(path: string): ModelsConfig {
	if (!existsSync(path)) return emptyConfig();
	const raw = readFileSync(path, "utf-8").trim();
	if (!raw) return emptyConfig();
	const parsed = JSON.parse(raw) as ModelsConfig;
	if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
		throw new Error(`${path} 顶层不是 JSON 对象`);
	}
	if (!parsed.providers || typeof parsed.providers !== "object") parsed.providers = {};
	return parsed;
}

function timestamp(): string {
	const d = new Date();
	const p = (n: number) => String(n).padStart(2, "0");
	return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}${String(d.getMilliseconds()).padStart(3, "0")}`;
}

/** Write models.json atomically, keeping a timestamped backup of the previous file. */
export function writeConfig(path: string, config: ModelsConfig): string | undefined {
	mkdirSync(dirname(path), { recursive: true });
	let backup: string | undefined;
	if (existsSync(path)) {
		backup = `${path}.bak.${timestamp()}`;
		copyFileSync(path, backup);
	}
	const tmp = `${path}.tmp`;
	writeFileSync(tmp, `${JSON.stringify(config, null, 2)}\n`, "utf-8");
	renameSync(tmp, path);
	return backup;
}

export function modelCount(entry: ProviderEntry | undefined): number {
	return Array.isArray(entry?.models) ? entry.models.length : 0;
}

/** Insert or update a provider, merging model lists by id. */
export function upsertProvider(
	config: ModelsConfig,
	name: string,
	entry: ProviderEntry,
	options: { merge?: boolean } = {},
): { added: string[]; kept: number } {
	const existing = config.providers[name];
	const models = Array.isArray(entry.models) ? entry.models : [];
	if (!existing) {
		config.providers[name] = { ...entry, models: dedupeModels(models) };
		return { added: models.map((m) => m.id), kept: 0 };
	}

	const previous = Array.isArray(existing.models) ? existing.models : [];
	const byId = new Map<string, ModelEntry>();
	if (options.merge) {
		for (const m of previous) if (m?.id) byId.set(m.id, m);
	}
	const added: string[] = [];
	let kept = 0;
	for (const m of models) {
		if (!m?.id) continue;
		if (byId.has(m.id)) {
			kept++;
			byId.set(m.id, { ...byId.get(m.id), ...m });
		} else {
			added.push(m.id);
			byId.set(m.id, m);
		}
	}
	config.providers[name] = { ...existing, ...entry, models: dedupeModels([...byId.values()]) };
	return { added, kept };
}

/** Drop a provider entirely. Returns true when it existed. */
export function removeProvider(config: ModelsConfig, name: string): boolean {
	if (!config.providers[name]) return false;
	delete config.providers[name];
	return true;
}

/** Remove specific models. Returns the removed ids and what is left. */
export function removeModels(
	config: ModelsConfig,
	name: string,
	ids: string[],
): { removed: string[]; remaining: number; providerMissing: boolean } {
	const entry = config.providers[name];
	if (!entry) return { removed: [], remaining: 0, providerMissing: true };
	const drop = new Set(ids);
	const before = Array.isArray(entry.models) ? entry.models : [];
	const kept = before.filter((m) => !drop.has(m.id));
	const removed = before.filter((m) => drop.has(m.id)).map((m) => m.id);
	entry.models = kept;
	return { removed, remaining: kept.length, providerMissing: false };
}

function dedupeModels(models: ModelEntry[]): ModelEntry[] {
	const byId = new Map<string, ModelEntry>();
	for (const m of models) if (m?.id) byId.set(m.id, m);
	return [...byId.values()];
}

// ------------------------------------------------------------------- naming

/** Turn "https://api.ilovetoken.top/v1" into "ilovetoken". */
export function guessProviderName(baseUrl: string): string {
	let host = "";
	try {
		host = new URL(baseUrl).hostname.toLowerCase();
	} catch {
		return "custom";
	}
	let labels = host.split(".").filter(Boolean);
	if (labels[0] === "api" || labels[0] === "www" || labels[0] === "openai") labels = labels.slice(1);
	const host_ = labels.join(".").replace(/[^a-z0-9.-]/g, "");
	const candidate = labels.length > 1 ? labels[0] : host_;
	return (candidate || "custom").replace(/[^a-z0-9_-]/g, "-").replace(/^-+|-+$/g, "") || "custom";
}

export function isValidProviderName(name: string): boolean {
	return /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(name);
}

const ACRONYMS = new Set(["gpt", "glm", "kimi", "qwen", "claude", "grok", "api", "ai", "llm", "moe", "vl", "tts", "ocr", "minimax"]);

/** "gpt-6.1-sol" -> "GPT 6.1 Sol". Cosmetic only. */
export function prettyModelName(id: string): string {
	const parts = id.split(/[-_/]/).filter(Boolean);
	return parts
		.map((part) => {
			const lower = part.toLowerCase();
			if (ACRONYMS.has(lower)) return lower.toUpperCase();
			if (/^o\d/.test(lower)) return lower;
			if (/^\d/.test(part)) return part;
			return part.charAt(0).toUpperCase() + part.slice(1);
		})
		.join(" ");
}

export function buildModelEntry(
	id: string,
	preset: ModelPreset,
	meta?: { name?: string; contextWindow?: number },
): ModelEntry {
	const entry: ModelEntry = {
		id,
		name: meta?.name?.trim() ? meta.name.trim() : prettyModelName(id),
		reasoning: preset.reasoning,
		input: [...preset.input],
		contextWindow: meta?.contextWindow && meta.contextWindow > 0 ? meta.contextWindow : preset.contextWindow,
		maxTokens: preset.maxTokens,
	};
	return entry;
}

// ------------------------------------------------------------- model fetch

export interface FetchModelsOptions {
	baseUrl: string;
	api: ApiType;
	apiKey?: string;
	signal?: AbortSignal;
	timeoutMs?: number;
}

export interface FetchModelsResult {
	ok: boolean;
	items: { id: string; name?: string; contextWindow?: number; endpointTypes?: string[] }[];
	url?: string;
	error?: string;
}

/**
 * Derive the provider base URL from the /models URL that actually worked.
 * A relay may answer on /v1/models while rejecting /models, so the entered base
 * cannot be trusted. Anthropic base URLs must NOT contain /v1 because Pi appends
 * /v1/messages itself.
 */
export function baseUrlFromModelsUrl(modelsUrl: string, api: ApiType): string {
	let url = modelsUrl.trim().replace(/\/+$/, "");
	url = url.replace(/\/models$/, "");
	if (api === "anthropic-messages") url = url.replace(/\/v1$/, "");
	return url.replace(/\/+$/, "");
}

/** Map a relay's advertised endpoint types (e.g. "openai-response") to Pi API ids. */
export function apiFromEndpointTypes(types: string[]): ApiType[] {
	const map: Record<string, ApiType> = {
		openai: "openai-completions",
		"openai-chat": "openai-completions",
		"openai-completions": "openai-completions",
		"openai-response": "openai-responses",
		"openai-responses": "openai-responses",
		anthropic: "anthropic-messages",
		"anthropic-messages": "anthropic-messages",
	};
	const out = new Set<ApiType>();
	for (const type of types) {
		const api = map[String(type).toLowerCase()];
		if (api) out.add(api);
	}
	return [...out];
}

export function modelsEndpointCandidates(baseUrl: string, api: ApiType): string[] {
	const base = baseUrl.trim().replace(/\/+$/, "");
	if (!base) return [];
	const stripV1 = base.replace(/\/v1$/, "");
	if (api === "anthropic-messages") {
		return [...new Set([`${stripV1}/v1/models`, `${base}/models`])];
	}
	return [...new Set([`${base}/models`, `${stripV1}/v1/models`])];
}

function extractList(json: unknown): any[] {
	if (Array.isArray(json)) return json;
	if (!json || typeof json !== "object") return [];
	const obj = json as Record<string, any>;
	for (const key of ["data", "models", "items", "result", "results"]) {
		if (Array.isArray(obj[key])) return obj[key];
	}
	if (obj.data && Array.isArray(obj.data.models)) return obj.data.models;
	return [];
}

function asContextWindow(item: Record<string, any>): number | undefined {
	const raw =
		item.context_length ??
		item.context_window ??
		item.contextWindow ??
		item.max_context_length ??
		item.max_model_len ??
		item.max_input_tokens ??
		item.input_token_limit ??
		item.top_provider?.context_length;
	const n = typeof raw === "string" ? Number.parseInt(raw, 10) : raw;
	return typeof n === "number" && Number.isFinite(n) && n > 0 ? Math.floor(n) : undefined;
}

function extractItems(json: unknown): { id: string; name?: string; contextWindow?: number; endpointTypes?: string[] }[] {
	const seen = new Set<string>();
	const out: { id: string; name?: string; contextWindow?: number; endpointTypes?: string[] }[] = [];
	for (const raw of extractList(json)) {
		let id: string | undefined;
		let name: string | undefined;
		let contextWindow: number | undefined;
		let endpointTypes: string[] | undefined;
		if (typeof raw === "string") {
			id = raw;
		} else if (raw && typeof raw === "object") {
			const item = raw as Record<string, any>;
			const candidate = item.id ?? item.model ?? item.name ?? item.slug;
			if (typeof candidate === "string") id = candidate;
			if (typeof item.display_name === "string") name = item.display_name;
			else if (typeof item.name === "string" && id && item.name !== id) name = item.name;
			contextWindow = asContextWindow(item);
			const types = item.supported_endpoint_types ?? item.supported_endpoints ?? item.endpoint_types;
			if (Array.isArray(types)) {
				endpointTypes = types.filter((t: unknown): t is string => typeof t === "string");
			}
		}
		const trimmed = id?.trim();
		if (!trimmed || seen.has(trimmed)) continue;
		seen.add(trimmed);
		out.push({ id: trimmed, name, contextWindow, endpointTypes });
	}
	return out.sort((a, b) => a.id.localeCompare(b.id));
}

function authHeaders(api: ApiType, apiKey?: string): Record<string, string> {
	const headers: Record<string, string> = { accept: "application/json" };
	const key = apiKey?.trim();
	if (!key) return headers;
	headers.authorization = `Bearer ${key}`;
	if (api === "anthropic-messages") {
		headers["x-api-key"] = key;
		headers["anthropic-version"] = "2023-06-01";
	}
	return headers;
}

/** GET a /models endpoint and normalize whatever shape comes back. */
export async function fetchModels(options: FetchModelsOptions): Promise<FetchModelsResult> {
	const timeoutMs = options.timeoutMs ?? 20000;
	const urls = modelsEndpointCandidates(options.baseUrl, options.api);
	if (urls.length === 0) return { ok: false, items: [], error: "base URL 为空" };

	const errors: string[] = [];
	for (const url of urls) {
		const controller = new AbortController();
		const timer = setTimeout(() => controller.abort(), timeoutMs);
		const onAbort = () => controller.abort();
		options.signal?.addEventListener("abort", onAbort, { once: true });
		try {
			const res = await fetch(url, {
				method: "GET",
				headers: authHeaders(options.api, options.apiKey),
				signal: controller.signal,
			});
			const text = await res.text();
			if (!res.ok) {
				errors.push(`${url} → HTTP ${res.status} ${text.replace(/\s+/g, " ").slice(0, 160)}`);
				continue;
			}
			let json: unknown;
			try {
				json = JSON.parse(text);
			} catch {
				errors.push(`${url} → 返回的不是 JSON: ${text.replace(/\s+/g, " ").slice(0, 120)}`);
				continue;
			}
			const items = extractItems(json);
			if (items.length === 0) {
				errors.push(`${url} → 没有解析到模型 id`);
				continue;
			}
			return { ok: true, items, url };
		} catch (error) {
			const err = error as Error;
			if (options.signal?.aborted) return { ok: false, items: [], error: "已取消" };
			errors.push(`${url} → ${err.name === "AbortError" ? `超时 (${timeoutMs}ms)` : err.message}`);
		} finally {
			clearTimeout(timer);
			options.signal?.removeEventListener("abort", onAbort);
		}
	}
	return { ok: false, items: [], error: errors.join("\n") || "未知错误" };
}
