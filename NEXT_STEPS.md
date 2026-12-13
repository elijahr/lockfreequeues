# Next Steps for lockfreequeues

> [!TIP]
> **Active AI Assistant Onboarding**: This project includes an active onboarding directive in `ONBOARDING.md` and `AGENTS.md`. You can ask your AI coding assistant (Claude Code, Antigravity, OpenCode, Codex, Cursor):
> > *"Read ONBOARDING.md and help me configure this project."*
> 
> The assistant will verify toolchains, interview you to hydrate `AGENTS.md` with domain architecture, configure CI runner options, and run `just finish-onboarding` to finalize and commit the provenance trailer.

Welcome to your newly scaffolded project! This repository was generated with **Polyform** configured with composable facets:
- Nim: `True`
- Python: `False`
- TypeScript: `False`
- C/C++: `False`

Follow this checklist to complete project onboarding and configure CI/CD.

---

## 1. Initial Local Setup & Verification

Run the canonical `just` recipes to verify your development environment:

```bash
# 1. Install toolchain dependencies
just setup

# 2. Run test suite
just test

# 3. Check formatting and linter
just lint

# 4. Check for committed secrets
just check-secrets
```

---

## 3. GitHub Secrets & CI Automation
### Momus AI PR Review (`.github/workflows/momus.yml`)
Momus provides automated, noise-filtered AI code reviews on pull requests using `~anthropic/claude-sonnet-latest` via `https://openrouter.ai/api/v1`.

- **Required Secret**:
  - `LLM_API_KEY`: Your OpenRouter (or provider-specific) API key.
  - You can configure this either as:
    - A **Repository secret**: Go to **Settings > Secrets and variables > Actions > New repository secret**, or
    - An **Environment secret**: Go to **Settings > Environments > New environment**, create an environment named `code-review`, and add `LLM_API_KEY` under Environment secrets. The workflow uses `environment: code-review` and `secrets: inherit` by default.
- **Optional GitHub App Integration**:
  - If you wish Momus to post formal `APPROVE` reviews rather than `COMMENT`, configure:
    - `MOMUS_APP_ID`: Your GitHub App ID.
    - `MOMUS_APP_PRIVATE_KEY`: Your GitHub App PEM private key.
- **Triggering Reviews & Security Gating**:
  - Reviews are securely gated to repository maintainers and collaborators (`OWNER`, `MEMBER`, `COLLABORATOR`).
  - PRs from maintainers are reviewed automatically when opened.
  - PRs from external forks are not reviewed automatically on open to protect secrets; maintainers trigger a review by commenting `/ai-review` on the PR.
  - Re-trigger reviews at any time by commenting `/ai-review` or `@axiomantic-momus[bot]`.

---

## 4. Repository Security & Branch Protection

Polyform includes defense-in-depth secret scanning and branch protection automation:

- **Pre-commit scanning**: Gitleaks hook runs locally on every commit (`just check-secrets`).
- **CI scanning**: Dedicated `Secrets Scan` job runs on pull requests and pushes to `main`.
- **GitHub Secret Scanning & Push Protection**: Blocks accidental secret pushes before acceptance by the server.
- **Main Branch Ruleset (`.github/rulesets/main-protection.json`)**: Prevents force-pushes (`non_fast_forward`), blocks branch deletion, and requires passing `Secrets Scan` status checks before merge.

To configure or audit repository protection programmatically:

```bash
# Apply Secret Scanning, Push Protection, and main branch ruleset
just protect-repo

# Audit protection status and check for drift
just check-protection
```

---

## 5. Architectural Toolchain Details
### Nim Core Library
- **Core Library Source**: `src/lockfreequeues.nim`
- **Nimble Package Definition**: `lockfreequeues.nimble`
- **Tests**: `tests/` (run via `just test` or `nimble test`)
- **Build & Test Cache Isolation**: Compilation caches are scoped under project-local `nimcache/tests/` via `nim.cfg` and `tests/config.nims` (preventing disk bloat in `~/.cache/nim`), test binaries are auto-pruned upon test completion, and caches can be purged with `just clean-cache`.
- **Cross-Workspace `ccache` Reuse**: `config.nims`, `.envrc`, and CMake enable `ccache` with `-ffile-prefix-map` and isolated per-workspace `NIMCACHE` (`nimcache/`). Opt out with `CCACHE_DISABLE=1` or `POLYFORM_NO_CCACHE=1`.
- **Fast Unit Test Bundling (`just test-fast`)**: `nimble testFast` bundles `tests/unit/t*.nim` (if present) or `tests/t*.nim` excluding `*_integration.nim` into one temporary `nimcache/megatest.nim` binary under the same bounded timeout.
- **Bounded Test Suites**: `nimble test` compiles each suite, then runs it under GNU `timeout --kill-after=10 300` with stdin from `/dev/null`, so a hung suite fails with `TIMEOUT: <suite> exceeded <N>s` instead of stalling CI. Override with `LOCKFREEQUEUES_TEST_TIMEOUT=<secs>` (`=0` disables the bound for local debugging). Without GNU `timeout`/`gtimeout` (stock macOS, Windows) it uses the portable `scripts/bounded_run.nim` fallback automatically; `LOCKFREEQUEUES_FORCE_PORTABLE_TIMEOUT=1` forces it.

---

## 6. Local Overrides (`justfile.local`)

To declare project-specific or developer-local `just` recipes without colliding with upstream template updates, create a `justfile.local` in the project root:

```just
# justfile.local
my-custom-task:
    @echo "Running custom local task..."
```

`justfile.local` is automatically ignored by `.gitignore` and imported by `justfile`.

---

## 7. Upstream Template Updates

Polyform supports continuous upstream template synchronization via Copier:

```bash
# Pull upstream template improvements and workflow updates
just update-template
```

Answers are tracked in `.copier-answers.yml`. Domain code is never overwritten.
