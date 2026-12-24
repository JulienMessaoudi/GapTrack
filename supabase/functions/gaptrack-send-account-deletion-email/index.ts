import { createClient } from "npm:@supabase/supabase-js@^2";

const ALLOWED_ORIGINS = new Set([
  "https://gaptrack.fr",
  "https://www.gaptrack.fr",
  "http://localhost:3000",
  "http://localhost:4321",
]);

function corsHeaders(req: Request): Record<string, string> {
  const origin = req.headers.get("origin") || "https://gaptrack.fr";

  return {
    "Access-Control-Allow-Origin": ALLOWED_ORIGINS.has(origin)
      ? origin
      : "https://gaptrack.fr",
    "Access-Control-Allow-Headers":
      "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

function json(
  req: Request,
  body: Record<string, unknown>,
  status = 200
) {
  return Response.json(body, {
    status,
    headers: corsHeaders(req),
  });
}

function firstValueFromJsonSecret(
  value: string | null | undefined
): string {
  const raw = String(value || "").trim();

  if (!raw) return "";

  try {
    const parsed = JSON.parse(raw);

    if (typeof parsed === "string") {
      return parsed.trim();
    }

    if (Array.isArray(parsed)) {
      const found = parsed.find(
        (item) =>
          typeof item === "string" &&
          item.trim()
      );

      return typeof found === "string"
        ? found.trim()
        : "";
    }

    if (parsed && typeof parsed === "object") {
      const preferred = (parsed as Record<string, unknown>)
        .default;

      if (
        typeof preferred === "string" &&
        preferred.trim()
      ) {
        return preferred.trim();
      }

      const found = Object.values(parsed).find(
        (item) =>
          typeof item === "string" &&
          item.trim()
      );

      return typeof found === "string"
        ? found.trim()
        : "";
    }
  } catch {
    return raw;
  }

  return "";
}

function getSecretKey(): string {
  return (
    firstValueFromJsonSecret(
      Deno.env.get("SUPABASE_SECRET_KEYS")
    ) ||
    Deno.env.get("SERVICE_ROLE_KEY") ||
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ||
    ""
  );
}

function getPublicKey(): string {
  return (
    firstValueFromJsonSecret(
      Deno.env.get("SUPABASE_PUBLISHABLE_KEYS")
    ) ||
    Deno.env.get("SUPABASE_ANON_KEY") ||
    ""
  );
}

function normalizeRedirect(
  value: unknown
): string | null {
  try {
    const url = new URL(String(value || ""));

    if (!ALLOWED_ORIGINS.has(url.origin)) {
      return null;
    }

    if (url.pathname !== "/app") {
      return null;
    }

    if (
      url.searchParams.get(
        "gaptrack_delete_confirm"
      ) !== "1"
    ) {
      return null;
    }

    return url.toString();
  } catch {
    return null;
  }
}

function escapeHtml(value: string): string {
  return value
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#039;");
}

function buildDeletionEmail(params: {
  email: string;
  confirmationUrl: string;
}): string {
  const email = escapeHtml(params.email);
  const confirmationUrl = escapeHtml(
    params.confirmationUrl
  );

  return `<!doctype html>
<html lang="fr">
<head>
  <meta charset="utf-8">
  <meta
    name="viewport"
    content="width=device-width,initial-scale=1"
  >
  <title>
    Confirmez la suppression de votre compte GapTrack
  </title>
</head>

<body
  style="
    margin:0;
    padding:0;
    background:#071126;
    font-family:Arial,Helvetica,sans-serif;
    color:#ffffff;
  "
>
<table
  role="presentation"
  width="100%"
  cellspacing="0"
  cellpadding="0"
  border="0"
  bgcolor="#071126"
  style="
    width:100%;
    background:#071126;
    padding:40px 16px;
  "
>
<tr>
<td align="center">

<table
  role="presentation"
  width="100%"
  cellspacing="0"
  cellpadding="0"
  border="0"
  bgcolor="#101c36"
  style="
    width:100%;
    max-width:650px;
    background:#101c36;
    border:1px solid #244b88;
    border-radius:18px;
    overflow:hidden;
  "
>

<!-- HEADER -->
<tr>
<td
  bgcolor="#173c7a"
  style="
    padding:34px 38px;
    background:#173c7a;
    border-bottom:1px solid #4e81cf;
  "
>
  <div
    style="
      color:#ffffff;
      font-size:34px;
      font-weight:800;
      line-height:1.1;
    "
  >
    GapTrack
  </div>

  <div
    style="
      margin-top:8px;
      color:#c7d8f5;
      font-size:16px;
    "
  >
    Audit SSI et gestion des preuves
  </div>
</td>
</tr>


<!-- CONTENT -->
<tr>
<td style="padding:44px 38px;">

  <div
    style="
      display:inline-block;
      padding:8px 14px;
      border:1px solid #ef4444;
      border-radius:999px;
      color:#fca5a5;
      font-size:12px;
      font-weight:700;
      letter-spacing:.4px;
    "
  >
    SUPPRESSION DU COMPTE
  </div>


  <h1
    style="
      margin:28px 0 20px;
      color:#ffffff;
      font-size:30px;
      line-height:1.25;
    "
  >
    Confirmez la suppression
    de votre compte
  </h1>


  <p
    style="
      margin:0 0 18px;
      color:#cbd5e1;
      font-size:17px;
      line-height:1.7;
    "
  >
    Une demande de suppression définitive
    de votre compte GapTrack a été effectuée.
  </p>


  <p
    style="
      margin:0 0 18px;
      color:#cbd5e1;
      font-size:17px;
      line-height:1.7;
    "
  >
    Compte concerné :
    <strong style="color:#ffffff;">
      ${email}
    </strong>
  </p>


  <p
    style="
      margin:0;
      color:#cbd5e1;
      font-size:17px;
      line-height:1.7;
    "
  >
    Cliquez sur le bouton ci-dessous
    pour confirmer votre identité et poursuivre
    la procédure de suppression.
  </p>


  <!-- BUTTON -->
  <table
    role="presentation"
    cellspacing="0"
    cellpadding="0"
    border="0"
    style="margin:32px 0;"
  >
    <tr>
      <td
        bgcolor="#dc2626"
        style="
          background:#dc2626;
          border-radius:10px;
        "
      >
        <a
          href="${confirmationUrl}"
          style="
            display:inline-block;
            padding:16px 25px;
            color:#ffffff;
            text-decoration:none;
            font-size:16px;
            font-weight:700;
          "
        >
          Confirmer la suppression
        </a>
      </td>
    </tr>
  </table>


  <!-- WARNING -->
  <div
    style="
      padding:20px;
      border:1px solid #a33b45;
      border-radius:12px;
      background:#32151e;
      color:#fecaca;
      font-size:14px;
      line-height:1.65;
    "
  >
    <strong>
      Attention :
    </strong>

    cette procédure entraînera la suppression
    définitive de votre compte GapTrack et
    des données serveur associées une fois
    la confirmation finale effectuée
    dans l'application.
  </div>


  <!-- IGNORE -->
  <div
    style="
      margin-top:24px;
      padding:18px;
      border:1px solid #244b88;
      border-radius:12px;
      color:#a9bad5;
      font-size:14px;
      line-height:1.65;
    "
  >
    Si vous n'êtes pas à l'origine
    de cette demande, ignorez simplement
    cet e-mail.

    Votre compte ne sera pas supprimé
    tant que la procédure n'est pas
    confirmée.
  </div>

</td>
</tr>


<!-- FOOTER -->
<tr>
<td
  bgcolor="#091329"
  style="
    padding:24px 38px;
    background:#091329;
    border-top:1px solid #244b88;
    color:#8194b4;
    font-size:13px;
    line-height:1.7;
  "
>
  Cet e-mail automatique a été envoyé
  par GapTrack.

  <br>

  Assistance :
  <a
    href="mailto:contact@gaptrack.fr"
    style="color:#60a5fa;"
  >
    contact@gaptrack.fr
  </a>
</td>
</tr>

</table>

</td>
</tr>
</table>
</body>
</html>`;
}


Deno.serve(async (req: Request) => {

  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: corsHeaders(req),
    });
  }


  if (req.method !== "POST") {
    return json(
      req,
      {
        ok: false,
        error: "Method not allowed",
      },
      405
    );
  }


  const origin =
    req.headers.get("origin") || "";

  if (
    origin &&
    !ALLOWED_ORIGINS.has(origin)
  ) {
    return json(
      req,
      {
        ok: false,
        error: "Origin not allowed",
      },
      403
    );
  }


  // =====================================================
  // ENVIRONMENT
  // =====================================================

  const supabaseUrl =
    Deno.env.get("SUPABASE_URL") || "";

  const secretKey =
    getSecretKey();

  const publicKey =
    getPublicKey();

  const resendApiKey =
    Deno.env.get("RESEND_API_KEY") || "";

  const fromEmail =
    Deno.env.get("CONTACT_FROM_EMAIL") ||
    "GapTrack <contact@gaptrack.fr>";


  if (
    !supabaseUrl ||
    !secretKey ||
    !publicKey ||
    !resendApiKey
  ) {
    return json(
      req,
      {
        ok: false,
        error:
          "Configuration serveur incomplète.",
        hasSupabaseUrl: Boolean(supabaseUrl),
        hasSecretKey: Boolean(secretKey),
        hasPublicKey: Boolean(publicKey),
        hasResendApiKey: Boolean(resendApiKey),
      },
      500
    );
  }


  // =====================================================
  // AUTHENTICATED USER
  // =====================================================

  const authorization =
    req.headers.get("Authorization") || "";

  if (
    !authorization.startsWith("Bearer ")
  ) {
    return json(
      req,
      {
        ok: false,
        error: "Authentication required",
      },
      401
    );
  }


  const userClient = createClient(
    supabaseUrl,
    publicKey,
    {
      global: {
        headers: {
          Authorization: authorization,
        },
      },
      auth: {
        persistSession: false,
        autoRefreshToken: false,
      },
    }
  );


  const {
    data: { user },
    error: userError,
  } = await userClient.auth.getUser();


  if (
    userError ||
    !user?.id ||
    !user.email
  ) {
    return json(
      req,
      {
        ok: false,
        error:
          "Session utilisateur invalide ou expirée.",
      },
      401
    );
  }


  // =====================================================
  const access = await userClient.rpc("gaptrack_session_allowed");
  if (access.error || access.data !== true) {
    return json(req, { ok: false, error: "MFA_REQUIRED" }, 403);
  }

  // BODY + REDIRECT VALIDATION
  // =====================================================

  let body: {
    redirectTo?: unknown;
  } = {};

  try {
    body = await req.json();
  } catch {
    return json(
      req,
      {
        ok: false,
        error: "Invalid JSON body",
      },
      400
    );
  }


  const redirectTo =
    normalizeRedirect(body.redirectTo);

  if (!redirectTo) {
    return json(
      req,
      {
        ok: false,
        error:
          "URL de confirmation invalide.",
      },
      400
    );
  }


  // =====================================================
  // ADMIN CLIENT
  // =====================================================

  const admin = createClient(
    supabaseUrl,
    secretKey,
    {
      auth: {
        persistSession: false,
        autoRefreshToken: false,
      },
    }
  );


  // =====================================================
  // GENERATE SECURE SUPABASE MAGIC LINK
  // =====================================================

  const {
    data: linkData,
    error: linkError,
  } = await admin.auth.admin.generateLink({
    type: "magiclink",
    email: user.email,
    options: {
      redirectTo,
    },
  });


  if (linkError) {
    console.error(
      "Unable to generate deletion magic link",
      linkError
    );

    return json(
      req,
      {
        ok: false,
        error:
          "Impossible de générer le lien de validation.",
      },
      500
    );
  }


  const confirmationUrl =
    linkData?.properties?.action_link;


  if (!confirmationUrl) {
    return json(
      req,
      {
        ok: false,
        error:
          "Supabase n'a retourné aucun lien de validation.",
      },
      500
    );
  }


  // =====================================================
  // SEND CUSTOM EMAIL THROUGH RESEND
  // =====================================================

  const subject =
    "Confirmez la suppression de votre compte";


  const text = [
    "GapTrack",
    "",
    "Confirmez la suppression de votre compte.",
    "",
    `Compte : ${user.email}`,
    "",
    "Une demande de suppression définitive de votre compte GapTrack a été effectuée.",
    "",
    "Pour poursuivre :",
    confirmationUrl,
    "",
    "Si vous n'êtes pas à l'origine de cette demande, ignorez cet e-mail.",
    "",
    "Assistance : contact@gaptrack.fr",
  ].join("\n");


  const resendResponse = await fetch(
    "https://api.resend.com/emails",
    {
      method: "POST",

      headers: {
        "Authorization":
          `Bearer ${resendApiKey}`,
        "Content-Type":
          "application/json",
      },

      body: JSON.stringify({
        from: fromEmail,
        to: [user.email],
        subject,
        html: buildDeletionEmail({
          email: user.email,
          confirmationUrl,
        }),
        text,
      }),
    }
  );


  const resendData =
    await resendResponse
      .json()
      .catch(() => ({}));


  if (!resendResponse.ok) {
    console.error(
      "Resend rejected deletion email",
      resendData
    );

    return json(
      req,
      {
        ok: false,
        error:
          "L'e-mail de validation n'a pas pu être envoyé.",
      },
      502
    );
  }


  return json(req, {
    ok: true,
    emailSent: true,
  });
});