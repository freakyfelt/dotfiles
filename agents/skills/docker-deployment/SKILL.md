---
name: docker-deployment
version: 1.0.0
description: Docker containerization, Docker Compose, and CI/CD pipelines. Use when containerizing applications, setting up local development environments with Docker Compose, or configuring container-based CI/CD workflows.
tags: ["docker", "container", "ci-cd", "github-actions", "docker-compose"]
---

## When NOT to Use This Skill

- **Kubernetes deployments** - Use k8s-specific tooling
- **Local development without containers** - Use direct Node.js/npm setup
- **Serverless** - Use cloud provider's serverless documentation

# Containerization and Deployment

Containerization, Docker Compose, and CI/CD pipelines for services.

## Quick Start

Build and run a container:

```bash
docker build -t my-app .
docker run -p 3000:3000 my-app
```

## Docker

See [references/docker.md](references/docker.md)

### Multi-Stage Dockerfile Pattern
```dockerfile
FROM node:20-bookworm-slim AS builder
WORKDIR /app
COPY package*.json . && npm ci
COPY . && npm run build

FROM node:20-bookworm-slim
RUN groupadd -g 1001 nodejs && useradd -r -u 1001 -g nodejs nodejs
COPY --from=builder --chown=nodejs:nodejs /app/dist ./dist
COPY --from=builder --chown=nodejs:nodejs /app/package*.json ./
RUN npm ci --omit=dev && USER nodejs

HEALTHCHECK CMD node -e "require('http').get('http://localhost:3000/health')"
CMD ["node", "dist/index.js"]
```

### Best Practices
1. **Use bookworm-slim** - better glibc compatibility than Alpine
2. **Always run as non-root** - `USER nodejs`
3. **Order layers** - least to most frequently changing
4. **Use health checks** - for container orchestration
5. **Multi-stage builds** - keep images small

## Docker Compose

See [references/docker-compose.md](references/docker-compose.md)

### Development Pattern
```yaml
services:
  app:
    build: .
    ports:
      - "3000:3000"
    environment:
      POSTGRES_URL: postgresql://postgres:postgres@postgres:5432/dev_db
    depends_on:
      postgres:
        condition: service_healthy
    volumes:
      - .:/app
      - /app/node_modules

  postgres:
    image: postgres:16
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: dev_db
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
    volumes:
      - postgres_data:/var/lib/postgresql/data
```

## CI/CD

See [references/ci-cd.md](references/ci-cd.md)

### GitHub Actions - Build & Push
```yaml
jobs:
  build:
    steps:
      - uses: actions/checkout@v4
      - uses: docker/setup-buildx-action@v3
      - uses: docker/login-action@v3
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - uses: docker/build-push-action@v5
        with:
          push: ${{ github.event_name != 'pull_request' }}
          tags: ghcr.io/${{ github.repository }}:${{ github.sha }}
```

### Conventional Commits
```
<type>[scope]: <description>
Types: feat, fix, docs, style, refactor, perf, test, ci, chore
Breaking: feat!: remove deprecated API
```

### Workflow Checklist
- [ ] Write Dockerfile following multi-stage pattern
- [ ] Add health check endpoint (/health)
- [ ] Test Docker Compose locally
- [ ] Configure CI pipeline
- [ ] Set up container registry credentials
- [ ] Verify image builds in CI

## Quick Troubleshooting

| Error | Solution |
|-------|----------|
| `connection refused` | Check health check endpoint and app startup logs |
| `module not found` | Ensure correct WORKDIR and COPY paths in Dockerfile |
| `permission denied` | Add `USER nodejs` and `chown` to Dockerfile |
| BuildKit cache issues | Use `DOCKER_BUILDKIT=1` and `--no-cache` flag |

## Companion Skills

For application logic (HTTP APIs, database, testing), see the **ts-nodejs** skill.
