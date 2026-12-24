import { createClient } from "npm:@supabase/supabase-js@2.107.0";

const origins = new Set(["https://gaptrack.fr", "https://www.gaptrack.fr"]);
const limit = 10485760;
const mime = new Map(Object.entries({
  pdf: "application/pdf", png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg",
  txt: "text/plain", csv: "text/csv",
  docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  pptx: "application/vnd.openxmlformats-officedocument.presentationml.presentation",
}));
const safe = (value: string) => /^[a-zA-Z0-9_-][a-zA-Z0-9._-]{0,159}$/.test(value) && !value.includes("..");
const env = (key: string) => Deno.env.get(key) || "";
const url = env("SUPABASE_URL");
const options = { persistSession: false, autoRefreshToken: false };
const admin = createClient(url, env("SUPABASE_SERVICE_ROLE_KEY"), { auth: options });
const quarantine = admin.storage.from("gaptrack-scan-quarantine");

async function purge() {
  const {data, error} = await admin.rpc("gaptrack_expired_scan_keys");
  if (error) throw error;
  if (data?.length) {
    const result = await quarantine.remove(data.map((row: {name: string}) => row.name));
    if (result.error) throw result.error;
  }
}

Deno.serve(async req => {
  const origin = req.headers.get("origin") || "";
  const headers = {
    "Access-Control-Allow-Origin": origins.has(origin) ? origin : "https://gaptrack.fr",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS", "Cache-Control":"no-store", Vary:"Origin",
  };
  const reply = (status: string, code = 200) => Response.json({status}, {status:code,headers});
  if (origin && !origins.has(origin)) return reply("denied",403);
  if (req.method === "OPTIONS") return new Response(null,{headers});
  if (req.method !== "POST") return reply("invalid",405);
  const authorization = req.headers.get("authorization") || "";
  if (!authorization.startsWith("Bearer ")) return reply("denied",401);
  try {
    if (new URL(req.url).pathname.endsWith("/purge")) {
      if (authorization !== "Bearer " + env("SUPABASE_SERVICE_ROLE_KEY")) return reply("denied",403);
      await purge();
      return reply("purged");
    }
    const caller = createClient(url, env("SUPABASE_ANON_KEY"), {
      global:{headers:{Authorization:authorization}},auth:options
    });
    const {data:auth, error} = await caller.auth.getUser(authorization.slice(7));
    if (error || !auth.user) return reply("denied",401);
    const context = async () => {
      const {data,error} = await caller.rpc("gaptrack_scan_context");
      if (error || !data || data.uid !== auth.user.id || !safe(data.scope)) return null;
      return data.scope as string;
    };
    const scope = await context();
    if (!scope) return reply("denied",403);
    const token = env("SCAN_TOKEN");
    const endpoint = env("SCAN_URL");
    if (token.length < 43 || !/^https:\/\/[a-z0-9.-]+\/scan$/i.test(endpoint)) return reply("unavailable");
    const size = Number(req.headers.get("content-length"));
    if (size > limit + 16384 || !req.body) return reply("invalid");
    const reader = req.body.getReader();
    const chunks: BlobPart[] = [];
    let total = 0;
    while (true) {
      const {done,value} = await reader.read();
      if (done) break;
      total += value.length;
      if (total > limit + 16384) { await reader.cancel(); return reply("invalid"); }
      chunks.push(value.slice().buffer);
    }
    const form = await new Response(new Blob(chunks),{headers:{"content-type":req.headers.get("content-type") || ""}}).formData();
    const file = form.get("file");
    const audit = String(form.get("audit") || "");
    const control = String(form.get("control") || "");
    const id = String(form.get("id") || "");
    if (!(file instanceof File) || !file.size || file.size > limit || !safe(audit) || !safe(control)
        || !/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(id)) return reply("invalid");
    const name = file.name;
    const ext = name.split(".").pop()?.toLowerCase() || "";
    const type = mime.get(ext);
    if (!name.includes(".") || !safe(id+"-"+name) || !type) return reply("invalid");
    const path = [scope,audit,control,id+"-"+name].join("/");
    const bytes = await file.arrayBuffer();
    const digest = Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes)),n=>n.toString(16).padStart(2,"0")).join("");
    await purge();
    const key = auth.user.id + "/" + crypto.randomUUID();
    const staged = await quarantine.upload(key,bytes,{contentType:"application/octet-stream",upsert:false,cacheControl:"0"});
    if (staged.error) return reply("unavailable");
    const res = await fetch(endpoint,{method:"POST",body:bytes,redirect:"error",signal:AbortSignal.timeout(45000),
      headers:{Authorization:"Bearer "+token,"Content-Type":"application/octet-stream","X-Format":ext}});
    if (!res.ok) return reply("pending");
    const scan = await res.json();
    if (scan.sha256 !== digest) return reply("pending");
    if (scan.verdict === "blocked" || scan.verdict === "invalid") return reply(scan.verdict);
    if (scan.verdict !== "clean") return reply("pending");
    if (await context() !== scope) return reply("denied",403);
    const saved = await admin.storage.from("gaptrack-evidence").upload(path,bytes,{
      contentType:type,cacheControl:"0",upsert:false,metadata:{sha256:digest}
    });
    if (saved.error) return reply("unavailable");
    await quarantine.remove([key]).catch(()=>undefined);
    return Response.json({status:"clean",path,sha256:digest,type},{headers});
  } catch {
    return reply("unavailable");
  }
});
