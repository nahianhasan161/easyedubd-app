// Supabase Edge Function: vdocipher-otp
//
// Issues a VdoCipher OTP for one DRM lesson after checking, on the
// server, that:
//   1. the caller is signed in (Supabase JWT),
//   2. the calling installation is an approved, non-revoked device,
//   3. the caller may watch the lesson (free / preview / enrolled / admin),
//   4. for offline: the lesson allows downloads.
// The VdoCipher video id and API secret never reach the app.
//
// Deploy:   supabase functions deploy vdocipher-otp
// Secrets:  supabase secrets set VDOCIPHER_API_SECRET=...
// (SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY are
//  provided by Supabase automatically.)
//
// Request (POST, Authorization: Bearer <user access token>):
//   { "lesson_id": "123", "installation_id": "...", "offline": false }
// Response 200:
//   { "otp": "...", "playbackInfo": "...", "offline": false,
//     "rental_seconds": 604800 | null }
// Errors: 401 unauthenticated, 403 device_not_approved | not_enrolled |
//   download_not_allowed, 404 no_media, 502 vdocipher_error.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const apiSecret = Deno.env.get("VDOCIPHER_API_SECRET");
  if (!apiSecret) return json({ error: "server_not_configured" }, 500);

  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) {
    return json({ error: "unauthenticated" }, 401);
  }

  let body: { lesson_id?: unknown; installation_id?: unknown; offline?: unknown };
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  const lessonId = String(body.lesson_id ?? "").trim();
  const installationId = String(body.installation_id ?? "").trim();
  const offline = body.offline === true;
  if (!lessonId || !installationId) return json({ error: "bad_request" }, 400);

  // Client acting as the user: RLS + auth.uid() apply.
  const asUser = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });
  // Service client: reads the admin-only media table.
  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false },
  });

  const { data: userData, error: userErr } = await asUser.auth.getUser();
  if (userErr || !userData.user) return json({ error: "unauthenticated" }, 401);
  const user = userData.user;

  const [{ data: deviceOk }, { data: canAccess }] = await Promise.all([
    asUser.rpc("is_device_approved", { p_installation_id: installationId }),
    asUser.rpc("can_access_lesson", { p_lesson_id: lessonId }),
  ]);
  if (deviceOk !== true) return json({ error: "device_not_approved" }, 403);
  if (canAccess !== true) return json({ error: "not_enrolled" }, 403);

  const { data: lesson } = await admin
    .from("lesson")
    .select("id, allow_download, video_provider")
    .eq("id", lessonId)
    .maybeSingle();
  if (!lesson || lesson.video_provider !== "vdocipher") {
    return json({ error: "no_media" }, 404);
  }
  if (offline && lesson.allow_download !== true) {
    return json({ error: "download_not_allowed" }, 403);
  }

  const { data: media } = await admin
    .from("lesson_media")
    .select("vdocipher_video_id")
    .eq("lesson_id", lessonId)
    .maybeSingle();
  if (!media?.vdocipher_video_id) return json({ error: "no_media" }, 404);

  // Watermark: who is watching. Shown moving over the video so a camera
  // recording can be traced back to the account.
  const { data: profile } = await admin
    .from("profiles")
    .select("phone, full_name")
    .eq("id", user.id)
    .maybeSingle();
  const mark = [profile?.phone, user.email].filter(Boolean).join(" · ") ||
    user.id.slice(0, 8);

  let rentalSeconds: number | null = null;
  const otpBody: Record<string, unknown> = {
    ttl: 300,
    annotate: JSON.stringify([
      {
        type: "rtext",
        text: mark,
        alpha: "0.55",
        color: "0xFFFFFF",
        size: "14",
        interval: "5000",
      },
    ]),
  };
  if (offline) {
    const { data: days } = await admin
      .from("app_config")
      .select("value")
      .eq("key", "offline_rental_days")
      .maybeSingle();
    const rentalDays = Number(days?.value ?? 7) || 7;
    rentalSeconds = Math.round(rentalDays * 86400);
    otpBody.licenseRules = JSON.stringify({
      canPersist: true,
      rentalDuration: rentalSeconds,
    });
  }

  const vdoRes = await fetch(
    `https://dev.vdocipher.com/api/videos/${encodeURIComponent(media.vdocipher_video_id)}/otp`,
    {
      method: "POST",
      headers: {
        Accept: "application/json",
        "Content-Type": "application/json",
        Authorization: `Apisecret ${apiSecret}`,
      },
      body: JSON.stringify(otpBody),
    },
  );
  if (!vdoRes.ok) {
    console.error("vdocipher otp failed", vdoRes.status, await vdoRes.text());
    return json({ error: "vdocipher_error" }, 502);
  }
  const otp = await vdoRes.json() as { otp: string; playbackInfo: string };

  if (offline) {
    await admin.from("lesson_download").insert({
      profile_id: user.id,
      lesson_id: lessonId,
      installation_id: installationId,
      expires_at: new Date(Date.now() + rentalSeconds! * 1000).toISOString(),
    });
  }

  return json({
    otp: otp.otp,
    playbackInfo: otp.playbackInfo,
    offline,
    rental_seconds: rentalSeconds,
  });
});
