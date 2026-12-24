import { useEffect, useState } from "react";
import { ShieldCheck } from "lucide-react";
import { supabase } from "../lib/supabase";
import { Button } from "./ui/button";
import { Input } from "./ui/input";

// Never decide from a cached role, email or editable user metadata.
export async function sessionAllowed() {
  const { data, error } = await supabase.rpc("gaptrack_session_allowed");
  if (error || typeof data !== "boolean") throw new Error("Session check unavailable");
  return data;
}

type Factor = { id: string; label: string };
export function MfaRequired({ lang, unavailable }: { lang: string; unavailable: boolean }) {
  const fr = lang !== "en";
  const [factors, setFactors] = useState<Factor[]>([]);
  const [id, setId] = useState("");
  const [qr, setQr] = useState("");
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(true);
  const [failed, setFailed] = useState(unavailable);
  const [error, setError] = useState("");
  const retry = fr ? "Réessayer" : "Retry";
  const mfa = supabase.auth.mfa;

  useEffect(() => {
    if (unavailable) return;
    let live = true;
    async function load() {
      const { data, error } = await mfa.listFactors();
      if (error) throw error;
      if (!live) return;
      const verified = data.totp.filter(f => f.status === "verified");
      if (!verified.length && data.all.some(f => f.status === "verified")) throw new Error();
      setFactors(verified.map((f, i) => ({ id: f.id, label: f.friendly_name || "TOTP " + (i + 1) })));
      setId(verified[0]?.id || "");
      setBusy(false);
    }
    void load().catch(() => { if (live) setFailed(true); });
    return () => { live = false; };
  }, [unavailable, mfa]);

  async function enroll() {
    if (busy) return;
    setBusy(true);
    setError("");
    try {
      // Only remove unfinished enrollments created by this screen.
      const list = await mfa.listFactors();
      if (list.error) throw list.error;
      for (const f of list.data.all) {
        if (f.status === "unverified" && f.factor_type === "totp" && f.friendly_name === "GapTrack MFA") {
          const removed = await mfa.unenroll({ factorId: f.id });
          if (removed.error) throw removed.error;
        }
      }
      const { data, error } = await mfa.enroll({ factorType: "totp", issuer: "GapTrack", friendlyName: "GapTrack MFA" });
      if (error) throw error;
      setId(data.id);
      setQr(data.totp.qr_code);
    } catch {
      setError(fr ? "Configuration impossible. Actualise la page puis réessaie." : "Setup failed. Reload and retry.");
    } finally { setBusy(false); }
  }

  async function verify() {
    if (busy || !id || !/^\d{6}$/.test(code)) return;
    setBusy(true);
    setError("");
    try {
      const result = await mfa.challengeAndVerify({ factorId: id, code });
      if (result.error) throw result.error;
      setQr("");
      if (!(await sessionAllowed())) { setFailed(true); return; }
      // MFA_CHALLENGE_VERIFIED also triggers the app session listener.
      window.location.reload();
    } catch {
      setCode("");
      setError(fr ? "Vérification impossible. Essaie le prochain code de ton application." : "Verification failed. Try the next code.");
    } finally { setBusy(false); }
  }

  return (
    <main className="min-h-screen flex items-center justify-center bg-slate-950 text-slate-100 p-4">
      <section className="w-full max-w-md rounded-2xl border border-slate-700 bg-slate-900 p-6 space-y-5" aria-labelledby="mfa-title">
        <div className="flex items-center gap-2 text-blue-300"><ShieldCheck aria-hidden="true" /> GapTrack</div>
        <h1 id="mfa-title" className="text-2xl font-semibold">{fr ? "Double authentification" : "Two-factor authentication"}</h1>
        {failed ? <>
          <p role="alert">{fr ? "Impossible de vérifier la session. L’accès reste fermé." : "Session check unavailable. Access is locked."}</p>
          <Button onClick={() => window.location.reload()}>{retry}</Button>
        </> : !id ? busy ? <p role="status">{fr ? "Vérification…" : "Checking…"}</p> : <>
          <p>{fr ? "Pour accéder à ce compte, associe une application comme Microsoft Authenticator ou Google Authenticator." : "Link an authenticator app such as Microsoft Authenticator or Google Authenticator to access this account."}</p>
          <Button onClick={enroll}>{fr ? "Configurer la double authentification" : "Set up two-factor authentication"}</Button>
        </> : <form className="space-y-4" onSubmit={event => { event.preventDefault(); void verify(); }}>
          {qr && <>
            <p>{fr ? "Scanne ce QR code dans ton application d’authentification. Garde-le confidentiel." : "Scan this private QR code in your authenticator app. Never share it."}</p>
            <img className="mx-auto rounded-lg bg-white p-3" width={224} height={224} src={qr} alt="QR code TOTP" />
          </>}
          {factors.length > 1 && <select aria-label="Authenticator" className="bg-slate-800 p-2" value={id} onChange={e => setId(e.target.value)}>
            {factors.map(f => <option key={f.id} value={f.id}>{f.label}</option>)}
          </select>}
          <label htmlFor="mfa-code">{fr ? "Code à 6 chiffres de l’application" : "Six-digit code from your app"}</label>
          <Input id="mfa-code" className="bg-slate-950 text-white" inputMode="numeric" autoComplete="one-time-code" maxLength={6} pattern="[0-9]{6}" required value={code} onChange={e => setCode(e.target.value.replace(/\D/g, ""))} />
          <Button type="submit" disabled={busy || code.length !== 6}>{fr ? "Vérifier le code" : "Verify code"}</Button>
          {!qr && <p className="text-sm">{fr ? "Téléphone perdu ? Contacte le support GapTrack pour vérifier ton identité." : "Lost your phone? Contact GapTrack support to verify your identity."}</p>}
        </form>}
        {error && <p role="alert" className="text-red-300">{error}</p>}
        <button type="button" className="text-blue-300 underline" onClick={async () => {
          const result = await supabase.auth.signOut({ scope: "local" });
          if (result.error) setFailed(true);
          else window.location.replace("/login");
        }}>{fr ? "Se déconnecter" : "Sign out"}</button>
      </section>
    </main>
  );
}
