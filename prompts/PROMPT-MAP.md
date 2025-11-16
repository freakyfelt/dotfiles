# Prompt Navigation Guide

This document maps which prompts apply to different project types and guides you to the right prompt for your specific use case.

## Project Type Quick Reference

### 1. **Shared Library** (npm package for reuse)
- **Primary**: `typescript-nodejs.md`
- **Supporting**: `ci-cd.md`
- **Optional**: None (libraries don't use runtime patterns)

**Example**: `@freakyfelt/env-parser`, `@freakyfelt/yarpc-cli`

**Skip**: `docker.md`, `runtime-di.md`, `runtime-architecture.md`, `testing.md` (for services), `database.md`, `http.md`

---

### 2. **HTTP Runtime Service** (REST or YARPC API)
- **Primary**: `typescript-nodejs.md` (project setup) → `runtime-di.md` (DI patterns)
- **Core architecture**: `runtime-architecture.md`
- **API design**: `http.md`
- **Data persistence**: `database.md` (if using databases)
- **Testing**: `testing.md`
- **Deployment**: `docker.md`, `ci-cd.md`

**Example**: Widget API service, User management service

**Typical file structure**:
```
src/
  app/
    config.ts          (from runtime-di.md)
    context.ts         (from runtime-di.md)
  http/
    server.ts          (from runtime-architecture.md)
    handlers.ts        (from http.md)
  services/
    widget-service.ts  (from database.md / runtime-di.md)
  stores/
    widget-store.ts    (from database.md)
  index.ts            (from runtime-architecture.md)
test/
  context.ts          (from testing.md)
  mocks/              (from testing.md)
docker-compose.yml   (from docker.md)
Dockerfile           (from docker.md)
yarpc.yaml           (from http.md, if using YARPC)
```

---

### 3. **Background Worker / Queue Processor**
- **Primary**: `typescript-nodejs.md` (project setup) → `runtime-di.md` (DI patterns)
- **Core architecture**: `runtime-architecture.md` (adapt for worker patterns)
- **Data persistence**: `database.md`
- **Testing**: `testing.md`
- **Deployment**: `docker.md`, `ci-cd.md`

**Example**: Email sender, webhook processor, scheduled tasks

**Differences from HTTP services**:
- No HTTP server (or minimal health check endpoint)
- Listener pattern instead of HTTP handlers
- Message queue (SQS, RabbitMQ, Kafka) instead of HTTP routes

---

### 4. **Monorepo** (multiple packages)
- **Primary**: `typescript-nodejs.md` (with monorepo section)
- **Per-package**: Apply appropriate guide based on package type
  - Shared library → `ci-cd.md`
  - Runtime service → Full set (runtime-di, http, database, etc.)
- **Workspace coordination**: `ci-cd.md` (monorepo workflows)

**Example**: Workspace with `packages/core`, `packages/cli`, `packages/api`

---

## Detailed Prompt Descriptions

### `typescript-nodejs.md` - Project Initialization
**When to use**: Starting any new project

**Covers**:
- Language and tooling setup (TypeScript, npm/pnpm, ESLint, Prettier)
- Required questions to ask before setup (project type, deployment target, persistence layer)
- Generated files and configuration
- Package.json scripts standard
- Version control and release workflow

**Output**: Project scaffold with directory structure, config files, and initial setup

**Examples**:
- New shared library: `@freakyfelt/my-util`
- New HTTP service: `user-api`
- New monorepo: `workspace with multiple packages`

---

### `runtime-di.md` - Dependency Injection & AppContext
**When to use**: Building any runtime service (HTTP, worker, etc.)

**Covers**:
- AppConfig: typed configuration from environment variables
- AppContext: lifecycle container for all dependencies
- AppClients: database drivers, HTTP clients, logger
- AppStores: domain-specific repositories
- AppServices: business logic orchestration
- DI pattern: using `Pick<>` types for explicit dependencies
- Naming conventions: `context.clients.*`, `context.stores.*`, `context.services.*`

**Key patterns**:
- Import config types directly from client libraries
- Use `Pick<>` types to declare dependencies
- Constructor injection with full objects (not individual parameters)

**Examples in code**:
```typescript
// src/app/config.ts
export interface AppConfig { /* typed from env */ }
export async function resolveConfig(): Promise<AppConfig>

// src/app/context.ts
export interface AppContext { clients, stores, services, start(), stop() }
export async function createAppContext(config): Promise<AppContext>

// src/stores/widget-store.ts
type ClientDeps = Pick<AppClients, "postgres">;
class WidgetStore { constructor(private clients: ClientDeps) }

// src/services/widget-service.ts
type StoreDeps = Pick<AppStores, "widgets">;
class WidgetService { constructor(private stores: StoreDeps) }
```

---

### `runtime-architecture.md` - Layered Architecture & Logging
**When to use**: Designing the overall structure of a runtime service

**Covers**:
- Layered architecture (HTTP adapters → Services → Stores → Clients)
- Protocol-agnostic core (services/stores work with any HTTP framework, gRPC, etc.)
- Pino logging setup and patterns
- HTTP handlers and request routing
- Server lifecycle management (startup, graceful shutdown)
- Local development workflow

**Key patterns**:
- Services and stores are protocol-agnostic
- HTTP layer translates requests to service and store (for simple cases) calls
- Structured logging at entry/exit points
- Graceful shutdown with signal handling

**Examples in code**:
```typescript
// src/http/handlers.ts - Protocol adapter
// uses WidgetStore for simple case 
async function handleGetWidget(req, res, context): Promise<void>

// uses WidgetService for complex cases
async function handleDeleteWidget(req, res, context): Promise<void>

// src/stores/widget-store.ts - Protocol-agnostic
class WidgetStore { async getWidget(id): Promise<Widget | null> }

// src/services/widget-service.ts - Protocol-agnostic
class WidgetService { async deleteWidget(id): Promise<Widget> }

// src/index.ts - Lifecycle management
async function main() {
  const context = await createAppContext(config);
  await context.start();
  server.listen(...);
  process.on("SIGTERM", shutdown);
}
```

---

### `database.md` - Persistence Patterns
**When to use**: Adding any database or storage layer

**Covers**:
- Store pattern: domain-specific repositories
- Timestamp handling: ISO8601 standards
- Codecs: conversion between storage and domain types
- PostgreSQL schema design and query patterns
- Document stores: DynamoDB, Fireproof patterns
- Schema migrations
- Multi-store coordination
- Best practices for store design

**Key patterns**:
- One store per domain entity
- Codecs for storage → domain conversion
- Parameterized queries to prevent SQL injection
- Use `Pick<AppClients>` in store constructors

**Examples in code**:
```typescript
// src/stores/widget-store.ts
type ClientDeps = Pick<AppClients, "postgres">;
class WidgetStore {
  async create(input): Promise<Widget>
  async getById(id): Promise<Widget | null>
  async update(id, input): Promise<Widget>
}

// migrations/001_create_widgets.sql
CREATE TABLE widgets (...)
```

---

### `http.md` - HTTP APIs (REST & YARPC)
**When to use**: Building HTTP request handlers or API contracts

**Covers**:
- YARPC (operation-focused): queries and mutations compiled to OpenAPI 3.1
- REST (resource-focused): standard HTTP verbs and resource paths
- OpenAPI 3.1 specification structure
- YARPC CLI transformation
- Handler implementation patterns
- Input validation with JSON schemas
- Error handling and status code mapping

**Key patterns**:
- YARPC: `/queries/{op}` for reads, `/mutations/{op}` for writes
- REST: `GET /resources/{id}`, `POST /resources`, `PUT /resources/{id}`
- Query parameters for query operations, request body for mutations
- Standard error response format

**Examples in code**:
```typescript
// src/http/handlers.ts
async function handleGetWidget(req, res, context): Promise<void> {
  const id = url.searchParams.get("id");
  const widget = await context.stores.widgets.getWidget(id);
  if (!widget) {
    res.writeHead(404);
    res.end(JSON.stringify({ error: "Widget not found" }));
    return;
  }
  res.writeHead(200);
  res.end(JSON.stringify(widget));
}

// yarpc.yaml or openapi.yaml
paths:
  /queries/getWidget:
    get:
      parameters:
        - name: id
          in: query
```

---

### `testing.md` - Integration Testing
**When to use**: Setting up test suites and test infrastructure

**Covers**:
- Node.js built-in test module (no external frameworks)
- TestContext pattern: test-specific AppContext with mocks and containers
- TestContainers for real database instances (PostgreSQL, DynamoDB)
- Mock Service Worker (MSW) for HTTP mocking
- Integration tests over unit tests
- Test file organization
- Database testing with real containers
- Test data factories

**Key patterns**:
- Mock on system edges (HTTP, databases) not internal boundaries
- Use real containerized databases in tests
- TestContext extends AppContext with mocks
- Each test manages its own context lifecycle

**Examples in code**:
```typescript
// test/context.ts
export async function createTestContext(overrides?): Promise<TestContext>

// src/stores/widget-store.test.ts
test("WidgetStore", async (t) => {
  let context: TestContext;
  t.before(async () => {
    context = await createTestContext();
    await context.start();
  });
  t.after(async () => {
    await context.cleanup();
  });
  await t.test("should create and retrieve", async () => {
    const widget = await context.stores.widgets.create(...);
    assert.ok(widget.id);
  });
});
```

---

### `docker.md` - Local Development & GitHub Actions
**When to use**: Setting up Docker for local development and automated image building

**Covers**:
- Multi-stage Dockerfile (build + runtime)
- Health checks for container monitoring
- Docker Compose for local development with all dependencies
- Environment variable injection for configuration and secrets
- Automated image building via GitHub Actions
- Publishing to GitHub Container Registry (GHCR)
- Security best practices (non-root user, minimal images)
- Logging and observability in containers

**Key patterns**:
- Multi-stage: build in stage 1, minimal runtime in stage 2
- Use slim images (small footprint)
- Always non-root user
- Health check endpoint at `/health`
- Graceful shutdown with SIGTERM handling

**Examples in code**:
```dockerfile
# Dockerfile
FROM node:24-bookworm-slim AS builder
# ... build
FROM node:24-bookworm-slim
COPY --from=builder /app/dist ./dist
USER nodejs
HEALTHCHECK --interval=30s CMD node -e "require('http').get(...)"
CMD ["node", "dist/index.js"]
```

```yaml
# docker-compose.yml
services:
  app:
    build: .
    depends_on:
      postgres:
        condition: service_healthy
  postgres:
    image: postgres:16-bookworm-slim
    healthcheck: ...
```

---

### `ci-cd.md` - Continuous Integration & Release
**When to use**: Setting up automated testing, building, and publishing

**Covers**:
- Conventional commits specification
- Release-Please automation (semantic versioning)
- GitHub Actions workflows (lint, test, build, publish)
- Branch protection rules
- Pre-commit hooks (commitlint)
- Publishing to npm registry
- Monorepo workflows
- Scheduled maintenance tasks

**Key patterns**:
- Conventional commits: `feat:`, `fix:`, `docs:`, etc.
- Release-Please generates changelogs and versions automatically
- Separate workflows for CI (on all branches) and release (on main)
- Pre-commit validation of commit messages

**Examples in code**:
```bash
# Commit messages
git commit -m "feat(api): add user endpoint"
git commit -m "fix: handle null values in store"
git commit -m "docs: update README"
```

```yaml
# .github/workflows/ci.yml
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - run: npm run lint
  test:
    runs-on: ubuntu-latest
    steps:
      - run: npm test
  build:
    runs-on: ubuntu-latest
    steps:
      - run: npm run build
```

---

## Usage Flowchart

```
┌─ What are you building?
│
├─ Shared library (npm package)
│  └─ Start: typescript-nodejs.md
│     └─ Then: ci-cd.md
│
├─ HTTP API Service (REST or YARPC)
│  └─ Start: typescript-nodejs.md (select "Runtime")
│     ├─ Then: runtime-di.md (AppContext, DI)
│     ├─ Then: runtime-architecture.md (structure, logging)
│     ├─ Then: http.md (API design)
│     ├─ If using databases: database.md
│     ├─ Then: testing.md (test setup)
│     ├─ Then: docker.md (containerization)
│     └─ Then: ci-cd.md (automation)
│
├─ Background Worker / Queue Processor
│  └─ Start: typescript-nodejs.md (select "Runtime")
│     ├─ Then: runtime-di.md (AppContext, DI)
│     ├─ Then: runtime-architecture.md (structure, logging, adapt for worker)
│     ├─ Then: database.md (if using databases)
│     ├─ Then: testing.md (test setup)
│     ├─ Then: docker.md (containerization)
│     └─ Then: ci-cd.md (automation)
│
├─ Monorepo (multiple packages)
│  └─ Start: typescript-nodejs.md (select "Monorepo")
│     ├─ For each package:
│     │  ├─ If library: ci-cd.md
│     │  └─ If service: runtime-di.md → http.md → database.md → testing.md → docker.md
│     └─ Then: ci-cd.md (workspace automation)
│
└─ CLI Tool
   └─ Start: typescript-nodejs.md (select "Runtime" or "Library")
      ├─ Then: runtime-di.md (if stateful, i.e., "Runtime")
      ├─ Then: database.md (if using storage)
      ├─ Then: testing.md
      └─ Then: ci-cd.md
```

---

## Cross-Reference by Concern

### Project Setup
- `typescript-nodejs.md` - Initial project scaffold

### Dependency Injection & Configuration
- `runtime-di.md` - AppConfig, AppContext, DI patterns

### Architecture & Organization
- `runtime-architecture.md` - Layered architecture, logging

### HTTP APIs
- `http.md` - REST, YARPC, OpenAPI specs

### Data Persistence
- `database.md` - Stores, migrations, schemas, codecs

### Testing
- `testing.md` - Test setup, integration tests, TestContext, containers

### Deployment & Operations
- `docker.md` - Containerization, orchestration, security
- `ci-cd.md` - Automation, releases, versioning

---

## Common Questions → Prompts

| Question | Answer | Prompts |
|----------|--------|---------|
| How do I structure a new TypeScript project? | See project setup | `typescript-nodejs.md` |
| How do I manage configuration and dependencies? | Use AppContext and DI | `runtime-di.md` |
| How do I design my API endpoints? | Use YARPC or REST | `http.md` |
| How do I persist data to a database? | Use Stores with codecs | `database.md` |
| How do I write tests? | Integration tests with TestContext | `testing.md` |
| How do I containerize my service? | Use multi-stage Dockerfile + Docker Compose | `docker.md` |
| How do I automate testing and releases? | Use GitHub Actions + Release-Please | `ci-cd.md` |
| What's the overall architecture? | Layered: HTTP → Services → Stores → Clients | `runtime-architecture.md` |
| How do I handle secrets? | Inject via environment variables (for now) | `docker.md` |
| How do I build Docker images? | GitHub Actions builds and publishes automatically | `docker.md` |

---

## Prompt Dependencies

```
typescript-nodejs.md (foundation for all projects)
├─ Shared Library path:
│  └─ ci-cd.md (publish to npm)
│
└─ Runtime Service path:
   ├─ runtime-di.md (AppContext setup)
   │  ├─ runtime-architecture.md (structure, logging)
   │  └─ http.md (API design)
   │     └─ docker.md (containerization)
   ├─ database.md (if using storage)
   │  └─ testing.md (integration tests)
   └─ ci-cd.md (automation, releases)
```

**Read order for HTTP service**:
1. `typescript-nodejs.md` - Set up project
2. `runtime-di.md` - Understand DI and AppContext
3. `runtime-architecture.md` - Learn overall structure
4. `http.md` - Design API endpoints
5. `database.md` - Add persistence (if needed)
6. `testing.md` - Write integration tests
7. `docker.md` - Containerize for deployment
8. `ci-cd.md` - Automate testing and releases

---

## Example Scenarios

### Scenario 1: Building a User API Service

**Project structure**:
- REST API with PostgreSQL
- Local development with Docker Compose
- Automated Docker image builds via GitHub Actions
- Published with semantic versioning

**Prompts to read** (in order):
1. `typescript-nodejs.md` - Create new project, select "Runtime" type
2. `runtime-di.md` - Set up AppConfig, AppContext
3. `http.md` - Design REST endpoints
4. `database.md` - Define User store, create schema
5. `testing.md` - Write integration tests with TestContainers
6. `docker.md` - Create Dockerfile, Docker Compose, and GitHub Actions workflow
7. `ci-cd.md` - Set up Release-Please and version automation

**Key files to create**:
```
src/app/config.ts          (from runtime-di.md)
src/app/context.ts         (from runtime-di.md)
src/http/server.ts         (from http.md)
src/http/handlers.ts       (from http.md)
src/stores/user-store.ts   (from database.md)
src/services/user-service.ts (new, coordinates logic)
src/index.ts               (from runtime-architecture.md)
test/context.ts            (from testing.md)
test/fixtures/users.ts     (from testing.md)
docker-compose.yml         (from docker.md)
Dockerfile                 (from docker.md)
.github/workflows/docker.yml (from docker.md)
openapi.yaml              (from http.md)
migrations/001_create_users_table.sql (from database.md)
```

---

### Scenario 2: Building a Shared Utility Library

**Project structure**:
- TypeScript utility functions
- Published to npm with `@freakyfelt/` scope
- Supports multiple Node.js versions

**Prompts to read** (in order):
1. `typescript-nodejs.md` - Create new project, select "Library" type
2. `ci-cd.md` - Set up Release-Please and GitHub Actions

**Key files to create**:
```
src/index.ts               (main export)
src/utils/my-util.ts       (implementation)
tsconfig.json              (from typescript-nodejs.md)
package.json               (from typescript-nodejs.md)
.eslintrc.json             (from typescript-nodejs.md)
.prettierrc.json           (from typescript-nodejs.md)
release-please-config.json (from ci-cd.md)
.github/workflows/ci.yml   (from ci-cd.md)
.github/workflows/release.yml (from ci-cd.md)
```

---

### Scenario 3: Building a Monorepo with API + CLI

**Project structure**:
- `packages/api` - HTTP service
- `packages/cli` - Command-line tool
- Shared code in `packages/core`

**Prompts to read** (in order):
1. `typescript-nodejs.md` - Create monorepo, select "Monorepo" type with pnpm workspaces
2. For `packages/core` (shared library):
   - `ci-cd.md` - Update for workspaces
3. For `packages/api` (HTTP service):
   - `runtime-di.md`, `http.md`, `database.md`, `testing.md`, `docker.md`
4. For `packages/cli` (CLI tool):
   - `runtime-di.md`, `testing.md`, `ci-cd.md`
5. `ci-cd.md` - Set up workspace automation

---

## Maintaining These Prompts

When adding new patterns or features:

1. **Update existing prompt** if it's clarifying or expanding current patterns
2. **Create new prompt** if introducing a new concern (e.g., "monitoring.md")
3. **Update PROMPT-MAP.md** to reflect new relationships

**Naming convention**: Keep hyphenated lowercase (e.g., `error-handling.md`, not `ErrorHandling.md`)

---

## Quick Links

- [TypeScript & Node.js Setup](typescript-nodejs.md)
- [Dependency Injection & AppContext](runtime-di.md)
- [Runtime Architecture & Logging](runtime-architecture.md)
- [HTTP APIs (REST & YARPC)](http.md)
- [Database & Persistence](database.md)
- [Integration Testing](testing.md)
- [Docker Deployment](docker.md)
- [CI/CD & Release Automation](ci-cd.md)
