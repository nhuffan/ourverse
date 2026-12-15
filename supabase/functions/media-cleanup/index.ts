// Drains private.media_cleanup: removes queued diary photos from Storage through the Storage API
// (Storage refuses SQL deletes). Meant to run on a schedule (see supabase/snippets/media_cleanup_cron.sql).
//
// - Callers must send `Authorization: Bearer <MEDIA_CLEANUP_SECRET>`; without the secret configured the
//   function refuses every call. Gateway JWT checks are off for this function (config.toml) because the
//   caller is a scheduler, not a user.
// - Uses the service-role key the Edge runtime provides; it never leaves the server.
// - Logs counts only, never object paths.
import { createClient } from "jsr:@supabase/supabase-js@2";

const BUCKET = "diary-media";
const BATCH = 100;
const MAX_BATCHES = 20;

function json(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

/** Constant-time comparison so the secret cannot be guessed byte by byte from timing. */
function sameSecret(given: string, expected: string): boolean {
  const a = new TextEncoder().encode(given);
  const b = new TextEncoder().encode(expected);
  let diff = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) diff |= (a[i] ?? 0) ^ (b[i] ?? 0);
  return diff === 0;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });

  const secret = Deno.env.get("MEDIA_CLEANUP_SECRET") ?? "";
  if (secret.length < 32) return json(503, { error: "not_configured" });
  const given = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!sameSecret(given, secret)) return json(401, { error: "unauthorized" });

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) return json(503, { error: "not_configured" });
  const db = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

  let removed = 0;
  let cleared = 0;
  for (let batch = 0; batch < MAX_BATCHES; batch++) {
    const claim = await db.rpc("media_cleanup_claim", { p_limit: BATCH });
    if (claim.error) {
      console.error("media-cleanup: claim failed", claim.error.code);
      return json(500, { error: "claim_failed", removed, cleared });
    }
    const paths = (claim.data as { object_path: string }[]).map((r) => r.object_path);
    if (paths.length === 0) break;

    // Objects that are already gone are simply not returned; only a real error keeps them queued.
    const gone = await db.storage.from(BUCKET).remove(paths);
    if (gone.error) {
      console.error("media-cleanup: storage remove failed", gone.error.name);
      return json(500, { error: "remove_failed", removed, cleared });
    }
    removed += gone.data?.length ?? 0;

    const done = await db.rpc("media_cleanup_done", { p_paths: paths });
    if (done.error) {
      console.error("media-cleanup: done failed", done.error.code);
      return json(500, { error: "done_failed", removed, cleared });
    }
    cleared += done.data as number;
    if (paths.length < BATCH) break;
  }

  console.log(`media-cleanup: removed ${removed} object(s), cleared ${cleared} queue row(s)`);
  return json(200, { removed, cleared });
});
