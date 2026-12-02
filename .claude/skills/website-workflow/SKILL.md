---
name: website-workflow
description: Use whenever the user asks to build, redesign, upgrade or substantially change a website, landing page or web page (Hebrew/RTL or any language). Runs the house process from research to tested delivery and says which specialist skill to load at each step, so only the relevant ones are used.
---

# Website workflow (house process)

Follow these phases in order. Each phase names the ONE or TWO skills to load for it; do not load the others.
Skip a phase only when the request clearly doesn't need it (e.g. a copy-only change skips phases 2–3 and 6–8), and say which phases you skipped.
Never invent business facts, numbers, testimonials, logos or certifications: use what the user supplied, or mark the gap as `[להשלמה]` and list it at the end.

## 1. Research & brief
- Read everything the user gave (PDFs, decks, old site, links). Extract: business, offer, audience, differentiators, goal (leads / sales / WhatsApp / bookings), contact details, real proof points, brand colors and assets.
- If a fact that changes the result is missing (goal, offer, contact channel), ask ONE focused question; otherwise decide and note the assumption.
- Skill: none by default. Load `brainstorming` only when the brief is vague or the user wants to explore options. Load `customer-research` / `competitor-profiling` only if the user asks for market research.

## 2. Structure & UX plan
- Map the page to AIDA: hero (clear promise + primary CTA in the first screen), proof, problem, solution, benefits, how it works, offer/pricing, objections (FAQ), final CTA, footer. Drop sections that add nothing.
- Plan the conversion path: one primary action, repeated at decision points; secondary channel (WhatsApp/phone) available but not competing.
- Skills: `cro` (conversion structure). Add `site-architecture` only for multi-page sites.

## 3. Visual direction (premium, not generic)
- Pick ONE concept tied to the brand (e.g. a motif from the logo or the product). Define tokens first: colors (with AA contrast), type scale, spacing, radius, shadow, motion.
- Hebrew fonts: Heebo / Assistant / Rubik for UI; Frank Ruhl Libre / David Libre for display serif. Self-host woff2 with `unicode-range` + `font-display: swap`.
- Avoid template tells: identical card grids everywhere, purple gradients, gradient text, glow shadows, emoji icons, stock clichés, centered-everything.
- Skills: `impeccable` (primary design brain). Use `ui-ux-pro-max`'s search script for palettes/fonts/styles when you need options:
  `python3 -I .claude/skills/ui-ux-pro-max/scripts/search.py "<query>" --domain style|color|typography`.
  Use `frontend-design` only if `impeccable` is unavailable.

## 4. Copywriting & CTA
- Hebrew that sounds human: short sentences, benefit-led headlines, concrete numbers only when sourced, CTAs that say what happens next ("קבלו מחירון ותוכניות", not "שלח").
- Handle objections honestly (price, trust, process, timing). No fake scarcity, timers or guarantees.
- Skill: `copywriting`. Use `copy-editing` instead when the user supplied copy and only wants it tightened.

## 5. Build
- Default stack: semantic HTML + modern CSS (custom properties) + small vanilla JS modules, no build step — unless the project already uses a framework or needs app-like state (then React/Next; load `vercel-react-best-practices`).
- Structure: `index.html`, `assets/css`, `assets/js` (config / analytics / form / ui), `assets/img` (AVIF + WebP + JPG, responsive `srcset`, width/height set), `assets/fonts`.
- Forms: client + server validation, honeypot + min-fill-time, loading/success/error states, no fake success, UTM capture, consent checkbox (privacy) + separate optional marketing consent. On Netlify prefer Netlify Forms; otherwise a serverless endpoint → webhook.
- Analytics: push events to `dataLayer`; load GTM/GA4/Pixel only with real IDs AND consent. Never invent tracking IDs.
- Skill: none extra for static sites.

## 6. Mobile & RTL
- Mobile-first. Must work at 320, 375, 390, 430, 768, 1024, 1440, 1920 with no horizontal scroll, ≥44px tap targets, ≥16px inputs (no iOS zoom).
- `<html lang="he" dir="rtl">`; use logical properties (`margin-inline-start`, `inset-inline-end`); flip directional icons/arrows; wrap numbers, prices, phones, emails and Latin brand names in `<bdi>` or `dir="ltr"`; check tab/arrow-key order in RTL.
- Mobile-specific UX: sticky bottom CTA bar, simplified nav, form high on the page near the final CTA.

## 7. Motion
- transform/opacity only, 150–700ms, ease-out; staggered reveal on scroll; never hide critical content behind animation (no opacity:0 on the LCP element); full `prefers-reduced-motion` support.
- Skill: `impeccable` (its animate guidance). Use `vercel-react-view-transitions` only in React apps.

## 8. SEO, accessibility, performance
- SEO: title, meta description, OG/Twitter, canonical (once domain known), one H1, logical H2/H3, alt text, JSON-LD that matches visible content, robots.txt. Skills: `seo-audit` (+ `schema` when adding structured data).
- Accessibility (WCAG 2.2 AA / IS 5568): contrast, focus-visible, skip link, labels, aria only where needed, accessible menu/tabs/accordion, accessibility statement page for Israeli sites. Skill: `web-design-guidelines` for the review.
- Performance: preload hero image + fonts, lazy-load the rest, no layout shift, minimal JS.

## 9. Test with Playwright (mandatory before saying "done")
Skill: `webapp-testing` (Python Playwright; Node Playwright is also preinstalled). Serve locally (`python3 -m http.server`), then:
1. Screenshots at 375 and 1440 (full page; scroll through first so reveal animations fire, using `behavior: 'instant'`), and look at them.
2. Console errors / failed requests = 0. `scrollWidth == innerWidth` at 320, 375 and 1440.
3. Interactions: mobile menu (open, Esc, focus trap), tabs (keyboard incl. RTL arrows), accordion, every CTA target, WhatsApp/phone links, form: empty submit → errors in Hebrew, valid submit → success only when the endpoint confirms (mock it), failure → error with direct-contact fallback.
4. Lighthouse (`npx lighthouse@12 … --preset=desktop` and mobile) with Chromium at `/opt/pw-browsers/chromium-*/chrome-linux64/chrome`. Report real numbers; never claim targets you didn't measure.
5. The Impeccable hook reports design findings after edits and at Stop — triage every finding (fix, or narrow `ignore-value` with a reason; never `ignore-rule`/`ignore-file` without the user).

## 10. Fix & verify
- Fix everything found in phase 9, then re-run the checks that failed. Skill: `systematic-debugging` for anything non-obvious; `verification-before-completion` before the final report.

## 11. Deliver
Report in the user's language (Hebrew, plain words, no jargon): what was built, preview/screenshots, test results with numbers, what could not be tested, and a checklist of `[להשלמה]` items the user must supply. Give click-by-click steps for anything the user must do in a dashboard.
