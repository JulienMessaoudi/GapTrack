import { LandingHomePage } from "./LandingHomePage";

type LandingPageView = "plateforme" | "apropos" | "securite" | "confidentialite" | "mentions-legales" | "cgu";
type SubscriptionPlan = "free" | "premium_solo" | "premium_team";

function pathForPage(page: LandingPageView): string {
  if (page === "apropos") return "/a-propos";
  if (page === "securite") return "/securite";
  if (page === "confidentialite") return "/confidentialite";
  if (page === "mentions-legales") return "/mentions-legales";
  if (page === "cgu") return "/cgu";
  return "/";
}

export default function LandingHomePageClient({
  initialPage,
}: {
  initialPage?: LandingPageView;
}) {
  const handleAccess = (plan?: SubscriptionPlan) => {
    try {
      if (plan) {
        window.sessionStorage.setItem("gaptrack_selected_plan", plan);
      }
    } catch {
      // Session storage can be unavailable in some browser privacy modes.
    }

    window.location.href = "/login";
  };

  const handleNavigate = (page: LandingPageView) => {
    const nextPath = pathForPage(page);

    if (window.location.pathname !== nextPath) {
      window.history.pushState({}, "", nextPath);
    }
  };

  return (
    <LandingHomePage
      initialPage={initialPage}
      onAccess={handleAccess}
      onNavigate={handleNavigate}
    />
  );
}
