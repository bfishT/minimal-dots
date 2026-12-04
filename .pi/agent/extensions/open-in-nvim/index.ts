/**
 * Open in Neovim
 *
 * Keeps the Pi TUI visible while opening files in an nvim pane.
 *
 * Setup:
 *   tmux new -s work
 *   # left pane
 *   pi
 *   # right pane
 *   nvim --listen /tmp/nvim-pi-work.sock .
 *
 * Commands:
 *   /open src/foo.ts:42       open a file at a line
 *   /open src/foo.ts:42:7     open a file at a line and column
 *   /follow [on|off]          mirror agent reads into the nvim pane
 *
 * The model also gets an `open_in_nvim` tool.
 */
import { Type } from "@earendil-works/pi-ai";
import { defineTool, type ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { openInNvim, parseTarget } from "./nvim-open-lib.ts";

const STATUS_KEY = "nvim-follow";

const openTool = defineTool({
	name: "open_in_nvim",
	label: "Open in nvim",
	description:
		"Open a file in the user's running Neovim pane, optionally at a line and column. Use when the user asks to open, show, or jump to a file.",
	parameters: Type.Object({
		path: Type.String({ description: "File path, relative to the working directory" }),
		line: Type.Optional(Type.Number({ description: "1-based line number" })),
		column: Type.Optional(Type.Number({ description: "1-based column number" })),
	}),
	async execute(_toolCallId, params, _signal, _onUpdate, ctx) {
		const result = openInNvim({ path: params.path, line: params.line, col: params.column }, ctx.cwd);
		if (!result.ok) throw new Error(result.error);

		const where = params.line ? `:${params.line}${params.column ? `:${params.column}` : ""}` : "";
		return {
			content: [{ type: "text", text: `Opened ${params.path}${where} in nvim` }],
			details: {
				path: params.path,
				line: params.line ?? null,
				column: params.column ?? null,
			},
		};
	},
});

export default function (pi: ExtensionAPI) {
	let follow = false;
	let warned = false;
	let lastRead = "";

	pi.registerTool(openTool);

	pi.registerCommand("open", {
		description: "Open a file in the nvim pane: /open path[:line[:col]]",
		handler: async (args, ctx) => {
			const target = parseTarget(args);
			if (!target) {
				ctx.ui.notify("Usage: /open path[:line[:col]]", "warning");
				return;
			}

			const result = openInNvim(target, ctx.cwd);
			if (!result.ok) {
				ctx.ui.notify(result.error, "error");
				return;
			}

			const where = target.line ? `:${target.line}${target.col ? `:${target.col}` : ""}` : "";
			ctx.ui.notify(`Opened ${target.path}${where} in nvim`, "info");
		},
	});

	pi.registerCommand("follow", {
		description: "Mirror agent file reads into the nvim pane: /follow [on|off]",
		handler: async (args, ctx) => {
			const arg = args.trim().toLowerCase();
			follow = arg === "on" ? true : arg === "off" ? false : !follow;
			warned = false;
			lastRead = "";

			if (ctx.hasUI) {
				ctx.ui.setStatus(STATUS_KEY, follow ? "nvim follow" : undefined);
				ctx.ui.notify(`nvim follow ${follow ? "on" : "off"}`, "info");
			}
		},
	});

	// Follow mode: show the file the agent is reading, without opening any UI.
	pi.on("tool_call", async (event, ctx) => {
		if (!follow || event.toolName !== "read") return;

		const input = event.input as { path?: unknown; file_path?: unknown; offset?: unknown };
		const path = typeof input.path === "string" ? input.path : typeof input.file_path === "string" ? input.file_path : undefined;
		if (!path) return;

		const line = typeof input.offset === "number" && input.offset > 0 ? input.offset : undefined;
		const key = `${path}:${line ?? ""}`;
		if (key === lastRead) return;
		lastRead = key;

		const result = openInNvim({ path, line }, ctx.cwd);
		if (!result.ok) {
			if (!warned && ctx.hasUI) {
				warned = true;
				ctx.ui.notify(`nvim follow: ${result.error}`, "warning");
			}
		} else {
			warned = false;
		}
	});

	pi.on("session_start", (_event, ctx) => {
		follow = false;
		warned = false;
		lastRead = "";
		if (ctx.hasUI) ctx.ui.setStatus(STATUS_KEY, undefined);
	});
}
