---
description: Project guardrails for BHXShipper-iOS (manual-only git commit/push, public repo secret safety, Gemini 3.5+, SQLite FK sync, and IPA release publishing).
---

# BHXShipper-iOS Workspace Rules

## 1. Git Commit & Push Policy (Strict)
- **NEVER** run `git commit` or `git push` automatically after editing files.
- Always apply edits and run local verification/tests first, summarize the changes to the user, and wait for an explicit user instruction (e.g., "commit đi", "push lên git", "build đi") before committing or pushing.
- Goal: batch changes cleanly and prevent unnecessary GitHub Actions macOS/Web CI builds.

## 2. Public Repository Secret Hygiene
- `nguyenhai86/BHXShipper-iOS` is a **public** repository.
- NEVER commit, hardcode, or echo in logs any AI API keys (Gemini, OpenRouter, OpenAI), Supabase tokens/service keys, Cloudflare tokens, or the Cloudflare KV Sync PIN (`BHX_SYNC_PIN`).
- Keep runtime keys only in Cloudflare Pages KV (protected by `BHX_SYNC_PIN`) or local device settings.

## 3. Technical Invariants
- **Gemini `thinkingConfig` compatibility (iOS & Web)**:
  - For `gemini-3*` models (e.g. `gemini-3.5-flash-lite`), use `thinkingConfig: { "thinkingLevel": "MINIMAL" }` — do NOT send `thinkingBudget: 0` (returns `HTTP 400 INVALID_ARGUMENT`).
  - Keep `thinkingConfig: { "thinkingBudget": 0 }` only for `gemini-2.5*` models, and retain HTTP 400 retry fallback stripping `thinkingConfig`.
- **SQLite Foreign Key safety with 7-day partial sync (iOS)**:
  - Because iOS pulls only recent 7-day `orders` by default, always verify/sanitize `orderId` and `customerId` against local + pulled records before upserting child tables (`customer_promises`, `customer_interests`) to avoid SQLite `rc=19 FOREIGN KEY constraint failed`.
- **Publishing `BHXShipper.ipa` to GitHub Releases**:
  - Do not upload release assets directly from the remote VM (`uploads.github.com` returns `HTTP 401`).
  - Use `.github/workflows/publish-ipa-release.yml` (runs automatically after `Build BHXShipper iOS IPA (SideStore)` succeeds, or manually via `gh workflow run publish-ipa-release.yml -f run_id=<ID>`).
