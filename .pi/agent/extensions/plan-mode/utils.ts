/**
 * Pure utility functions for plan mode.
 * Extracted for testability.
 */

// Commands that delete or mutate files, escalate privileges, or disrupt the
// system are blocked in plan mode. Everything else (network, tmux, ssh, git
// clone, package managers, builds, ...) is allowed.
const BLOCKED_PATTERNS = [
	// File / directory destruction and mutation
	/\brm\b/i,
	/\brmdir\b/i,
	/\bshred\b/i,
	/\bunlink\b/i,
	/\btruncate\b/i,
	/\bdd\b/i,
	/\bmv\b/i,
	/\bmkfs(\.[a-z0-9]+)?\b/i,
	/\bwipefs\b/i,
	/\bfdisk\b/i,
	/\bparted\b/i,
	/\bmkswap\b/i,
	/\bchmod\b/i,
	/\bchown\b/i,
	/\bchgrp\b/i,
	/\btee\b/i,
	/\bsed\s+(-[a-z]*i|--in-place)\b/i,
	/\bperl\s+-[a-z]*i\b/i,
	// In-place editors (only when invoked as the command)
	/(^|[|&;]\s*)(vim?|nvim|nano|emacs|code|subl)\b/i,
	// Output redirection that writes to a real file (allow >&, /dev/null)
	/(^|[^0-9<>&])>{1,2}\s*(?!&)(?!\/dev\/null(?![\/\w.-]))/,
	// Privilege escalation
	/\bsudo\b/i,
	/\bsu\b/i,
	/\bdoas\b/i,
	// Process / system disruption
	/\bkill(all)?\b/i,
	/\bpkill\b/i,
	/\breboot\b/i,
	/\bshutdown\b/i,
	/\bpoweroff\b/i,
	/\bhalt\b/i,
	/\bsystemctl\s+(start|stop|restart|enable|disable|mask|unmask)/i,
	/\bservice\s+\S+\s+(start|stop|restart)/i,
	/\bmount\b/i,
	/\bumount\b/i,
];

export function isBlockedInPlanMode(command: string): boolean {
	return BLOCKED_PATTERNS.some((p) => p.test(command));
}

export type TodoStatus = "pending" | "in_progress" | "completed" | "blocked";

export interface TodoItem {
	step: number;
	text: string;
	completed: boolean;
	status?: TodoStatus;
}

export function cleanStepText(text: string): string {
	let cleaned = text
		.replace(/\*{1,2}([^*]+)\*{1,2}/g, "$1") // Remove bold/italic
		.replace(/`([^`]+)`/g, "$1") // Remove code
		.replace(
			/^(Use|Run|Execute|Create|Write|Read|Check|Verify|Update|Modify|Add|Remove|Delete|Install)\s+(the\s+)?/i,
			"",
		)
		.replace(/\s+/g, " ")
		.trim();

	if (cleaned.length > 0) {
		cleaned = cleaned.charAt(0).toUpperCase() + cleaned.slice(1);
	}
	if (cleaned.length > 100) {
		cleaned = `${cleaned.slice(0, 97)}...`;
	}
	return cleaned;
}

const PLAN_HEADER_PATTERNS = [
	/^[ \t]*\*{0,2}Plan:\*{0,2}[ \t]*$/im,
	/^[ \t]*(?:#{1,6}[ \t]*)?(?:\*\*|__)[ \t]*(?:Plan|计划)[ \t]*(?:\*\*|__)[ \t]*[:：]?[ \t]*$/im,
	/^[ \t]*#{1,6}[ \t]*(?:Plan|计划)[ \t]*[:：]?[ \t]*$/im,
	/^[ \t]*(?:Plan|计划)[ \t]*[:：][ \t]*$/im,
];

function findPlanSection(message: string): string | undefined {
	for (const pattern of PLAN_HEADER_PATTERNS) {
		const match = message.match(pattern);
		if (match?.index !== undefined) {
			return message.slice(match.index + match[0].length);
		}
	}
	// Last resort: a "Plan:"/"计划：" label that shares its line with the first step.
	const inline = message.match(/\*{0,2}(?:Plan|计划)[:：]\*{0,2}[ \t]*/i);
	if (inline?.index !== undefined) {
		return message.slice(inline.index + inline[0].length);
	}
	return undefined;
}

export function extractTodoItems(message: string): TodoItem[] {
	const items: TodoItem[] = [];
	const planSection = findPlanSection(message);
	if (planSection === undefined) return items;

	const numberedPattern = /^[ \t]*(\d+)[.)、][ \t]*(.+)$/gm;

	for (const match of planSection.matchAll(numberedPattern)) {
		const raw = match[2]
			.replace(/\*{1,2}([^*]+)\*{1,2}/g, "$1")
			.replace(/`([^`]+)`/g, "$1")
			.trim();
		if (raw.length < 2 || /^[-/`]/.test(raw)) continue;
		const cleaned = cleanStepText(raw);
		if (cleaned.length >= 2) {
			items.push({ step: items.length + 1, text: cleaned, completed: false, status: "pending" });
		}
		if (items.length >= 40) break;
	}
	return items;
}

export function extractDoneSteps(message: string): number[] {
	const steps: number[] = [];
	for (const match of message.matchAll(/\[DONE:(\d+)\]/gi)) {
		const step = Number(match[1]);
		if (Number.isFinite(step)) steps.push(step);
	}
	return steps;
}

export function markCompletedSteps(text: string, items: TodoItem[]): number {
	const doneSteps = extractDoneSteps(text);
	for (const step of doneSteps) {
		const item = items.find((t) => t.step === step);
		if (item) {
			item.completed = true;
			item.status = "completed";
		}
	}
	return doneSteps.length;
}
