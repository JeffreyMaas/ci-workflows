# syntax=docker/dockerfile:1
# Go service: compiled on the runner's own CPU ($BUILDPLATFORM) for the target platform, so an
# arm64 image needs no emulation for the compile.

FROM --platform=$BUILDPLATFORM golang:1.24-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download
COPY . .
ARG TARGETOS TARGETARCH
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH \
    go build -trimpath -ldflags="-s -w" -o /out/app ./cmd/importer

# distroless/static has CA certificates and tzdata but no shell or package manager, so there
# is little for the image scan to flag. Use alpine instead only if the service needs a shell.
FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/app /app
ENTRYPOINT ["/app"]

# cgo (e.g. onnxruntime_go in vinyl-collection-search): drop --platform=$BUILDPLATFORM from the
# build stage and set CGO_ENABLED=1, so it compiles natively per platform (arm64 under QEMU).
