# syntax=docker/dockerfile:1
# Next.js (output: "standalone"). The JS build runs on the runner's own CPU ($BUILDPLATFORM):
# its output runs on any CPU. Only native modules must match the target platform; sharp is
# handled below (this replaces the "Add linux-musl-arm64 sharp binaries" workflow step).
#
# Prisma: add the target to schema.prisma so its engine is generated for it, e.g.
#   binaryTargets = ["native", "linux-musl-arm64-openssl-3.0.x"]

FROM --platform=$BUILDPLATFORM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm npm ci
COPY . .

# Baked into the client bundle: passed with the workflow's build-args input.
ARG NEXT_PUBLIC_SOCKET_URL
ENV NEXT_TELEMETRY_DISABLED=1
RUN npm run build

# The standalone output holds sharp's binaries for the build machine; swap in the target's.
ARG TARGETARCH
RUN --mount=type=cache,target=/root/.npm \
    if [ -d node_modules/sharp ]; then \
      cpu=$([ "$TARGETARCH" = amd64 ] && echo x64 || echo "$TARGETARCH"); \
      v=$(node -p "require('sharp/package.json').version"); \
      npm install --prefix /tmp/sharp --os=linux --cpu="$cpu" --libc=musl --no-save --no-audit --no-fund "sharp@$v" && \
      rm -rf .next/standalone/node_modules/@img && mkdir -p .next/standalone/node_modules/@img && \
      cp -r /tmp/sharp/node_modules/@img/. .next/standalone/node_modules/@img/; \
    fi

FROM node:22-alpine
WORKDIR /app
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 PORT=3000 HOSTNAME=0.0.0.0
COPY --from=build --chown=node:node /app/.next/standalone ./
COPY --from=build --chown=node:node /app/.next/static ./.next/static
COPY --from=build --chown=node:node /app/public ./public
USER node
EXPOSE 3000
CMD ["node", "server.js"]
