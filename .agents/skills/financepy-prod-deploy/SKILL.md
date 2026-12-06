---
name: financepy-prod-deploy
description: >-
  Runbook for Finance-PY local environment constraints, protected main PR workflow,
  full backup procedure, Yahoo Finance production resilience, and SSH/Docker
  deployment to the production server (fabrizio@100.105.31.71).
---

# Finance-PY: Entorno, Backups, PRs y Despliegue a Producción

## 1. Limitación del entorno local (Mac)
- Este Mac solo dispone del Ruby del sistema (`2.6.10`, sin Homebrew, `rbenv`, `mise` ni `docker`).
- No correr `bin/rails test` o `bundle` en local (`Gemfile` requiere Ruby `3.4.7`); validar sintaxis con `ruby -c <archivo.rb>` y delegar la suite completa a GitHub Actions mediante PR.
- Para compilar e instalar la APK Android (`native/financespy-kmp`) en el celular conectado por USB (`R5GL11MGS2H`), exportar siempre:
  ```zsh
  export JAVA_HOME="/Users/mac/Desktop/01 Finance/01 - Proyectos /tools/jdk/jdk-17.0.21.1+2/Contents/Home"
  export ANDROID_HOME="/Users/mac/Desktop/01 Finance/01 - Proyectos /tools/android-sdk"
  export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
  cd "native/financespy-kmp" && ./gradlew :androidApp:assembleDebug && adb install -r "androidApp/build/outputs/apk/debug/androidApp-debug.apk"
  ```

## 2. Prevención de conflictos y subida de PRs (rama `main` protegida)
`main` rechaza pushes directos (`GH006`). Como los PRs se integran con *Squash and merge*, **siempre** sincronizar `origin/main` antes de crear o publicar una rama para evitar conflictos con PRs previos:

```zsh
git fetch origin main
git checkout -B <nombre-rama> origin/main
# aplicar cambios, hacer commit y subir:
git push -u origin <nombre-rama> --force-with-lease
```

- Si el árbol principal tiene cambios locales de otras tareas en curso, crear el PR desde un `git worktree` temporal en `/tmp/` para no mezclar ni revertir trabajo local, y validar la sintaxis Ruby 3.4 dentro del contenedor de producción:
  ```zsh
  git fetch origin main
  git worktree add -B <nombre-rama> /tmp/<dir-pr> origin/main
  # aplicar cambios y validar sintaxis en el contenedor Ruby 3.4:
  tar -C /tmp/<dir-pr> -cf - <archivos> | ssh -o BatchMode=yes fabrizio@100.105.31.71 'docker exec -i financespy-web-1 sh -c "mkdir -p /tmp/v && tar -C /tmp/v -xf - && find /tmp/v -name \"*.rb\" -exec ruby -c {} + && rm -rf /tmp/v"'
  git -C /tmp/<dir-pr> add -A && git -C /tmp/<dir-pr> commit -m "<mensaje>"
  git -C /tmp/<dir-pr> push -u origin <nombre-rama> --force-with-lease
  git worktree remove --force /tmp/<dir-pr>
  ```

## 3. Respaldo Completo (Código + APK + Base de Datos de Producción)
Antes de cambios estructurales, guardar un respaldo integral en `backups/` (excluido en `.gitignore`). El contenedor PostgreSQL de producción (`financespy-postgres-1`) usa la variable `$POSTGRES_USER` (no el rol `postgres`):

```zsh
BKP_DIR="backups/backup-$(date +%F-%H%M)"
mkdir -p "$BKP_DIR"
git bundle create "$BKP_DIR/finance-py-full-repo.bundle" --all
git archive --format=tar.gz -o "$BKP_DIR/finance-py-HEAD.tar.gz" HEAD
cp -p "native/financespy-kmp/androidApp/build/outputs/apk/debug/androidApp-debug.apk" "$BKP_DIR/" 2>/dev/null || true
ssh -o BatchMode=yes fabrizio@100.105.31.71 'docker exec financespy-postgres-1 sh -c "pg_dumpall -U \"\$POSTGRES_USER\"" | gzip -9' > "$BKP_DIR/production-db.sql.gz"
```

## 4. Conexión SSH y despliegue en servidor
- **Host Tailscale**: `ssh fabrizio@100.105.31.71` (clave `~/.ssh/id_ed25519`).
- Si SSH pide passphrase en modo no interactivo, pedir al usuario ejecutar `ssh-add ~/.ssh/id_ed25519` en su terminal.
- Tras el merge del PR en GitHub, ejecutar:
  ```zsh
  ssh -o BatchMode=yes fabrizio@100.105.31.71 "cd ~/financespy && bash ./bin/deploy_notebook.sh"
  ```
  *(El script espera automáticamente hasta 900s a que GHCR publique la imagen del nuevo SHA, reinicia `web`, `worker` y `caddy`, y verifica `GET /up returned 200 OK`).*

## 5. Resiliencia de Yahoo Finance en Producción
- **Priorizar `query2.finance.yahoo.com`:** Usar `[ "https://query2.finance.yahoo.com", base_url ].uniq` tanto para `/v8/finance/chart` como para `/v1/finance/search` (búsqueda de tickers y noticias).
- **No bloquear búsquedas por `crumb`:** No invocar `check_rate_limit!` en endpoints `query2` sin autenticación (`search_securities`, `fetch_news`, `fetch_quote_and_series`), ya que un `429` en `/v1/test/getcrumb` (`query1`) bloquearía todo el proveedor durante 10 minutos.
- **Fallback garantizado:** `Security.providers` debe incluir siempre `Provider::YahooFinance.new`, `search_securities` debe hacer fallback a `/v8/finance/chart` si `/v1/finance/search` viene vacío, y `MarketTrackerService` debe calcular `open_price` y `avg_volume` desde las velas OHLC cuando `/v10/finance/quoteSummary` no esté disponible.
- **Circuit breaker `429` + Fallback CNBC / CoinGecko:** `fetch_chart_with_fallback` activa un cooldown corto de `90s` (`CHART_RATE_LIMIT_COOLDOWN`) ante `429` para pasar de inmediato al fallback sin quemar `5–8s` por ticker. En `Provider::YahooFinance::Fallbacks`, índices (`^GSPC`, `^IXIC`, `^DJI`, `^VIX`), futuros (`GC=F`, `CL=F`) y FX (`PYG=X`) usan CNBC (`CNBC_QUOTE_URL` + `CNBC_BARS_BASE_URL`), los activos `*-USD` usan CoinGecko y Nasdaq se limita a tickers US (`us_equity_ticker?`). Los activos `offline?` omiten llamadas externas en `MarketTrackerService#market_overview`.
- **Inversiones en Panel vs. pestaña Inversiones (`offline` + RLS):**
  - En `financespy-postgres-1`, la BD se llama `${POSTGRES_DB:-$POSTGRES_USER}` (no `financespy_production`).
  - Si un `Security` queda con `offline: true`, ni `MarketTrackerService` (pestaña **Inversiones**) ni `ImportMarketDataJob` (tabla `holdings`) actualizan su precio.
  - El widget **Inicio > Panel** (`app/views/pages/dashboard/_investment_summary.html.erb`) lee de `holdings` (BD), no de `MarketTrackerService`: al reactivar un `Security` en producción, ejecutar `Security::Price::Importer` + `Balance::Materializer` (seteando `SELECT set_config('app.current_family_id', '<family_id>', false)` en `rails runner` por RLS) para que el Panel muestre el valor y rentabilidad actualizados.
