import React, { useEffect, useState } from "react";
import {
  ArrowRight,
  BarChart3,
  CheckCircle2,
  ClipboardCheck,
  Ear,
  Eye,
  FileText,
  Lock,
  Grid2X2,
  Layers,
  Lightbulb,
  Linkedin,
  ListTodo,
  Mail,
  Settings,
  Shield,
  ShieldCheck,
  Star,
  Target,
  Users,
} from "lucide-react";
import "./LandingHomePage.css";

type LandingPageView = "plateforme" | "apropos" | "securite" | "confidentialite" | "mentions-legales" | "cgu";
type SubscriptionPlan = "free" | "premium_solo" | "premium_team";
type PremiumPlan = "premium_solo" | "premium_team";

const CONTACT_EMAIL = "contact@gaptrack.fr";
const SITE_URL = "https://gaptrack.fr";
const GAPTRACK_LINKEDIN_URL = "https://www.linkedin.com/company/gaptrack/";
const JULIEN_LINKEDIN_URL = "https://www.linkedin.com/in/julien-messaoudi/";

type ContactRequestKind = "contact" | "premium" | "support" | "privacy";

function buildContactFormUrl(params: {
  type?: ContactRequestKind;
  email?: string;
  name?: string;
  organization?: string;
  source?: string;
  plan?: PremiumPlan;
} = {}): string {
  const search = new URLSearchParams();
  search.set("type", params.type || "contact");

  if (params.email?.trim()) search.set("email", params.email.trim());
  if (params.name?.trim()) search.set("name", params.name.trim());
  if (params.organization?.trim()) search.set("organization", params.organization.trim());
  if (params.source?.trim()) search.set("source", params.source.trim());
  if (params.plan) search.set("plan", params.plan);

  return `/contact?${search.toString()}`;
}

function handleSeoLinkClick(event: React.MouseEvent<HTMLAnchorElement>, action: () => void): void {
  // Let the browser keep native link behaviours such as open in a new tab,
  // copy link address, or download/search-engine discovery through href.
  if (
    event.defaultPrevented ||
    event.button !== 0 ||
    event.metaKey ||
    event.ctrlKey ||
    event.shiftKey ||
    event.altKey
  ) {
    return;
  }

  event.preventDefault();
  action();
}

function landingPageFromPathname(pathname: string): LandingPageView | null {
  const path = String(pathname || "/").replace(/\/+$/, "") || "/";

  if (path === "/") return "plateforme";
  if (path === "/a-propos") return "apropos";
  if (path === "/securite") return "securite";
  if (path === "/confidentialite") return "confidentialite";
  if (path === "/mentions-legales") return "mentions-legales";
  if (path === "/cgu") return "cgu";

  return null;
}

function landingPageFromCurrentLocation(fallback: LandingPageView): LandingPageView {
  if (typeof window === "undefined") return fallback;
  return landingPageFromPathname(window.location.pathname) || fallback;
}

const GAPTRACK_FAQS = [
  {
    question: "À quoi sert GapTrack ?",
    answer: "GapTrack est un logiciel d’audit SSI qui aide à centraliser les audits, les preuves, les écarts, les plans d’action et les indicateurs de conformité dans un espace sécurisé.",
  },
  {
    question: "Quels référentiels peut-on utiliser dans GapTrack ?",
    answer: "GapTrack est indépendant du référentiel utilisé. La plateforme ne fournit ni catalogue de référentiels ni contenu normatif préchargé : le RSSI, l’auditeur ou l’organisation renseigne le nom du référentiel et importe sa propre grille d’audit au format JSON ou XLSX. GapTrack sert ensuite à piloter les contrôles, les preuves, les écarts et les plans d’action.",
  },
  {
    question: "Quelle est la différence entre Free, Premium Solo et Premium Team ?",
    answer: "Free permet de découvrir GapTrack pendant 14 jours avec un audit, un utilisateur et des fichiers de preuve locaux. Premium Solo débloque l’usage professionnel individuel avec audits illimités, exports PDF/CSV et stockage cloud privé. Premium Team inclut les rôles, les affectations, le stockage partagé, la validation des preuves, le journal avancé et les modèles personnalisés. Le forfait de 99 € HT par mois couvre jusqu’à 3 utilisateurs. Chaque utilisateur supplémentaire coûte 19 € HT par mois.",
  },
  {
    question: "Comment GapTrack aide-t-il à suivre les écarts de conformité ?",
    answer: "La plateforme permet d’identifier les écarts, de les prioriser, de suivre leur statut et de rattacher des plans d’action afin de piloter la remédiation dans le temps.",
  },
];


// Use a native timeline where available. ScrollTrigger is only loaded for
// engines without scroll timelines or the embedded app's own scroll port.
function bindScrollProgress(root: HTMLElement) {
  const page = root.closest(".gth-public");
  if (page && CSS.supports("animation-timeline: scroll(root block)")) return;
  const bar = root.querySelector<HTMLElement>(".gth-scroll-progress");
  const visual = root.querySelector<HTMLElement>(".gth-privacy-visual");
  if (!bar) return;

  let disposed = false;
  let release: (() => void) | undefined;
  const render = (progress: number) => {
    bar.style.transform = `scaleX(${progress})`;
    visual?.style.setProperty("--gth-sheen-x", `${progress * 120 - 60}%`);
  };
  void Promise.all([import("gsap"), import("gsap/ScrollTrigger")]).then(([{ gsap }, { ScrollTrigger }]) => {
    if (disposed) return;
    gsap.registerPlugin(ScrollTrigger);
    const trigger = ScrollTrigger.create({
      scroller: page ? window : root,
      start: 0,
      end: "max",
      onUpdate: self => render(self.progress),
      onRefresh: self => render(self.progress),
    });
    release = () => trigger.kill();
  }).catch(() => {
    // A missing optional chunk must never block reading or navigation.
    if (disposed) return;
    const port = page ? window : root;
    const scroller = page ? document.documentElement : root;
    let frame = 0;
    let range = 1;
    const update = () => {
      frame = 0;
      render(Math.max(0, Math.min(1, scroller.scrollTop / range)));
    };
    const schedule = () => { if (!frame) frame = requestAnimationFrame(update); };
    const resize = new ResizeObserver(() => {
      range = Math.max(1, scroller.scrollHeight - scroller.clientHeight);
      schedule();
    });
    resize.observe(root);
    resize.observe(root.querySelector(".gth-route-panel")!);
    port.addEventListener("scroll", schedule, { passive: true });
    release = () => {
      cancelAnimationFrame(frame);
      resize.disconnect();
      port.removeEventListener("scroll", schedule);
    };
  });
  return () => {
    disposed = true;
    release?.();
    bar.style.removeProperty("transform");
    visual?.style.removeProperty("--gth-sheen-x");
  };
}

function useAppleLikeLandingEffects(activePage: LandingPageView) {
  const rootRef = React.useRef<HTMLElement>(null);
  useEffect(() => {
    const root = rootRef.current;
    if (!root) return;
    const motion = window.matchMedia("(prefers-reduced-motion: reduce)");
    const mouse = window.matchMedia("(min-width: 821px) and (hover: hover) and (pointer: fine)");
    const halo = root.querySelector<HTMLElement>(".gth-pointer");
    const release = bindScrollProgress(root);
    let frame = 0;
    let x = 0;
    let y = 0;
    const draw = () => {
      frame = 0;
      if (halo) halo.style.transform = `translate3d(${x}px, ${y}px, 0)`;
    };
    const move = (event: PointerEvent) => {
      if (event.pointerType === "touch") return;
      x = event.clientX;
      y = event.clientY;
      if (!frame) frame = requestAnimationFrame(draw);
    };

    const entrances = new Set<Animation>();
    const loops = root.querySelectorAll<HTMLElement>(
      ".gth-dashboard-hero, .gth-scroll-cue span, .gth-privacy-orbit, .gth-hero h1 span, .gth-about-copy h1 span"
    );
    let observer: IntersectionObserver | undefined;
    const reset = () => {
      observer?.disconnect();
      entrances.forEach(animation => animation.cancel());
      entrances.clear();
      root.removeEventListener("pointermove", move);
      cancelAnimationFrame(frame);
      frame = 0;
      halo?.style.removeProperty("transform");
      loops.forEach(el => el.classList.remove("gth-paused"));
    };
    const setup = () => {
      reset();
      if (motion.matches) return;
      if (mouse.matches) root.addEventListener("pointermove", move, { passive: true });
      if (!("IntersectionObserver" in window)) return;
      const below = new WeakSet<Element>();
      observer = new IntersectionObserver((entries, io) => {
        for (const entry of entries) {
          const el = entry.target;
          if (!el.classList.contains("gth-reveal")) {
            el.classList.toggle("gth-paused", !entry.isIntersecting);
            continue;
          }
          // No hidden initial state. Only animate a block entering from below.
          if (entry.isIntersecting) {
            if (below.has(el) && entry.boundingClientRect.top > 0) {
              const animation = el.animate([{ opacity: 0, translate: "0 22px" }, { opacity: 1, translate: "0 0" }],
                { duration: 420, easing: "cubic-bezier(.22,1,.36,1)" });
              entrances.add(animation);
              animation.onfinish = () => entrances.delete(animation);
            }
            io.unobserve(el);
          } else if (entry.boundingClientRect.top > 0) below.add(el);
        }
      });
      loops.forEach(el => observer?.observe(el));
      root.querySelectorAll(".gth-reveal").forEach(el => {
        if (!el.parentElement?.closest(".gth-reveal")) observer?.observe(el);
      });
    };
    const visibility = () => root.classList.toggle("gth-hidden", document.hidden);
    visibility();
    setup();
    document.addEventListener("visibilitychange", visibility);
    motion.addEventListener("change", setup);
    mouse.addEventListener("change", setup);
    return () => {
      document.removeEventListener("visibilitychange", visibility);
      motion.removeEventListener("change", setup);
      mouse.removeEventListener("change", setup);
      reset();
      release?.();
    };
  }, [activePage]);
  return rootRef;
}

function JsonLd() {
  const softwareApplicationSchema = {
    "@context": "https://schema.org",
    "@type": "SoftwareApplication",
    name: "GapTrack",
    applicationCategory: "BusinessApplication",
    operatingSystem: "Web",
    url: `${SITE_URL}/`,
    description:
      "GapTrack est un logiciel d’audit SSI indépendant du référentiel : importez votre propre grille d’audit au format JSON ou XLSX, puis centralisez les contrôles, les preuves, les écarts et les plans d’action.",
    offers: {
      "@type": "Offer",
      price: "0",
      priceCurrency: "EUR",
    },
    publisher: {
      "@type": "Organization",
      name: "GapTrack",
      url: `${SITE_URL}/`,
    },
  };

  const faqSchema = {
    "@context": "https://schema.org",
    "@type": "FAQPage",
    mainEntity: GAPTRACK_FAQS.map((faq) => ({
      "@type": "Question",
      name: faq.question,
      acceptedAnswer: {
        "@type": "Answer",
        text: faq.answer,
      },
    })),
  };

  return (
    <>
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{
          __html: JSON.stringify(softwareApplicationSchema),
        }}
      />
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{
          __html: JSON.stringify(faqSchema),
        }}
      />
    </>
  );
}

export function LandingHomePage({
  onAccess,
  initialPage = "plateforme",
  onNavigate,
}: {
  onAccess: (plan?: SubscriptionPlan) => void;
  initialPage?: LandingPageView;
  onNavigate?: (page: LandingPageView) => void;
}) {
  const [page, setPage] = useState<LandingPageView>(() => landingPageFromCurrentLocation(initialPage));

  useEffect(() => {
    setPage(landingPageFromCurrentLocation(initialPage));
  }, [initialPage]);

  useEffect(() => {
    if (typeof window === "undefined") return;

    const syncFromPath = () => {
      setPage(landingPageFromCurrentLocation(initialPage));
    };

    window.addEventListener("popstate", syncFromPath);
    window.addEventListener("pageshow", syncFromPath);

    return () => {
      window.removeEventListener("popstate", syncFromPath);
      window.removeEventListener("pageshow", syncFromPath);
    };
  }, [initialPage]);

  const rootRef = useAppleLikeLandingEffects(page);
  const target = React.useRef<string | null>(null);
  const goTo = (id: string) => {
    document.getElementById(id)?.scrollIntoView({ block: "start" });
  };
  React.useLayoutEffect(() => {
    if (!target.current) return;
    if (target.current === "top") {
      rootRef.current?.querySelector(".gth-route-panel")?.classList.add("gth-route-enter");
      const root = rootRef.current;
      const port = root?.closest(".gth-public") ? window : root;
      port?.scrollTo({ top: 0, behavior: "instant" });
    } else {
      goTo(target.current);
    }
    target.current = null;
  }, [page, rootRef]);

  const openPage = (next: LandingPageView, id = "top") => {
    if (page === next) {
      goTo(id);
      return;
    }
    target.current = id;
    setPage(next);
    onNavigate?.(next);
  };
  const openOffers = () => openPage("plateforme", "gth-pricing");
  const openFaq = () => openPage("plateforme", "faq");

  return (
    <main ref={rootRef} className="gth-page">
      <div className="gth-pointer" aria-hidden="true" />
      <div className="gth-grid-bg" />
      <div className="gth-aurora gth-aurora-one" aria-hidden="true" />
      <div className="gth-aurora gth-aurora-two" aria-hidden="true" />
      <div className="gth-scroll-progress" aria-hidden="true" />
      <header className="gth-header">
        <a
          className="gth-logo gth-logo-button"
          href="/"
          onClick={(event) => handleSeoLinkClick(event, () => openPage("plateforme"))}
          aria-label="GapTrack accueil"
        >
          <img src="/icon-192.png" alt="" className="gth-logo-icon" aria-hidden="true" loading="eager" decoding="async" />
          <span>
            <strong>GapTrack</strong>
            <small>Audit SSI</small>
          </span>
        </a>

        <nav className="gth-nav" aria-label="Navigation principale">
          <a className={page === "plateforme" ? "gth-nav-active" : ""} href="/" onClick={(event) => handleSeoLinkClick(event, () => openPage("plateforme"))}>Accueil</a>
          <a href="/#gth-pricing" onClick={(event) => handleSeoLinkClick(event, openOffers)}>Offres</a>
          <a href="/#faq" onClick={(event) => handleSeoLinkClick(event, openFaq)}>FAQ</a>
          <a className={page === "apropos" ? "gth-nav-active" : ""} href="/a-propos" onClick={(event) => handleSeoLinkClick(event, () => openPage("apropos"))}>À propos</a>
        </nav>

        <a className="gth-login-button" href="/login" onClick={(event) => handleSeoLinkClick(event, () => onAccess())}>
          Se connecter
          <ArrowRight aria-hidden="true" />
        </a>
      </header>

      <div key={page} className="gth-route-panel">
        {page === "confidentialite" ? <PrivacyPage /> : page === "mentions-legales" ? <LegalNoticePage /> : page === "cgu" ? <TermsPage /> : page === "apropos" ? <AboutPage /> : page === "securite" ? <SecurityPage /> : <HomePage openPage={openPage} />}
      </div>

      <footer className="gth-footer" aria-label="Pied de page GapTrack">
        <p className="gth-footer-copy">
          © 2026 GapTrack · Par{" "}
          <a
            className="gth-credit-link"
            href={JULIEN_LINKEDIN_URL}
            aria-label="Julien Messaoudi sur LinkedIn (nouvel onglet)"
            target="_blank"
            rel="noopener noreferrer"
          >
            Julien Messaoudi
          </a>
        </p>

        <nav className="gth-footer-links" aria-label="Liens légaux et contact">
          <a href="/mentions-legales" onClick={(event) => handleSeoLinkClick(event, () => openPage("mentions-legales"))}>Mentions légales</a>
          <span aria-hidden="true">—</span>
          <a href="/cgu" onClick={(event) => handleSeoLinkClick(event, () => openPage("cgu"))}>CGU</a>
          <span aria-hidden="true">—</span>
          <a href="/confidentialite" onClick={(event) => handleSeoLinkClick(event, () => openPage("confidentialite"))}>Confidentialité</a>
          <span aria-hidden="true">—</span>
          <a href="/securite" onClick={(event) => handleSeoLinkClick(event, () => openPage("securite"))}>Sécurité</a>
          <span aria-hidden="true">—</span>
          <a href="/contact">Contact</a>
        </nav>

        <a
          className="gth-footer-linkedin"
          href={GAPTRACK_LINKEDIN_URL}
          target="_blank"
          rel="noopener noreferrer"
          aria-label="Suivre GapTrack sur LinkedIn (nouvel onglet)"
        >
          <Linkedin size={17} aria-hidden="true" />
          Suivre GapTrack sur LinkedIn
        </a>
      </footer>
    </main>
  );
}

const FREE_SIGNUP_URL = "/login?mode=signup";

function HomePage({
  openPage,
}: {
  openPage: (page: LandingPageView) => void;
}) {


  return (
    <>
      <JsonLd />

      <section className="gth-hero" id="top">
        <div className="gth-hero-copy gth-reveal">
          <div className="gth-kicker">
            <ShieldCheck aria-hidden="true" />
            PLATEFORME SÉCURISÉE
          </div>

          <h1>Logiciel d’audit SSI pour centraliser <br />vos preuves, écarts <br /><span>et plans d’action</span></h1>

          <div className="gth-hero-actions" style={{ marginTop: 24 }}>
            <a className="gth-primary" href={FREE_SIGNUP_URL}>
              Essayer gratuitement
              <ArrowRight aria-hidden="true" />
            </a>
            <a className="gth-secondary" href="/a-propos" onClick={(event) => handleSeoLinkClick(event, () => openPage("apropos"))}>
              En savoir plus
            </a>
          </div>

          <p className="gth-lead">
            Une expérience fluide pour piloter vos audits, suivre les actions et partager les preuves avec les bonnes personnes.
          </p>

          <div className="gth-benefits" aria-label="Bénéfices principaux">
            <Benefit icon={<ShieldCheck />} title="Centralisez vos audits et preuves" text="Toutes vos données au même endroit, accessibles et traçables." />
            <Benefit icon={<Target />} title="Suivez les écarts en temps réel" text="Identifiez, priorisez et résolvez plus rapidement." />
            <Benefit icon={<Users />} title="Collaborez en toute sécurité" text="Travaillez avec vos équipes et partenaires avec des accès maîtrisés." />
          </div>
        </div>

        <DashboardMock />
        <div className="gth-scroll-cue" aria-hidden="true"><span /></div>
      </section>

      <section className="gth-features-section gth-reveal" id="gth-features">
        <h2>Une plateforme complète pour votre conformité</h2>
        <div className="gth-feature-grid" style={{ gridAutoRows: "1fr" }}>
          <Feature icon={<Layers />} title="Votre référentiel" text="Importez votre grille d’audit au format XLSX ou JSON." />
          <Feature icon={<FileText />} title="Gestion des écarts" text="Évaluez les écarts et suivez leur résolution." />
          <Feature icon={<ClipboardCheck />} title="Plans d’action" text="Assignez et suivez vos actions correctives." />
          <Feature icon={<BarChart3 />} title="Reporting & KPIs" text="Suivez vos indicateurs et créez vos rapports." />
        </div>
      </section>

      <PricingSection
        onRequestPremium={(plan) => {
          window.location.href = buildContactFormUrl({ type: "premium", plan, source: `Landing page GapTrack - ${plan === "premium_solo" ? "Premium Solo" : "Premium Team"}` });
        }}
      />

      <FaqSection />
    </>
  );
}


function PricingSection({ onRequestPremium }: { onRequestPremium: (plan: PremiumPlan) => void }) {
  const plans: Array<{
    key: SubscriptionPlan;
    label: string;
    badge: string;
    price: string;
    period: string;
    description: string;
    features: string[];
    note?: string;
    reassurance?: string[];
    cta: string;
    highlighted?: boolean;
  }> = [
    {
      key: "free",
      label: "Free",
      badge: "Pour découvrir",
      price: "0€",
      period: "· 14 jours",
      description: "Découvrez GapTrack et réalisez votre premier audit dans un espace individuel synchronisé.",
      features: [
        "Essai de 14 jours",
        "1 audit actif",
        "1 utilisateur",
        "Audit synchronisé avec votre compte",
        "Tableau de bord",
        "Fichiers de preuve stockés localement",
        "Sans export PDF / CSV",
      ],
      note: "Après les 14 jours, vos données restent liées à votre compte. Passez à Premium Solo pour continuer à travailler seul ou à Premium Team pour collaborer.",
      cta: "Essayer gratuitement",
    },
    {
      key: "premium_solo",
      label: "Premium Solo",
      badge: "Pour travailler seul",
      price: "29 €",
      period: "HT / mois",
      description: "Pilotez tous vos audits dans un espace professionnel individuel, avec exports et stockage cloud privé de vos preuves.",
      features: [
        "Audits illimités",
        "1 utilisateur",
        "Tableau de bord complet",
        "Exports PDF / CSV",
        "Plans d’action complets",
        "Stockage cloud privé des preuves",
        "Import de grilles XLSX et JSON",
      ],
      reassurance: ["Même compte et mêmes données", "Espace cloud personnel", "Passage à Premium Team à tout moment"],
      cta: "Choisir Premium Solo",
    },
    {
      key: "premium_team",
      label: "Premium Team",
      badge: "Pour collaborer",
      price: "99 €",
      period: "HT / mois",
      description: "Pour les équipes et cabinets qui partagent leurs audits, attribuent les actions et valident les preuves.",
      features: [
        "Tout Premium Solo",
        "3 utilisateurs inclus",
        "19 € HT / mois par utilisateur supplémentaire",
        "Rôles et permissions",
        "Affectation des actions",
        "Stockage cloud partagé",
        "Validation / refus des preuves",
        "Journal d’audit avancé",
      ],
      reassurance: ["Activation sans perte des données", "Espace partagé sécurisé", "Accompagnement à l’activation"],
      cta: "Choisir Premium Team",
      highlighted: true,
    },
  ];

  return (
    <section className="gth-pricing-section gth-reveal" id="gth-pricing" aria-label="Offres GapTrack Free, Premium Solo et Premium Team">
      <div className="gth-pricing-heading">
        <div className="gth-kicker"><Star aria-hidden="true" />OFFRES GAPTRACK</div>
        <h2>Choisissez la version adaptée à votre usage</h2>
        <p>Essayez GapTrack en Free, passez à Premium Solo pour travailler professionnellement seul, ou choisissez Premium Team pour collaborer à plusieurs.</p>
      </div>
      <div className="gth-pricing-grid">
        {plans.map((plan) => {
          const requestedPlan = plan.key === "free" ? null : plan.key as PremiumPlan;
          return (
            <article key={plan.key} className={`gth-price-card gth-reveal${plan.highlighted ? " gth-price-card-premium" : ""}`}>
              <div className="gth-price-topline"><span>{plan.badge}</span>{plan.highlighted ? <strong>Recommandé</strong> : null}</div>
              <h3>{plan.label}</h3>
              <p>{plan.description}</p>
              <div className="gth-price"><strong>{plan.price}</strong>{plan.period ? <small>{plan.period}</small> : null}</div>
              <ul>{plan.features.map((feature) => <li key={feature}><CheckCircle2 aria-hidden="true" />{feature}</li>)}</ul>
              {plan.note ? <p className="gth-price-note">{plan.note}</p> : null}
              {plan.reassurance ? <div className="gth-premium-reassurance" aria-label={`Réassurances ${plan.label}`}>{plan.reassurance.map((item) => <span key={item}><ShieldCheck aria-hidden="true" />{item}</span>)}</div> : null}
              <a
                className={plan.highlighted ? "gth-primary" : "gth-secondary"}
                href={requestedPlan ? buildContactFormUrl({ type: "premium", plan: requestedPlan, source: `Landing page GapTrack - ${plan.label}` }) : FREE_SIGNUP_URL}
                onClick={requestedPlan ? (event) => handleSeoLinkClick(event, () => onRequestPremium(requestedPlan)) : undefined}
              >
                {plan.cta}{requestedPlan ? <Mail aria-hidden="true" /> : <ArrowRight aria-hidden="true" />}
              </a>
            </article>
          );
        })}
      </div>
      <div className="gth-pricing-reassurance"><ShieldCheck aria-hidden="true" /><div><strong>Un seul compte, trois niveaux d’accès.</strong><span>Vos données restent sur le même compte lorsque vous passez de Free à Premium Solo ou Premium Team.</span></div></div>
    </section>
  );
}

function FaqSection() {
  const faqs = GAPTRACK_FAQS;

  return (
    <section className="gth-faq-section gth-reveal" id="faq" aria-labelledby="gth-faq-title">
      <div className="gth-faq-heading">
        <div className="gth-kicker">
          <Lightbulb aria-hidden="true" />
          FAQ AUDIT SSI
        </div>
        <h2 id="gth-faq-title">Questions fréquentes sur GapTrack</h2>
        <p>Des réponses claires pour comprendre comment GapTrack accompagne les audits SSI, la gestion des preuves, le suivi des écarts et la conformité.</p>
      </div>

      <div className="gth-faq-grid">
        {faqs.map((faq) => (
          <article className="gth-faq-card gth-reveal" key={faq.question}>
            <h3>{faq.question}</h3>
            <p>{faq.answer}</p>
          </article>
        ))}
      </div>
    </section>
  );
}



function PrivacyPage() {
  const dataCategories = [
    {
      icon: <Users />,
      title: "Compte et organisation",
      text: "Nom, adresse e-mail, organisation, rôle, groupe de travail, état du compte et formule Free, Premium Solo ou Premium Team sont utilisés pour créer le profil, authentifier l’utilisateur et appliquer les droits associés.",
    },
    {
      icon: <FileText />,
      title: "Audits et plans d’action",
      text: "Référentiel, périmètre, contrôles, statuts, commentaires, responsables, échéances, écarts et plans d’action sont enregistrés afin de permettre le pilotage de l’audit.",
    },
    {
      icon: <ShieldCheck />,
      title: "Preuves et fichiers",
      text: "Nom du fichier, type, taille, emplacement de stockage, note, auteur, date d’ajout et contenu du fichier peuvent être traités lorsqu’une preuve est déposée dans l’espace cloud.",
    },
    {
      icon: <Eye />,
      title: "Données techniques et demandes",
      text: "Informations de session, journaux applicatifs, adresse IP ou empreinte anti-abus, navigateur, demandes de contact, support, Premium Solo, Premium Team ou confidentialité peuvent être traités pour exploiter et protéger le service.",
    },
  ];

  const purposes = [
    {
      title: "Fournir le service",
      basis: "Contrat ou mesures précontractuelles",
      text: "Créer le compte, authentifier l’utilisateur, afficher son espace, synchroniser les audits, stocker les preuves et produire les exports demandés.",
    },
    {
      title: "Répondre aux demandes",
      basis: "Mesures précontractuelles ou intérêt légitime",
      text: "Traiter une question générale, une demande Premium Solo ou Premium Team, une demande d’assistance ou un échange nécessaire au fonctionnement du service.",
    },
    {
      title: "Sécuriser GapTrack",
      basis: "Intérêt légitime",
      text: "Prévenir les accès non autorisés, limiter les abus, diagnostiquer les erreurs, conserver une traçabilité utile et protéger les utilisateurs.",
    },
    {
      title: "Respecter les droits",
      basis: "Obligation légale",
      text: "Identifier et traiter les demandes d’accès, rectification, effacement, limitation, opposition ou portabilité, puis documenter leur traitement.",
    },
  ];

  const retentionRows = [
    {
      category: "Compte et profil",
      active: "Pendant la durée d’utilisation du compte.",
      end: "Suppression de la base active visée sous 30 jours après validation de la clôture, sauf obligation légale ou litige.",
    },
    {
      category: "Audits, plans d’action et preuves cloud",
      active: "Jusqu’à leur suppression par un utilisateur autorisé ou jusqu’à la clôture du compte ou de l’espace concerné.",
      end: "Suppression de la base active visée sous 30 jours après la demande validée. Des copies résiduelles peuvent subsister jusqu’à la rotation des sauvegardes du prestataire.",
    },
    {
      category: "Demandes de contact, support, Premium Solo ou Premium Team",
      active: "Pendant le traitement de la demande et les échanges associés.",
      end: "12 mois après le dernier échange, sauf nécessité précontractuelle, contractuelle ou contentieuse plus longue.",
    },
    {
      category: "Journaux techniques et sécurité",
      active: "Durée nécessaire au diagnostic, à la sécurité et à la prévention des abus.",
      end: "12 mois maximum en principe, avec prolongation limitée lorsqu’un incident ou une obligation impose de conserver certains éléments.",
    },
    {
      category: "Demandes d’exercice de droits",
      active: "Pendant l’instruction de la demande.",
      end: "3 ans après sa clôture afin de documenter la réponse apportée, avec conservation limitée aux éléments nécessaires.",
    },
  ];

  const privacyRights = [
    "Accès aux données personnelles et aux informations sur leur traitement",
    "Rectification des informations inexactes ou incomplètes",
    "Effacement, lorsque les conditions légales sont réunies",
    "Limitation du traitement dans les cas prévus par le RGPD",
    "Opposition aux traitements fondés sur l’intérêt légitime",
    "Portabilité des données fournies, lorsque ce droit s’applique",
    "Retrait du consentement pour les traitements qui reposeraient sur celui-ci",
    "Réclamation auprès de la CNIL en cas de difficulté persistante",
  ];

  return (
    <section className="gth-privacy gth-privacy-detailed" id="top">
      <div className="gth-privacy-hero gth-reveal">
        <div className="gth-privacy-copy">
          <div className="gth-kicker gth-privacy-kicker">
            <ShieldCheck aria-hidden="true" />
            CONFIDENTIALITÉ GAPTRACK
          </div>

          <h1>
            Traitement des données <br />
            <span>dans GapTrack</span>
          </h1>

          <p className="gth-lead gth-privacy-lead">
            Retrouvez ici les informations relatives aux données traitées par GapTrack : catégories de données collectées, finalités des traitements, prestataires techniques, durées de conservation et modalités d’exercice de vos droits.
          </p>

          <div className="gth-privacy-meta" aria-label="Engagements principaux de confidentialité">
            <span><CheckCircle2 aria-hidden="true" /> Pas de vente de données personnelles</span>
            <span><CheckCircle2 aria-hidden="true" /> Pas de publicité comportementale</span>
            <span><CheckCircle2 aria-hidden="true" /> Demandes traitées via un formulaire dédié</span>
          </div>

          <p className="gth-privacy-version">
            Version publiée le <strong>18 juillet 2026</strong>. Cette politique doit être mise à jour lorsqu’un traitement, un prestataire ou une durée de conservation change.
          </p>
        </div>

        <div className="gth-privacy-visual" aria-label="Résumé visuel des traitements GapTrack">
          <div className="gth-privacy-orbit" aria-hidden="true" />
          <div className="gth-privacy-core">
            <ShieldCheck aria-hidden="true" />
            <strong>Transparence documentée</strong>
            <span>Compte, audits, preuves, demandes et journaux techniques sont décrits avec leur finalité, leur durée et leurs destinataires.</span>
          </div>
          <div className="gth-privacy-node gth-privacy-node-one">Identité</div>
          <div className="gth-privacy-node gth-privacy-node-two">Audits</div>
          <div className="gth-privacy-node gth-privacy-node-three">Preuves</div>
          <div className="gth-privacy-node gth-privacy-node-four">Droits</div>
        </div>
      </div>

      <div className="gth-privacy-controller gth-reveal">
        <div className="gth-privacy-controller-icon"><Users aria-hidden="true" /></div>
        <div>
          <span>RESPONSABLE DU TRAITEMENT</span>
          <h2>Julien Messaoudi — projet GapTrack</h2>
          <p>
            Le responsable détermine les finalités et les moyens des traitements décrits sur cette page. Pour toute question, utilisez le formulaire dédié afin que la demande soit enregistrée et orientée correctement.
          </p>
        </div>
        <a className="gth-secondary" href={buildContactFormUrl({ type: "privacy", source: "Politique de confidentialité" })}>
          Contacter GapTrack
          <Mail aria-hidden="true" />
        </a>
      </div>

      <div className="gth-privacy-section gth-reveal">
        <div>
          <h2>Données susceptibles d’être traitées</h2>
          <p>
            GapTrack limite la collecte aux informations nécessaires à l’utilisation du service, à la collaboration, au support et à la sécurité. Le contenu d’une preuve reste choisi par l’utilisateur qui la dépose.
          </p>
        </div>

        <div className="gth-privacy-grid gth-privacy-grid-four">
          {dataCategories.map((category) => (
            <article className="gth-privacy-card gth-reveal" key={category.title}>
              <div className="gth-privacy-card-icon">{category.icon}</div>
              <h3>{category.title}</h3>
              <p>{category.text}</p>
            </article>
          ))}
        </div>
      </div>

      <div className="gth-privacy-section gth-privacy-purposes gth-reveal">
        <div>
          <h2>Finalités et bases juridiques</h2>
          <p>
            Chaque traitement doit correspondre à un objectif déterminé. GapTrack ne réutilise pas les contenus d’audit ou les preuves à des fins publicitaires, de profilage commercial ou de décision automatisée produisant un effet juridique.
          </p>
        </div>

        <div className="gth-privacy-purpose-grid">
          {purposes.map((purpose) => (
            <article className="gth-privacy-purpose-card gth-reveal" key={purpose.title}>
              <div>
                <span>BASE JURIDIQUE</span>
                <strong>{purpose.basis}</strong>
              </div>
              <h3>{purpose.title}</h3>
              <p>{purpose.text}</p>
            </article>
          ))}
        </div>
      </div>

      <div className="gth-privacy-section gth-privacy-processors gth-reveal">
        <div>
          <h2>Destinataires, prestataires et localisation</h2>
          <p>
            Les données ne sont accessibles qu’aux personnes autorisées dans GapTrack et aux prestataires nécessaires à l’exploitation technique du service.
          </p>
          <a className="gth-privacy-inline-link" href="/securite">
            Consulter les mesures de sécurité
            <ArrowRight aria-hidden="true" />
          </a>
        </div>

        <div className="gth-privacy-processor-grid">
          <article className="gth-privacy-processor">
            <div className="gth-privacy-card-icon"><ShieldCheck aria-hidden="true" /></div>
            <div>
              <span>AUTHENTIFICATION · BASE · STOCKAGE · FONCTIONS</span>
              <h3>Supabase</h3>
              <p>
                Supabase fournit l’authentification, PostgreSQL, le stockage privé des preuves et des fonctions serveur. Le projet GapTrack est actuellement déployé dans la région <strong>eu-west-2 — Londres, Royaume-Uni</strong>.
              </p>
              <small>
                Le Royaume-Uni se situe hors de l’Espace économique européen. Les conditions contractuelles de Supabase prévoient des mécanismes destinés à encadrer les transferts internationaux et l’intervention de sous-traitants ultérieurs.
              </small>
            </div>
          </article>

          <article className="gth-privacy-processor">
            <div className="gth-privacy-card-icon"><Settings aria-hidden="true" /></div>
            <div>
              <span>HÉBERGEMENT WEB · DISTRIBUTION · JOURNAUX TECHNIQUES</span>
              <h3>Vercel</h3>
              <p>
                Vercel héberge et distribue le site GapTrack. Des données techniques de requête, de déploiement ou de diagnostic peuvent être traitées par Vercel et ses sous-traitants, notamment aux États-Unis ou dans d’autres pays.
              </p>
              <small>
                GapTrack s’appuie sur les garanties contractuelles disponibles dans l’accord Vercel applicable, dont les clauses contractuelles types lorsqu’elles sont requises.
              </small>
            </div>
          </article>

          <article className="gth-privacy-processor gth-privacy-processor-wide">
            <div className="gth-privacy-card-icon"><Users aria-hidden="true" /></div>
            <div>
              <span>ACCÈS FONCTIONNEL</span>
              <h3>Utilisateurs autorisés de votre espace</h3>
              <p>
                Les administrateurs, auditeurs, contributeurs ou lecteurs rattachés au même groupe peuvent accéder aux données selon leurs droits. Une organisation reste responsable des informations qu’elle saisit, des personnes qu’elle invite et du niveau d’accès qu’elle leur attribue.
              </p>
            </div>
          </article>
        </div>
      </div>

      <div className="gth-privacy-section gth-privacy-retention gth-reveal">
        <div>
          <h2>Durées de conservation de référence</h2>
          <p>
            Les données ne doivent pas être conservées indéfiniment. Les périodes ci-dessous constituent la politique opérationnelle publiée pour GapTrack et doivent rester cohérentes avec les procédures de suppression et les réglages des prestataires.
          </p>
        </div>

        <div className="gth-privacy-table-wrap">
          <table className="gth-privacy-table">
            <caption>Durées de conservation des principales catégories de données</caption>
            <thead>
              <tr>
                <th scope="col">Catégorie</th>
                <th scope="col">Conservation active</th>
                <th scope="col">Suppression ou archivage limité</th>
              </tr>
            </thead>
            <tbody>
              {retentionRows.map((row) => (
                <tr key={row.category}>
                  <th scope="row">{row.category}</th>
                  <td>{row.active}</td>
                  <td>{row.end}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      <div className="gth-privacy-browser gth-reveal">
        <div className="gth-privacy-browser-copy">
          <div className="gth-kicker gth-privacy-kicker">
            <Lock aria-hidden="true" />
            NAVIGATEUR ET SESSION
          </div>
          <h2>Stockages fonctionnels, pas de publicité ciblée</h2>
          <p>
            GapTrack utilise le stockage local, le stockage de session et, pour certaines preuves locales, IndexedDB. Ces mécanismes servent à maintenir la session, mémoriser le choix « se souvenir de moi », conserver des préférences et permettre certains usages locaux.
          </p>
          <p>
            Une session peut être conservée dans le navigateur selon le choix de l’utilisateur. La déconnexion, la suppression du compte ou l’effacement des données du site dans le navigateur permettent de supprimer tout ou partie de ces éléments locaux.
          </p>
        </div>

        <div className="gth-privacy-browser-grid">
          <article>
            <strong>localStorage</strong>
            <span>Préférences persistantes et session lorsque l’option de mémorisation est activée.</span>
          </article>
          <article>
            <strong>sessionStorage</strong>
            <span>Session limitée à l’onglet ou à la session du navigateur lorsque la mémorisation n’est pas activée.</span>
          </article>
          <article>
            <strong>IndexedDB</strong>
            <span>Stockage local de certains fichiers ou éléments de preuve lorsque le mode de fonctionnement le prévoit.</span>
          </article>
          <article>
            <strong>Cookies et traceurs</strong>
            <span>Aucun usage publicitaire ou de mesure d’audience tierce n’est prévu dans la version actuelle du site public.</span>
          </article>
        </div>
      </div>

      <div className="gth-privacy-rights gth-reveal">
        <div>
          <div className="gth-kicker gth-privacy-kicker">
            <Mail aria-hidden="true" />
            EXERCER VOS DROITS
          </div>
          <h2>Une procédure identifiable et un délai de réponse encadré</h2>
          <p>
            Envoyez votre demande depuis le formulaire « Données personnelles ». GapTrack peut demander des informations complémentaires strictement nécessaires pour vérifier l’identité du demandeur et éviter la divulgation à un tiers.
          </p>
          <p className="gth-privacy-rights-delay">
            Une réponse est apportée dans les meilleurs délais et, en principe, dans un délai maximal d’un mois à compter de la réception de la demande. Ce délai peut être prolongé dans les conditions prévues par le RGPD.
          </p>
          <div className="gth-privacy-right-actions">
            <a className="gth-primary" href={buildContactFormUrl({ type: "privacy", source: "Politique de confidentialité" })}>
              Exercer mes droits
              <Mail aria-hidden="true" />
            </a>
            <a className="gth-secondary" href="https://www.cnil.fr/fr/plaintes" target="_blank" rel="noopener noreferrer">
              Saisir la CNIL
              <ArrowRight aria-hidden="true" />
            </a>
          </div>
        </div>

        <div className="gth-privacy-rights-list">
          {privacyRights.map((right) => (
            <span key={right}><CheckCircle2 aria-hidden="true" /> {right}</span>
          ))}
        </div>
      </div>

      <div className="gth-privacy-disclosure gth-reveal">
        <ShieldCheck aria-hidden="true" />
        <div>
          <strong>Information importante avant de déposer une preuve sensible</strong>
          <p>
            Une preuve d’audit peut contenir des données personnelles, des secrets techniques ou des informations relatives à des tiers. Avant le dépôt, vérifiez que vous êtes autorisé à la partager, limitez son contenu au strict nécessaire et appliquez, lorsque possible, une anonymisation ou une pseudonymisation.
          </p>
        </div>
      </div>
    </section>
  );
}



function LegalNoticePage() {
  const legalBlocks = [
    {
      title: "Éditeur du site",
      text: (
        <>
          Le site GapTrack, accessible à l’adresse <a href={SITE_URL}>{SITE_URL}</a>, est édité par{" "}
          <strong>Julien Messaoudi</strong>, dans le cadre du projet logiciel GapTrack.
          <br />
          Contact : <a href={buildContactFormUrl({ type: "contact", source: "Site public GapTrack" })}>{CONTACT_EMAIL}</a>
        </>
      ),
    },
    {
      title: "Directeur de la publication",
      text: (
        <>
          Le directeur de la publication est <strong>Julien Messaoudi</strong>.
        </>
      ),
    },
    {
      title: "Hébergement",
      text: (
        <>
          Le site est hébergé par <strong>Vercel Inc.</strong>, 440 N Barranca Ave #4133,
          Covina, CA 91723, United States.
          <br />
          Site web : <a href="https://vercel.com" target="_blank" rel="noopener noreferrer">https://vercel.com</a>
        </>
      ),
    },
    {
      title: "Propriété intellectuelle",
      text: (
        <>
          Les textes, interfaces, éléments graphiques, logos, composants logiciels et contenus présents sur GapTrack
          sont protégés par le droit de la propriété intellectuelle. Toute reproduction ou réutilisation non autorisée
          est interdite.
        </>
      ),
    },
    {
      title: "Données personnelles",
      text: (
        <>
          GapTrack peut traiter les données nécessaires au fonctionnement du service : compte utilisateur, rôles,
          audits SSI, preuves, écarts, plans d’action et journaux d’activité. Les détails sont précisés dans la{" "}
          <a href="/confidentialite">politique de confidentialité</a>.
        </>
      ),
    },
    {
      title: "Cookies et stockage local",
      text: (
        <>
          Le site peut utiliser des éléments techniques nécessaires au fonctionnement du service, notamment pour
          l’authentification, la sécurité, la session utilisateur et certaines préférences locales.
        </>
      ),
    },
    {
      title: "Responsabilité",
      text: (
        <>
          L’éditeur s’efforce de fournir des informations fiables et à jour. L’utilisation de GapTrack ne dispense pas
          l’utilisateur de réaliser ses propres vérifications dans le cadre de ses démarches d’audit, de conformité ou de cybersécurité.
        </>
      ),
    },
    {
      title: "Droit applicable",
      text: (
        <>
          Les présentes mentions légales sont soumises au droit français.
        </>
      ),
    },
  ];

  return (
    <section className="gth-privacy" id="top">
      <div className="gth-privacy-hero gth-reveal">
        <div className="gth-privacy-copy">
          <div className="gth-kicker gth-privacy-kicker">
            <FileText aria-hidden="true" />
            MENTIONS LÉGALES
          </div>

          <h1>
            Informations légales <br />
            relatives au site <br />
            <span>GapTrack</span>
          </h1>

          <p className="gth-lead gth-privacy-lead">
            Retrouvez ici les informations permettant d’identifier l’éditeur de GapTrack, son hébergeur et ses moyens de contact, ainsi que les règles applicables en matière de propriété intellectuelle et de responsabilité.
          </p>

          <div className="gth-privacy-meta" aria-label="Résumé des mentions légales GapTrack">
            <span><CheckCircle2 aria-hidden="true" /> Éditeur identifié</span>
            <span><CheckCircle2 aria-hidden="true" /> Hébergeur indiqué</span>
            <span><CheckCircle2 aria-hidden="true" /> Contact accessible</span>
          </div>
        </div>

        <div className="gth-privacy-visual" aria-label="Résumé visuel des mentions légales">
          <div className="gth-privacy-orbit" aria-hidden="true" />
          <div className="gth-privacy-core">
            <FileText aria-hidden="true" />
            <strong>Cadre légal</strong>
            <span>Éditeur, hébergeur, contact, données personnelles et responsabilité sont centralisés sur cette page.</span>
          </div>
          <div className="gth-privacy-node gth-privacy-node-one">Éditeur</div>
          <div className="gth-privacy-node gth-privacy-node-two">Hébergeur</div>
          <div className="gth-privacy-node gth-privacy-node-three">Contact</div>
          <div className="gth-privacy-node gth-privacy-node-four">Données</div>
        </div>
      </div>

      <div className="gth-privacy-section gth-privacy-legal gth-reveal">
        <div>
          <h2>Mentions légales</h2>
          <p>Dernière mise à jour : 2026</p>
        </div>

        <div className="gth-privacy-legal-grid">
          {legalBlocks.map((block) => (
            <article key={block.title}>
              <h3>{block.title}</h3>
              <p>{block.text}</p>
            </article>
          ))}
        </div>
      </div>

      <div className="gth-privacy-rights gth-reveal">
        <div>
          <div className="gth-kicker gth-privacy-kicker">
            <Mail aria-hidden="true" />
            CONTACT
          </div>
          <h2>Une question sur le site ou les mentions légales ?</h2>
          <p>
            Vous pouvez contacter l’éditeur du site à l’adresse indiquée ci-dessous.
          </p>
          <a className="gth-primary" href={buildContactFormUrl({ type: "contact", source: "Mentions légales" })}>
            Contacter GapTrack
            <Mail aria-hidden="true" />
          </a>
        </div>

        <div className="gth-privacy-rights-list">
          <span><ShieldCheck aria-hidden="true" /> Page accessible depuis le footer</span>
          <span><Lock aria-hidden="true" /> Informations juridiques centralisées</span>
          <span><CheckCircle2 aria-hidden="true" /> Lien vers la confidentialité</span>
        </div>
      </div>
    </section>
  );
}


function TermsPage() {
  const termsBlocks = [
    {
      title: "Objet des CGU",
      text: (
        <>
          Les présentes conditions générales d’utilisation encadrent l’accès et l’utilisation de GapTrack, une plateforme
          destinée à structurer des audits SSI, des contrôles, des preuves, des écarts, des plans d’action et des indicateurs
          de suivi de conformité.
        </>
      ),
    },
    {
      title: "Acceptation des conditions",
      text: (
        <>
          En créant un compte ou en utilisant GapTrack, l’utilisateur reconnaît avoir pris connaissance des présentes CGU
          et s’engage à les respecter. Si l’utilisateur agit pour une organisation, il déclare disposer de l’autorisation
          nécessaire pour utiliser le service au nom de cette organisation.
        </>
      ),
    },
    {
      title: "Accès au service",
      text: (
        <>
          L’accès à certaines fonctionnalités nécessite un compte utilisateur. GapTrack peut proposer une offre Free, une offre Premium Solo et une
          offre Premium Team, dont les limites fonctionnelles peuvent évoluer : nombre d’audits, exports, stockage cloud des preuves,
          gestion des utilisateurs, rôles, validations ou modèles personnalisés.
        </>
      ),
    },
    {
      title: "Compte utilisateur",
      text: (
        <>
          L’utilisateur s’engage à fournir des informations exactes, à protéger ses identifiants et à ne pas partager son accès
          avec une personne non autorisée. Toute activité réalisée depuis un compte peut être rattachée à ce compte pour des
          raisons de sécurité, de traçabilité et de fonctionnement du service.
        </>
      ),
    },
    {
      title: "Utilisation autorisée",
      text: (
        <>
          GapTrack doit être utilisé uniquement pour des finalités licites liées à l’audit, la conformité, la cybersécurité ou
          l’organisation interne. Il est interdit d’utiliser le service pour contourner des mesures de sécurité, accéder à des
          données sans autorisation, déposer des contenus illicites ou perturber le fonctionnement de la plateforme.
        </>
      ),
    },
    {
      title: "Données, audits et preuves",
      text: (
        <>
          GapTrack ne fournit aucun catalogue de référentiels ni contenu normatif ou réglementaire préchargé. L’utilisateur
          renseigne le nom du référentiel et importe sa propre grille d’audit au format JSON ou XLSX. Il reste responsable des
          informations, contrôles, commentaires, fichiers, preuves et documents qu’il ajoute dans GapTrack, ainsi que des droits
          nécessaires pour importer, consulter ou partager ces éléments au sein de son organisation.
        </>
      ),
    },
    {
      title: "Rôles et autorisations",
      text: (
        <>
          Lorsque plusieurs utilisateurs sont rattachés à un même espace, les droits peuvent dépendre du rôle attribué
          : administrateur, auditeur, contributeur ou lecteur. L’administrateur de l’espace reste responsable de l’attribution
          et du retrait des accès accordés aux membres de son organisation.
        </>
      ),
    },
    {
      title: "Limites du service",
      text: (
        <>
          GapTrack est un outil d’aide au suivi et à la structuration d’audits SSI. Son utilisation ne garantit pas à elle seule
          la conformité à un référentiel, l’obtention d’une certification, l’absence de vulnérabilités ou la validation officielle
          d’un audit. Les décisions de conformité restent sous la responsabilité de l’utilisateur ou de son organisation.
        </>
      ),
    },
    {
      title: "Disponibilité et évolution",
      text: (
        <>
          GapTrack peut évoluer, être corrigé, amélioré ou temporairement indisponible pour maintenance, sécurité ou raisons
          techniques. L’éditeur s’efforce de maintenir un service fiable, sans garantir une disponibilité permanente ou sans
          interruption.
        </>
      ),
    },
    {
      title: "Propriété intellectuelle",
      text: (
        <>
          Les interfaces, textes, éléments graphiques, composants logiciels, logos et contenus propres à GapTrack restent protégés
          par le droit de la propriété intellectuelle. L’utilisateur conserve ses droits sur les contenus qu’il importe, sous réserve
          des droits accordés pour permettre le fonctionnement du service.
        </>
      ),
    },
    {
      title: "Suspension ou suppression",
      text: (
        <>
          Un compte ou un accès peut être suspendu ou supprimé en cas d’usage abusif, frauduleux, illicite, dangereux pour la sécurité
          du service ou contraire aux présentes CGU. L’utilisateur peut également demander la suppression de son compte selon les
          modalités indiquées dans la politique de confidentialité.
        </>
      ),
    },
    {
      title: "Données personnelles",
      text: (
        <>
          Les traitements de données personnelles liés à GapTrack sont décrits dans la{" "}
          <a href="/confidentialite">politique de confidentialité</a>. Cette page précise notamment les catégories de données,
          les finalités, les droits des utilisateurs, les durées de conservation et les moyens de contact.
        </>
      ),
    },
    {
      title: "Cookies et stockage local",
      text: (
        <>
          GapTrack peut utiliser des cookies ou mécanismes de stockage strictement nécessaires au fonctionnement du service,
          notamment pour la session, l’authentification, la sécurité, certaines préférences ou la continuité d’utilisation.
        </>
      ),
    },
    {
      title: "Droit applicable",
      text: (
        <>
          Les présentes CGU sont soumises au droit français. En cas de difficulté, l’utilisateur est invité à contacter GapTrack
          afin de rechercher une solution amiable avant toute autre démarche.
        </>
      ),
    },
  ];

  return (
    <section className="gth-privacy" id="top">
      <div className="gth-privacy-hero gth-reveal">
        <div className="gth-privacy-copy">
          <div className="gth-kicker gth-privacy-kicker">
            <ClipboardCheck aria-hidden="true" />
            CONDITIONS D’UTILISATION
          </div>

          <h1>
            Conditions générales <br />
            d’utilisation de <br />
            <span>GapTrack</span>
          </h1>

          <p className="gth-lead gth-privacy-lead">
            Retrouvez ici les règles d’accès et d’utilisation de GapTrack : création de compte, rôles, preuves, limites du service, responsabilités et contact.
          </p>

          <div className="gth-privacy-meta" aria-label="Résumé des CGU GapTrack">
            <span><CheckCircle2 aria-hidden="true" /> Règles d’utilisation</span>
            <span><CheckCircle2 aria-hidden="true" /> Responsabilités précisées</span>
            <span><CheckCircle2 aria-hidden="true" /> Données et preuves encadrées</span>
          </div>
        </div>

        <div className="gth-privacy-visual" aria-label="Résumé visuel des conditions d’utilisation">
          <div className="gth-privacy-orbit" aria-hidden="true" />
          <div className="gth-privacy-core">
            <ClipboardCheck aria-hidden="true" />
            <strong>Cadre d’usage</strong>
            <span>Compte, rôles, audits, preuves, limites du service et responsabilités sont clarifiés pour utiliser GapTrack correctement.</span>
          </div>
          <div className="gth-privacy-node gth-privacy-node-one">Compte</div>
          <div className="gth-privacy-node gth-privacy-node-two">Rôles</div>
          <div className="gth-privacy-node gth-privacy-node-three">Preuves</div>
          <div className="gth-privacy-node gth-privacy-node-four">Usage</div>
        </div>
      </div>

      <div className="gth-privacy-section gth-privacy-legal gth-reveal">
        <div>
          <h2>Conditions générales d’utilisation</h2>
          <p>Dernière mise à jour : 28 juin 2026</p>
        </div>

        <div className="gth-privacy-legal-grid">
          {termsBlocks.map((block) => (
            <article key={block.title}>
              <h3>{block.title}</h3>
              <p>{block.text}</p>
            </article>
          ))}
        </div>
      </div>

      <div className="gth-privacy-rights gth-reveal">
        <div>
          <div className="gth-kicker gth-privacy-kicker">
            <Mail aria-hidden="true" />
            CONTACT
          </div>
          <h2>Une question sur les conditions d’utilisation ?</h2>
          <p>
            Vous pouvez contacter GapTrack pour toute question concernant l’accès au service, les comptes, les preuves ou les présentes CGU.
          </p>
          <a className="gth-primary" href={buildContactFormUrl({ type: "contact", source: "Conditions générales d’utilisation" })}>
            Contacter GapTrack
            <Mail aria-hidden="true" />
          </a>
        </div>

        <div className="gth-privacy-rights-list">
          <span><ShieldCheck aria-hidden="true" /> Service d’aide au pilotage SSI</span>
          <span><Lock aria-hidden="true" /> Accès par compte et par rôle</span>
          <span><FileText aria-hidden="true" /> Lien avec confidentialité et mentions légales</span>
        </div>
      </div>
    </section>
  );
}

function SecurityPage() {
  const verifiedMeasures = [
    "Authentification gérée par Supabase Auth avec confirmation de l’adresse e-mail",
    "Politique applicative de mot de passe : 12 caractères minimum, complexité et données personnelles interdites",
    "Double authentification TOTP prise en charge pour les comptes qui l’activent",
    "Accès aux données filtré par des politiques Row Level Security (RLS)",
    "Rôles administrateur, auditeur, contributeur et lecteur",
    "Stockage privé des preuves et ouverture par lien signé valable 60 secondes",
    "En-têtes HTTP de protection appliqués sur l’hébergement Vercel",
  ];

  const currentLimits = [
    "Aucune certification ISO 27001, SOC 2 ou qualification équivalente n’est revendiquée à ce jour",
    "Aucun rapport de test d’intrusion indépendant n’est actuellement publié",
    "Les objectifs contractuels de disponibilité, de sauvegarde, de RPO et de RTO ne sont pas encore publiés",
    "La page décrit les contrôles observables dans la version actuelle, pas une garantie absolue contre tout incident",
  ];

  return (
    <section className="gth-security" id="top">
      <div className="gth-security-hero gth-reveal">
        <div className="gth-security-copy">
          <div className="gth-kicker gth-security-kicker">
            <ShieldCheck aria-hidden="true" />
            SÉCURITÉ & TRANSPARENCE
          </div>

          <h1>
            Sécurité et protection des données <br />
            <span>dans GapTrack</span>
          </h1>

          <p className="gth-lead gth-security-lead">
            Retrouvez ici les mesures mises en œuvre pour protéger vos données et vos audits : contrôles d’accès, hébergement, sauvegardes, responsabilités partagées et limites des garanties proposées.
          </p>

          <div className="gth-security-meta" aria-label="État de la documentation sécurité">
            <span><CheckCircle2 aria-hidden="true" /> Dernière vérification technique : 18 juillet 2026</span>
            <span><Shield aria-hidden="true" /> Périmètre : application web, authentification, données et preuves</span>
          </div>
        </div>

        <div className="gth-security-summary" aria-label="Résumé des mesures de sécurité GapTrack">
          <div className="gth-security-score">
            <span className="gth-security-status"><CheckCircle2 aria-hidden="true" /> Mesures actuellement en place</span>
            <ShieldCheck aria-hidden="true" />
            <strong>Protection en plusieurs couches</strong>
            <span>
              Supabase sécurise l’authentification, la base et le stockage. GapTrack ajoute des règles applicatives, des rôles, des contrôles de chemin et une traçabilité métier. Vercel distribue l’interface via HTTPS avec des en-têtes de protection.
            </span>
          </div>
          <ul>
            <li><CheckCircle2 aria-hidden="true" /> Données isolées par utilisateur ou groupe grâce aux politiques RLS</li>
            <li><CheckCircle2 aria-hidden="true" /> Preuves conservées dans un bucket non public</li>
            <li><CheckCircle2 aria-hidden="true" /> Liens de consultation temporaires, générés à la demande</li>
            <li><CheckCircle2 aria-hidden="true" /> MFA TOTP disponible pour renforcer les comptes sensibles</li>
          </ul>
        </div>
      </div>

      <div className="gth-security-section gth-reveal">
        <div>
          <h2>Architecture et contrôles</h2>
          <p className="gth-security-section-intro">
            Les affirmations ci-dessous correspondent au fonctionnement actuellement présent dans l’application.
          </p>
        </div>

        <div className="gth-security-grid">
          <SecurityCard
            icon={<Lock />}
            title="Authentification et sessions"
            text="Les comptes utilisent Supabase Auth. L’inscription impose une confirmation de l’e-mail. Les jetons sont renouvelés automatiquement et la persistance de session dépend du choix « Se souvenir de moi »."
          />
          <SecurityCard
            icon={<ShieldCheck />}
            title="Mots de passe et MFA"
            text="GapTrack applique 12 caractères minimum, une complexité renforcée et refuse les fragments issus du nom, de l’organisation ou de l’e-mail. Un second facteur TOTP est vérifié lorsqu’il est activé sur le compte."
          />
          <SecurityCard
            icon={<Users />}
            title="Rôles et autorisations"
            text="Les profils administrateur, auditeur, contributeur et lecteur limitent les actions disponibles. Les politiques RLS vérifient également l’utilisateur, le groupe et le rôle côté base de données."
          />
          <SecurityCard
            icon={<FileText />}
            title="Preuves privées"
            text="Les fichiers Premium Solo sont conservés dans un espace cloud privé personnel ; Premium Team utilise un espace cloud partagé par groupe. Le bucket Supabase reste non public et la consultation utilise un lien signé temporaire."
          />
          <SecurityCard
            icon={<Eye />}
            title="Traçabilité métier"
            text="GapTrack journalise les opérations importantes sur les audits, contrôles, preuves, plans d’action et utilisateurs. Ce journal facilite le suivi, mais n’est pas présenté comme un dispositif d’archivage probatoire certifié."
          />
          <SecurityCard
            icon={<Settings />}
            title="Protection HTTP"
            text="L’hébergement Vercel applique notamment HSTS, X-Content-Type-Options, X-Frame-Options, Referrer-Policy, Permissions-Policy et une règle CSP interdisant l’intégration du site dans une frame."
          />
        </div>
      </div>

      <div className="gth-security-section gth-security-infrastructure gth-reveal">
        <div>
          <h2>Hébergement et localisation</h2>
          <p className="gth-security-section-intro">
            Les responsabilités sont réparties entre GapTrack et ses prestataires techniques.
          </p>
        </div>

        <div className="gth-security-infrastructure-grid">
          <article className="gth-security-provider">
            <div className="gth-security-provider-icon"><Shield aria-hidden="true" /></div>
            <div>
              <span>DONNÉES & AUTHENTIFICATION</span>
              <h3>Supabase</h3>
              <p>Projet GapTrack hébergé dans la région européenne <strong>eu-west-2</strong>. Supabase fournit l’authentification, PostgreSQL, les politiques RLS et le stockage privé des preuves.</p>
            </div>
          </article>

          <article className="gth-security-provider">
            <div className="gth-security-provider-icon"><Settings aria-hidden="true" /></div>
            <div>
              <span>INTERFACE WEB</span>
              <h3>Vercel</h3>
              <p>L’interface Astro est déployée sur Vercel et servie sous le domaine <strong>gaptrack.fr</strong>. Les routes privées sont configurées sans mise en cache et sans indexation par les moteurs de recherche.</p>
            </div>
          </article>
        </div>
      </div>

      <div className="gth-security-section gth-security-transparency gth-reveal">
        <div>
          <h2>Niveau de garantie publié</h2>
          <p className="gth-security-section-intro">
            GapTrack distingue ce qui est vérifiable aujourd’hui de ce qui reste à formaliser.
          </p>
        </div>

        <div className="gth-security-transparency-grid">
          <article className="gth-security-state gth-security-state-verified">
            <header>
              <CheckCircle2 aria-hidden="true" />
              <div>
                <span>VÉRIFIÉ DANS LA VERSION ACTUELLE</span>
                <h3>Contrôles techniques actifs</h3>
              </div>
            </header>
            <ul>
              {verifiedMeasures.map((measure) => (
                <li key={measure}><CheckCircle2 aria-hidden="true" /> {measure}</li>
              ))}
            </ul>
          </article>

          <article className="gth-security-state gth-security-state-roadmap">
            <header>
              <Settings aria-hidden="true" />
              <div>
                <span>NON REVENDIQUÉ À CE JOUR</span>
                <h3>Garanties encore à formaliser</h3>
              </div>
            </header>
            <ul>
              {currentLimits.map((limit) => (
                <li key={limit}><Settings aria-hidden="true" /> {limit}</li>
              ))}
            </ul>
          </article>
        </div>
      </div>

      <div className="gth-security-section gth-security-commitment gth-reveal">
        <div>
          <h2>Responsabilités partagées</h2>
          <p>
            La sécurité de GapTrack dépend aussi de la gestion des comptes et des contenus déposés. Les organisations doivent attribuer le rôle minimal nécessaire, activer le MFA sur les comptes sensibles, retirer rapidement les accès obsolètes et éviter de téléverser des informations sans rapport avec l’audit.
          </p>
        </div>
        <div className="gth-security-checklist">
          <span><CheckCircle2 aria-hidden="true" /> Utiliser un compte nominatif par personne</span>
          <span><CheckCircle2 aria-hidden="true" /> Activer le MFA TOTP sur les comptes exposés ou privilégiés</span>
          <span><CheckCircle2 aria-hidden="true" /> Vérifier les rôles et membres du groupe régulièrement</span>
          <span><CheckCircle2 aria-hidden="true" /> Supprimer les preuves devenues inutiles</span>
        </div>
      </div>

      <div className="gth-security-report gth-reveal">
        <div className="gth-security-report-icon"><Mail aria-hidden="true" /></div>
        <div>
          <span>SIGNALEMENT RESPONSABLE</span>
          <h2>Vous avez identifié une vulnérabilité ?</h2>
          <p>
            Décrivez le comportement observé, la route concernée, les étapes de reproduction et l’impact potentiel. N’incluez pas de données personnelles, de secrets ni de preuves appartenant à un tiers. Aucun délai de traitement contractuel n’est actuellement publié.
          </p>
        </div>
        <a className="gth-primary" href={buildContactFormUrl({ type: "support", source: "Page Sécurité" })}>
          Signaler un problème
          <Mail aria-hidden="true" />
        </a>
      </div>

      <div className="gth-security-disclaimer gth-reveal">
        <Shield aria-hidden="true" />
        <p>
          Cette page est informative. Elle décrit les mesures visibles dans la version actuellement déployée de GapTrack et ne constitue ni une certification, ni un rapport d’audit indépendant, ni un engagement contractuel de niveau de service.
        </p>
      </div>
    </section>
  );
}


function SecurityCard({ icon, title, text }: { icon: React.ReactNode; title: string; text: string }) {
  return (
    <article className="gth-security-card gth-reveal">
      <div className="gth-security-card-icon">{icon}</div>
      <h3>{title}</h3>
      <p>{text}</p>
    </article>
  );
}

function AboutPage() {
  return (
    <section className="gth-about" id="top">
      <div className="gth-about-hero gth-reveal">
        <div className="gth-about-copy">
          <div className="gth-kicker gth-about-kicker">
            <Users aria-hidden="true" />
            À PROPOS DE GAPTRACK
          </div>

          <h1>
            Un projet conçu <br />
            pour simplifier l’audit <br />
            <span>et la conformité</span>
          </h1>

          <p className="gth-lead gth-about-lead">
            GapTrack vise à aider les équipes SSI à centraliser leurs audits, leurs preuves, leurs écarts et leurs plans d’action dans un outil simple, fiable et sécurisé.
          </p>

          <div className="gth-hero-actions gth-about-actions">
            <a className="gth-primary gth-about-contact-primary" href={buildContactFormUrl({ type: "contact", source: "Page À propos" })}>
              Contacter le créateur
              <Mail aria-hidden="true" />
            </a>
          </div>
        </div>

        <div className="gth-about-principles" aria-label="Mission, vision et engagement GapTrack">
          <Principle
            icon={<Shield />}
            title="Mission"
            text="Rendre la conformité plus simple, plus lisible et plus utile au quotidien pour les équipes."
            bullets={["Clarté opérationnelle", "Sécurité par conception"]}
            color="blue"
          />
          <Principle
            icon={<Eye />}
            title="Vision"
            text="Proposer un outil capable de transformer la conformité en levier de confiance et de progression."
            bullets={["Approche durable", "Conformité pragmatique"]}
            color="purple"
          />
          <Principle
            icon={<Users />}
            title="Engagement"
            text="Garder une approche claire, transparente et centrée sur les besoins concrets des utilisateurs."
            bullets={["Écoute et clarté", "Transparence et éthique"]}
            color="teal"
          />
        </div>
      </div>

      <div className="gth-about-section gth-reveal" id="gth-about-values">
        <h2>Ce qui anime<br />le projet</h2>
        <div className="gth-about-cards three">
          <AboutValue icon={<Lightbulb />} title="Clarté" text="GapTrack rend la conformité plus lisible et actionnable pour les équipes." tone="blue" />
          <AboutValue icon={<ShieldCheck />} title="Fiabilité" text="Les audits sont structurés avec méthode, traçabilité et rigueur." tone="purple" />
          <AboutValue icon={<Star />} title="Exigence" text="Le projet cherche à concilier simplicité, sécurité et qualité d’exécution." tone="teal" />
        </div>
      </div>

      <div className="gth-about-section gth-about-approach gth-reveal">
        <h2>Approche</h2>
        <div className="gth-about-flow">
          <AboutValue icon={<Ear />} title="Comprendre" text="Partir des besoins terrain des équipes audit, risque et sécurité." tone="blue" />
          <span className="gth-flow-connector" />
          <AboutValue icon={<Grid2X2 />} title="Structurer" text="Transformer la complexité réglementaire en workflows clairs." tone="purple" />
          <span className="gth-flow-connector" />
          <AboutValue icon={<Users />} title="Accompagner" text="Aider les organisations à progresser durablement dans leur conformité." tone="teal" />
        </div>
      </div>

      <section className="gth-about-section gth-reveal" id="fondateur" aria-labelledby="gth-founder-title">
        <h2 id="gth-founder-title">Le fondateur</h2>
        <div className="gth-founder">
          <img
            src="/images/about/julien-messaoudi.webp"
            alt="Portrait de Julien Messaoudi"
            width={800}
            height={800}
            loading="lazy"
            decoding="async"
          />
          <div>
            <h3>Julien Messaoudi</h3>
            <p>Élève ingénieur en cybersécurité, je m’intéresse à la gouvernance, à la gestion des risques et à la conformité (GRC).</p>
            <p>J’ai créé GapTrack pour que chacun puisse mener ses audits avec ses propres grilles et retrouver, pour chaque écart, les preuves, le responsable et les actions à suivre.</p>
            <a href={JULIEN_LINKEDIN_URL} target="_blank" rel="noopener noreferrer" aria-label="Voir le profil LinkedIn de Julien Messaoudi (nouvel onglet)">
              <Linkedin size={17} aria-hidden="true" />
              Voir mon profil LinkedIn
            </a>
          </div>
        </div>
      </section>

      <div className="gth-about-cta gth-about-cta-simple gth-reveal">
        <div className="gth-network" aria-hidden="true" />
        <strong>Un outil pensé pour une conformité plus simple, plus fiable et plus utile.</strong>
        <div className="gth-cta-shield" aria-hidden="true"><ShieldCheck /></div>
      </div>
    </section>
  );
}

function Principle({
  icon,
  title,
  text,
  bullets,
  color,
}: {
  icon: React.ReactNode;
  title: string;
  text: string;
  bullets: string[];
  color: "blue" | "purple" | "teal";
}) {
  return (
    <article className={`gth-principle gth-principle-${color} gth-reveal`}>
      <div className="gth-principle-icon">{icon}</div>
      <h3>{title}</h3>
      <p>{text}</p>
      <ul>
        {bullets.map((bullet) => (
          <li key={bullet}><CheckCircle2 />{bullet}</li>
        ))}
      </ul>
    </article>
  );
}

function AboutValue({ icon, title, text, tone }: { icon: React.ReactNode; title: string; text: string; tone: "blue" | "purple" | "teal" }) {
  return (
    <article className={`gth-about-card gth-about-card-${tone} gth-reveal`}>
      <div className="gth-about-card-icon">{icon}</div>
      <div>
        <h3>{title}</h3>
        <p>{text}</p>
      </div>
    </article>
  );
}

function Benefit({ icon, title, text }: { icon: React.ReactNode; title: string; text: string }) {
  return (
    <div className="gth-benefit gth-reveal">
      <span className="gth-benefit-icon">{icon}</span>
      <span>
        <strong>{title}</strong>
        <small>{text}</small>
      </span>
    </div>
  );
}

function Feature({ icon, title, text }: { icon: React.ReactNode; title: string; text: string }) {
  return (
    <article className="gth-feature-card gth-reveal">
      <div className="gth-feature-icon">{icon}</div>
      <div>
        <h3>{title}</h3>
        <p>{text}</p>
      </div>
      <ArrowRight className="gth-feature-arrow" aria-hidden="true" />
    </article>
  );
}

function DashboardMock() {
  const navigation = [
    { label: "Listing", icon: <ClipboardCheck /> },
    { label: "Cette semaine", icon: <Lightbulb /> },
    { label: "Plan d’action", icon: <ListTodo /> },
    { label: "Risques", icon: <Shield /> },
    { label: "Tableau de bord", icon: <BarChart3 />, active: true },
    { label: "Journal d’audit", icon: <FileText /> },
    { label: "Paramètres", icon: <Settings /> },
  ];

  const domains = [
    { label: "Organisation", maturity: 58, evidence: 44 },
    { label: "Personnes", maturity: 66, evidence: 61 },
    { label: "Technologie", maturity: 72, evidence: 68 },
  ];

  return (
    <section
      className="gth-dashboard gth-product-preview gth-dashboard-hero"
      aria-label="Aperçu fidèle de l’interface GapTrack avec des données d’exemple"
    >
      <header className="gth-preview-toolbar">
        <div className="gth-preview-brand">
          <img
            src="/icon-192.png"
            alt=""
            className="gth-preview-brand-icon"
            aria-hidden="true"
            loading="eager"
            decoding="async"
          />
          <span><strong>GapTrack</strong><small>Audit SSI</small></span>
        </div>

        <div className="gth-preview-session">
          <span>Audit actif</span>
          <strong>Audit de conformité SSI</strong>
          <small>Grille importée par l’organisation</small>
        </div>

        <div className="gth-preview-sync"><CheckCircle2 aria-hidden="true" /> Synchronisé</div>
      </header>

      <aside className="gth-preview-sidebar" aria-label="Navigation de l’application">
        <nav>
          {navigation.map((item) => (
            <span key={item.label} className={item.active ? "active" : undefined}>
              {item.icon}
              {item.label}
            </span>
          ))}
        </nav>
        <div className="gth-preview-plan">
          <small>Offre</small>
          <strong>Premium Team</strong>
        </div>
      </aside>

      <div className="gth-preview-main">
        <div className="gth-preview-page-heading">
          <div>
            <span>Tableau de bord</span>
            <h3>Synthèse de maturité et priorités</h3>
          </div>
          <div className="gth-preview-demo-badge">Aperçu produit · données d’exemple</div>
        </div>

        <section className="gth-preview-audit-card">
          <div className="gth-preview-audit-badges">
            <span className="is-complete">Fiche audit complète</span>
            <span>Référentiel interne</span>
            <span>Audit initial</span>
            <span>Criticité élevée</span>
          </div>
          <div className="gth-preview-audit-summary">
            <div>
              <strong>Audit de démonstration</strong>
              <small>Périmètre et objectifs renseignés</small>
            </div>
            <button type="button" tabIndex={-1}><Settings aria-hidden="true" /> Modifier la fiche</button>
          </div>
        </section>

        <section className="gth-preview-understand">
          <div>
            <strong>Comprendre le niveau de maturité</strong>
            <span>Niveau géré · maturité 68% · évaluation 74%</span>
          </div>
          <span className="gth-preview-domain-link"><BarChart3 aria-hidden="true" /> Voir les domaines</span>
        </section>

        <div className="gth-preview-kpis">
          <PreviewKpi label="Maturité des contrôles évalués" value="68%" detail="Contrôles évalués et applicables" tone="primary" />
          <PreviewKpi label="Contrôles évalués" value="74 / 100" detail="Couverture de l’audit : 74%" />
          <PreviewKpi label="Écarts critiques" value="6" detail="2 impacts 3 sans plan" tone="danger" />
          <PreviewKpi label="Preuves manquantes" value="9" detail="Sur contrôles conformes ou partiels" tone="warning" />
        </div>

        <div className="gth-preview-content-grid">
          <section className="gth-preview-maturity-card">
            <div className="gth-preview-card-heading">
              <div>
                <strong>Maturité des contrôles évalués</strong>
                <small>Le taux d’évaluation reste un indicateur distinct.</small>
              </div>
              <b>68%</b>
            </div>
            <div className="gth-preview-main-progress"><span style={{ width: "68%" }} /></div>
            <div className="gth-preview-coverage-row">
              <span>Évaluation</span>
              <div><i style={{ width: "74%" }} /></div>
              <strong>74%</strong>
            </div>
          </section>

          <section className="gth-preview-priority-card">
            <div className="gth-preview-card-heading">
              <div>
                <strong>Domaines les plus critiques</strong>
                <small>Maturité et preuves suivies séparément</small>
              </div>
              <Target aria-hidden="true" />
            </div>

            <div className="gth-preview-domain-list">
              {domains.map((domain) => (
                <div className="gth-preview-domain-row" key={domain.label}>
                  <span>{domain.label}</span>
                  <div className="gth-preview-domain-bars">
                    <i style={{ width: `${domain.maturity}%` }} />
                    <i className="evidence" style={{ width: `${domain.evidence}%` }} />
                  </div>
                  <strong>{domain.maturity}%</strong>
                </div>
              ))}
            </div>
          </section>
        </div>
      </div>
    </section>
  );
}

function PreviewKpi({
  label,
  value,
  detail,
  tone = "neutral",
}: {
  label: string;
  value: string;
  detail: string;
  tone?: "neutral" | "primary" | "danger" | "warning";
}) {
  return (
    <article className={`gth-preview-kpi gth-preview-kpi-${tone}`}>
      <span>{label}</span>
      <strong>{value}</strong>
      <small>{detail}</small>
    </article>
  );
}
