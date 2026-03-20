# Docker Reference

Containerization and image builds.

## Multi-Stage Dockerfile

```dockerfile
# Stage 1: Build
FROM node:20-bookworm-slim AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

# Stage 2: Runtime
FROM node:20-bookworm-slim
WORKDIR /app
RUN groupadd -g 1001 nodejs && useradd -r -u 1001 -g nodejs nodejs

COPY --from=builder --chown=nodejs:nodejs /app/dist ./dist
COPY --from=builder --chown=nodejs:nodejs /app/package*.json ./
RUN npm ci --omit=dev

USER nodejs

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s \
  CMD node -e "require('http').get('http://localhost:3000/health')"

EXPOSE 3000
CMD ["node", "dist/index.js"]
```

## Dockerfile.dev (Development)

```dockerfile
FROM node:20-bookworm-slim
WORKDIR /app
COPY package*.json ./
RUN npm install
EXPOSE 3000
```

## Build and Run

```bash
# Build image
docker build -t my-app .

# Run container
docker run -p 3000:3000 my-app

# View logs
docker logs -f my-app

# Stop container
docker stop my-app
```

## Health Check Endpoint

Applications must expose an unauthenticated health check endpoint at `GET /health` that returns a 200 status code.

```typescript
if (url.pathname === "/health" && req.method === "GET") {
  res.writeHead(200);
  res.end(JSON.stringify({ status: "healthy" }));
}
```

## Best Practices

1. **Use bookworm-slim** - better glibc compatibility than Alpine
2. **Always run as non-root** - `USER nodejs`
3. **Order layers** - least to most frequently changing
4. **Use health checks** - for container orchestration
5. **Multi-stage builds** - keep images small

## Troubleshooting

| Issue | Solution |
|-------|----------|
| Build fails | Check Node.js version matches `node:X-bookworm-slim` |
| Module not found | Verify WORKDIR and COPY paths in Dockerfile |
| Permission denied | Add `groupadd`/`useradd` and `chown` before USER |
| Health check fails | Ensure `/health` endpoint returns 200, increase timeout |
