# Commands per stack

Fill `scripts/gate.sh` with one line per stack as `name|directory|extensions|quick check|full check`, and `scripts/format.sh` as `directory|extensions|format command`, each line in single quotes. The quick check gets `$LOVE_CHANGED` with that stack's changed files, relative to its directory. Replace `pnpm exec` with the project's runner (`npx --no-install`, `yarn`, `bunx`). Prefer quiet reporters (`--reporter=dot`, `-q`), since short output saves tokens.

## Gate and format

| Stack | Extensions | Quick check | Full check | Format |
|---|---|---|---|---|
| TS, ESLint, Vitest | `ts,tsx,js,jsx,mjs,cjs` | `pnpm exec tsc --noEmit --incremental && pnpm exec eslint --max-warnings=0 --no-warn-ignored $LOVE_CHANGED && pnpm exec vitest related --run --passWithNoTests $LOVE_CHANGED` | `pnpm lint && pnpm typecheck && pnpm test && pnpm build` | `pnpm exec prettier --write --ignore-unknown --log-level=silent` |
| TS, Biome | same | `pnpm exec tsc --noEmit --incremental && pnpm exec biome check --no-errors-on-unmatched $LOVE_CHANGED && pnpm exec vitest related --run --passWithNoTests $LOVE_CHANGED` | same | `pnpm exec biome format --write --no-errors-on-unmatched` |
| TS, Jest | same | replace vitest with `pnpm exec jest --findRelatedTests --passWithNoTests $LOVE_CHANGED` | same | same |
| Go | `go` | `go vet ./... && go test ./...` | `go vet ./... && go test -race ./... && go build ./...` | `gofmt -w` |
| Python, ruff, pytest | `py` | `uv run ruff check $LOVE_CHANGED && uv run pytest -q -x --testmon` | `uv run ruff check && uv run ruff format --check && uv run pyright && uv run pytest -q` | `uv run ruff format` |
| Dart, Flutter | `dart` | `dart analyze --fatal-infos $LOVE_CHANGED` | `dart analyze --fatal-infos && flutter test` | `dart format` |
| PHP, Pint, PHPStan, Pest | `php` | `vendor/bin/phpstan analyse --no-progress $LOVE_CHANGED && vendor/bin/pest --dirty` | `vendor/bin/pint --test && vendor/bin/phpstan analyse --no-progress && vendor/bin/pest` | `vendor/bin/pint` |
| C#, .NET | `cs,csproj,props,targets` | `dotnet build -warnaserror -v q -nologo && dotnet test --no-build -v q --filter "Category!=Slow"` | `dotnet format --verify-no-changes -v q && dotnet build -warnaserror -v q -nologo && dotnet test --no-build -v q` | `dotnet format whitespace --folder --include` |

Go caches the tests of packages that didn't change, so `go test ./...` stays quick. Without `pytest-testmon`, `pytest -q -x` runs the whole suite. .NET has no related-test selection, so the quick check skips tests marked `[Trait("Category", "Slow")]` (database containers, end-to-end, load), and the full check runs them. The `--filter` syntax is VSTest's; under Microsoft.Testing.Platform, use the test framework's trait filter instead.

## Package manager safety

| Package manager | Setting |
|---|---|
| pnpm 10 or newer | Dependency install scripts don't run unless listed in `onlyBuiltDependencies`. Add `minimumReleaseAge: 1440` to `pnpm-workspace.yaml` so versions published in the last day aren't installed. |
| npm | `ignore-scripts=true` in `.npmrc`. |
| Bun | Dependency install scripts only run for packages in `trustedDependencies`. Keep that list short. |
| uv | CI runs `uv sync --locked`. |
| Composer | List allowed plugins in `config.allow-plugins` and nothing else. |
| NuGet | `<RestorePackagesWithLockFile>true</RestorePackagesWithLockFile>` in `Directory.Build.props`, commit `packages.lock.json`, and CI runs `dotnet restore --locked-mode`. |

## Ask rules

Add to `permissions.ask` in `.claude/settings.json` the commands this stack uses that touch production or destroy data. Examples follow.

| Tool | Rules |
|---|---|
| Prisma | `Bash(*prisma migrate deploy*)`, `Bash(*prisma migrate reset*)`, `Bash(*prisma db push*)` |
| Drizzle | `Bash(*drizzle-kit push*)`, `Bash(*drizzle-kit migrate*)` |
| EF Core | `Bash(*dotnet ef database update*)`, `Bash(*dotnet ef database drop*)`, `Bash(*dotnet ef migrations remove*)` |
| Vercel | `Bash(*vercel *)` |
| Fly | `Bash(*fly deploy*)` |
| SSH deploy | `Bash(ssh *)`, `Bash(scp *)` |

## CI setup

| Stack | Steps before `scripts/gate.sh` |
|---|---|
| pnpm | `pnpm/action-setup@v6`, `actions/setup-node@v7` with `node-version: 24` and `cache: pnpm`, `pnpm install --frozen-lockfile` |
| Go | `actions/setup-go@v6` with `go-version-file: go.mod` |
| uv | `astral-sh/setup-uv@v7`, `uv sync --locked` |
| Flutter | `subosito/flutter-action@v2` with `channel: stable` and `cache: true`, `flutter pub get` |
| PHP | `shivammathur/setup-php@v2`, `composer install --no-interaction` |
| .NET | `actions/setup-dotnet@v6` with `global-json-file: global.json`, `dotnet restore --locked-mode` |

The dependency audit for the weekly job is `pnpm audit --prod --audit-level=high`, `govulncheck ./...`, `uvx pip-audit`, `composer audit` or `dotnet restore -p:NuGetAudit=true -p:NuGetAuditMode=all -p:NuGetAuditLevel=high -warnaserror`.

## Bot firewall

Hosts to add to `hosts` in `.love/bot/firewall.sh` besides the package registry.

| Stack | Hosts |
|---|---|
| .NET | `api.nuget.org`, plus `ocsp.digicert.com`, `crl3.digicert.com`, `crl4.digicert.com` and `cacerts.digicert.com` for NuGet's package signature check. Never turn the check off with `DOTNET_NUGET_SIGNATURE_VERIFICATION=false`. |
