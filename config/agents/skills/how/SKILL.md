---
name: how
description: "Use for \"how does X work\", code walkthroughs before changing something, and placement / ownership / layering questions (\"where should this live\", \"which package owns this\", \"is this the right layer\"). Explains subsystem architecture, runtime flow, onboarding mental models. Can critique architecture. Use why for motivation."
---

# How

Explore the codebase to answer "how does X work?" questions. Produce clear architectural explanations at the level of a senior engineer onboarding onto a subsystem. Enough to build a working mental model, not annotated source code.

Two modes:

1. **Explain** (default). Explore the codebase and produce a clear explanation.
2. **Critique.** Explain first, then identify architectural issues.

## Explain

### 1. Understand the question

Parse what the user is asking about:

- "How does the rate limiter work?", a subsystem
- "How do we handle billing for on-demand usage?", a feature flow
- "How is the auth service structured?", an architectural overview
- "Walk me through what happens when a user submits a form", a runtime trace

Identify the scope. If ambiguous, state your best-guess interpretation before exploring. Don't ask. Let the user redirect if you're off.

### 2. Explore

- Start broad: find the relevant directories, grep for key types, interfaces, and entry points.
- Follow the thread: from an entry point, trace the call chain (callers, callees, data flow, type definitions).
- Read the actual code. Don't guess from file names.
- Stop when you can describe the full path from input to output (or trigger to effect) without hand-waving any step.
- Note anything surprising, non-obvious, or that a newcomer would get wrong.

For a broad subsystem, split it into 2-4 slices (data model, request path, configuration) and trace each in turn, then reconcile them into one picture.

### 3. Write the explanation

Follow this structure, adapted to the question. Not every section is needed for every question.

**Overview.** 1-2 paragraphs. What it is, what it does, why it exists. Enough to decide whether to keep reading.

**Key Concepts.** The important types, services, or abstractions. Brief definition of each. Not exhaustive, just the ones needed to understand the rest.

**How It Works.** The core of the explanation. Walk through the flow: what triggers it, what happens step by step, where data goes, the decision points. Prose, not pseudocode. Reference specific files and functions so the reader can go look, but don't dump code blocks unless a snippet is genuinely necessary. When components talk to each other or data moves through stages, add a mermaid or ASCII diagram if it clarifies more than prose.

**Where Things Live.** A brief map of the relevant files/directories. Not every file, just the ones needed to start working in this area.

**Gotchas.** Non-obvious or surprising things that would trip someone up. Historical context that explains why something looks weird. Known sharp edges.

Style:

- Use concrete language. Say "the `UserService` calls `AuthClient.refresh()`", not "the service delegates to the client".
- When something is complex, explain why it's complex. When something is simple, don't pad it out.
- Acknowledge open questions and gaps honestly rather than papering over them.

## Critique

Triggered when the user asks for architectural issues, problems, or improvements, not just understanding.

1. Run the full explain flow above. You must understand the architecture before critiquing it.
2. Review the code against [references/critique-rubric.md](references/critique-rubric.md). Read the actual code behind every finding.
3. Judge as a pragmatic lead. Categorize findings:
   - **Act on.** Architectural problems worth fixing now
   - **Consider.** Real concerns, but the cost/benefit is unclear
   - **Noted.** Valid observations, low priority
   - **Dismissed.** Wrong on inspection, or a style preference

Present the explanation first, then the critique below it. The explanation should stand on its own; someone who just wants to understand the system shouldn't wade through critique.
