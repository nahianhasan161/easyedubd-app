// Supabase Edge Function: youtube-public-sync
//
// Asks YouTube which lesson videos are public and, when an admin has
// turned automatic unlocking on, opens those lessons for everyone
// (`lesson.youtube_public`). A video made unlisted later locks again.
//
// Needs migration 0012.
// Secret:  supabase secrets set YOUTUBE_API_KEY=...   (YouTube Data API v3)
// Deploy:  supabase functions deploy youtube-public-sync --no-verify-jwt
//   (no-verify-jwt because the daily job has no user; the function does
//    its own check: an admin's login or the job's token.)
//
// Request (POST): { "action": "check" }                    look, then apply
//                 { "action": "set_auto", "value": bool }  switch, then same
// Response 200: { checked, public, unlisted, missing, opened, locked, auto }
// Errors: 401 unauthenticated, 403 not_admin, 500 server_not_configured,
//   502 youtube_error (nothing is changed then).

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import {
  chunks,
  copyFinder,
  flagChanges,
  type Privacy,
  type Video,
  videoIdOf,
} from "./logic.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

class YoutubeError extends Error {}

// deno-lint-ignore no-explicit-any
async function youtube(path: string, params: Record<string, string>): Promise<any> {
  const res = await fetch(
    `https://www.googleapis.com/youtube/v3/${path}?${new URLSearchParams(params)}`,
    { headers: { "X-Goog-Api-Key": Deno.env.get("YOUTUBE_API_KEY")! } },
  );
  if (!res.ok) {
    const body = await res.json().catch(() => null);
    throw new YoutubeError(
      `YouTube ${res.status}: ${body?.error?.message ?? "no details"}`.slice(0, 300),
    );
  }
  return await res.json();
}

/** Status of each id. Ids YouTube doesn't return are deleted or private. */
async function fetchVideos(ids: string[]): Promise<Map<string, Video>> {
  const found = new Map<string, Video>();
  for (const part of chunks(ids, 50)) {
    const data = await youtube("videos", {
      part: "status,snippet",
      id: part.join(","),
      maxResults: "50",
    });
    for (const v of data.items ?? []) {
      found.set(v.id, {
        privacy: v.status.privacyStatus as Privacy,
        title: v.snippet.title,
        channelId: v.snippet.channelId,
      });
    }
  }
  return found;
}

/** Public uploads of a channel ("UC..." has its uploads in "UU..."). */
async function fetchPublicUploads(channelId: string) {
  const out: { id: string; title: string }[] = [];
  let pageToken = "";
  for (let page = 0; page < 60; page++) {
    const data = await youtube("playlistItems", {
      part: "snippet,status",
      playlistId: `UU${channelId.slice(2)}`,
      maxResults: "50",
      ...(pageToken ? { pageToken } : {}),
    });
    for (const i of data.items ?? []) {
      if (i.status?.privacyStatus === "public") {
        out.push({ id: i.snippet.resourceId.videoId, title: i.snippet.title });
      }
    }
    pageToken = data.nextPageToken ?? "";
    if (!pageToken) break;
  }
  return out;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const admin = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );

  // Who is asking: the daily job (token) or a signed-in admin.
  const cronToken = req.headers.get("x-cron-token");
  let isJob = false;
  if (cronToken) {
    const { data } = await admin
      .from("youtube_sync_secret").select("token").eq("id", 1).maybeSingle();
    isJob = !!data?.token && data.token === cronToken;
    if (!isJob) return json({ error: "unauthenticated" }, 401);
  } else {
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return json({ error: "unauthenticated" }, 401);
    }
    const asUser = createClient(supabaseUrl, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false },
    });
    const { data: isAdmin } = await asUser.rpc("is_admin");
    if (isAdmin !== true) return json({ error: "not_admin" }, 403);
  }

  const body = await req.json().catch(() => ({}));
  const action = body?.action ?? "check";
  if (action !== "check" && (action !== "set_auto" || isJob || typeof body.value !== "boolean")) {
    return json({ error: "bad_request" }, 400);
  }

  if (!Deno.env.get("YOUTUBE_API_KEY")) {
    return json({ error: "server_not_configured" }, 500);
  }

  // deno-lint-ignore no-explicit-any
  const readAll = async (table: string, columns: string): Promise<any[]> => {
    // deno-lint-ignore no-explicit-any
    const rows: any[] = [];
    for (let from = 0;; from += 1000) {
      const { data, error } = await admin.from(table).select(columns)
        .order("id").range(from, from + 999);
      if (error) throw error;
      rows.push(...data);
      if (data.length < 1000) return rows;
    }
  };

  try {
    const [lessons, chapters, courses, state] = await Promise.all([
      readAll("lesson", 'id, title, chapter_id, "videoId", youtube_public'),
      readAll("chapter", "id, course_id"),
      readAll("course", "id, title, is_free"),
      admin.from("youtube_sync_state").select("auto_unlock").eq("id", 1).single(),
    ]);
    if (state.error) throw state.error;

    // Everything is read from YouTube before anything is written, so a
    // YouTube failure leaves every lesson as it was.
    const idOf = new Map<number, string | null>(
      lessons.map((l) => [l.id, videoIdOf(l.videoId)]),
    );
    const ids = [...new Set([...idOf.values()].filter((v): v is string => !!v))];
    const videos = await fetchVideos(ids);
    if (ids.length > 0 && videos.size === 0) {
      throw new YoutubeError("YouTube returned none of the lesson videos");
    }

    const channels = new Map<string, number>();
    for (const v of videos.values()) {
      channels.set(v.channelId, (channels.get(v.channelId) ?? 0) + 1);
    }
    const ownChannel = [...channels].sort((a, b) => b[1] - a[1])[0]?.[0];
    const findCopy = copyFinder(ownChannel ? await fetchPublicUploads(ownChannel) : []);

    // The switch is stored only now, after YouTube has answered.
    let auto = state.data.auto_unlock === true;
    if (action === "set_auto") {
      auto = body.value;
      const { error } = await admin.from("youtube_sync_state")
        .update({ auto_unlock: auto }).eq("id", 1);
      if (error) throw error;
    }

    const privacyOf = (lessonId: number): Privacy | null => {
      const id = idOf.get(lessonId);
      return id ? videos.get(id)?.privacy ?? "missing" : null;
    };
    const chapterById = new Map(chapters.map((c) => [c.id, c]));
    const courseById = new Map(courses.map((c) => [c.id, c]));
    const now = new Date().toISOString();
    const rows = lessons
      // Empty = "coming soon"; a non-empty value that is no video is a bad link.
      .filter((l) => String(l.videoId ?? "").trim() !== "")
      .map((l) => {
        const id = idOf.get(l.id);
        const video = id ? videos.get(id) : undefined;
        const privacy = video?.privacy ?? "missing";
        const course = courseById.get(chapterById.get(l.chapter_id)?.course_id);
        return {
          lesson_id: String(l.id),
          video_id: id ?? String(l.videoId),
          privacy,
          lesson_title: l.title ?? "",
          course_title: course?.title ?? "",
          course_is_free: course?.is_free === true,
          public_copy_id: video && privacy !== "public" ? findCopy(video.title) : null,
          checked_at: now,
        };
      });
    for (const part of chunks(rows, 500)) {
      const { error } = await admin.from("lesson_youtube_status").upsert(part);
      if (error) throw error;
    }
    // Rows of lessons that were deleted or emptied since the last check.
    const { error: oldError } = await admin.from("lesson_youtube_status")
      .delete().lt("checked_at", now);
    if (oldError) throw oldError;

    const { open, lock } = flagChanges(
      lessons.map((l) => ({
        id: l.id,
        privacy: privacyOf(l.id),
        open: l.youtube_public === true,
      })),
      auto,
    );
    for (const [list, value] of [[open, true], [lock, false]] as const) {
      for (const part of chunks(list, 200)) {
        const { error } = await admin.from("lesson")
          .update({ youtube_public: value }).in("id", part);
        if (error) throw error;
      }
    }

    await admin.from("youtube_sync_state")
      .update({ last_run_at: now, last_error: null }).eq("id", 1);

    const count = (p: Privacy) => rows.filter((r) => r.privacy === p).length;
    return json({
      checked: rows.length,
      public: count("public"),
      unlisted: count("unlisted"),
      missing: count("missing") + count("private"),
      opened: open.length,
      locked: lock.length,
      auto,
    });
  } catch (e) {
    const fromYoutube = e instanceof YoutubeError;
    const message = (e as { message?: string })?.message ?? String(e);
    console.error("youtube-public-sync failed", message);
    await admin.from("youtube_sync_state").update({ last_error: message }).eq("id", 1);
    return json(
      { error: fromYoutube ? "youtube_error" : "sync_failed", message },
      fromYoutube ? 502 : 500,
    );
  }
});
