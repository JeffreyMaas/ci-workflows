# ci-workflows

Shared GitHub Actions workflows for the homelab services: tests, dependency scanning, and
building, scanning and publishing container images to GHCR (optionally copied to Gitea).
Deployment is Kargo's job: nothing here commits image tags back into manifests.

This repository is public so repositories of any owner (user `Jmaasy`, org `JeffreyMaas`, ...)
can call it. It must never contain secrets, internal hostnames or IP addresses: those come
from the caller's secrets.

## Workflows

| Workflow | What it does |
|---|---|
| `go-ci.yml` | gofmt, go vet, tests (`-race`), govulncheck |
| `node-ci.yml` | install from the lockfile (npm/pnpm/yarn detected), run `lint typecheck test build` if present |
| `jvm-ci.yml` | Maven (`verify`) or Gradle (`build`), wrapper preferred |
| `deps-scan.yml` | Grype over the repository's manifests and lockfiles, any language |
| `docker-image.yml` | build → Grype scan of every platform → tag → optional Gitea copy |

A service calls a language workflow, `deps-scan.yml` and `docker-image.yml`; see
[`examples/`](examples). Example Dockerfiles are in [`examples/dockerfiles/`](examples/dockerfiles).

```yaml
jobs:
  test:
    uses: JeffreyMaas/ci-workflows/.github/workflows/go-ci.yml@v1
  deps:
    uses: JeffreyMaas/ci-workflows/.github/workflows/deps-scan.yml@v1
  image:
    needs: [test, deps]
    uses: JeffreyMaas/ci-workflows/.github/workflows/docker-image.yml@v1
    permissions: { contents: read, packages: write }
    with:
      platforms: linux/amd64,linux/arm64
```

## The Dockerfile does the build

`docker-image.yml` only runs `docker build`, so every Dockerfile builds the application itself
(multi-stage). Build stages use `FROM --platform=$BUILDPLATFORM` so Go cross-compiles and JS/JVM
builds run natively, without QEMU; only the runtime stage is per platform. The language
workflows run tests; they do not produce what goes into the image.

### Shared Dockerfile templates

A service that fits a template has no Dockerfile of its own: base images are then updated in
one place (Dependabot, 7-day cooldown) for every service.

```yaml
uses: JeffreyMaas/ci-workflows/.github/workflows/docker-image.yml@v1
with:
  dockerfile-template: go
  target: runtime-alpine            # runtime-distroless (default) | runtime-scratch | runtime-alpine
  build-args: |
    MAIN=./cmd/importer
    APK_PACKAGES=ffmpeg chromaprint
```

| Template | Build args | Targets |
|---|---|---|
| [`go`](templates/go/Dockerfile) | `MAIN` (default `.`), `FILES` (paths shipped next to the binary, e.g. `sql` → `/sql/`), `APK_PACKAGES` | `runtime-distroless`, `runtime-scratch`, `runtime-alpine` |
| [`nextjs`](templates/nextjs/Dockerfile) | `APP_DIR` (default `.`), `APK_PACKAGES` | one (Node 26, `node server.js`, port 3000) |
| [`jvm`](templates/jvm/Dockerfile) | `JAR` (default: the one runnable jar), `APK_PACKAGES` | `runtime-distroless` (default), `runtime-alpine` |
| [`node-static`](templates/node-static/Dockerfile) | `APP_DIR` (default `.`), `OUTPUT_DIR` (default `dist`) | one (nginx, port 80) |

`nextjs` needs, in the repository:
- `output: "standalone"` in `next.config`, and no custom server.
- npm (`package-lock.json`) or pnpm (`pnpm-lock.yaml`, version in `packageManager`) at the
  context root. npm workspaces are not supported: monorepos use pnpm, with `APP_DIR=apps/web`.
- `NEXT_PUBLIC_*` values in a committed `<APP_DIR>/.env.production`, not build args: they are
  public anyway (they ship to the browser). Server settings stay runtime environment variables.
- Prisma: `prisma generate` in the `build` or `postinstall` script, `APK_PACKAGES=openssl`, and
  the target engine in `binaryTargets` (e.g. `linux-musl-arm64-openssl-3.0.x`): the build runs
  on the runner's CPU. sharp (`next/image`) is handled by the template.
- A `.dockerignore` with `node_modules` and `.next`.

`jvm` builds Kotlin or Java on JDK 25 (LTS) and runs the jar on a Java 25 JRE:
- Maven (`pom.xml`) or Gradle (`gradlew`; the wrapper is required) is detected, as in `jvm-ci`.
- Tests run in `jvm-ci` (`java-version: "25"`); the image build skips them.
- One runnable jar in `target/` or `build/libs/` (a Spring Boot or shaded jar); otherwise set `JAR`.
- Dependencies are cached in their own layer, keyed on the build files only.
- `JAVA_TOOL_OPTIONS=-XX:MaxRAMPercentage=75` by default; override it in the Kubernetes env.
- A `.dockerignore` with `target` (Maven) or `build` and `.gradle` (Gradle).

`node-static` is for apps built with Node whose output is plain files (Vite, React, Vue, Astro
static, ...). Templates are named after the toolchain; a static site built with something else
(Hugo, Flutter web, ...) would get its own `<toolchain>-static` template with the same nginx
runtime and rules:
- npm or pnpm as above; with pnpm only the app and its workspace dependencies are installed
  and built, so other apps in the monorepo (e.g. a mobile app) are skipped.
- Build-time values (`VITE_*`) in a committed `<APP_DIR>/.env.production`, as above.
- `<APP_DIR>/nginx.conf` (a `server` block) replaces the built-in SPA config, which serves
  `index.html` for unknown paths and caches `/assets/` for good.
- A `.dockerignore` with `node_modules` and the output directory.

- Anything a template does not cover (cgo, extra files, a different runtime) keeps its own
  Dockerfile: leave `dockerfile-template` empty. `examples/dockerfiles/` has starting points.
- The template is fetched from this repository at `templates-ref` (default `v1`). Keep it equal
  to the `@ref` the workflow is called with: when testing a branch of this repository, set both.
- The repository's `.dockerignore` still applies.
- `lint.yml` builds every template for amd64 and arm64 against `tests/` and runs the result.
- Local build without a Dockerfile:

  ```sh
  curl -fsSL https://raw.githubusercontent.com/JeffreyMaas/ci-workflows/v1/templates/go/Dockerfile \
    | docker build -f - --target runtime-scratch -t app .
  ```

## Images and tags

Image: `ghcr.io/<owner, lowercase>/<image-name>`; `image-name` defaults to the repository name.
On Gitea: `<GITEA_REGISTRY_URL>/<owner, lowercase>/<image-name>`.

| Event | Published |
|---|---|
| push / workflow_dispatch / workflow_run on the default branch | `:<full commit sha>`, `:latest`, `extra-tags` |
| pull_request with `pr-snapshot: true` (same-repo PRs) | `:pr-<number>` |
| anything else (other branches, fork PRs) | nothing: built and scanned only |

The image is first pushed **by digest, without a tag**, then scanned. Tags are created only if
the scan passes, so a tag never points at an image that failed. A failed scan leaves an
untagged version in GHCR that nothing references.

- **Kargo** follows `:latest` (by digest) or a `regex:^[0-9a-f]{40}$` on the SHA tags.
- **CronJobs** are not managed by Kargo: they use `:latest` with `imagePullPolicy: Always`, so
  each run pulls the newest scanned image.

## Scanning policy

Grype scans both the source (`deps-scan.yml`) and every image platform (`docker-image.yml`),
with the same settings:

- `fail-on: high`: high and critical findings block the build.
- `only-fixed: true`: only findings that have a fix block (an unfixable CVE in a base image does
  not stop every deploy). Set `only-fixed: false` to block on those too.
- False positives or accepted risks go in a `.grype.yaml` in the service repository root, with
  a comment saying why:

  ```yaml
  ignore:
    # Only reachable through the CLI flag we never set. Revisit 2027-03.
    - vulnerability: CVE-2026-12345
  ```

`go-ci.yml` also runs govulncheck, which only reports vulnerabilities in code that is actually
called, and blocks on them.

## Supply chain

- Every third-party action is pinned to a full commit SHA (`lint.yml` enforces it). A moved or
  hijacked tag cannot change what runs. In the trivy-action compromise (March 2026), tags
  were force-pushed to malicious commits for about 12 hours; SHA-pinned users were not affected.
- Tools downloaded at run time are pinned too (Grype `v0.124.0`, govulncheck `v1.11.0`,
  actionlint `v1.7.12`; Go modules are checked against the Go checksum database).
- Template base images are pinned by tag and digest (`lint.yml` enforces it). Alpine-based
  runtimes also run `apk upgrade` on every build, so OS fixes don't wait for a new base image
  (docker-image.yml passes `OS_PACKAGES_REFRESH` to keep the build cache from reusing an old one).
- Dependabot proposes updates to actions and template base images only once a release is
  7 days old (`cooldown`).

## Versioning

Callers use `@v1`, a tag that moves to the newest `v1.x.y`. Merging to `main` changes nothing
for the services until a release moves it. Release with the `release` workflow, once `lint`
has passed on `main`:

```sh
gh workflow run release.yml -f bump=minor   # or the Run workflow button in the Actions tab
```

| `bump` | When | Example |
|---|---|---|
| `patch` | a fix, nothing new for callers | v1.2.3 → v1.2.4 |
| `minor` | something new: a template, an input | v1.2.3 → v1.3.0 |
| `major` | callers must change something (renamed or removed inputs, different defaults) | v1.2.3 → v2.0.0, `v1` stays |

It tags the next version, moves `v1`, and creates a GitHub release with notes. It refuses if
lint has not passed on that commit, or if the commit is already released. A released `vX.Y.Z`
never moves; to roll back, move `v1` back to an earlier one by hand.

## Migrating a service

1. Use a template if one fits (and delete the repository's Dockerfile); otherwise make the
   Dockerfile build the application (see `examples/dockerfiles/`), with build-time settings
   (`NEXT_PUBLIC_*`, `VITE_*`) as `ARG`s.
2. Replace the old workflow with a caller from `examples/`.
3. Remove the "update image in manifest" and "commit and push" steps and `contents: write`.
4. Point the Kargo warehouse at the image (`./enable-kargo.sh <service>` in homelab-automation).
5. If you copy to Gitea: its path is now `<host>/<owner>/<image-name>` for every service (some
   repositories used `GITEA_USERNAME` as the owner before).
