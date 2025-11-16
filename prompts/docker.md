# Docker Deployment Guide for TypeScript Node.js Projects

This guide covers containerization patterns and Docker Compose setup for local development. Docker images are built and published via GitHub Actions.

## Overview

Docker containerization is recommended for:
- **Runtime services**: HTTP servers, background workers, microservices
- **Development consistency**: Match production environment locally
- **Deployment**: Standard container image for cloud platforms (built via CI/CD)

Libraries (npm packages) are **not** containerized; only runtime projects are.

### Base Image Choice: `bookworm-slim`

All Dockerfiles in this guide use `node:20-bookworm-slim` (Debian-based) instead of Alpine Linux. While Alpine is smaller (~50MB), it uses musl libc instead of glibc, which can cause compatibility issues with:
- Native modules that expect glibc
- Certain system dependencies
- Binary compatibility across different environments

**Debian bookworm-slim** (~150MB) provides:
- **Full glibc compatibility**: Works with all native Node.js modules
- **Familiar ecosystem**: Most container best practices assume Debian
- **Better debuggability**: Includes standard Unix tools (bash, curl, etc.)
- **Still lean**: Much smaller than full Debian (850MB+)

The slight size increase is worth the compatibility and stability gains in production.

## Dockerfile: Multi-Stage Build

Use a multi-stage Dockerfile to minimize image size and separate build from runtime:

```dockerfile
# Stage 1: Build
FROM node:20-bookworm-slim AS builder

WORKDIR /app

# Install dependencies
COPY package*.json ./
RUN npm ci

# Copy source and build
COPY . .
RUN npm run typecheck
RUN npm run build

# Stage 2: Runtime
FROM node:20-bookworm-slim

WORKDIR /app

# Create non-root user for security
RUN groupadd -g 1001 nodejs && useradd -r -u 1001 -g nodejs nodejs

# Copy only necessary files from builder
COPY --from=builder --chown=nodejs:nodejs /app/dist ./dist
COPY --from=builder --chown=nodejs:nodejs /app/package*.json ./

# Install production dependencies only
RUN npm ci --omit=dev && npm cache clean --force

# Switch to non-root user
USER nodejs

# Health check for container orchestration
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD node -e "require('http').get('http://localhost:3000/health', (r) => {if (r.statusCode !== 200) throw new Error(r.statusCode)})"

# Expose port (configure in runtime via env var)
EXPOSE 3000

# Run application
CMD ["node", "dist/index.js"]
```

### Multi-Stage Benefits

- **Smaller images**: Build dependencies not included in final image
- **Faster deployments**: Reduced upload/download time
- **Security**: Source code and dev dependencies excluded
- **Caching**: Layer caching speeds up rebuilds

### Image Size Optimization

- **Base image**: Use `bookworm-slim` for better glibc compatibility (150MB vs 300MB+ for full Debian)
- **Node version**: Pin to specific LTS version (currently 20, moving to 22)
- **Non-root user**: Always use non-root for security
- **Production deps only**: Never include dev dependencies

## Health Check Endpoint

Add a `/health` endpoint to your application for container orchestration:

```typescript
// src/http/server.ts
import http from "http";
import type { AppContext } from "../app/context.ts";

export function createHttpServer(context: AppContext): http.Server {
  return http.createServer(async (req, res) => {
    const url = new URL(req.url || "", `http://${req.headers.host}`);

    // Health check endpoint for container orchestration
    if (url.pathname === "/health" && req.method === "GET") {
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ status: "healthy" }));
      return;
    }

    // ... rest of routing
  });
}
```

## Docker Compose: Local Development

Use Docker Compose to run services locally with all dependencies (database, cache, etc.):

```yaml
# docker-compose.yml
version: "3.9"

services:
  # Your application
  app:
    build:
      context: .
      dockerfile: Dockerfile.dev
    container_name: my-app
    ports:
      - "3000:3000"
    environment:
      NODE_ENV: development
      LOG_LEVEL: debug
      POSTGRES_URL: postgresql://postgres:postgres@postgres:5432/dev_db
      DYNAMODB_ENDPOINT: http://localstack:4566
      DYNAMODB_REGION: us-east-1
    depends_on:
      postgres:
        condition: service_healthy
      localstack:
        condition: service_healthy
    volumes:
      - .:/app
      - /app/node_modules
    command: npm run dev

  # PostgreSQL database
  postgres:
    image: postgres:16
    container_name: my-app-postgres
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: dev_db
    ports:
      - "5432:5432"
    volumes:
      - postgres_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
      interval: 10s
      timeout: 5s
      retries: 5

  # LocalStack for AWS services (DynamoDB, S3, etc.)
  localstack:
    image: localstack/localstack:latest
    container_name: my-app-localstack
    ports:
      - "4566:4566"
    environment:
      SERVICES: dynamodb,s3
      DEBUG: 1
      DATA_DIR: /tmp/localstack/data
    volumes:
      - localstack_data:/tmp/localstack
    healthcheck:
      test: ["CMD-SHELL", "awslocal kinesis list-streams || exit 1"]
      interval: 10s
      timeout: 5s
      retries: 5

volumes:
  postgres_data:
  localstack_data:
```

### Docker Compose for Development (`Dockerfile.dev`)

Create a separate development Dockerfile without multi-stage build:

```dockerfile
# Dockerfile.dev
FROM node:20-bookworm-slim

WORKDIR /app

# Install dependencies
COPY package*.json ./
RUN npm install

# Don't copy source; use volume mount for hot reload
# Command will be overridden by docker-compose

EXPOSE 3000
```

### Running Locally with Docker Compose

```bash
# Start all services
docker compose up -d

# View logs
docker compose logs -f app

# Run tests
docker compose exec app npm test

# Stop all services
docker compose down

# Rebuild after dependency changes
docker compose build --no-cache && docker compose up -d
```

## Environment Variables in Containers

### Configuration Pattern

Define all configuration through environment variables (see `runtime-di.md`):

```typescript
// src/app/config.ts
import { EnvParser } from "@freakyfelt/env-parser";

interface AppEnv {
  NODE_ENV: "development" | "production" | "test";
  SERVER_PORT: number;
  SERVER_HOST: string;
  LOG_LEVEL: "debug" | "info" | "warn" | "error";
  POSTGRES_URL?: string;
  DYNAMODB_REGION?: string;
  DYNAMODB_ENDPOINT?: string;
}

export async function resolveConfig(overrides?: Partial<AppConfig>): Promise<AppConfig> {
  const env = new EnvParser<keyof AppEnv>();

  return {
    server: {
      port: env.int("SERVER_PORT", 3000),
      host: env.str("SERVER_HOST", "0.0.0.0"), // Use 0.0.0.0 in containers
    },
    logging: {
      level: env.str<LogLevel>("LOG_LEVEL", "info"),
    },
    postgres: {
      connectionString: env.str("POSTGRES_URL"),
    },
    // ... other config
  };
}
```

### Container Environment File

Create `.env.example` for documentation:

```
# Server
NODE_ENV=production
SERVER_PORT=3000
SERVER_HOST=0.0.0.0

# Logging
LOG_LEVEL=info

# Database
POSTGRES_URL=postgresql://user:password@postgres:5432/db_name

# AWS (if using DynamoDB, S3, etc.)
DYNAMODB_REGION=us-east-1
DYNAMODB_ENDPOINT=https://dynamodb.us-east-1.amazonaws.com

# Optional: Secrets (injected via environment variables)
API_KEY_EXTERNAL_SERVICE=xxx
DATABASE_PASSWORD=xxx
```

Never commit `.env` files; use `.env.example` for documentation.

### Secrets via Environment Variables

For now, secrets are injected as environment variables at container startup:

```bash
# Docker run
docker run \
  -e API_KEY="secret-value" \
  -e DATABASE_PASSWORD="db-password" \
  my-app:latest

# Docker Compose
environment:
  API_KEY: ${API_KEY}
  DATABASE_PASSWORD: ${DATABASE_PASSWORD}

# Kubernetes (simplistic)
env:
  - name: API_KEY
    value: "secret-value"
```

**Note**: For production, a more sophisticated secrets management strategy (AWS Secrets Manager, HashiCorp Vault, Kubernetes Secrets, etc.) should be implemented. See `deployment.md` for production guidance.

## Building Docker Images via GitHub Actions

Docker images are built and published automatically via GitHub Actions on every commit to `main` and on version tags.

### GitHub Actions: Build & Push

Create `.github/workflows/docker.yml`:

```yaml
name: Build & Push Docker Image

on:
  push:
    branches: [main]
    tags: ['v*']
  pull_request:
    branches: [main]

jobs:
  build:
    name: Build & Push
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write
    steps:
      - uses: actions/checkout@v4

      - name: Set up Docker Buildx
        uses: docker/setup-buildx-action@v3

      - name: Log in to GitHub Container Registry
        uses: docker/login-action@v3
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}

      - name: Extract metadata
        id: meta
        uses: docker/metadata-action@v5
        with:
          images: ghcr.io/${{ github.repository }}
          tags: |
            type=ref,event=branch
            type=semver,pattern={{version}}
            type=sha

      - name: Build and push
        uses: docker/build-push-action@v5
        with:
          context: .
          push: ${{ github.event_name != 'pull_request' }}
          tags: ${{ steps.meta.outputs.tags }}
          labels: ${{ steps.meta.outputs.labels }}
          cache-from: type=gha
          cache-to: type=gha,mode=max
```

### How It Works

1. **On pull requests**: Image is built but not pushed (validates Dockerfile works)
2. **On merge to main**: Image is built and pushed with tag `latest` and git SHA
3. **On version tags** (e.g., `v1.0.0`): Image is built and pushed with semantic version tag

### Image Tags

```
ghcr.io/myusername/my-app:main         # Latest main branch
ghcr.io/myusername/my-app:1.0.0        # Released version
ghcr.io/myusername/my-app:abc1234      # Git SHA for traceability
```

### Local Build and Test

Before pushing, test locally:

```bash
# Build image locally
docker build -t my-app:latest .

# Run container
docker run -p 3000:3000 \
  -e NODE_ENV=production \
  -e SERVER_PORT=3000 \
  -e POSTGRES_URL=postgresql://... \
  my-app:latest

# Test health check
curl http://localhost:3000/health
```

## Security Best Practices

### 1. Non-Root User

Always run as non-root:

```dockerfile
RUN groupadd -g 1001 nodejs && useradd -r -u 1001 -g nodejs nodejs
USER nodejs
```

### 2. Minimal Base Images

Use Debian slim or distroless images:

```dockerfile
# Debian slim (good balance of size and glibc compatibility)
FROM node:20-bookworm-slim

# Distroless (minimal, no shell, maximum security, but less debuggability)
FROM gcr.io/distroless/nodejs20-debian12
```

### 3. Resource Limits

Always set memory and CPU limits in orchestration:

```yaml
# Docker Compose
services:
  app:
    deploy:
      resources:
        limits:
          cpus: '0.5'
          memory: 512M
        reservations:
          cpus: '0.25'
          memory: 256M
```

### 4. Layer Caching Optimization

Order Dockerfile commands from least to most frequently changing:

```dockerfile
FROM node:20-bookworm-slim

WORKDIR /app

# Copy package files first (rarely changes)
COPY package*.json ./

# Install dependencies (only if package.json changes)
RUN npm ci

# Copy source code last (frequently changes)
COPY tsconfig.json ./
COPY src/ ./src/

# Build step (frequently changes)
RUN npm run build
```

### 5. Image Scanning

Scan images for vulnerabilities before deployment:

```bash
# Using Trivy
trivy image ghcr.io/myusername/my-app:latest
```

Add to GitHub Actions:

```yaml
# .github/workflows/docker.yml
- name: Run Trivy scan
  uses: aquasecurity/trivy-action@master
  with:
    image-ref: ghcr.io/${{ github.repository }}:latest
    format: sarif
    output: trivy-results.sarif

- name: Upload Trivy scan
  uses: github/codeql-action/upload-sarif@v2
  with:
    sarif_file: trivy-results.sarif
```

## Logging & Observability

### JSON Logging for Container Environments

Pino automatically outputs JSON when `tty` is not detected (running in containers):

```typescript
// src/app/config.ts
function resolveConfig() {
  const env = new EnvParser<keyof AppEnv>();
  const NODE_ENV = env.str("NODE_ENV", "development")
  const isDevelopment = NODE_ENV === "development";
  const isTTY = process.stdout.isTTY;

  // ...snip...
  const logging = {
    level: config.logging.level,
    // In containers (no tty), Pino outputs JSON automatically
    // In development (with tty), can use pino-pretty
    transport: isDevelopment && isTTY
      ? {
          target: "pino-pretty",
          options: { colorize: true },
        }
      : undefined,
  };
}

// src/app/context.ts
import pino from "pino";

// snip
const logger = pino(config.logging)
```

In containers, all logs are JSON for easy parsing by container orchestrators.

## Troubleshooting

### Container won't start

```bash
docker compose up app
# Check logs for errors
docker compose logs app

# Common issues:
# - Port already in use: docker compose down && docker compose up
# - Database not ready: Check depends_on and healthchecks
# - Missing env vars: Check .env and docker-compose.yml
```

### Health check failing

```bash
# Test manually
curl http://localhost:3000/health

# Check logs
docker logs <container-id>

# Verify health check command in Dockerfile
docker inspect <image-id> | grep -A 10 HealthCheck
```

### High memory usage

```bash
# Check memory limits
docker stats

# Profile with Node.js inspector
docker exec <container-id> node --inspect=0.0.0.0:9229 dist/index.js
```

## See Also

- `runtime-di.md`: Configuration and AppContext
- `runtime-architecture.md`: Server lifecycle and logging
- `ci-cd.md`: GitHub Actions for general CI workflows
- `testing.md`: Testing with Docker Compose services
- `deployment.md`: *(Coming soon)* Production deployment strategies (Kubernetes, ECS, Lambda, secrets management)
