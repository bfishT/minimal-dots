/**
 * Tolerant `edit` tool.
 *
 * Overrides the built-in edit tool with the same exact-match contract, plus:
 *   - whole-line loose matching (indentation, tabs/spaces, trailing whitespace)
 *   - duplicate matches reported with line numbers
 *   - "not found" errors that include the closest actual text and line numbers,
 *     so the model can copy it instead of guessing again
 *
 * Content differences are never applied automatically.
 */

import { constants } from "node:fs";
import { access, readFile, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { withFileMutationQueue } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";
import {
	formatDuplicateError,
	formatNotFoundError,
	matchEdit,
	normalizeToLF,
	reindentReplacement,
} from "./matcher.ts";
import { type AppliedRegion, buildDiff } from "./diff.ts";

interface Edit {
	oldText: string;
	newText: string;
}

const editSchema = Type.Object({
	path: Type.String({ description: "Path to the file to edit (relative or absolute)" }),
	edits: Type.Array(
		Type.Object({
			oldText: Type.String({
				description:
					"Exact text for one targeted replacement. It must be unique in the original file and must not overlap with any other edits[].oldText in the same call.",
			}),
			newText: Type.String({ description: "Replacement text for this targeted edit." }),
		}),
		{
			description:
				"One or more targeted replacements. Each edit is matched against the original file, not incrementally. Do not include overlapping or nested edits. If two changes touch the same block or nearby lines, merge them into one edit instead.",
		},
	),
});

function isSingleEditInput(value: unknown): value is Edit {
	if (!value || typeof value !== "object" || Array.isArray(value)) return false;
	const edit = value as Record<string, unknown>;
	return typeof edit.oldText === "string" && typeof edit.newText === "string";
}

function prepareArguments(input: unknown): unknown {
	if (!input || typeof input !== "object") return input;
	const args = input as Record<string, unknown>;

	if (typeof args.edits === "string") {
		try {
			const parsed = JSON.parse(args.edits);
			if (Array.isArray(parsed)) args.edits = parsed;
			else if (isSingleEditInput(parsed)) args.edits = [parsed];
		} catch {
			// Leave it alone; validation will report the problem.
		}
	} else if (isSingleEditInput(args.edits)) {
		args.edits = [args.edits];
	}

	// Legacy shape: { path, oldText, newText }
	if (typeof args.oldText === "string" && typeof args.newText === "string") {
		const edits = Array.isArray(args.edits) ? [...args.edits] : [];
		edits.push({ oldText: args.oldText, newText: args.newText });
		const { oldText: _oldText, newText: _newText, ...rest } = args;
		return { ...rest, edits };
	}

	return args;
}

function splitBom(raw: string): { bom: string; text: string } {
	if (raw.startsWith("\uFEFF")) return { bom: "\uFEFF", text: raw.slice(1) };
	return { bom: "", text: raw };
}

function detectLineEnding(content: string): "\r\n" | "\n" {
	const crlfIndex = content.indexOf("\r\n");
	const lfIndex = content.indexOf("\n");
	if (crlfIndex === -1) return "\n";
	if (lfIndex === -1) return "\r\n";
	return crlfIndex < lfIndex ? "\r\n" : "\n";
}

function restoreLineEndings(text: string, ending: "\r\n" | "\n"): string {
	return ending === "\r\n" ? text.replace(/\n/g, "\r\n") : text;
}

export default function (pi: ExtensionAPI) {
	pi.registerTool({
		name: "edit",
		label: "edit",
		description:
			"Edit a single file using targeted text replacement. Every edits[].oldText must match a unique, non-overlapping region of the original file (whitespace/indentation differences are tolerated when the edit spans whole lines). If a match fails, the error reports the closest actual text and line numbers: copy that text exactly instead of guessing.",
		promptSnippet:
			"Make precise file edits with exact text replacement, including multiple disjoint edits in one call",
		promptGuidelines: [
			"Use edit for precise changes (edits[].oldText must match the file).",
			"Copy oldText verbatim from the latest read output. Never retype LaTeX/code from memory: keep every backslash and keep \\(...\\) vs $...$ exactly as in the file.",
			"When changing multiple separate locations in one file, use one edit call with multiple entries in edits[] instead of multiple edit calls.",
			"Each edits[].oldText is matched against the original file, not after earlier edits are applied. Do not emit overlapping or nested edits.",
			"Keep edits[].oldText small (2-8 lines) while still unique. Do not pad with large unchanged regions.",
			"If edit fails, its error shows the closest actual file text with line numbers. Use that exact text (or re-read those lines) instead of guessing again.",
		],
		parameters: editSchema,
		prepareArguments,

		async execute(_toolCallId, input, signal, _onUpdate, ctx) {
			const args = input as { path?: unknown; edits?: unknown };
			const path = typeof args.path === "string" ? args.path : "";
			const edits = Array.isArray(args.edits) ? (args.edits as Edit[]) : [];
			if (!path) throw new Error("Edit tool input is invalid. path must be a string.");
			if (edits.length === 0) {
				throw new Error("Edit tool input is invalid. edits must contain at least one replacement.");
			}

			const absolutePath = resolve(ctx?.cwd || process.cwd(), path);

			return withFileMutationQueue(absolutePath, async () => {
				const throwIfAborted = () => {
					if (signal?.aborted) throw new Error("Operation aborted");
				};
				throwIfAborted();

				try {
					await access(absolutePath, constants.R_OK | constants.W_OK);
				} catch (error) {
					const code =
						error instanceof Error && "code" in error ? (error as NodeJS.ErrnoException).code : undefined;
					throw new Error(`Could not edit file: ${path}.${code ? ` Error code: ${code}` : ""}`);
				}

				throwIfAborted();
				const raw = await readFile(absolutePath, "utf-8");
				const { bom, text } = splitBom(raw);
				const ending = detectLineEnding(text);
				const content = normalizeToLF(text);

				const applied: AppliedRegion[] = [];

				for (let i = 0; i < edits.length; i++) {
					const oldText = normalizeToLF(edits[i].oldText ?? "");
					const newText = normalizeToLF(edits[i].newText ?? "");

					if (oldText.length === 0) {
						throw new Error(
							edits.length === 1
								? `oldText must not be empty in ${path}.`
								: `edits[${i}].oldText must not be empty in ${path}.`,
						);
					}

					const result = matchEdit(content, oldText);
					if (!result.ok) {
						if (result.reason === "duplicate") {
							throw new Error(
								formatDuplicateError(path, i, edits.length, result.occurrences, result.lines),
							);
						}
						throw new Error(formatNotFoundError(path, i, edits.length, oldText, content));
					}

					let replacement = newText;
					if (result.match.kind === "loose" && result.match.leadingWhitespace) {
						replacement = reindentReplacement(newText, oldText, result.match.leadingWhitespace);
					}

					applied.push({
						start: result.match.region.start,
						end: result.match.region.end,
						newText: replacement,
						editIndex: i,
						kind: result.match.kind,
					});
				}

				applied.sort((a, b) => a.start - b.start);
				for (let i = 1; i < applied.length; i++) {
					const previous = applied[i - 1];
					const current = applied[i];
					if (previous.end > current.start) {
						throw new Error(
							`edits[${previous.editIndex}] and edits[${current.editIndex}] overlap in ${path}. Merge them into one edit or target disjoint regions.`,
						);
					}
				}

				throwIfAborted();
				let newContent = content;
				for (let i = applied.length - 1; i >= 0; i--) {
					const region = applied[i];
					newContent =
						newContent.slice(0, region.start) + region.newText + newContent.slice(region.end);
				}

				if (newContent === content) {
					throw new Error(
						edits.length === 1
							? `No changes made to ${path}. The replacement produced identical content.`
							: `No changes made to ${path}. The replacements produced identical content.`,
					);
				}

				await writeFile(absolutePath, bom + restoreLineEndings(newContent, ending), "utf-8");
				throwIfAborted();

				const { diff, firstChangedLine } = buildDiff(content, applied);
				return {
					content: [
						{
							type: "text" as const,
							text: `Successfully replaced ${applied.length} block(s) in ${path}.`,
						},
					],
					details: {
						diff,
						firstChangedLine,
						replacements: applied.length,
					},
				};
			});
		},
	});
}
