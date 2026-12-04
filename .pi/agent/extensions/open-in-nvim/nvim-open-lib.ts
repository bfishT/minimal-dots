/**
 * Helpers for sending files to a running Neovim server.
 *
 * Kept separate from the extension so the parsing and RPC path can be tested
 * without loading Pi.
 */
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { isAbsolute, resolve } from "node:path";

export type NvimTarget = {
	path: string;
	line?: number;
	col?: number;
};

export type OpenResult = { ok: true } | { ok: false; error: string };

/** Socket used by the nvim pane. Matches the pi-tmux helper. */
export function socketPath(): string {
	const fromEnv = process.env.NVIM_PI_SOCK?.trim();
	if (fromEnv) return fromEnv;

	if (process.env.TMUX) {
		const result = spawnSync("tmux", ["display-message", "-p", "#S"], {
			encoding: "utf8",
			timeout: 2000,
		});
		if (result.status === 0) {
			const name = result.stdout.trim().replace(/[^A-Za-z0-9_.-]/g, "_");
			if (name) return `/tmp/nvim-pi-${name}.sock`;
		}
	}

	return "/tmp/nvim-pi.sock";
}

/** Accept `path`, `path:42`, `path:42:7`, or `path#L42C7`. */
export function parseTarget(raw: string): NvimTarget | undefined {
	let value = raw.trim();
	if (!value) return undefined;

	value = value.replace(/^@/, "");
	const quote = value[0];
	if ((quote === "`" || quote === "'" || quote === '"') && value.endsWith(quote)) {
		value = value.slice(1, -1);
	}

	const hash = value.match(/^(.*)#L(\d+)(?:C(\d+))?$/i);
	if (hash) {
		return {
			path: hash[1],
			line: Number(hash[2]),
			col: hash[3] ? Number(hash[3]) : undefined,
		};
	}

	const colon = value.match(/^(.*?):(\d+)(?::(\d+))?$/);
	if (colon) {
		return {
			path: colon[1],
			line: Number(colon[2]),
			col: colon[3] ? Number(colon[3]) : undefined,
		};
	}

	return { path: value };
}

/**
 * Open a file in the Neovim listening on `sock` and position the cursor.
 * Returns an error instead of throwing so callers can decide how noisy to be.
 */
export function openInNvim(target: NvimTarget, cwd: string, sock = socketPath()): OpenResult {
	if (!existsSync(sock)) {
		return {
			ok: false,
			error: `nvim server not found at ${sock}. Start it with: nvim --listen ${sock} .`,
		};
	}

	const abs = isAbsolute(target.path) ? target.path : resolve(cwd, target.path);
	if (!existsSync(abs)) {
		return { ok: false, error: `File not found: ${abs}` };
	}

	const line = target.line && target.line > 0 ? Math.floor(target.line) : undefined;
	const col = line && target.col && target.col > 0 ? Math.floor(target.col) : undefined;

	// Build a Vim expression. fnameescape handles spaces and special chars;
	// the single-quoted Vim string handles quotes in the path.
	const vimString = (value: string) => `'${value.replace(/'/g, "''")}'`;
	const expressionFor = (verb: string) => {
		let command = line
			? `"${verb} +${line} " . fnameescape(${vimString(abs)})`
			: `"${verb} " . fnameescape(${vimString(abs)})`;
		if (line && col) {
			command += ` . " | call cursor(${line}, ${col})"`;
		}
		return `execute(${command})`;
	};

	const run = (verb: string) =>
		spawnSync("nvim", ["--server", sock, "--remote-expr", expressionFor(verb)], {
			encoding: "utf8",
			timeout: 5000,
		});

	// Replacing an unmodified buffer is the least surprising. If it is modified,
	// use a new tab instead of risking `E37: No write since last change`.
	const modified = spawnSync("nvim", ["--server", sock, "--remote-expr", "&modified"], {
		encoding: "utf8",
		timeout: 2000,
	});
	const useTab = modified.status === 0 && modified.stdout.trim() === "1";

	let result = run(useTab ? "tab drop" : "edit");
	if (result.status !== 0 && !useTab) {
		// The current buffer may be unmodifiable or a special buffer; retry safely.
		const retry = run("tab drop");
		if (retry.status === 0) return { ok: true };
		result = retry;
	}

	if (result.error) return { ok: false, error: result.error.message };
	if (result.status !== 0) {
		const detail = (result.stderr || result.stdout || `nvim exited with code ${result.status}`).trim();
		return { ok: false, error: detail };
	}

	return { ok: true };
}
