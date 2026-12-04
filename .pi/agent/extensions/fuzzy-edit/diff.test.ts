import { expect, test } from "bun:test";
import { buildDiff } from "./diff.ts";

test("diff format matches the renderer", () => {
	const base = "a\nb\nc\nd\ne\n";
	const { diff, firstChangedLine } = buildDiff(base, [
		{ start: 2, end: 3, newText: "B", editIndex: 0, kind: "exact" },
	]);
	expect(diff).toContain("-2 b");
	expect(diff).toContain("+2 B");
	expect(diff).toContain(" 1 a");
	expect(diff).toContain(" 3 c");
	expect(firstChangedLine).toBe(2);
	for (const line of diff.split("\n")) {
		expect(line).toMatch(/^[+-\s]\s*\d*\s/);
	}
});

test("multiple hunks and line-number shift", () => {
	const base = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n";
	const { diff } = buildDiff(base, [
		{ start: 2, end: 3, newText: "TWO", editIndex: 0, kind: "exact" },
		{ start: 16, end: 17, newText: "NINE", editIndex: 1, kind: "exact" },
	]);
	expect(diff).toContain("- 2 2");
	expect(diff).toContain("+ 2 TWO");
	expect(diff).toContain("- 9 9");
	expect(diff).toContain("+ 9 NINE");
});
