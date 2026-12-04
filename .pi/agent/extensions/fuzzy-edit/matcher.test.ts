import { describe, expect, test } from "bun:test";
import {
	formatNotFoundError,
	findClosest,
	matchEdit,
	normalizeLineForLooseMatch,
	normalizeToLF,
	reindentReplacement,
} from "./matcher.ts";

const sample = [
	"\\section{Intro}",
	"During the hot hours, the mean 10~m wind speed is",
	"15.3~km/h at Lusail and 16.2~km/h at Bayfront.",
	"Local air speed at occupant height is approximated by",
	"\\(v=U_{10}(1.5/10)^{0.2}f_{\\mathrm{shelter}}\\), with",
	"",
	"\\begin{table}[H]",
	"\\centering",
	"\\caption{Weather statistics}",
	"\\end{table}",
].join("\n");

describe("matchEdit", () => {
	test("exact match", () => {
		const r = matchEdit(sample, "\\centering\n\\caption{Weather statistics}");
		expect(r.ok).toBe(true);
		if (r.ok) expect(r.match.kind).toBe("exact");
	});

	test("loose match tolerates indentation and inner spaces", () => {
		const r = matchEdit(sample, "    During the hot hours, the mean 10~m wind speed is\n  15.3~km/h at Lusail and 16.2~km/h at Bayfront.");
		expect(r.ok).toBe(true);
		if (r.ok) {
			expect(r.match.kind).toBe("loose");
			expect(sample.slice(r.match.region.start, r.match.region.end)).toBe(
				"During the hot hours, the mean 10~m wind speed is\n15.3~km/h at Lusail and 16.2~km/h at Bayfront.",
			);
		}
	});

	test("loose match keeps the following newline", () => {
		const r = matchEdit(sample, "  \\end{table}");
		expect(r.ok).toBe(true);
		if (r.ok) expect(r.match.region.end).toBe(sample.length);
	});

	test("duplicate reports lines", () => {
		const content = "foo bar\nx\nfoo bar\n";
		const r = matchEdit(content, "foo bar");
		expect(r.ok).toBe(false);
		if (!r.ok && r.reason === "duplicate") {
			expect(r.occurrences).toBe(2);
			expect(r.lines).toEqual([1, 3]);
		}
	});

	test("does not auto-apply different content", () => {
		const r = matchEdit(sample, "1.28~km/h at Lusail");
		expect(r.ok).toBe(false);
	});

	test("loose match does not treat blank lines as wildcards", () => {
		const r = matchEdit(sample, "During the hot hours\n\n15.3~km/h at Lusail");
		expect(r.ok).toBe(false);
	});
});

describe("findClosest", () => {
	test("locates a stale line and reports real text", () => {
		const c = findClosest(sample, "15.3~km/h at Lusail and 1.28~km/h at Bayfront.");
		expect(c).not.toBeNull();
		if (c) {
			expect(c.text).toContain("15.3~km/h at Lusail");
			expect(c.startLine).toBeLessThanOrEqual(3);
			expect(c.endLine).toBeGreaterThanOrEqual(3);
			expect(c.score).toBeGreaterThan(0.5);
		}
	});

	test("error message includes the actual file text", () => {
		const msg = formatNotFoundError("Upload.tex", 0, 1, "15.3~km/h at Lusail and 1.28~km/h at Bayfront.", sample);
		expect(msg).toContain("Could not find the exact text in Upload.tex");
		expect(msg).toContain("Use that exact text");
	});
});

test("normalizeToLF", () => {
	expect(normalizeToLF("a\r\nb\rc")).toBe("a\nb\rc");
});

test("loose normalization", () => {
	expect(normalizeLineForLooseMatch("\t  foo   bar  ")).toBe("foo bar");
});

test("loose match reports leading whitespace", () => {
	const r = matchEdit("\t  value   = 1\n", "value = 1");
	expect(r.ok).toBe(true);
	if (r.ok) expect(r.match.leadingWhitespace).toEqual(["\t  "]);
});

test("reindentReplacement keeps file indentation", () => {
	expect(reindentReplacement("value = 2", "value = 1", ["\t  "])).toBe("\t  value = 2");
	expect(reindentReplacement("  value = 2", "value = 1", ["\t  "])).toBe("  value = 2");
	expect(reindentReplacement("a\nb", "x\ny", ["\t", "  "])).toBe("\ta\n  b");
	expect(reindentReplacement("a\nb\nc", "x\ny", ["\t", "  "])).toBe("a\nb\nc");
});
