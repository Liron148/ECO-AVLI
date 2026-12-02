# CLAUDE.md

## About this repo
- `ora148/` — ORA 148 real-estate landing page (Hebrew, RTL), live on Netlify at `/ora148/`. Leads go through Netlify Forms (form name `lead`).
- Root `*.html` — an older climate-risk demo site. Netlify publishes the repo root, so every file here is publicly served.
- `netlify.toml` + `netlify/functions/` — routing and the optional webhook lead function.
- `.claude/skills/` — installed skills (sources in `.claude/skills/SOURCES.md`). `.claude/settings.json` — Impeccable design-check hooks.
- Do not change the live site (`ora148/`, root pages, Netlify config) unless the user asked for that change.

## How to talk to the user
- Reply in Hebrew, in plain non-technical language. When the user must do something in a dashboard (GitHub, Netlify, Google), give numbered click-by-click steps and ask for a screenshot if they get stuck.
- Never invent business data, statistics, testimonials or tracking IDs. Mark gaps as `[להשלמה]` and list them.

## Skills: use the right ones automatically, and only those
For any request to build, redesign or upgrade a website or landing page, load `website-workflow` first and follow it; it names which specialist skill to load in each phase.

Otherwise pick from this table. Load at most the skills a task needs (usually 1–2), when the step that needs them starts:

| Task | Skill(s) |
|---|---|
| Visual design, redesign, critique, polish, animation | `impeccable` (primary); `ui-ux-pro-max` search script for palette/font/style options |
| Page copy / headlines / CTA | `copywriting` (new copy) or `copy-editing` (tighten existing) |
| Conversion review of a page or form | `cro`; `ab-testing` only to plan a test |
| SEO / structured data / AI search | `seo-audit`; `schema` for JSON-LD; `ai-seo` for AI-answer visibility |
| Accessibility / UI best-practice review | `web-design-guidelines` |
| Test a site in a browser, screenshots | `webapp-testing` |
| Bug or unexpected behavior | `systematic-debugging` |
| Before saying work is done | `verification-before-completion` |
| Large multi-step build (several pages / features) | `writing-plans`, then execute inline |
| Vague brief, exploring ideas | `brainstorming` (only then) |
| React / Next.js code | `vercel-react-best-practices` (+ `vercel-composition-patterns` for component APIs) |
| Analytics / ad pixels / conversions | `analytics` or `conversion-tracking` |
| Logos, banners, brand kits, slide decks, shadcn UI | `design`, `banner-design`, `brand`, `slides`, `ui-styling` — only when that deliverable is asked for |
| Other marketing (ads, email, social, pricing, launch…) | the matching marketing skill, only when asked |

Rules that prevent overlap:
- Design: `impeccable` leads. Do not also load `frontend-design`, `design-system` or `ui-styling` for the same work unless `impeccable` can't cover it.
- Superpowers: do not run `using-superpowers`; don't force `test-driven-development` on static marketing pages (Playwright checks in `website-workflow` replace it). Use TDD for real application logic.
- Deploys: this repo deploys on Netlify. Don't use `deploy-to-vercel` / `vercel-*` deploy skills unless the user asks for Vercel.

## Impeccable hook
After edits to UI files (and at the end of a turn) the Impeccable hook may add design findings to the context. Triage each one: fix real problems; for a confident false positive add the narrowest `ignore-value` with a reason and say so; never add `ignore-rule` / `ignore-file` without the user's approval.

## Quality bar before finishing website work
Playwright screenshots at 375 and 1440 reviewed, zero console errors, no horizontal scroll at 320/375/1440, all CTAs/forms/menu/tabs/accordion exercised, Lighthouse measured (report real numbers), Impeccable findings triaged, defects fixed and re-checked. Say plainly what was not tested.
