import { useEffect, useRef, useState } from "react";

type Turnstile = {
  render: (node: HTMLElement, options: Record<string, unknown>) => string;
  remove: (id: string) => void;
};

const sitekey = (import.meta.env.PUBLIC_TURNSTILE_SITE_KEY || "").trim();
const scriptUrl = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";

export default function ContactTurnstile({ onToken }: { onToken: (token: string) => void }) {
  const container = useRef<HTMLDivElement>(null);
  const [failed, setFailed] = useState(!sitekey);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    if (!sitekey) return;
    let active = true;
    let widgetId: string | undefined;
    const api = () => (window as Window & { turnstile?: Turnstile }).turnstile;
    const fail = () => {
      if (!active) return;
      onToken("");
      setFailed(true);
    };
    const timer = window.setTimeout(fail, 15000);
    function render() {
      if (!active || !container.current) return;
      window.clearTimeout(timer);
      try {
        const turnstile = api();
        if (!turnstile) return fail();
        widgetId = turnstile.render(container.current, {
          sitekey, action: "contact", theme: "dark", language: "fr",
          size: container.current.clientWidth < 300 ? "compact" : "flexible",
          retry: "never",
          callback: (token: string) => {
            if (active) {
              setFailed(false);
              onToken(token);
            }
          },
          "expired-callback": () => { if (active) onToken(""); },
          "refresh-expired": "auto",
          "error-callback": fail,
          "timeout-callback": fail,
        });
      } catch {
        fail();
      }
    }
    const script = document.createElement("script");
    if (api()) render();
    else {
      script.src = scriptUrl;
      script.async = true;
      script.onload = render;
      script.onerror = fail;
      document.head.appendChild(script);
    }
    return () => {
      active = false;
      window.clearTimeout(timer);
      script.remove();
      if (widgetId !== undefined) api()?.remove(widgetId);
    };
  }, [attempt, onToken]);

  return (
    <div>
      <div ref={container} />
      {failed && (
        <div className="gt-contact-error" role="alert">
          Vérification anti-spam indisponible.{" "}
          {sitekey && <button type="button" onClick={() => {
            setFailed(false);
            onToken("");
            setAttempt((value) => value + 1);
          }}>Réessayer</button>}{" "}
          Vous pouvez écrire à <a href="mailto:contact@gaptrack.fr">contact@gaptrack.fr</a>.
        </div>
      )}
    </div>
  );
}
