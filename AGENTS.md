# Repository Guidelines

## Project Structure & Module Organization
- Code: `app/` (Rails MVC, services, jobs, mailers, components), JS in `app/javascript/`, styles/assets in `app/assets/` (Tailwind, images, fonts).
- Config: `config/`, environment examples in `.env.local.example` and `.env.test.example`.
- Data: `db/` (migrations, seeds), fixtures in `test/fixtures/`.
- Tests: `test/` mirroring `app/` (e.g., `test/models/*_test.rb`).
- Tooling: `bin/` (project scripts), `docs/` (guides), `public/` (static), `lib/` (shared libs).

## Build, Test, and Development Commands
- Setup: `cp .env.local.example .env.local && bin/setup` — install deps, set DB, prepare app.
- Run app: `bin/dev` — starts Rails server and asset/watchers via `Procfile.dev`.
- Test suite: `bin/rails test` — run all Minitest tests; add `TEST=test/models/user_test.rb` to target a file.
- Lint Ruby: `bin/rubocop` — style checks; add `-A` to auto-correct safe cops.
- Lint/format JS/CSS: `npm run lint` and `npm run format` — uses Biome.
- Security scan: `bin/brakeman` — static analysis for common Rails issues.

## Coding Style & Naming Conventions
- Ruby: 2-space indent, `snake_case` for methods/vars, `CamelCase` for classes/modules. Follow Rails conventions for folders and file names.
- Views: ERB checked by `erb-lint` (see `.erb_lint.yml`). Avoid heavy logic in views; prefer helpers/components.
- JavaScript: `lowerCamelCase` for vars/functions, `PascalCase` for classes/components. Let Biome format code.
- Commit small, cohesive changes; keep diffs focused.

## Testing Guidelines
- Framework: Minitest (Rails). Name files `*_test.rb` and mirror `app/` structure.
- Run: `bin/rails test` locally and ensure green before pushing.
- Fixtures/VCR: Use `test/fixtures` and existing VCR cassettes for HTTP. Prefer unit tests plus focused integration tests.

## Commit & Pull Request Guidelines
- Commits: Imperative subject ≤ 72 chars (e.g., "Add account balance validation"). Include rationale in body and reference issues (`#123`).
- PRs: Clear description, linked issues, screenshots for UI changes, and migration notes if applicable. Ensure CI passes, tests added/updated, and `rubocop`/Biome are clean.

## Security & Configuration Tips
- Never commit secrets. Start from `.env.local.example`; use `.env.local` for development only.
- Run `bin/brakeman` before major PRs. Prefer environment variables over hard-coded values.

## API Development Guidelines

### OpenAPI Documentation (MANDATORY)
When adding or modifying API endpoints in `app/controllers/api/v1/`, you **MUST** create or update corresponding OpenAPI request specs for **DOCUMENTATION ONLY**:

1. **Location**: `spec/requests/api/v1/{resource}_spec.rb`
2. **Framework**: RSpec with rswag for OpenAPI generation
3. **Schemas**: Define reusable schemas in `spec/swagger_helper.rb`
4. **Generated Docs**: `docs/api/openapi.yaml`
5. **Regenerate**: Run `RAILS_ENV=test bundle exec rake rswag:specs:swaggerize` after changes

### Post-commit API consistency (LLM checklist)
After every API endpoint commit, ensure: (1) **Minitest** behavioral coverage in `test/controllers/api/v1/{resource}_controller_test.rb` (no behavioral assertions in rswag); (2) **rswag** remains docs-only (no `expect`/`assert_*` in `spec/requests/api/v1/`); (3) **rswag auth** uses the same API key pattern everywhere (`X-Api-Key`, not OAuth/Bearer). Full checklist: [.cursor/rules/api-endpoint-consistency.mdc](.cursor/rules/api-endpoint-consistency.mdc).

## Securities Providers

If you need to add a new securities price provider (Tiingo, EODHD, Binance-style crypto, etc.), see [adding-a-securities-provider.md](./docs/llm-guides/adding-a-securities-provider.md) for the full walkthrough — provider class, registry wiring, MIC handling, settings UI, locales, and tests.

## Providers: Pending Transactions and FX Metadata (SimpleFIN/Plaid/Lunchflow)

- Pending detection
  - SimpleFIN: pending when provider sends `pending: true`, or when `posted` is blank/0 and `transacted_at` is present.
  - Plaid: pending when Plaid sends `pending: true` (stored at `transaction.extra["plaid"]["pending"]` for bank/credit transactions imported via `PlaidEntry::Processor`).
  - Lunchflow: pending when API returns `isPending: true` in transaction response (stored at `transaction.extra["lunchflow"]["pending"]`).
- Storage (extras)
  - Provider metadata lives on `Transaction#extra`, namespaced (e.g., `extra["simplefin"]["pending"]`).
  - SimpleFIN FX: `extra["simplefin"]["fx_from"]`, `extra["simplefin"]["fx_date"]`.
- UI
  - Shows a small “Pending” badge when `transaction.pending?` is true.
- Variability
  - Some providers don’t expose pendings; in that case nothing is shown.
- Configuration (default-off)
  - SimpleFIN runtime toggles live in `config/initializers/simplefin.rb` via `Rails.configuration.x.simplefin.*`.
  - Lunchflow runtime toggles live in `config/initializers/lunchflow.rb` via `Rails.configuration.x.lunchflow.*`.
  - ENV-backed keys:
    - `SIMPLEFIN_INCLUDE_PENDING=1` (forces `pending=1` on SimpleFIN fetches when caller didn’t specify a `pending:` arg)
    - `SIMPLEFIN_DEBUG_RAW=1` (logs raw payload returned by SimpleFIN)
    - `LUNCHFLOW_INCLUDE_PENDING=1` (forces `include_pending=true` on Lunchflow API requests)
    - `LUNCHFLOW_DEBUG_RAW=1` (logs raw payload returned by Lunchflow)

### Provider support notes

- SimpleFIN: supports pending + FX metadata; stored under `extra["simplefin"]`.
- Plaid: supports pending when the upstream Plaid payload includes `pending: true`; stored under `extra["plaid"]`.
- Plaid investments: investment transactions currently do not store pending metadata.
- Lunchflow: supports pending via `include_pending` query parameter; stored under `extra["lunchflow"]`.
- Manual/CSV imports: no pending concept.

## Progress Reports & Workspace Storage
- When creating progress reports or summaries for the user, always save a copy inside the Hitachi Finance folder at `docs/reportes/YYYY-MM-DD-<topic>.md` (in addition to any conversation artifact).
- Persistent operational memory for agents lives in [docs/MEMORIA.md](./docs/MEMORIA.md) and open tasks in [docs/PENDING.md](./docs/PENDING.md).

## PostgreSQL Query Gotchas
- When combining `LIMIT` branches with `UNION` / `UNION ALL` (e.g. inside `SELECT EXISTS (...)`), wrap every branch in parentheses: `(SELECT 1 FROM ... LIMIT 1) UNION ALL (...)`.
- Never put `ALTER TABLE public.<table> ENABLE ROW LEVEL SECURITY` or `CREATE POLICY ... public.current_family_id()` inside standard Rails migrations: the production DB migration role lacks `public` schema DDL privileges (`PG::InsufficientPrivilege`).

## UI, Turbo & LLM Conventions
- The Account **Activity** `+ Nuevo` menu is rendered by `app/components/UI/account/activity_feed.html.erb` (not `app/views/accounts/show/_activity.html.erb`), and the header `...` menu by `app/views/accounts/show/_menu.html.erb`.
- Avoid inline `<script>` tags in Turbo-navigated views and avoid relying on `bg-primary` for solid fills; use Stimulus controllers (`app/javascript/controllers/`) and explicit fill colors.
- Use `OpenAI::Client` with `Setting.openai_access_token`, `Setting.openai_uri_base`, and `Setting.openai_model` for LLM calls (do not reference `Anthropic::Client`, which is not in `Gemfile`).
- In Android KMP (`native/financespy-kmp`), `AccountEntity#accountType` arrives in lowercase (e.g. `"loan"`, `"depository"`, `"investment"`): always compare with `equals(..., ignoreCase = true)`. Use `PreviewContextConfigurationEffect()` under `LocalInspectionMode provides true` when Robolectric unit tests render `composeResources` (`painterResource`).
- **Investments vs. Dashboard Panel**: `Investments::MarketTrackerService` fetches live quotes (30s cache) unless `security.offline?` is `true`, whereas **Inicio > Panel** (`app/views/pages/dashboard/_investment_summary.html.erb`) reads materialized `holdings` from PostgreSQL (`Security::Price::Importer` + `Balance::Materializer`).
- **Bank Logos & Scheduled Savings (`Ahorro Programado`)**: Official logos live in `app/assets/images/banks/` (resolved via `BankCatalog.match` + `Account#bank_catalog_entry`, with fallback to `linked_account`) and mirrored as `128×128` PNGs in `native/financespy-kmp/shared/src/commonMain/composeResources/drawable/bank_*.png` (`BankLogoCatalog`). Linked `scheduled_savings` accounts stay nested as subaccounts under their parent `Depository` in `BalanceSheet::ClassificationGroup`, sidebar, `/accounts`, and Android `BalanceSheetBreakdownCard`, and are excluded from `Dashboard::AvailableToSpendComponent`.
- **Inverse FX Quotes (`PYG -> USD`)**: `Transfer::Creator` and `Money#exchange_to` always expect a canonical `source -> destination` multiplier in `exchange_rate`. On web forms (`app/javascript/utils/fx_conversion.js` + `exchange_rate_form_controller.js`), low-unit pairs (`rate < 0.05` or low-unit source currency) default to inverse human quote mode (`1 DEST = ? SRC`, dividing instead of multiplying) and convert back to `1 / rate` into `exchangeRateField`.
