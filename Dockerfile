FROM node:20-alpine AS build
WORKDIR /app
COPY package*.json tsconfig.json ./
COPY frontend/package*.json frontend/tsconfig.json frontend/vite.config.ts frontend/index.html ./frontend/
RUN npm ci --ignore-scripts --no-audit --no-fund && npm --prefix frontend ci --ignore-scripts --no-audit --no-fund
COPY src/ ./src/
COPY frontend/src/ ./frontend/src/
RUN npm run build:server && npm --prefix frontend run build && npm prune --omit=dev --ignore-scripts --no-audit --no-fund

FROM node:20-alpine

# Install shell and repository tooling used by review/edit workflows
RUN apk add --no-cache bash git curl ripgrep

WORKDIR /app
COPY package*.json ./
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
COPY review-skills/ ./review-skills/
COPY .env.example ./

RUN mkdir -p /tmp/gitlab-claude-work /app/data /app/logs

# Create non-root user
RUN addgroup -g 1001 -S claude && \
    adduser -S claude -u 1001 -G claude

# Create .codex directory for the user
RUN mkdir -p /home/claude/.codex && \
    chown -R claude:claude /home/claude/.codex

# Change ownership of writable runtime directories only. Application files remain
# root-owned but readable, which avoids a slow recursive chown over node_modules.
RUN chown -R claude:claude /tmp/gitlab-claude-work /app/data /app/logs

USER claude

# Set HOME environment for the claude user
ENV HOME=/home/claude
ENV DATA_DIR=/app/data
ENV LOG_DIR=/app/logs

# Expose port
EXPOSE 3000

# Health check
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD ["node", "-e", "require('http').get('http://127.0.0.1:' + (process.env.PORT || 3000) + '/health', res => process.exit(res.statusCode === 200 ? 0 : 1)).on('error', () => process.exit(1))"]

CMD ["node", "dist/index.js"]
