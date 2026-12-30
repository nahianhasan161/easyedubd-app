// Pure rules of youtube-public-sync, kept apart so they can be tested:
//   node --test supabase/functions/youtube-public-sync/logic.test.ts

export type Privacy = "public" | "unlisted" | "private" | "missing";
export type Video = { privacy: Privacy; title: string; channelId: string };

/** The 11-character id from a bare id or any common YouTube link. */
export function videoIdOf(input: unknown): string | null {
  const s = String(input ?? "").trim();
  if (/^[\w-]{11}$/.test(s)) return s;
  let url: URL;
  try {
    url = new URL(s);
  } catch {
    return null;
  }
  const host = url.hostname.toLowerCase();
  let id: string | null = null;
  if (host === "youtu.be") {
    id = url.pathname.split("/")[1] ?? null;
  } else if (/(^|\.)youtube(-nocookie)?\.com$/.test(host)) {
    id = url.searchParams.get("v") ??
      url.pathname.match(/^\/(?:embed|shorts|live|v)\/([^/]+)/)?.[1] ?? null;
  }
  return id && /^[\w-]{11}$/.test(id) ? id : null;
}

export function chunks<T>(list: T[], size: number): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < list.length; i += size) out.push(list.slice(i, i + size));
  return out;
}

/** Title without case, spaces and punctuation; Bangla vowel signs stay. */
export function titleKey(title: string): string {
  return title.normalize("NFC").toLowerCase().replace(/[^\p{L}\p{M}\p{N}]/gu, "");
}

/**
 * Finds a public video with the same title. Only a suggestion for the
 * admin, so a title used by several public videos is left out.
 */
export function copyFinder(publicVideos: { id: string; title: string }[]) {
  const byTitle = new Map<string, string | null>();
  for (const v of publicVideos) {
    const key = titleKey(v.title);
    if (key.length < 8) continue;
    const known = byTitle.get(key);
    byTitle.set(key, known === undefined || known === v.id ? v.id : null);
  }
  return (title: string): string | null => byTitle.get(titleKey(title)) ?? null;
}

/** Which lessons must be opened or locked so that open = auto && public. */
export function flagChanges(
  lessons: { id: number; privacy: Privacy | null; open: boolean }[],
  auto: boolean,
): { open: number[]; lock: number[] } {
  const open: number[] = [];
  const lock: number[] = [];
  for (const l of lessons) {
    const want = auto && l.privacy === "public";
    if (want && !l.open) open.push(l.id);
    if (!want && l.open) lock.push(l.id);
  }
  return { open, lock };
}
