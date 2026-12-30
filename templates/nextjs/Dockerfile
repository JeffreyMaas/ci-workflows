# syntax=docker/dockerfile:1
# Shared Next.js template, used by docker-image.yml with `dockerfile-template: nextjs`.
#
# The app must use `output: "standalone"` in next.config. npm (package-lock.json) or pnpm
# (pnpm-lock.yaml; version from package.json "packageManager") is picked from the lockfile
# at the context root. npm workspaces are not supported: use pnpm for monorepos.
#
# Build args (docker-image.yml `build-args`):
#   APP_DIR       the Next.js app, relative to the context (default: .), e.g. apps/web
#   APK_PACKAGES  extra Alpine packages in the runtime image, e.g. "openssl" for Prisma
#
# Build-time values (NEXT_PUBLIC_*) are not build args: commit them in <APP_DIR>/.env.production,
# which `next build` reads. They end up in the browser bundle, so they are never secrets.
# Server-side settings stay runtime environment variables (Kubernetes env).
#
# The JS build runs on the runner's own CPU ($BUILDPLATFORM): its output runs on any CPU,
# so arm64 needs no slow QEMU build. Native modules must match the target instead:
#   sharp   swapped for the target's binaries below (next/image works on arm64).
#   Prisma  add the target engine to schema.prisma, e.g.
#             binaryTargets = ["native", "linux-musl-arm64-openssl-3.0.x"]
#           and run `prisma generate` in the build (or postinstall) script.
# Anything else native, or a custom server, means the repo keeps its own Dockerfile.
#
# Runs as the image's `node` user (1000) on port 3000 (PORT), started with server.js.
# Base images are pinned by digest and kept up to date by Dependabot (7-day cooldown).

FROM --platform=$BUILDPLATFORM node:26.15.1-alpine@sha256:5f34ae846dc28d3666d2929d94301a3cf79ca946c36f467525ee869dfb171e33 AS build
ENV NEXT_TELEMETRY_DISABLED=1 COREPACK_ENABLE_DOWNLOAD_PROMPT=0
WORKDIR /repo

# Dependencies first, from the lockfile only: this layer stays cached until a dependency
# changes. Install scripts run later, once the source is there (e.g. prisma generate).
COPY package.json package-lock.jso[n] pnpm-lock.yam[l] pnpm-workspace.yam[l] .npmr[c] ./
RUN set -eu; \
    if [ -f pnpm-lock.yaml ]; then \
      command -v corepack > /dev/null || npm install -g --no-audit --no-fund corepack@0.37.0; \
      corepack enable pnpm; \
      pnpm fetch; \
    elif [ -f package-lock.json ]; then \
      npm ci --ignore-scripts --no-audit --no-fund; \
    else \
      echo "No package-lock.json or pnpm-lock.yaml at the context root" >&2; exit 1; \
    fi

COPY . .
ARG APP_DIR=.
RUN set -eu; \
    if [ -f pnpm-lock.yaml ]; then \
      pnpm install --offline --frozen-lockfile; \
      if [ "$APP_DIR" = . ]; then pnpm run build; \
      else pnpm --filter "{./${APP_DIR}}..." run build; fi; \
    else \
      npm rebuild; \
      npm run --if-present postinstall; \
      npm run --prefix "$APP_DIR" build; \
    fi; \
    test -f "$APP_DIR/.next/standalone/${APP_DIR}/server.js" || { \
      echo "No .next/standalone: set output: \"standalone\" in next.config" >&2; exit 1; }; \
    mkdir -p "$APP_DIR/public"

# The standalone output holds sharp's binaries for the build machine; add the target's.
ARG BUILDARCH TARGETARCH
RUN set -eu; \
    pkg=$(find "$APP_DIR/.next/standalone" -path '*/node_modules/sharp/package.json' | head -n1); \
    if [ -n "$pkg" ] && [ "$TARGETARCH" != "$BUILDARCH" ]; then \
      cpu=$([ "$TARGETARCH" = amd64 ] && echo x64 || echo "$TARGETARCH"); \
      v=$(node -p "require('./$pkg').version"); \
      npm install --prefix /tmp/sharp --os=linux --cpu="$cpu" --libc=musl \
        --no-save --no-audit --no-fund "sharp@$v"; \
      mkdir -p "$APP_DIR/.next/standalone/node_modules/@img"; \
      cp -r /tmp/sharp/node_modules/@img/. "$APP_DIR/.next/standalone/node_modules/@img/"; \
    fi

FROM node:26.15.1-alpine@sha256:5f34ae846dc28d3666d2929d94301a3cf79ca946c36f467525ee869dfb171e33 AS runtime
# Alpine's fixed packages, not only those in the (older) base image. OS_PACKAGES_REFRESH changes
# on every docker-image.yml run, so the build cache never keeps an old upgrade.
ARG OS_PACKAGES_REFRESH=""
RUN apk upgrade --no-cache
# The standalone server needs only `node`. The package managers that ship with the image
# (npm, npx, corepack, yarn) bundle their own dependencies (tar, glob, minimatch, ...), whose
# vulnerabilities would block the scan without ever being used at runtime.
RUN rm -rf /usr/local/lib/node_modules /opt/yarn-* \
      /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
      /usr/local/bin/yarn /usr/local/bin/yarnpkg
ARG APK_PACKAGES=""
RUN if [ -n "$APK_PACKAGES" ]; then apk add --no-cache $APK_PACKAGES; fi
ARG APP_DIR=.
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 PORT=3000 HOSTNAME=0.0.0.0
WORKDIR /app
# Writable by the app: Next.js keeps its image and ISR cache under .next/cache.
COPY --from=build --chown=1000:1000 /repo/${APP_DIR}/.next/standalone ./
COPY --from=build --chown=1000:1000 /repo/${APP_DIR}/.next/static ./${APP_DIR}/.next/static
COPY --from=build --chown=1000:1000 /repo/${APP_DIR}/public ./${APP_DIR}/public
WORKDIR /app/${APP_DIR}
# Numeric UID so Kubernetes runAsNonRoot can verify the user is not root.
USER 1000:1000
EXPOSE 3000
CMD ["node", "server.js"]
