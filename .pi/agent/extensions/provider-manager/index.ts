/**
 * Provider Manager — add / inspect / remove model channels in ~/.pi/agent/models.json
 *
 * Usage:
 *   /provider                interactive menu
 *   /provider add [baseUrl] [apiKey] [apiType]
 *   /provider list
 *   /provider remove [name]
 *   /add-provider            shortcut for /provider add
 *   /remove-provider         shortcut for /provider remove
 *
 * The add flow asks for base URL + API key, discovers models from the endpoint's
 * /models API, lets you pick which ones to keep (multi-select with live filter),
 * and writes the result to models.json.
 */

import { getAgentDir, type ExtensionAPI, type ExtensionContext } from "@earendil-works/pi-coding-agent";
import { Key, matchesKey, truncateToWidth } from "@earendil-works/pi-tui";
import {
	API_LABELS,
	type ApiType,
	apiFromEndpointTypes,
	baseUrlFromModelsUrl,
	buildModelEntry,
	DEFAULT_PRESET,
	fetchModels,
	guessProviderName,
	isValidProviderName,
	type ModelEntry,
	type ModelPreset,
	modelCount,
	modelsJsonPath,
	type ModelsConfig,
	type ProviderEntry,
	readConfig,
	removeModels,
	removeProvider,
	upsertProvider,
	writeConfig,
} from "./store.ts";

const API_TYPES: ApiType[] = ["openai-completions", "openai-responses", "anthropic-messages"];
const STATUS_KEY = "provider-manager";

interface CapabilityPreset extends ModelPreset {
	label: string;
	description: string;
}

const PRESETS: CapabilityPreset[] = [
	{
		...DEFAULT_PRESET,
		label: "推理 · 图文 · 200K / 32K",
		description: "通用编码模型，支持 thinking 与图片输入",
	},
	{ ...DEFAULT_PRESET, key: "text-reasoning", input: ["text"], label: "推理 · 纯文本 · 200K / 32K", description: "支持 thinking，不接受图片" },
	{
		...DEFAULT_PRESET,
		key: "vision",
		reasoning: false,
		label: "非推理 · 图文 · 200K / 32K",
		description: "普通对话模型，支持图片输入",
	},
	{
		...DEFAULT_PRESET,
		key: "large",
		contextWindow: 1_000_000,
		maxTokens: 131072,
		label: "推理 · 图文 · 1M / 128K",
		description: "长上下文大模型（Gemini / Grok / GPT-5.x 等）",
	},
];

// ------------------------------------------------------------------ helpers

function resolveKeyForFetch(raw?: string): string | undefined {
	if (!raw) return undefined;
	const value = raw.trim();
	if (value.startsWith("$$")) return value.slice(2);
	if (value.startsWith("$")) {
		const name = value.slice(1).replace(/^\{/, "").replace(/\}$/, "");
		return process.env[name];
	}
	if (value.startsWith("!")) return undefined;
	return value;
}

function normalizeBaseUrl(input: string): string {
	let url = input.trim();
	if (!url) return "";
	if (!/^https?:\/\//i.test(url)) url = `https://${url}`;
	return url.replace(/\/+$/, "");
}

function formatCount(n: number): string {
	return n >= 1_000_000 ? `${Math.round(n / 100_000) / 10}M` : n >= 1000 ? `${Math.round(n / 1000)}K` : String(n);
}

function summarize(config: ModelsConfig): string {
	const names = Object.keys(config.providers);
	if (names.length === 0) return "models.json 中还没有任何渠道";
	const lines = names.map((name) => {
		const entry = config.providers[name];
		return `${name.padEnd(18)} ${String(modelCount(entry)).padStart(3)} 个模型  ${entry.api ?? "?"}  ${entry.baseUrl ?? ""}`;
	});
	const total = names.reduce((sum, name) => sum + modelCount(config.providers[name]), 0);
	return `${names.length} 个渠道 / ${total} 个模型\n\n${lines.join("\n")}`;
}

/** Multi-select list with live filtering. Returns selected ids, or null when cancelled. */
async function pickMany(
	ctx: ExtensionContext,
	options: {
		title: string;
		items: { id: string; label?: string; description?: string }[];
		preselected?: string[];
		emptyHint?: string;
	},
): Promise<string[] | null> {
	const all = options.items;
	if (all.length === 0) return [];
	const selected = new Set(options.preselected ?? []);

	if (ctx.mode !== "tui") {
		const how = await ctx.ui.select(options.title, ["全部选择", "手动输入 ID（逗号分隔）", "取消"]);
		if (!how || how === "取消") return null;
		if (how === "全部选择") return all.map((item) => item.id);
		const typed = await ctx.ui.input("模型 ID", "id1, id2, ...");
		if (typed === undefined) return null;
		const wanted = new Set(
			typed
				.split(/[,\s]+/)
				.map((s) => s.trim())
				.filter(Boolean),
		);
		return all.filter((item) => wanted.has(item.id)).map((item) => item.id);
	}

	const result = await ctx.ui.custom<string[] | null>((tui, theme, _kb, done) => {
		let query = "";
		let index = 0;
		let cached: string[] | undefined;
		const rows = 14;

		const visible = () => {
			const q = query.toLowerCase();
			if (!q) return all;
			return all.filter(
				(item) => item.id.toLowerCase().includes(q) || (item.label ?? "").toLowerCase().includes(q),
			);
		};

		const refresh = () => {
			cached = undefined;
			tui.requestRender();
		};

		const handleInput = (data: string) => {
			const list = visible();
			if (matchesKey(data, Key.escape) || matchesKey(data, "ctrl+c")) {
				done(null);
				return;
			}
			if (matchesKey(data, Key.enter)) {
				done([...selected]);
				return;
			}
			if (matchesKey(data, Key.up)) {
				index = Math.max(0, index - 1);
				refresh();
				return;
			}
			if (matchesKey(data, Key.down)) {
				index = list.length === 0 ? 0 : Math.min(list.length - 1, index + 1);
				refresh();
				return;
			}
			if (matchesKey(data, Key.space)) {
				const item = list[index];
				if (item) {
					if (selected.has(item.id)) selected.delete(item.id);
					else selected.add(item.id);
					if (index < list.length - 1) index++;
				}
				refresh();
				return;
			}
			if (matchesKey(data, "ctrl+a")) {
				for (const item of list) selected.add(item.id);
				refresh();
				return;
			}
			if (matchesKey(data, "ctrl+u")) {
				selected.clear();
				refresh();
				return;
			}
			if (matchesKey(data, "backspace")) {
				if (query.length > 0) {
					query = query.slice(0, -1);
					index = 0;
					refresh();
				}
				return;
			}
			if (data.length >= 1 && /^[^\x00-\x1f\x7f]/.test(data) && !data.startsWith("\x1b")) {
				query += data;
				index = 0;
				refresh();
			}
		};

		const render = (width: number): string[] => {
			if (cached) return cached;
			const w = Math.max(1, width);
			const list = visible();
			if (index > list.length - 1) index = Math.max(0, list.length - 1);
			const lines: string[] = [];
			lines.push(theme.fg("accent", "─".repeat(w)));

			const counter = `${selected.size}/${all.length} 已选`;
			const filterInfo = query ? `  ${theme.fg("warning", `过滤: ${query} (${list.length})`)}` : "";
			lines.push(
				truncateToWidth(
					`${theme.fg("accent", theme.bold(options.title))}  ${theme.fg("muted", counter)}${filterInfo}`,
					w,
				),
			);

			const start = Math.max(0, Math.min(index - Math.floor(rows / 2), Math.max(0, list.length - rows)));
			const end = Math.min(list.length, start + rows);
			if (list.length === 0) {
				lines.push(theme.fg("dim", "  (没有匹配的模型)"));
			}
			for (let i = start; i < end; i++) {
				const item = list[i];
				const isCursor = i === index;
				const isChecked = selected.has(item.id);
				const pointer = isCursor ? theme.fg("accent", "> ") : "  ";
				const box = isChecked ? theme.fg("success", "[x] ") : theme.fg("dim", "[ ] ");
				const label = item.label && item.label !== item.id ? `${item.id}  ${theme.fg("dim", item.label)}` : item.id;
				const colour = isCursor ? "accent" : isChecked ? "success" : "text";
				const tail = item.description ? `  ${theme.fg("dim", item.description)}` : "";
				lines.push(truncateToWidth(`${pointer}${box}${theme.fg(colour, label)}${tail}`, w));
			}
			if (list.length > rows) {
				lines.push(theme.fg("dim", `  … ${index + 1}/${list.length}`));
			}
			lines.push(
				truncateToWidth(
					theme.fg("dim", "↑↓ 移动 · space 勾选 · ctrl+a 全选 · ctrl+u 清空"),
					w,
				),
			);
			lines.push(truncateToWidth(theme.fg("dim", "输入文字过滤 · enter 确认 · esc 取消"), w));
			if (options.emptyHint) lines.push(truncateToWidth(theme.fg("dim", `  ${options.emptyHint}`), w));
			lines.push(theme.fg("accent", "─".repeat(w)));
			cached = lines;
			return lines;
		};

		return {
			render,
			invalidate: () => {
				cached = undefined;
			},
			handleInput,
		};
	});

	return result ?? null;
}

async function pickPreset(ctx: ExtensionContext, items: { id: string; contextWindow?: number }[]): Promise<ModelPreset | null> {
	const withMeta = items.filter((item) => item.contextWindow).length;
	const labels = PRESETS.map((p) => `${p.label} — ${p.description}`);
	labels.push("自定义… — 手动设置上下文窗口 / 输出上限 / 推理 / 图像");
	const title =
		withMeta > 0
			? `模型能力预设（${withMeta} 个模型会沿用服务端报告的上下文长度）`
			: "模型能力预设（用于写入 models.json）";

	const choice = await ctx.ui.select(title, labels);
	if (!choice) return null;

	const presetIndex = labels.indexOf(choice);
	if (presetIndex >= 0 && presetIndex < PRESETS.length) {
		const chosen = PRESETS[presetIndex];
		return { key: chosen.key, reasoning: chosen.reasoning, input: [...chosen.input], contextWindow: chosen.contextWindow, maxTokens: chosen.maxTokens };
	}

	const contextRaw = await ctx.ui.input("上下文窗口 (tokens)", "200000");
	if (contextRaw === undefined) return null;
	const maxRaw = await ctx.ui.input("最大输出 (tokens)", "32768");
	if (maxRaw === undefined) return null;
	const reasoning = await ctx.ui.select("是否推理模型？", ["是（支持 thinking 等级）", "否"]);
	if (!reasoning) return null;
	const vision = await ctx.ui.select("是否支持图片输入？", ["否（纯文本）", "是（文本 + 图像）"]);
	if (!vision) return null;

	const contextWindow = Number.parseInt(contextRaw.replace(/[^0-9]/g, ""), 10) || DEFAULT_PRESET.contextWindow;
	const maxTokens = Number.parseInt(maxRaw.replace(/[^0-9]/g, ""), 10) || DEFAULT_PRESET.maxTokens;
	return {
		key: "custom",
		reasoning: reasoning.startsWith("是"),
		input: vision.startsWith("是") ? ["text", "image"] : ["text"],
		contextWindow,
		maxTokens,
	};
}

function defaultCompat(api: ApiType, baseUrl: string): Record<string, unknown> | undefined {
	if (api !== "openai-responses") return undefined;
	try {
		if (new URL(baseUrl).hostname.endsWith("openai.com")) return undefined;
	} catch {
		/* ignore */
	}
	return { supportsStore: false };
}

async function reloadRegistry(ctx: ExtensionContext): Promise<string | undefined> {
	try {
		await ctx.modelRegistry.refresh({ allowNetwork: false });
		return undefined;
	} catch (error) {
		return (error as Error).message;
	}
}

// ---------------------------------------------------------------- add flow

export async function addProvider(ctx: ExtensionContext, pi: ExtensionAPI, args: string): Promise<void> {
	const tokens = args.trim().split(/\s+/).filter(Boolean);
	let baseUrl = tokens[0] ?? "";
	let apiKey = tokens[1] ?? "";
	let apiArg = tokens[2] ?? "";

	if (!baseUrl) {
		const input = await ctx.ui.input("渠道 Base URL", "https://api.example.com/v1");
		if (input === undefined) return;
		baseUrl = input;
	}
	baseUrl = normalizeBaseUrl(baseUrl);
	if (!baseUrl) {
		ctx.ui.notify("Base URL 不能为空", "error");
		return;
	}

	if (!apiKey) {
		const input = await ctx.ui.input("API Key", "sk-...（留空表示不需要鉴权，可用 $ENV_VAR）");
		if (input === undefined) return;
		apiKey = input.trim();
	}

	let api: ApiType;
	const normalisedApi = apiArg.trim() as ApiType;
	if (API_TYPES.includes(normalisedApi)) {
		api = normalisedApi;
	} else {
		const choice = await ctx.ui.select(
			"API 协议",
			API_TYPES.map((type) => `${type} — ${API_LABELS[type]}`),
		);
		if (!choice) return;
		api = API_TYPES.find((type) => choice.startsWith(type)) ?? "openai-completions";
	}

	const suggested = guessProviderName(baseUrl);
	const nameInput = await ctx.ui.input("渠道名称（models.json 中的 provider key）", suggested);
	if (nameInput === undefined) return;
	const name = (nameInput.trim() || suggested).replace(/\s+/g, "-");
	if (!isValidProviderName(name)) {
		ctx.ui.notify(`渠道名 "${name}" 不合法：只能包含字母、数字、点、下划线和短横线`, "error");
		return;
	}

	let config: ModelsConfig;
	try {
		config = readConfig(modelsJsonPath(getAgentDir()));
	} catch (error) {
		ctx.ui.notify(`读取 models.json 失败：${(error as Error).message}`, "error");
		return;
	}

	let merge = false;
	if (config.providers[name]) {
		const action = await ctx.ui.select(`渠道 "${name}" 已存在（${modelCount(config.providers[name])} 个模型）`, [
			"合并：保留已有模型，新增勾选的模型",
			"覆盖：用本次结果替换整个渠道",
			"取消",
		]);
		if (!action || action.startsWith("取消")) return;
		merge = action.startsWith("合并");
	}

	ctx.ui.setStatus(STATUS_KEY, "获取模型列表…");
	const fetched = await fetchModels({ baseUrl, api, apiKey: resolveKeyForFetch(apiKey), signal: ctx.signal });
	ctx.ui.setStatus(STATUS_KEY, undefined);

	let items = fetched.items;
	if (!fetched.ok) {
		ctx.ui.notify(`自动获取模型失败：\n${fetched.error ?? "未知错误"}`, "warning");
		const fallback = await ctx.ui.select("接下来怎么办？", ["手动输入模型 ID", "先保存空渠道（稍后再加模型）", "取消"]);
		if (!fallback || fallback.startsWith("取消")) return;
		if (fallback.startsWith("先保存")) {
			items = [];
		} else {
			const typed = await ctx.ui.input("模型 ID（逗号或空格分隔）", "gpt-4o, qwen-max, deepseek-chat");
			if (typed === undefined) return;
			items = typed
				.split(/[,\s]+/)
				.map((s) => s.trim())
				.filter(Boolean)
				.map((id) => ({ id }));
			if (items.length === 0) return;
		}
	} else {
		ctx.ui.notify(`从 ${fetched.url} 发现 ${fetched.items.length} 个模型`, "info");
	}

	// The endpoint may have answered on a different path than the one typed
	// (/v1/models instead of /models). Save the base that actually works, or Pi
	// would POST to a 404 path later.
	let effectiveBaseUrl = baseUrl;
	if (fetched.ok && fetched.url) {
		effectiveBaseUrl = baseUrlFromModelsUrl(fetched.url, api);
		if (effectiveBaseUrl !== baseUrl) {
			ctx.ui.notify(`base URL 已按可用路径修正：${baseUrl} → ${effectiveBaseUrl}`, "info");
		}
	}

	// Some relays advertise which protocols each model supports; warn early when
	// the chosen protocol is not among them.
	const advertised = new Set<string>();
	for (const item of fetched.items) for (const type of item.endpointTypes ?? []) advertised.add(type);
	const supportedApis = apiFromEndpointTypes([...advertised]);
	if (supportedApis.length > 0 && !supportedApis.includes(api)) {
		ctx.ui.notify(
			`服务端报告的可用协议：${supportedApis.join(", ")}；你选的是 ${api}，若不工作请改用前者`,
			"warning",
		);
	}

	const preset = await pickPreset(ctx, items);
	if (!preset) return;

	let chosen: string[] = [];
	if (items.length > 0) {
		const picked = await pickMany(ctx, {
			title: `选择要加入 "${name}" 的模型`,
			items: items.map((item) => ({
				id: item.id,
				label: item.name,
				description: item.contextWindow ? `${formatCount(item.contextWindow)} ctx` : undefined,
			})),
			preselected: merge ? undefined : items.map((item) => item.id),
			emptyHint: merge ? "enter 直接确认（不新增模型）" : "enter 确认；一个都不勾选将只保存渠道信息",
		});
		if (picked === null) return;
		chosen = picked;
	}

	const models: ModelEntry[] = chosen.map((id) => {
		const meta = items.find((item) => item.id === id);
		return buildModelEntry(id, preset, { name: meta?.name, contextWindow: meta?.contextWindow });
	});

	const entry: ProviderEntry = {
		baseUrl: effectiveBaseUrl,
		api,
		models,
	};
	// A keyless endpoint still needs a placeholder credential, otherwise Pi hides
	// the provider's models from /model.
	entry.apiKey = apiKey || "none";
	const compat = defaultCompat(api, baseUrl);
	if (compat) entry.compat = compat;

	const path = modelsJsonPath(getAgentDir());
	const result = upsertProvider(config, name, entry, { merge });
	let backup: string | undefined;
	try {
		backup = writeConfig(path, config);
	} catch (error) {
		ctx.ui.notify(`写入 models.json 失败：${(error as Error).message}`, "error");
		return;
	}
	const reloadError = await reloadRegistry(ctx);
	const added = result.added.filter(Boolean);
	const parts = [`渠道 "${name}" 已保存到 ${path}`];
	if (!apiKey) parts.push("API Key 留空，已写入占位值 none（无鉴权端点用）");
	if (added.length > 0) parts.push(`新增 ${added.length} 个模型`);
	if (merge && result.kept > 0) parts.push(`合并 ${result.kept} 个已有模型`);
	if (added.length === 0 && models.length === 0) parts.push("（模型列表为空，可稍后用 /provider 添加）");
	if (backup) parts.push(`备份：${backup}`);
	if (reloadError) parts.push(`重载失败：${reloadError}（运行 /reload 或 /model 重试）`);
	ctx.ui.notify(parts.join("\n"), reloadError ? "warning" : "info");

	if (added.length > 0 && !reloadError) {
		const pick = await ctx.ui.select("切换到新模型？", ["不切换", ...added.slice(0, 30)]);
		if (pick && pick !== "不切换") {
			const model = ctx.modelRegistry.find(name, pick);
			if (model) {
				await pi.setModel(model);
				ctx.ui.notify(`已切换到 ${name}/${pick}`, "info");
			} else {
				ctx.ui.notify(`找不到模型 ${name}/${pick}，运行 /model 手动选择`, "warning");
			}
		}
	}
}

// ------------------------------------------------------------- remove flow

export async function removeProviderFlow(ctx: ExtensionContext, args: string): Promise<void> {
	const path = modelsJsonPath(getAgentDir());
	let config: ModelsConfig;
	try {
		config = readConfig(path);
	} catch (error) {
		ctx.ui.notify(`读取 models.json 失败：${(error as Error).message}`, "error");
		return;
	}
	const names = Object.keys(config.providers);

	if (names.length === 0) {
		ctx.ui.notify("models.json 中还没有任何渠道", "info");
		return;
	}

	let name = args.trim();
	if (!name) {
		const labelToName = new Map<string, string>();
		const labels = names.map((n) => {
			const entry = config.providers[n];
			const label = `${n} — ${modelCount(entry)} 个模型 · ${entry.api ?? "?"}`;
			labelToName.set(label, n);
			return label;
		});
		const choice = await ctx.ui.select("选择渠道", labels);
		if (!choice) return;
		name = labelToName.get(choice) ?? choice;
	}
	if (!config.providers[name]) {
		ctx.ui.notify(`没有名为 "${name}" 的渠道。现有：${names.join(", ")}`, "error");
		return;
	}
	const entry = config.providers[name];

	const action = await ctx.ui.select(`渠道 "${name}" (${modelCount(entry)} 个模型)`, [
		"删除其中的部分模型",
		"删除整个渠道",
		"刷新模型列表（重新拉取并添加）",
		"取消",
	]);
	if (!action || action.startsWith("取消")) return;

	if (action.startsWith("刷新")) {
		await refreshProviderModels(ctx, name, entry);
		return;
	}

	if (action.startsWith("删除整个")) {
		const ok = await ctx.ui.confirm("删除渠道", `确定要从 models.json 删除 "${name}" 及其 ${modelCount(entry)} 个模型吗？`);
		if (!ok) return;
		removeProvider(config, name);
		let backup: string | undefined;
		try {
			backup = writeConfig(path, config);
		} catch (error) {
			ctx.ui.notify(`写入 models.json 失败：${(error as Error).message}`, "error");
			return;
		}
		const reloadError = await reloadRegistry(ctx);
		ctx.ui.notify(
			[`已删除渠道 "${name}"`, backup ? `备份：${backup}` : "", reloadError ? `重载失败：${reloadError}` : ""]
				.filter(Boolean)
				.join("\n"),
			reloadError ? "warning" : "info",
		);
		return;
	}

	// delete some models
	const models = Array.isArray(entry.models) ? entry.models : [];
	if (models.length === 0) {
		ctx.ui.notify(`渠道 "${name}" 里没有模型`, "info");
		return;
	}
	const picked = await pickMany(ctx, {
		title: `选择要从 "${name}" 删除的模型`,
		items: models.map((model) => ({
			id: model.id,
			label: model.name,
			description: model.contextWindow ? `${formatCount(model.contextWindow)} ctx` : undefined,
		})),
		emptyHint: "space 勾选要删除的模型，enter 确认",
	});
	if (picked === null || picked.length === 0) {
		if (picked && picked.length === 0) ctx.ui.notify("没有勾选任何模型，未做修改", "info");
		return;
	}

	const ok = await ctx.ui.confirm("删除模型", `确定删除 ${picked.length} 个模型？\n${picked.slice(0, 20).join("\n")}`);
	if (!ok) return;

	const removal = removeModels(config, name, picked);
	if (removal.remaining === 0) {
		const drop = await ctx.ui.confirm("渠道已空", `"${name}" 里已经没有模型了，要一并删除这个渠道吗？`);
		if (drop) removeProvider(config, name);
	}

	let backup: string | undefined;
	try {
		backup = writeConfig(path, config);
	} catch (error) {
		ctx.ui.notify(`写入 models.json 失败：${(error as Error).message}`, "error");
		return;
	}
	const reloadError = await reloadRegistry(ctx);
	ctx.ui.notify(
		[
			`已从 "${name}" 删除 ${removal.removed.length} 个模型（剩余 ${removal.remaining}）`,
			backup ? `备份：${backup}` : "",
			reloadError ? `重载失败：${reloadError}` : "",
		]
			.filter(Boolean)
			.join("\n"),
		reloadError ? "warning" : "info",
	);
}

async function refreshProviderModels(ctx: ExtensionContext, name: string, entry: ProviderEntry): Promise<void> {
	const baseUrl = entry.baseUrl;
	if (!baseUrl) {
		ctx.ui.notify(`渠道 "${name}" 没有 baseUrl，无法拉取`, "error");
		return;
	}
	const api = (API_TYPES.includes(entry.api as ApiType) ? entry.api : "openai-completions") as ApiType;

	ctx.ui.setStatus(STATUS_KEY, "获取模型列表…");
	const fetched = await fetchModels({ baseUrl, api, apiKey: resolveKeyForFetch(entry.apiKey), signal: ctx.signal });
	ctx.ui.setStatus(STATUS_KEY, undefined);
	if (!fetched.ok) {
		ctx.ui.notify(`获取模型失败：\n${fetched.error ?? "未知错误"}`, "error");
		return;
	}

	const existing = new Set((entry.models ?? []).map((m) => m.id));
	const newItems = fetched.items.filter((item) => !existing.has(item.id));	const knownItems = fetched.items.filter((item) => existing.has(item.id));

	const labels = [
		...(newItems.length > 0 ? [`新增全部 ${newItems.length} 个新模型`] : []),
		"手动勾选",
		...(knownItems.length > 0 ? [`删除 ${knownItems.length} 个服务端已下架的模型`] : []),
		"取消",
	];
	const action = await ctx.ui.select(`刷新 "${name}"（服务端 ${fetched.items.length} 个 / 本地 ${existing.size} 个）`, labels);
	if (!action || action === "取消") return;

	const servedBase = fetched.url ? baseUrlFromModelsUrl(fetched.url, api) : baseUrl;
	if (servedBase !== baseUrl) ctx.ui.notify(`base URL 已按可用路径修正：${baseUrl} → ${servedBase}`, "info");

	const path = modelsJsonPath(getAgentDir());
	let config: ModelsConfig;
	try {
		config = readConfig(path);
	} catch (error) {
		ctx.ui.notify(`读取 models.json 失败：${(error as Error).message}`, "error");
		return;
	}
	const stored = config.providers[name];
	if (stored && servedBase !== baseUrl) {
		stored.baseUrl = servedBase;
		entry.baseUrl = servedBase;
	}

	if (action.startsWith("删除 ")) {
		const gone = knownItems.map((item) => item.id);
		const ok = await ctx.ui.confirm("删除已下架模型", `确定删除本地这些服务端已不存在的模型吗？\n${gone.slice(0, 20).join("\n")}`);
		if (!ok) return;
		removeModels(config, name, gone);
	} else {
		const targets = action.startsWith("新增全部") ? newItems : fetched.items;
		const preset = await pickPreset(ctx, targets);
		if (!preset) return;

		let toAdd: { id: string; name?: string; contextWindow?: number }[];
		if (action.startsWith("新增全部")) {
			toAdd = newItems;
		} else {
			const picked = await pickMany(ctx, {
				title: `选择要加入 "${name}" 的模型（已存在的会更新）`,
				items: fetched.items.map((item) => ({
					id: item.id,
					label: item.name,
					description: item.contextWindow ? `${formatCount(item.contextWindow)} ctx` : undefined,
				})),
				preselected: newItems.map((item) => item.id),
			});
			if (!picked || picked.length === 0) return;
			toAdd = fetched.items.filter((item) => picked.includes(item.id));
		}

		const models = toAdd.map((item) =>
			buildModelEntry(item.id, preset, { name: item.name, contextWindow: item.contextWindow }),
		);
		upsertProvider(config, name, { ...entry, models }, { merge: true });
	}

	await saveAndNotify(ctx, path, config, `已刷新渠道 "${name}"`);
}

async function saveAndNotify(ctx: ExtensionContext, path: string, config: ModelsConfig, message: string): Promise<void> {
	let backup: string | undefined;
	try {
		backup = writeConfig(path, config);
	} catch (error) {
		ctx.ui.notify(`写入 models.json 失败：${(error as Error).message}`, "error");
		return;
	}
	const reloadError = await reloadRegistry(ctx);
	ctx.ui.notify(
		[message, backup ? `备份：${backup}` : "", reloadError ? `重载失败：${reloadError}` : ""].filter(Boolean).join("\n"),
		reloadError ? "warning" : "info",
	);
}

// -------------------------------------------------------------------- entry

export default function providerManager(pi: ExtensionAPI) {
	pi.registerCommand("provider", {
		description: "管理模型渠道：添加 / 列表 / 删除（/provider add|list|remove）",
		handler: async (args, ctx) => {
			const trimmed = args.trim();
			const [sub, ...rest] = trimmed.split(/\s+/);
			const tail = rest.join(" ");
			const command = (sub ?? "").toLowerCase();

			if (command.startsWith("add") || command === "添加" || command === "a") {
				await addProvider(ctx, pi, tail);
				return;
			}
			if (command.startsWith("list") || command === "列表" || command === "ls") {
				let config: ModelsConfig;
				try {
					config = readConfig(modelsJsonPath(getAgentDir()));
				} catch (error) {
					ctx.ui.notify(`读取 models.json 失败：${(error as Error).message}`, "error");
					return;
				}
				ctx.ui.notify(summarize(config), "info");
				return;
			}
			if (command.startsWith("remove") || command.startsWith("del") || command === "删除" || command === "rm") {
				await removeProviderFlow(ctx, tail);
				return;
			}

			const choice = await ctx.ui.select("模型渠道管理", [
				"添加渠道（base URL + API Key，自动获取模型）",
				"查看渠道与模型",
				"删除渠道或模型",
			]);
			if (!choice) return;
			if (choice.startsWith("添加")) await addProvider(ctx, pi, "");
			else if (choice.startsWith("查看")) {
				const config = readConfig(modelsJsonPath(getAgentDir()));
				ctx.ui.notify(summarize(config), "info");
			} else await removeProviderFlow(ctx, "");
		},
	});

	pi.registerCommand("add-provider", {
		description: "添加模型渠道：/add-provider [baseUrl] [apiKey] [apiType]",
		handler: async (args, ctx) => {
			await addProvider(ctx, pi, args);
		},
	});

	pi.registerCommand("remove-provider", {
		description: "删除渠道或渠道中的模型：/remove-provider [name]",
		handler: async (args, ctx) => {
			await removeProviderFlow(ctx, args);
		},
	});
}
