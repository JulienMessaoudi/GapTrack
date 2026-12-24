import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const EVIDENCE_BUCKET = "gaptrack-evidence";

type KeyCandidate = {
  source: string;
  value: string;
};

function jsonResponse(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json",
    },
  });
}

function normalizeEmail(value: unknown): string {
  return String(value || "").trim().toLowerCase();
}

function uniqueCandidates(candidates: KeyCandidate[]): KeyCandidate[] {
  const seen = new Set<string>();
  const out: KeyCandidate[] = [];

  for (const candidate of candidates) {
    const value = String(candidate.value || "").trim();
    if (!value || seen.has(value)) continue;
    seen.add(value);
    out.push({ source: candidate.source, value });
  }

  return out;
}

function firstValueFromJsonSecret(value: string | null | undefined): string {
  const raw = String(value || "").trim();
  if (!raw) return "";

  try {
    const parsed = JSON.parse(raw);

    if (typeof parsed === "string") return parsed.trim();

    if (Array.isArray(parsed)) {
      const item = parsed.find((entry) => typeof entry === "string" && entry.trim());
      return typeof item === "string" ? item.trim() : "";
    }

    if (parsed && typeof parsed === "object") {
      const values = Object.values(parsed);
      const item = values.find((entry) => typeof entry === "string" && entry.trim());
      return typeof item === "string" ? item.trim() : "";
    }
  } catch {
    // Some projects/secrets expose a plain value rather than JSON.
    return raw;
  }

  return "";
}

function getAdminKeyCandidates(): KeyCandidate[] {
  return uniqueCandidates([
    // New Supabase API keys are automatically exposed to hosted Edge Functions here.
    { source: "SUPABASE_SECRET_KEYS", value: firstValueFromJsonSecret(Deno.env.get("SUPABASE_SECRET_KEYS")) },

    // Custom secret manually added in Dashboard > Edge Functions > Secrets.
    // Supabase Dashboard forbids custom names beginning with SUPABASE_, so SERVICE_ROLE_KEY is allowed.
    { source: "SERVICE_ROLE_KEY", value: Deno.env.get("SERVICE_ROLE_KEY") || "" },

    // Legacy hosted variable. Present on projects that still have legacy service_role keys enabled.
    { source: "SUPABASE_SERVICE_ROLE_KEY", value: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "" },
  ]);
}

function publicKeyCandidates(): KeyCandidate[] {
  return uniqueCandidates([
    { source: "SUPABASE_ANON_KEY", value: Deno.env.get("SUPABASE_ANON_KEY") || "" },
    { source: "SUPABASE_PUBLISHABLE_KEYS", value: firstValueFromJsonSecret(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS")) },
  ]);
}

async function resolveAuthenticatedUser(params: {
  supabaseUrl: string;
  bearerToken: string;
  adminCandidates: KeyCandidate[];
  publicCandidates: KeyCandidate[];
}) {
  const allCandidates = uniqueCandidates([...params.publicCandidates, ...params.adminCandidates]);
  let lastError = "No Supabase API key candidate was available.";

  for (const candidate of allCandidates) {
    const client = createClient(params.supabaseUrl, candidate.value, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data, error } = await client.auth.getUser(params.bearerToken);

    if (data?.user?.id && data.user.email) {
      return { user: data.user, source: candidate.source, error: null as null | string };
    }

    lastError = `${candidate.source}: ${error?.message || "Unable to validate user token"}`;
  }

  return { user: null, source: "", error: lastError };
}

async function resolveAdminClient(params: {
  supabaseUrl: string;
  bearerToken: string;
  expectedUserId: string;
  adminCandidates: KeyCandidate[];
}) {
  let lastError = "No admin key candidate was available.";

  for (const candidate of params.adminCandidates) {
    const client = createClient(params.supabaseUrl, candidate.value, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    // Lightweight check: the admin/secret key must be able to call Auth Admin.
    // We use getUserById instead of delete/list to avoid modifying anything during validation.
    const { data, error } = await client.auth.admin.getUserById(params.expectedUserId);

    if (data?.user?.id === params.expectedUserId && !error) {
      return { admin: client, source: candidate.source, error: null as null | string };
    }

    lastError = `${candidate.source}: ${error?.message || "Admin key rejected"}`;
  }

  return { admin: null, source: "", error: lastError };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ ok: false, error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
  const adminCandidates = getAdminKeyCandidates();
  const publicCandidates = publicKeyCandidates();

  if (!supabaseUrl || adminCandidates.length === 0) {
    return jsonResponse(
      {
        ok: false,
        error: "Missing Supabase environment variables.",
        has_supabase_url: Boolean(supabaseUrl),
        admin_key_sources_found: adminCandidates.map((candidate) => candidate.source),
        public_key_sources_found: publicCandidates.map((candidate) => candidate.source),
        expected: "Use the hosted SUPABASE_SECRET_KEYS variable or add SERVICE_ROLE_KEY with the complete sb_secret_... value.",
      },
      500
    );
  }

  const authorization = req.headers.get("Authorization") || "";
  if (!authorization.startsWith("Bearer ")) {
    return jsonResponse({ ok: false, error: "Missing Authorization bearer token" }, 401);
  }

  const bearerToken = authorization.replace(/^Bearer\s+/i, "").trim();
  if (!bearerToken) {
    return jsonResponse({ ok: false, error: "Empty Authorization bearer token" }, 401);
  }

  const userResolution = await resolveAuthenticatedUser({
    supabaseUrl,
    bearerToken,
    adminCandidates,
    publicCandidates,
  });

  const user = userResolution.user;
  if (!user?.id || !user.email) {
    return jsonResponse(
      {
        ok: false,
        error: "Invalid or expired user session",
        detail: userResolution.error,
        key_sources_tried: uniqueCandidates([...publicCandidates, ...adminCandidates]).map((candidate) => candidate.source),
      },
      401
    );
  }

  // Query with the caller's JWT before starting any service-role work.
  const key = publicCandidates[0]?.value ?? adminCandidates[0]?.value;
  if (!key) return jsonResponse({ ok: false, error: "Session check unavailable" }, 503);
  const caller = createClient(supabaseUrl, key, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const access = await caller.rpc("gaptrack_session_allowed");
  if (access.error || access.data !== true) return jsonResponse({ ok: false, error: "MFA_REQUIRED" }, 403);

  let body: { confirmEmail?: string } = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }

  if (normalizeEmail(body.confirmEmail) !== normalizeEmail(user.email)) {
    return jsonResponse(
      { ok: false, error: "Email confirmation does not match the authenticated account" },
      400
    );
  }

  const adminResolution = await resolveAdminClient({
    supabaseUrl,
    bearerToken,
    expectedUserId: user.id,
    adminCandidates,
  });

  const admin = adminResolution.admin;
  if (!admin) {
    return jsonResponse(
      {
        ok: false,
        error: "Admin key rejected by Supabase.",
        detail: adminResolution.error,
        admin_key_sources_tried: adminCandidates.map((candidate) => candidate.source),
        fix: "If SERVICE_ROLE_KEY is used, make sure it is the complete Secret key value beginning with sb_secret_... and redeploy the function. If using hosted variables, keep SUPABASE_SECRET_KEYS enabled.",
      },
      500
    );
  }

  try {
    const { data: evidenceRows, error: evidenceReadError } = await admin
      .from("gaptrack_evidence_files")
      .select("storage_path")
      .eq("owner_user_id", user.id);

    if (evidenceReadError) throw evidenceReadError;

    const storagePaths = (evidenceRows || [])
      .map((row: { storage_path?: string | null }) => String(row.storage_path || ""))
      .filter(Boolean);

    for (let i = 0; i < storagePaths.length; i += 100) {
      const chunk = storagePaths.slice(i, i + 100);
      if (!chunk.length) continue;
      const { error: storageError } = await admin.storage.from(EVIDENCE_BUCKET).remove(chunk);
      if (storageError) throw storageError;
    }

    const { error: evidenceDeleteError } = await admin
      .from("gaptrack_evidence_files")
      .delete()
      .eq("owner_user_id", user.id);
    if (evidenceDeleteError) throw evidenceDeleteError;

    const { error: sessionsDeleteError } = await admin
      .from("gaptrack_audit_sessions")
      .delete()
      .eq("owner_user_id", user.id);
    if (sessionsDeleteError) throw sessionsDeleteError;

    const { error: profileDeleteError } = await admin
      .from("gaptrack_profiles")
      .delete()
      .eq("id", user.id);
    if (profileDeleteError) throw profileDeleteError;

    const { error: authDeleteError } = await admin.auth.admin.deleteUser(user.id);
    if (authDeleteError) throw authDeleteError;

    return jsonResponse({
      ok: true,
      deleted_user_id: user.id,
      user_key_source: userResolution.source,
      admin_key_source: adminResolution.source,
    });
  } catch (error) {
    console.error("GapTrack account deletion failed", error);
    const message = error instanceof Error ? error.message : String(error || "Unknown deletion error");
    return jsonResponse({ ok: false, error: message, admin_key_source: adminResolution.source }, 500);
  }
});
