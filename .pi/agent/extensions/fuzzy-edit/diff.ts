/**
 * Compact line diff for the edit renderer. Format matches the built-in
 * edit tool: "<prefix><line number> <content>", where prefix is "+", "-"
 * or " " (context).
 */

import { splitLinesWithEndings } from "./matcher.ts";

export interface AppliedRegion {
	start: number;
	end: number;
	newText: string;
	editIndex: number;
	kind: "exact" | "loose";
}

/** Build a compact diff in the format the built-in edit renderer expects. */
export function buildDiff(
	base: string,
	regions: AppliedRegion[],
): { diff: string; firstChangedLine?: number } {
	const linesWithEndings = splitLinesWithEndings(base);
	const oldLines = linesWithEndings.map((line) => (line.endsWith("\n") ? line.slice(0, -1) : line));
	if (oldLines.length === 0) return { diff: "" };

	const starts: number[] = [];
	let offset = 0;
	for (const line of linesWithEndings) {
		starts.push(offset);
		offset += line.length;
	}

	const lineIndexOf = (position: number): number => {
		let low = 0;
		let high = starts.length - 1;
		while (low < high) {
			const middle = Math.ceil((low + high) / 2);
			if (starts[middle] <= position) low = middle;
			else high = middle - 1;
		}
		return low;
	};

	const width = String(oldLines.length).length;
	const output: string[] = [];
	let delta = 0;
	let firstChangedLine: number | undefined;

	const sorted = [...regions].sort((a, b) => a.start - b.start);
	let previousEndLine = -1;

	for (const region of sorted) {
		const startLine = lineIndexOf(region.start);
		const lastChar = Math.max(region.start, region.end - 1);
		const endLine = lineIndexOf(lastChar);
		const removed = oldLines.slice(startLine, endLine + 1);

		let added = region.newText === "" ? [] : region.newText.split("\n");
		if (added.length > 0 && added[added.length - 1] === "" && region.newText.endsWith("\n")) {
			added.pop();
		}

		// Separate non-adjacent hunks.
		if (previousEndLine !== -1 && startLine > previousEndLine + 4) {
			output.push(` ${"".padStart(width, " ")} ...`);
		}

		for (let i = Math.max(previousEndLine + 1, startLine - 2); i < startLine; i++) {
			output.push(` ${String(i + 1).padStart(width, " ")} ${oldLines[i]}`);
		}

		for (let i = 0; i < removed.length; i++) {
			output.push(`-${String(startLine + 1 + i).padStart(width, " ")} ${removed[i]}`);
		}

		const newStart = startLine + 1 + delta;
		if (firstChangedLine === undefined) firstChangedLine = newStart;
		for (let i = 0; i < added.length; i++) {
			output.push(`+${String(newStart + i).padStart(width, " ")} ${added[i]}`);
		}

		delta += added.length - removed.length;
		previousEndLine = endLine;
	}

	// Trailing context.
	const lastLine = previousEndLine;
	if (lastLine !== -1) {
		for (let i = lastLine + 1; i <= Math.min(oldLines.length - 1, lastLine + 2); i++) {
			output.push(` ${String(i + 1 + delta).padStart(width, " ")} ${oldLines[i]}`);
		}
	}

	return { diff: output.join("\n"), firstChangedLine };
}
