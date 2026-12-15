---
name: why
description: "Trace the history or rationale of a design decision, tradeoff, or threshold, or investigate a past incident on request. Skip routine debugging, current CI failures, and questions about how code works today."
---

Start with the specific decision the user wants explained. Locate the relevant code and trace the change that introduced it with `git blame` or `git log -S`. Read the commit message and linked PR discussion. For an incident, start with the report or timeline if available.

Follow a ticket, design document, or other source when it can resolve a specific gap. Use the [source playbooks](references/source-playbook.md) if you need help with that source. Stop when you can explain the decision or have exhausted the relevant leads.

Lead with the strongest supported explanation. Cite the commit, PR, or other record that states the reason. Current behavior alone cannot establish intent. If the record is silent or conflicting, say so and distinguish inference from fact. Use the [confidence guide](references/epistemics.md) for ambiguous evidence.

If the user is planning a change, name the original constraint and whether it still applies.
