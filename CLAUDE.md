# Personal guardrails for this workspace

## External-repository permission rule

Before creating, writing, or modifying anything in a GitHub repository that is **not** owned by the `mperaltad` user namespace, ask the user for explicit permission and wait for their answer.

This includes, but is not limited to:

- Opening pull requests
- Opening issues
- Creating branches or tags
- Pushing commits
- Making releases
- Adding comments, reviews, or wiki edits
- Forking on the user's behalf

Treat every repository outside `github.com/mperaltad/*` as external unless the user has explicitly said otherwise for that specific repository.

## Positive target

When an action would touch an external repository, pause and present the plan. Only proceed after the user has clearly approved it.
