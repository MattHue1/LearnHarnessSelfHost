# syntax=docker/dockerfile:1.7

FROM node:26-bookworm-slim AS builder

WORKDIR /src

COPY . .

RUN npm ci \
	&& npm run plugins:setup \
	&& npm run build \
	&& node scripts/build-server.mjs


FROM node:26-bookworm-slim AS runtime

RUN apt-get update \
	&& apt-get install -y --no-install-recommends ca-certificates \
	&& rm -rf /var/lib/apt/lists/*

ENV NODE_ENV=production \
	HOSTNAME=0.0.0.0 \
	PORT=3000 \
	LH_DATA_DIR=/var/lib/learnharness/data \
	LH_AUTH_FILE=/var/lib/learnharness/auth/auth.json

WORKDIR /app

COPY --from=builder --chown=node:node /src/.next/standalone/ ./

RUN mkdir -p /app/.next/cache /var/lib/learnharness/data /var/lib/learnharness/auth /course-files \
	&& chown -R node:node /app/.next/cache /var/lib/learnharness /course-files

USER node

EXPOSE 3000

HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=5 \
	CMD ["node", "-e", "fetch('http://127.0.0.1:3000/api/settings').then((response) => { if (!response.ok) process.exit(1); }).catch(() => process.exit(1));"]

CMD ["node", "server.js"]
