// Small helpers for the Panel. No rules live here: drafts are kept by the backend. These keep typing smooth
// and split the text the backend sends for display.
import { useEffect, useRef, useState } from "react";
import type { Command, ItemView } from "../appTypes.ts";

/**
 * A text field bound to a backend draft. The field shows what was typed at once and each change is sent.
 * The backend answers each keystroke after newer ones may already be typed, so an answer that matches something
 * already sent is ignored. Any other value (the backend emptied or changed the draft) replaces the field.
 * `reset` empties the field at once for a draft the backend empties itself (a note taken by Return).
 */
export function useDraft(remote: string, push: (text: string) => void) {
  const [value, setValue] = useState(remote);
  const sent = useRef<string[]>([]);

  useEffect(() => {
    if (remote === value) {
      sent.current = [];
      return;
    }
    if (sent.current.includes(remote)) return;
    sent.current = [];
    setValue(remote);
  }, [remote]); // eslint-disable-line react-hooks/exhaustive-deps -- only a change from the backend matters

  const change = (text: string) => {
    sent.current = [...sent.current.slice(-19), text];
    setValue(text);
    push(text);
  };
  const reset = () => setValue("");
  return { value, change, reset };
}

/** A key that stays set for `ms` after `flash(key)`. Local UI state only. */
export function useFlash(ms = 1500) {
  const [key, setKey] = useState<string | null>(null);
  const timer = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  const flash = (k: string) => {
    setKey(k);
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setKey(null), ms);
  };
  return [key, flash] as const;
}

/**
 * There is no cancelEdit Command (the Mac has `cancelEdit()`). The backend's `submitEdit` changes nothing for an empty
 * field and ends the edit, so this empties the field first. Replace it with a real Command when one exists.
 */
export function cancelEdit(send: (cmd: Command) => void) {
  send({ type: "setEditDraft", text: "" });
  send({ type: "submitEdit" });
}

/** The time for an item saved today, the short date for an older one. Locale formatting, not UI words. */
export function formatCreated(secs: number, nowMs: number = Date.now()): string {
  const d = new Date(secs * 1000);
  if (d.toDateString() === new Date(nowMs).toDateString()) {
    return d.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
  }
  return d.toLocaleDateString([], { month: "short", day: "numeric" });
}

/** Weeks start on Monday, UTC, as in the core. 1969-12-29 is a Monday, 3 days before the epoch. */
function weekIndex(secs: number): number {
  return Math.floor((secs + 3 * 86400) / (7 * 86400));
}

/** As on the Mac: step back only while an earlier week holds an item. */
export function canStepBack(timeline: ItemView[], weekOffset: number, nowMs: number = Date.now()): boolean {
  if (timeline.length === 0) return false;
  const earliest = Math.min(...timeline.map((i) => weekIndex(i.created)));
  return earliest < weekIndex(nowMs / 1000) + weekOffset;
}

/** One line of the Summary, split for display. */
export type SummaryLine =
  | { kind: "heading"; text: string }
  /** A note and the number of its item. */
  | { kind: "item"; text: string; id: number }
  /** `No note: #3, #5`: text and numbers, in order. */
  | { kind: "noNote"; parts: (string | number)[] }
  | { kind: "text"; text: string };

const ITEM_END = /^ \(#(\d+)(?:, .*)?\)$/;

/**
 * Splits the core's Summary text for display. Its shape: a first line with the week, `**Heading**` lines,
 * `- note (#id, link)` lines and one `No note: #3, #5` line. Only the id that closes an item line and the numbers
 * in the No note line become numbers, so a "#3" typed inside a note stays text.
 */
export function parseSummary(text: string, weekLabel: string, noNotePrefix: string): SummaryLine[] {
  const raw = text.split("\n");
  if (weekLabel && raw[0]?.startsWith(weekLabel)) raw.shift();
  const out: SummaryLine[] = [];
  for (const r of raw) {
    const line = r.trimEnd();
    if (!line.trim()) continue;
    const heading = /^\*\*(.+)\*\*$/.exec(line);
    if (heading) {
      out.push({ kind: "heading", text: heading[1] });
    } else if (line.startsWith("- ")) {
      const body = line.slice(2);
      // The id is the last " (#" on the line, so a "(#3)" inside the note is not taken for it.
      const at = body.lastIndexOf(" (#");
      const end = at >= 0 ? ITEM_END.exec(body.slice(at)) : null;
      out.push(end ? { kind: "item", text: body.slice(0, at), id: Number(end[1]) } : { kind: "text", text: body });
    } else if (line.startsWith(noNotePrefix)) {
      const parts = line.split(/(#\d+)/).map((p, i) => (i % 2 === 1 ? Number(p.slice(1)) : p)).filter((p) => p !== "");
      out.push({ kind: "noNote", parts });
    } else {
      out.push({ kind: "text", text: line });
    }
  }
  return out;
}
