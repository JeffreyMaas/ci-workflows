# syntax=docker/dockerfile:1
# Shared Go template, used by docker-image.yml with `dockerfile-template: go`.
#
# Build args (docker-image.yml `build-args`):
#   MAIN          package to build, relative to the context (default: .), e.g. ./cmd/importer
#   FILES         space-separated files or directories, relative to the context, shipped next to
#                 the binary at the same path from / (e.g. "sql" -> /sql/). Owned by root, read-only.
#                 Prefer //go:embed for new code: it keeps the binary self-contained.
#   APK_PACKAGES  extra Alpine packages, runtime-alpine target only, e.g. "ffmpeg chromaprint"
#
# Runtime (docker-image.yml `target`):
#   runtime-distroless  default. CA certificates, tzdata, nonroot user; no shell.
#   runtime-scratch     nothing but the binary (no CA certificates: no outbound TLS).
#   runtime-alpine      a shell and apk, with APK_PACKAGES installed.
#
# cgo is off: the binary is cross-compiled on the runner's own CPU, so arm64 needs no QEMU.
# Services that need cgo, or anything else this does not cover, keep their own Dockerfile.
#
# Base images are pinned by digest and kept up to date by Dependabot (7-day cooldown).
# The official golang image sets GOTOOLCHAIN=local: a go.mod that requires a newer Go than
# this image fails with a clear error, until the image here is bumped.

FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS build
WORKDIR /src
# go.sum is optional: a module without dependencies has none.
COPY go.mod go.su[m] ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download
COPY . .
ARG TARGETOS TARGETARCH
ARG MAIN=.
# -buildvcs=false: the context may hold .git, and the image has no git binary.
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH \
    go build -trimpath -buildvcs=false -ldflags="-s -w" -o /out/app "$MAIN"
ARG FILES=""
# tar keeps the paths. A missing path fails the build (checked first: a pipe hides tar's exit code).
RUN set -e; mkdir -p /out/files; \
    for f in $FILES; do [ -e "$f" ] || { echo "FILES: '$f' not found in the build context" >&2; exit 1; }; done; \
    if [ -n "$FILES" ]; then tar -cf - $FILES | tar -xf - -C /out/files; fi; \
    chown -R 0:0 /out/files; chmod -R a+rX,go-w /out/files

FROM scratch AS runtime-scratch
COPY --from=build /out/app /app
COPY --from=build /out/files/ /
USER 65532:65532
ENTRYPOINT ["/app"]

FROM alpine:3.25@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e AS runtime-alpine
# Alpine's fixed packages, not only those in the (older) base image. OS_PACKAGES_REFRESH changes
# on every docker-image.yml run, so the build cache never keeps an old upgrade.
ARG OS_PACKAGES_REFRESH=""
RUN apk upgrade --no-cache
ARG APK_PACKAGES=""
RUN if [ -n "$APK_PACKAGES" ]; then apk add --no-cache $APK_PACKAGES; fi
COPY --from=build /out/app /app
COPY --from=build /out/files/ /
# Numeric UID so Kubernetes runAsNonRoot can verify the user is not root.
USER 65532:65532
ENTRYPOINT ["/app"]

# Last stage: the default when no target is given.
FROM gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5 AS runtime-distroless
COPY --from=build /out/app /app
COPY --from=build /out/files/ /
USER 65532:65532
ENTRYPOINT ["/app"]
