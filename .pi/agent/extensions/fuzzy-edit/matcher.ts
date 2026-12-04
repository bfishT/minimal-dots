/**
 * Tolerant matcher for the edit tool.
 *
 * Matching order:
 *   1. exact byte-for-byte match (same as the built-in edit tool)
 *   2. whole-line "loose" match: each line is NFKC-normalized, trimmed and has
 *      internal runs of spaces/tabs collapsed. This tolerates re-indentation,
 *      tabs-vs-spaces, trailing whitespace and common Unicode substitutions.
 *   3. not found: report the closest region of the file, with line numbers and
 *      the actual text, so the model can copy it instead of guessing.
 *
 * Content differences (wrong numbers, changed words, `$...$` vs `\(...\)`)
 * are deliberately *not* auto-applied: a wrong guess would corrupt the file.
 */

export interface Region {
	start: number;
	end: number;
}

export type MatchKind = "exact" | "loose";

export interface Match {
	region: Region;
	kind: MatchKind;
	/** For loose matches: leading whitespace of each matched file line. */
	leadingWhitespace?: string[];
}

export type MatchResult =
	| { ok: true; match: Match }
	| { ok: false; reason: "notfound" }
	| { ok: false; reason: "duplicate"; occurrences: number; lines: number[] };

export interface Closest {
	startLine: number; // 1-based, includes one line of context
	endLine: number; // 1-based, inclusive
	score: number; // 0..1
	text: string;
}

export function normalizeToLF(text: string): string {
	return text.replace(/\r\n/g, "\n");
}

/** Same normalization the built-in edit tool uses for Unicode punctuation. */
export function normalizeForFuzzyMatch(text: string): string {
	return text
		.normalize("NFKC")
		.split("\n")
		.map((line) => line.trimEnd())
		.join("\n")
		.replace(/[\u2018\u2019\u201A\u201B]/g, "'")
		.replace(/[\u201C\u201D\u201E\u201F]/g, '"')
		.replace(/[\u2010\u2011\u2012\u2013\u2014\u2015\u2212]/g, "-")
		.replace(/[\u00A0\u2002-\u200A\u202F\u205F\u3000]/g, " ");
}

export function normalizeLineForLooseMatch(line: string): string {
	return normalizeForFuzzyMatch(line)
		.replace(/[\u200B-\u200D\uFEFF]/g, "")
		.replace(/[ \t]+/g, " ")
		.trim();
}

export function splitLinesWithEndings(content: string): string[] {
	return content.match(/[^\n]*\n|[^\n]+/g) ?? [];
}

function stripEol(line: string): string {
	return line.endsWith("\n") ? line.slice(0, -1) : line;
}

/**
 * When a loose match replaced whole lines, keep the file's leading
 * whitespace for newText lines that do not bring their own indentation.
 */
export function reindentReplacement(
	newText: string,
	oldText: string,
	fileLeading: string[],
): string {
	const oldCount = oldText.endsWith("\n") ? oldText.split("\n").length - 1 : oldText.split("\n").length;
	const newLines = newText.split("\n");
	if (newLines.length !== oldCount) return newText;

	let changed = false;
	const result = newLines.map((line, index) => {
		if (line.length === 0 || /^[ \t]/.test(line)) return line;
		const indent = fileLeading[index] ?? "";
		if (!indent) return line;
		changed = true;
		return indent + line;
	});
	return changed ? result.join("\n") : newText;
}

export function lineNumberAt(content: string, index: number): number {
	let line = 1;
	for (let i = 0; i < index && i < content.length; i++) {
		if (content.charCodeAt(i) === 10) line++;
	}
	return line;
}

function findAllExact(content: string, oldText: string): Region[] {
	const regions: Region[] = [];
	if (oldText.length === 0) return regions;
	let from = 0;
	for (;;) {
		const index = content.indexOf(oldText, from);
		if (index === -1) break;
		regions.push({ start: index, end: index + oldText.length });
		from = index + 1;
	}
	return regions;
}

/**
 * Whole-line loose match. oldText must start and end on a line boundary
 * (leading/trailing whitespace differences are allowed).
 */
function findAllLoose(
	content: string,
	oldText: string,
): Array<{ region: Region; leadingWhitespace: string[] }> {
	const fileLines = splitLinesWithEndings(content);
	if (fileLines.length === 0) return [];

	const spans: Region[] = [];
	let offset = 0;
	for (const line of fileLines) {
		spans.push({ start: offset, end: offset + line.length });
		offset += line.length;
	}

	const wantTrailingNewline = oldText.endsWith("\n");
	const body = wantTrailingNewline ? oldText.slice(0, -1) : oldText;
	if (body.length === 0) return [];

	const oldNorm = body.split("\n").map(normalizeLineForLooseMatch);
	// Do not fuzzy-match blank lines or tiny fragments: too ambiguous.
	if (oldNorm.some((line) => line.length === 0)) return [];
	if (oldNorm.join("").length < 4) return [];

	const fileNorm = fileLines.map((line) => normalizeLineForLooseMatch(stripEol(line)));
	const regions: Array<{ region: Region; leadingWhitespace: string[] }> = [];

	for (let i = 0; i + oldNorm.length <= fileNorm.length; i++) {
		let matches = true;
		for (let j = 0; j < oldNorm.length; j++) {
			if (fileNorm[i + j] !== oldNorm[j]) {
				matches = false;
				break;
			}
		}
		if (!matches) continue;

		const start = spans[i].start;
		let end = spans[i + oldNorm.length - 1].end;
		// If oldText has no trailing newline, keep the file's newline outside
		// the replaced region so the following line is not joined.
		if (!wantTrailingNewline && end > start && content.charCodeAt(end - 1) === 10) {
			end--;
		}
		const leadingWhitespace = fileLines
			.slice(i, i + oldNorm.length)
			.map((line) => stripEol(line).match(/^[ \t]*/)?.[0] ?? "");
		regions.push({ region: { start, end }, leadingWhitespace });
	}

	return regions;
}

export function matchEdit(content: string, oldText: string): MatchResult {
	const exact = findAllExact(content, oldText);
	if (exact.length === 1) return { ok: true, match: { region: exact[0], kind: "exact" } };
	if (exact.length > 1) {
		return {
			ok: false,
			reason: "duplicate",
			occurrences: exact.length,
			lines: exact.map((region) => lineNumberAt(content, region.start)),
		};
	}

	const loose = findAllLoose(content, oldText);
	if (loose.length === 1) {
		return {
			ok: true,
			match: {
				region: loose[0].region,
				kind: "loose",
				leadingWhitespace: loose[0].leadingWhitespace,
			},
		};
	}
	if (loose.length > 1) {
		const lines = loose.map((entry) => lineNumberAt(content, entry.region.start));
		return {
			ok: false,
			reason: "duplicate",
			occurrences: loose.length,
			lines: Array.from(new Set(lines)),
		};
	}

	return { ok: false, reason: "notfound" };
}

/* ------------------------------------------------------------------ */
/* Closest-match reporting                                             */
/* ------------------------------------------------------------------ */

function bigrams(text: string): Map<string, number> {
	const result = new Map<string, number>();
	for (let i = 0; i < text.length - 1; i++) {
		const gram = text.slice(i, i + 2);
		result.set(gram, (result.get(gram) ?? 0) + 1);
	}
	return result;
}

function dice(a: Map<string, number>, b: Map<string, number>): number {
	if (a.size === 0 || b.size === 0) return a.size === b.size ? 1 : 0;
	let common = 0;
	let total = 0;
	for (const [gram, count] of a) {
		const other = b.get(gram);
		if (other !== undefined) common += Math.min(count, other);
		total += count;
	}
	for (const count of b.values()) total += count;
	return (2 * common) / total;
}

function truncateBlock(text: string, max = 1800): string {
	if (text.length <= max) return text;
	const head = text.slice(0, Math.floor(max * 0.7));
	const tail = text.slice(text.length - Math.floor(max * 0.25));
	return `${head}\n...\n${tail}`;
}

export function findClosest(content: string, oldText: string): Closest | null {
	const fileLines = splitLinesWithEndings(content).map(stripEol);
	if (fileLines.length === 0) return null;

	const body = oldText.endsWith("\n") ? oldText.slice(0, -1) : oldText;
	if (body.length === 0) return null;
	const oldLines = body.split("\n");
	const oldNorm = oldLines.map(normalizeLineForLooseMatch);
	const oldBigrams = oldNorm.map(bigrams);

	const fileNorm = fileLines.map(normalizeLineForLooseMatch);
	const fileBigrams = fileNorm.map(bigrams);

	let best: { start: number; score: number } | null = null;
	const count = oldNorm.length;
	const maxStart = fileNorm.length - count;

	for (let i = 0; i <= maxStart; i++) {
		let score = 0;
		let weight = 0;
		for (let j = 0; j < count; j++) {
			const expected = oldNorm[j];
			const actual = fileNorm[i + j];
			const w = Math.max(4, Math.min(expected.length, actual.length));
			let sim = dice(oldBigrams[j], fileBigrams[i + j]);
			// A single-line oldText is often a fragment of a longer file line.
			if (count === 1 && expected.length >= 8 && actual.includes(expected)) {
				sim = Math.max(sim, 0.95);
			}
			score += sim * w;
			weight += w;
		}
		const value = weight === 0 ? 0 : score / weight;
		if (best === null || value > best.score) best = { start: i, score: value };
	}

	if (best === null) return null;

	const start = Math.max(0, best.start - 1);
	const end = Math.min(fileLines.length, best.start + count + 1);
	const text = truncateBlock(fileLines.slice(start, end).join("\n"));
	return { startLine: start + 1, endLine: end, score: best.score, text };
}

function countBackslashes(text: string): number {
	let n = 0;
	for (const char of text) if (char === "\\") n++;
	return n;
}

function mismatchHints(oldText: string, actual: string): string[] {
	const hints: string[] = [];
	if (/\\(|\\)/.test(actual) && /^\$|[^\\]\$/.test(oldText) && !/\\\(/.test(oldText)) {
		hints.push("The file uses \\(...\\) math delimiters, not $...$.");
	}
	if (countBackslashes(actual) > countBackslashes(oldText)) {
		hints.push("Your oldText has fewer backslashes than the file; LaTeX commands may have lost their escaping.");
	}
	if (/\t/.test(actual) && !/\t/.test(oldText)) {
		hints.push("The file indents with tabs, not spaces.");
	}
	if (/~/.test(actual) && !/~/.test(oldText)) {
		hints.push("The file uses ~ for non-breaking spaces.");
	}
	if (/\[(Showing lines|Truncated|\d+ more lines in file)/.test(oldText)) {
		hints.push("Remove read-truncation markers from oldText.");
	}
	return hints.slice(0, 3);
}

export function formatNotFoundError(
	path: string,
	editIndex: number,
	totalEdits: number,
	oldText: string,
	content: string,
): string {
	const head =
		totalEdits === 1
			? `Could not find the exact text in ${path}. oldText must match the current file (whole-line blocks tolerate whitespace/indentation differences).`
			: `Could not find edits[${editIndex}] in ${path}. oldText must match the current file (whole-line blocks tolerate whitespace/indentation differences).`;

	const closest = findClosest(content, oldText);
	if (closest === null || closest.score < 0.45) {
		return [
			head,
			"The text does not appear in the current file. Re-read the target region and copy oldText verbatim.",
			"Do not retype it from memory or reformat the file's text.",
		].join("\n");
	}

	const lines = [
		head,
		`Closest text in the current file is at lines ${closest.startLine}-${closest.endLine} (${Math.round(
			closest.score * 100,
		)}% similar):`,
		"",
		closest.text,
		"",
		`Use that exact text as oldText (or re-read lines ${closest.startLine}-${closest.endLine}) and retry.`,
		"Do not retype it from memory.",
	];

	for (const hint of mismatchHints(oldText, closest.text)) {
		lines.push(`- ${hint}`);
	}
	return lines.join("\n");
}

export function formatDuplicateError(
	path: string,
	editIndex: number,
	totalEdits: number,
	occurrences: number,
	lines: number[],
): string {
	const head =
		totalEdits === 1
			? `Found ${occurrences} occurrences of the text in ${path}.`
			: `Found ${occurrences} occurrences of edits[${editIndex}] in ${path}.`;
	const where = lines.length > 0 ? ` (lines ${lines.slice(0, 8).join(", ")}${lines.length > 8 ? ", ..." : ""})` : "";
	return `${head}${where} The text must be unique. Please provide more context to make it unique.`;
}
