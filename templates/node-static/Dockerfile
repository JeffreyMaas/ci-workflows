# syntax=docker/dockerfile:1
# Shared template for static sites built with Node, used by docker-image.yml with
# `dockerfile-template: node-static`. For apps whose build output is plain files (Vite, React,
# Vue, Astro static, ...), served by nginx. Static sites built with another toolchain get
# their own <toolchain>-static template with the same nginx runtime and conventions.
#
# npm (package-lock.json) or pnpm (pnpm-lock.yaml; version from package.json "packageManager")
# is picked from the lockfile at the context root. npm workspaces are not supported: use pnpm
# for monorepos. With pnpm, only the app and its workspace dependencies are installed and built.
#
# Build args (docker-image.yml `build-args`):
#   APP_DIR     the app, relative to the context (default: .), e.g. apps/web
#   OUTPUT_DIR  the build output, relative to APP_DIR (default: dist)
#
# nginx config: <APP_DIR>/nginx.conf if the repository has one (a server block for
# conf.d/default.conf), else the SPA config below: unknown paths serve index.html.
#
# Build-time values (VITE_*, PUBLIC_*) are not build args: commit them in
# <APP_DIR>/.env.production, which the build reads. They end up in the browser bundle,
# so they are never secrets.
#
# The output is the same for every platform, so the build runs on the runner's own CPU.
# Serves on port 80. Base images are pinned by digest and kept up to date by Dependabot.

FROM --platform=$BUILDPLATFORM node:26.15.1-alpine@sha256:5f34ae846dc28d3666d2929d94301a3cf79ca946c36f467525ee869dfb171e33 AS build
ENV COREPACK_ENABLE_DOWNLOAD_PROMPT=0
WORKDIR /repo

# Dependencies first, from the lockfile only: this layer stays cached until a dependency
# changes. Install scripts run later, once the source is there.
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

COPY <<'EOF' /spa-nginx.conf
server {
    listen 80;
    server_name _;
    root /usr/share/nginx/html;
    index index.html;

    location / {
        try_files $uri $uri/ /index.html;
    }
    # Always revalidate the entry point; hashed assets can be cached for good.
    location = /index.html {
        add_header Cache-Control "no-cache";
    }
    location /assets/ {
        add_header Cache-Control "public, max-age=31536000, immutable";
    }
}
EOF

COPY . .
ARG APP_DIR=.
ARG OUTPUT_DIR=dist
RUN set -eu; \
    if [ -f pnpm-lock.yaml ]; then \
      if [ "$APP_DIR" = . ]; then \
        pnpm install --offline --frozen-lockfile; \
        pnpm run build; \
      else \
        pnpm install --offline --frozen-lockfile --filter "{./${APP_DIR}}..."; \
        pnpm --filter "{./${APP_DIR}}..." run build; \
      fi; \
    else \
      npm rebuild; \
      npm run --if-present postinstall; \
      npm run --prefix "$APP_DIR" build; \
    fi; \
    test -f "$APP_DIR/$OUTPUT_DIR/index.html" || { \
      echo "No $APP_DIR/$OUTPUT_DIR/index.html after the build: set OUTPUT_DIR" >&2; exit 1; }; \
    mkdir -p /out; \
    cp -r "$APP_DIR/$OUTPUT_DIR" /out/html; \
    if [ -f "$APP_DIR/nginx.conf" ]; then cp "$APP_DIR/nginx.conf" /out/default.conf; \
    else cp /spa-nginx.conf /out/default.conf; fi

FROM nginx:1.30.9-alpine@sha256:83cc137be6094da4a311e2882a048eb15d463ff06250f4c05dd611d27468bdce AS runtime
# Alpine's fixed packages, not only those in the (older) base image. OS_PACKAGES_REFRESH changes
# on every docker-image.yml run, so the build cache never keeps an old upgrade.
ARG OS_PACKAGES_REFRESH=""
RUN apk upgrade --no-cache
COPY --from=build /out/default.conf /etc/nginx/conf.d/default.conf
COPY --from=build /out/html /usr/share/nginx/html
EXPOSE 80
