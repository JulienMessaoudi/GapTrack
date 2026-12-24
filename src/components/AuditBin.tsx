import { useRef, useState } from "react";
import { Archive, RotateCcw, X } from "lucide-react";
import { supabase } from "../lib/supabase";
import { Button } from "./ui/button";

type Entry = {
  ticket: string; audit: string; file: string | null; control: string;
  removed: string; validated: boolean; archived: boolean; local: boolean;
};

export async function binRequest(args: { op: "list" | "audit" | "proof" | "restore"; audit?: string; control?: string; item?: string; ref?: string }) {
  const { data, error } = await supabase.rpc("gaptrack_bin", args);
  if (error) throw error;
  if (args.op === "list" && Array.isArray(data)) return data as Entry[];
  if (data !== true) throw new Error("BIN_UNCONFIRMED");
  return [];
}

export function AuditBin({ lang, flush, disabled }: { lang: string; flush: () => Promise<void>; disabled: boolean }) {
  const fr = lang === "fr";
  const dialog = useRef<HTMLDialogElement>(null);
  const [rows, setRows] = useState<Entry[]>([]);
  const [archive, setArchive] = useState(false);
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState("");
  const title = fr ? "Corbeille" : "Trash";
  const shown = rows.filter(row => row.archived === archive);

  async function run(ref?: string) {
    if (busy) return;
    setBusy(true);
    setFailure("");
    if (!ref) {
      setRows([]);
      setArchive(false);
      dialog.current?.showModal();
    }
    try {
      await flush();
      if (ref) {
        await binRequest({ op: "restore", ref });
        window.location.reload();
      } else setRows(await binRequest({ op: "list" }));
    } catch (error) {
      setFailure((error as {message?:string})?.message === "BIN_FREE_LIMIT"
        ? (fr ? "Free autorise un audit actif. Déplacez l’audit actuel dans la corbeille avant la restauration." : "Move the current audit to trash first on Free.")
        : (fr ? "Opération non confirmée. Fermez puis rouvrez la corbeille." : "Operation not confirmed. Close and reopen the trash."));
    } finally { setBusy(false); }
  }

  return <>
    <Button size="sm" variant="outline" type="button" disabled={disabled || busy} onClick={() => run()} title={title} aria-label={title}>
      <Archive className="h-4 w-4" /><span className="hidden sm:inline ml-2">{title}</span>
    </Button>
    <dialog ref={dialog} onCancel={e => { if (busy) e.preventDefault(); }} aria-label={title}
      className="m-auto w-[94vw] max-w-xl max-h-[85vh] overflow-auto rounded-xl border bg-background text-foreground p-5 shadow-xl backdrop:bg-black/60">
      <div className="flex items-center justify-between mb-3">
        <h2 className="font-semibold text-lg">{fr ? "Audits et preuves" : "Audits and evidence"}</h2>
        <Button type="button" size="icon" variant="ghost" disabled={busy} onClick={() => dialog.current?.close()} aria-label={fr ? "Fermer" : "Close"}><X className="h-5 w-5" /></Button>
      </div>
      <p className="text-sm text-muted-foreground mb-4">{fr
        ? "Après 30 jours, les éléments passent aux archives. Les preuves validées y vont directement. Restaurez d’abord l’audit pour accéder à sa corbeille."
        : "Items are archived after 30 days. Validated evidence is archived immediately. Restore the audit first to see its removed evidence."}</p>
      <div className="flex gap-2 mb-4">{[false,true].map(a =>
        <Button key={String(a)} type="button" size="sm" aria-pressed={a === archive} variant={a === archive ? "default" : "outline"} onClick={() => setArchive(a)}>
          {a ? "Archives" : title} ({rows.filter(row => row.archived === a).length})
        </Button>)}</div>
      {failure ? <p role="alert">{failure}</p>
        : busy ? <p role="status">{fr ? "Synchronisation…" : "Syncing…"}</p>
        : !shown.length ? <p className="text-sm">{fr ? "Aucun élément." : "No items."}</p>
        : shown.map(row => <div key={row.ticket} className="flex flex-wrap gap-3 justify-between items-center border-t py-3">
          <div className="min-w-0 flex-1 text-sm break-words">
            <strong>{row.file || row.audit}</strong>
            <div className="text-muted-foreground">{row.file ? row.audit + " · " + row.control : "Audit"} · {new Date(row.removed).toLocaleDateString(fr ? "fr-FR" : "en-GB")}</div>
            {row.validated && <p>{fr ? "Preuve validée · contrôle à revoir après restauration" : "Validated evidence · review after restore"}</p>}
            {row.local && <p>{fr ? "Fichier local disponible uniquement dans le navigateur d’origine." : "Local file available only in the original browser."}</p>}
          </div>
          <Button type="button" size="sm" variant="outline" onClick={() => run(row.ticket)}>
            <RotateCcw className="h-4 w-4 mr-2" />{fr ? "Restaurer" : "Restore"}
          </Button>
        </div>)}
    </dialog>
  </>;
}
