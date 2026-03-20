---
name: ts-nodejs
version: 1.0.0
description: TypeScript Node.js service development. Use when: initializing a new Node.js project, building REST/GraphQL APIs, implementing database persistence, or setting up CI/CD pipelines. Not for pure library development.
tags: ["typescript", "nodejs", "api", "postgresql", "dynamodb", "fastify"]
---

## When NOT to Use This Skill

- **Library development** - Use a library-specific setup (see project-setup.md)
- **Simple scripts** - Plain Node.js without TypeScript may suffice
- **Browser-only apps** - Use React/Vue/Angular skills instead

# TypeScript Node.js Development

Quick reference for TypeScript Node.js projects. See linked references for detailed implementation.

## Project Setup

See [references/project-setup.md](references/project-setup.md)

### Essential Scripts
```json
{
  "type": "module",
  "scripts": {
    "build": "tsdown src/index.ts",
    "ci": "npm run clean && npm run lint && npm run test && npm run build",
    "clean": "rm -rf dist/",
    "dev": "tsx src/index.ts",
    "format": "prettier --write src/",
    "typecheck": "tsc --noEmit",
    "lint": "npm run typecheck && eslint .",
    "test": "npm run typecheck && node --test"
  }
}
```

### Workflow
1. Run `npm run typecheck` - verify types
2. Run `npm run lint` - check code quality
3. Run `npm run test` - execute tests (includes typecheck)
4. Run `npm run build` - create production build
5. Only proceed to next step if current step passes

## Runtime Architecture

See [references/runtime.md](references/runtime.md)

### Layered Architecture
```
HTTP Layer → Services → Stores → Clients
```

### AppContext Structure
```typescript
AppContext: { config, clients, stores, services, start(), stop() }
```

### DI Pattern (Pick Types)
```typescript
// AppClients - union of all client types
interface AppClients {
  logger: Logger;
  postgres: PgClient;
  dynamodb: DynamoDBDocumentClient;
}

// Store - needs database client
type ClientDeps = Pick<AppClients, "postgres">;
class WidgetStore {
  constructor(private clients: ClientDeps) {}
}

// Service - needs stores
type StoreDeps = Pick<AppStores, "widgets">;
class WidgetService {
  constructor(private stores: StoreDeps) {}
}

// Full wiring in createAppContext
const stores: AppStores = {
  widgets: new WidgetStore({ postgres: clients.postgres }),
};
const services: AppServices = {
  widgets: new WidgetService({ stores }),
};
```

## HTTP APIs

See [references/http-apis.md](references/http-apis.md)

### Fastify Server
```typescript
const fastify = Fastify({ logger: true });

fastify.get("/queries/getWidget", {
  schema: { querystring: { id: { type: "string" } } }
}, async (request, reply) => {
  return context.services.widgets.getWidget(request.query.id);
});
```

### API Patterns
- **YARPC**: `GET /queries/{op}`, `POST /mutations/{op}`
- **REST**: `GET /resources/{id}`, `POST /resources`

### Error Handling
```typescript
class AppError extends Error {
  constructor(public code: string, message: string, public statusCode = 400) {
    super(message);
  }
}

function errorHandler(err: AppError, reply: FastifyReply) {
  reply.status(err.statusCode).send({ code: err.code, message: err.message });
}
```

### Health Check
```typescript
fastify.get("/health", async () => {
  return { status: "ok", timestamp: new Date().toISOString() };
});
```

## Common Pitfalls

- **ESM gotchas**: Don't mix `require()` with ESM - use dynamic `import()`
- **tsdown**: Output format defaults to ESM - use `--format cjs` for CommonJS
- **testcontainers**: PostgreSQL container needs `withDatabase()` explicitly set
- **Pino**: Don't use `console.log` - always use `logger` from context

## When to Use Which Database

| Use Case | Recommendation |
|----------|----------------|
| Relational data, complex queries | PostgreSQL |
| High write throughput, simple lookups | DynamoDB |
| Full-text search | PostgreSQL + pgvector |

ALWAYS ask the user for guidance on the desired database before proceeding.

## When to Use Which API Pattern

| Pattern | Use When |
|---------|----------|
| YARPC | Operation-based APIs, CQRS patterns (PREFERRED, will output OpenAPI 3.1 specs) |
| REST | Resource-centric, familiar to frontend devs |

## Quick Troubleshooting

| Error | Solution |
|-------|----------|
| `ERR_REQUIRE_ESM` | Use dynamic `import()` or build with tsdown |
| `testcontainers failed` | Ensure Docker is running, check `withDatabase()` |
| Type errors in tests | Run `npm run typecheck` before `node --test` |

## Database

See [references/database.md](references/database.md)

### PostgreSQL
See [references/database-postgres.md](references/database-postgres.md)

### DynamoDB
See [references/database-dynamodb.md](references/database-dynamodb.md)

### Store Interface
```typescript
class WidgetStore {
  async create(input): Promise<Widget> {}
  async getById(id): Promise<Widget | null> {}
  async listByUserId(userId): Promise<Widget[]> {}
  async update(id, input): Promise<Widget | null> {}
  async delete(id): Promise<void> {}
}
```

### Timestamps
```typescript
export type ISO8601Timestamp = string; // "2026-03-20T12:34:56.789Z"
```

## Testing

See [references/testing.md](references/testing.md)

### TestContext
```typescript
const context = await createTestContext();
await context.start();
t.after(() => context.cleanup());

await t.test("should create widget", async () => {
  const widget = await context.services.widgets.createWidget({...});
  assert.ok(widget.id);
});
```

### Philosophy
- **Integration tests** over unit tests
- **Mock on edges** (HTTP), not internal boundaries
- Use **testcontainers** for real databases

### Testing Workflow
1. Run `npm run typecheck` - verify types compile
2. Run `npm run test` - execute all tests
3. If tests fail: fix failures, repeat step 2
4. Only proceed to build after all tests pass

---

## Maintenance

- Last updated: 2026-03
- Review quarterly for tool updates
- tsdown: https://github.com/privatenumber/tsdown
