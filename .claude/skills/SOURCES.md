# Installed skills — sources

Installed 2026-12-02 by copying skill folders from the upstream repositories.

| Package | Repository | Commit | License | Skills |
|---|---|---|---|---|
| skills | github.com/anthropics/skills | 6e83444 | Apache-2.0 (per skill) | 3 |
| ui-ux-pro-max-skill | github.com/nextlevelbuilder/ui-ux-pro-max-skill | 1edeab8 | MIT | 7 |
| impeccable | github.com/pbakaus/impeccable | b539465 | Apache License | 1 |
| agent-skills | github.com/vercel-labs/agent-skills | 5a37a63 | see repo | 9 |
| marketingskills | github.com/coreyhaines31/marketingskills | 68882ca | MIT | 53 |
| superpowers | github.com/obra/superpowers | 22f0b46 | MIT | 15 |

Notes:
- Four Vercel skill folders were renamed to match their declared `name` (vercel-composition-patterns, vercel-react-best-practices, vercel-react-native-skills, vercel-react-view-transitions).
- Hooks: Impeccable's design-check hooks are enabled in .claude/settings.json (PostToolUse Edit|Write, Stop, SessionStart). Superpowers' SessionStart hook is intentionally NOT enabled: it injects "use skills before ANY response" into every session, which conflicts with the targeted skill routing in CLAUDE.md.
- To update: re-clone the repositories and copy the skill folders again.
