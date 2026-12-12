# Multi-Skill Orchestration

The single-skill spec (SKILL.md + references + scripts) assumes one skill answers one
request. When many skills combine into a team — a "super-individual" — three problems
appear that the spec does not cover. This guide documents the patterns and the
anti-patterns, with templates you can copy.

## The three team-scale failures

1. **Trigger-word collision.** One user sentence ("帮我看看这个合同要不要签") matches
   `chinese-lawyer` (权利义务), `chinese-tax-expert` (税负), AND
   `consultent-senior-financial-advisor-agent` (值不值得签) at once. If every description
   says "use whenever X is mentioned", all three fire, each re-analyzes the whole request,
   and the user gets three overlapping answers.
2. **Scattered intake.** Each skill asks for the same facts in its own vocabulary — one
   asks "时间地点", another asks "时区", a third asks "本地口径". The user re-answers the
   same thing three times, and the three skills hold incompatible representations.
3. **Conflicting verdicts.** Two skills reach opposite conclusions (lawyer says the clause
   is enforceable, tax expert says the structure fails) and nobody arbitrates. The final
   answer is whichever skill ran last.

## Pattern 1 — Boundary + yield clause in every description

The cheapest fix, and the one to apply first. Every skill's `description` field must:

- State what it does **and** what it does NOT cover.
- Name the skill it **yields to** when the request is not explicitly in its lane.

Template:

```
<description prefix: what it does, when to trigger, keywords>。
【分工】<what this skill does NOT cover> → <yield to sibling skill>。
用户意图不明（X or Y）时，先一句话二选一确认，不默认、不预判。
```

Example (from a real team):

```
...回答「这些数字对不对、有没有问题」。若意图是「这个数字意味着什么、下一步怎么决策」，
改用 consultent-senior-financial-advisor-agent；用户只说「帮我看看这些数字」而意图不明时，
先问一句再动手。
```

Why this works: a description with a yield clause *declines* work outside its lane at
trigger time, so only the right skill fires. A description with no yield clause *steals*
every overlapping request from its siblings.

Anti-pattern to avoid:

```
Use whenever the user mentions a contract, tax, or financial decision.
```

This has no boundary — it claims everything and crowds out the two sibling skills.

## Pattern 2 — Thin orchestrator

When a request genuinely spans several skills (a "super-individual" job, not one skill's
lane), route through a coordinator. The orchestrator must be **thin**: it does not do the
domain work itself, it only does four things:

1. **Unify intake once** — collect the shared facts a single time into one profile.
2. **Route by question type** — send each sub-question to the right skill(s).
3. **Force a cross-check before any conclusion** — no skill's output is final until it is
   compared against the others.
4. **Emit a merged output** — a fixed five-part shape:

```
1. Facts          — the shared, verified inputs (one canonical copy)
2. Each verdict   — per-skill conclusion, labeled with its source skill
3. Disagreements  — where two skills conflict, stated plainly (never silently resolved)
4. Synthesis      — the combined judgment and what it depends on
5. Verification   — how to check the synthesis (which number, which source, which human)
```

The orchestrator's own SKILL.md `description` names the team it coordinates and the
routing rule — it does not re-declare every sibling's trigger words.

Why thin matters: an orchestrator that also does domain work becomes another skill that
fights its children for the request. Keep it to intake → route → cross-check → merge.

## Pattern 3 — Shared vocabulary via one intake source

A concept must mean the same thing across skills. If one skill stores "时区" as
`Asia/Shanghai`, another as `UTC+8`, and a third asks the user again, the three will not
agree on any time-sensitive conclusion.

Pin shared definitions in **one** place — a shared intake script or a shared reference —
and have every skill read from it instead of re-defining it. Template for a shared intake:

```
scripts/profile.py   # collects name, timezone, entity, baseline facts once
                     # writes a single canonical JSON all skills read
references/glossary.md  # the shared vocabulary: one term, one definition
```

Never redefine a shared term inside a skill's own SKILL.md. If two skills define "税基"
differently, their conclusions cannot be compared.

## Anti-patterns (team scale)

1. **Omnibus skill** — one giant skill that swallows every sibling's trigger words. Same
   failure as Pattern 1's anti-pattern, one level up.
2. **Fat orchestrator** — the coordinator does the analysis itself, so children never get
   clean inputs.
3. **Silent arbitration** — the orchestrator picks a winner between conflicting verdicts
   without surfacing the disagreement. The user must see the conflict and the basis for
   the choice.
4. **Per-skill intake** — every skill re-asks the same facts. Fix with Pattern 3.
5. **Redundant trigger lists** — each skill enumerates all siblings' keywords. Use yield
   clauses instead; the routing lives in the orchestrator, not in every child.

## Checklist

- [ ] Every team member's description has a boundary + yield clause
- [ ] Overlapping trigger words are owned by at most one skill (the rest yield)
- [ ] Intake happens once, in one script, into one canonical profile
- [ ] Shared terms are defined once, in one glossary/reference
- [ ] Cross-check runs before any conclusion is emitted
- [ ] The merged output separates facts / verdicts / disagreements / synthesis / verification
- [ ] Disagreements are surfaced, never silently resolved

## Relationship to your existing skills

These patterns are already live in this environment, which is why they are worth
generalizing:

- `teams-index` — team-combination routing index (thin orchestrator at the catalog level).
- `managing-partner` — cross-team "需求拆解→编组→分发→整合→质检" (Pattern 2).
- `mingli-orchestrator` — unified intake via `scripts/profile.py`, routes by question type
  to ziwei/bazi/yuheng, forces a cross-check before 开批, emits a 五段式 merged output
  (Pattern 2 + Pattern 3 combined).

If you build more teams, copy that shape: one intake, one router, one cross-check, one
five-part merged output — and give every child a yield clause.
