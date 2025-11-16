# Testing Strategy for TypeScript Node.js Runtime Projects

This guide covers testing patterns and best practices for Node.js runtime projects using TypeScript, the built-in test module, and a `TestContext` pattern for dependency injection and mocking.

## Overview

Testing strategy focuses on:
- **Integration tests** over unit tests where possible
- **Mocking on system edges** (HTTP, external APIs, databases) rather than internal boundaries
- **TestContext** pattern for dependency injection and test-specific overrides
- **Node.js built-in test module** with no external test frameworks
- **Type safety** through TypeScript and `tsc --noEmit` validation

## Setup

### Dependencies

No external test frameworks required. Use only:
- Node.js built-in `test` module
- Node.js built-in `assert` module
- `msw` (Mock Service Worker) for HTTP mocking
- `testcontainers` and `localstack` for local service containers (PostgreSQL, etc.)

```json
{
  "devDependencies": {
    "msw": "^2.0.0",
    "testcontainers": "^10.0.0"
  }
}
```

### TypeScript Configuration

Ensure `tsconfig.json` includes both `src/` and `test/` directories:

```json
{
  "include": ["src/**/*.ts", "test/**/*.ts"]
}
```

### Package.json Scripts

```json
{
  "scripts": {
    "test": "npm run typecheck && node --test 'src/**/*.test.ts'",
    "test:only": "node --test",
    "typecheck": "tsc --noEmit"
  }
}
```

## TestContext Pattern

### Creating a TestContext

The `TestContext` extends your application's `AppContext` with containerized dependencies and HTTP mocks.

Do **not** mock stores or services; instead, provide real instances running against real (containerized) databases. Mock only at system boundaries (HTTP/external APIs) where avoiding real services is practical.

For AppContext structure and DI patterns, see `runtime-di.md`.

### PostgreSQL Test Database Helper

Create `test/mocks/postgres.ts` to encapsulate database container setup:

```typescript
// test/mocks/postgres.ts
import { PostgresContainer } from "testcontainers";
import type { ClientConfig as PgClientConfig } from "@pg-client/core";

export async function setupTestDB(): Promise<{
  config: PgClientConfig;
  container: PostgresContainer;
}> {
  const container = await new PostgresContainer()
    .withDatabase("test_db")
    .withUsername("test")
    .withUserPassword("test")
    .start();

  const config: PgClientConfig = {
    connectionString: container.getConnectionUri(),
    max: 5,
    // Include any other required fields from the postgres client config type
  };

  return { config, container };
}
```

The same pattern can be applied to other testcontainers, such as Redis or DynamoDB (via localstack).

### Test Context Module

Create `test/context.ts` to manage test containers and HTTP mocks:

```typescript
// test/context.ts
import { AppConfig, resolveConfig } from "../src/app/config.ts";
import { AppContext, createAppContext } from "../src/app/context.ts";
import { PostgresContainer } from "testcontainers";
import { setupServer, type SetupServerApi } from "msw/node";
import { rest } from "msw";
import { setupTestDB } from "./mocks/postgres.ts";

export interface TestContext extends AppContext {
  mocks: {
    postgres: PostgresContainer;
    externalApi: {
      server: SetupServerApi;
      reset: () => void;
    };
  };
  cleanup(): Promise<void>;
}

export async function createTestContext(
  overrides: Partial<AppConfig> = {}
): Promise<TestContext> {
  const defaultConfig: AppConfig = 
    postgres: {
      // will be overridden with values in createTestContext
      // empty pgConfig is valid since the default is to source from ENV
    },
    server: {
      port: 3001,
      host: "localhost",
    },
    logging: {
      level: "debug",
    },
  };
  const cleanupTasks: Array<() => Promise<void>> = [];

  const { config: pgConfig, container: pgContainer } = await setupTestDB();

  cleanupTasks.push(async () => {
      await pgContainer.stop();
  });

  // Setup MSW (Mock Service Worker) for HTTP mocking
  const mockServer = setupServer(
    // Default handlers; tests can override with mockServer.use(...)
    rest.get("/api/external/data", (req, res, ctx) => {
      return res(ctx.json({ success: true }));
    })
  );

  const externalApiMock = {
    server: mockServer,
    reset: () => {
      mockServer.resetHandlers();
    },
  };
  const mocks: TestContext["mocks"] = {
    postgres: pgContainer,
    externalApi: externalApiMock,
  };

  const config: AppConfig = {
    ...defaultConfig,
    ...{ postgres: postgresConfig },
    ...overrides,
  };

  const context = (await createAppContext(config)) as TestContext;

  // Wrap start/stop to manage mock server lifecycle
  const originalStart = context.start.bind(context);
  const originalStop = context.stop.bind(context);

  context.start = async () => {
    mockServer.listen({ onUnhandledRequest: "warn" });
    await originalStart();
  };

  context.stop = async () => {
    await originalStop();
    mockServer.close();
  };

  context.cleanup = async () => {
    await context.stop();
    for (const cleanup of cleanupTasks) {
      await cleanup();
    }
  };

  return context;
}
```

## Testing Patterns

### Philosophy

Prefer **integration tests** over unit tests:
- Test through full application layers (services → stores → database)
- Use real containerized dependencies (e.g., PostgreSQL via TestContainers)
- Mock only external HTTP APIs (via MSW)
- Avoid mocking stores or services; test the actual data persistence

This catches more bugs and verifies the full system works together.

### Integration Tests (Preferred)

Test through the full application layers using real containers:

```typescript
// src/services/widget-service.test.ts
import { test } from "node:test";
import assert from "node:assert";
import { createTestContext } from "../../test/context.ts";
import type { TestContext } from "../../test/context.ts";

test("WidgetService", async (t) => {
  let context: TestContext;
  // Optional: create a local variable for the subject under test (SUT)
  // - stores should use `store`, services should use `service`, etc
  // - all non-SUT dependencies should be referenced via `context`
  let service: WidgetService;

  t.before(async () => {
    context = await createTestContext();
    service = context.services.widgets;
    await context.start();
  });

  t.after(async () => {
    await context.stop();
  });

  await t.test("should create and retrieve a widget", async () => {
    const created = await service.createWidget({
      userId: "u-123",
      status: "active",
    });

    assert.ok(created.id);
    assert.equal(created.status, "active");

    // Verify through the store layer (via the context)
    const retrieved = await context.stores.widgets.getById(created.id);
    assert.deepEqual(retrieved, created);
  });

  await t.test("should list widgets by user", async () => {
    const widgets = await service.listByUser("u-123");
    assert.ok(Array.isArray(widgets));
  });
});
```

### System Edge Mocking with MSW

Mock HTTP calls at system boundaries using MSW:

```typescript
// src/services/integration.test.ts
import { test } from "node:test";
import assert from "node:assert";
import { rest } from "msw";
import { createTestContext, type TestContext } from "../../test/context.ts";

test("ExternalService", async (t) => {
  let context: TestContext;

  t.before(async () => {
    context = await createTestContext();
    await context.start();
  });

  t.after(async () => {
    await context.cleanup();
  });

  await t.test("should fetch external data", async () => {
    const result = await context.services.externalService.fetchData();
    assert.ok(result);
    assert.equal(result.data.id, "mock-1");
  });

  await t.test("should handle API errors", async () => {
    // Override default handler for this specific test
    context.mocks.externalApi?.server.use(
      rest.get("/api/external/data", (req, res, ctx) => {
        return res(
          ctx.status(503),
          ctx.json({ error: "Service unavailable" })
        );
      })
    );

    await assert.rejects(
      async () => context.services.externalService.fetchData(),
      /Service unavailable/
    );
  });
});
```

### Testing Stores

Test persistence layer with real containerized PostgreSQL:

```typescript
// src/stores/widget-store.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { createTestContext, type TestContext } from "../../test/context.ts";

test("WidgetStore", async (t) => {
  let context: TestContext;

  t.before(async () => {
    // TestContainers will spin up a real PostgreSQL instance
    context = await createTestContext();
    await context.start();

    // Run migrations
    if (context.clients.postgres) {
      await context.clients.postgres.runMigrations?.();
    }
  });

  t.after(async () => {
    // Cleanup database connection and container
    await context.cleanup();
  });

  await t.test("should insert and retrieve a widget", async () => {
    const widget = await context.stores.widgets.create({
      userId: "u-test-456",
      status: "active",
      name: "Test Widget",
    });

    assert.ok(widget.id);
    assert.equal(widget.status, "active");

    const retrieved = await context.stores.widgets.getById(widget.id);
    assert.deepEqual(retrieved, widget);
  });

  await t.test("should update a widget", async () => {
    const widget = await context.stores.widgets.create({
      userId: "u-test-789",
      status: "active",
      name: "Original Name",
    });

    await context.stores.widgets.update(widget.id, { status: "disabled" });
    const updated = await context.stores.widgets.getById(widget.id);

    assert.equal(updated?.status, "disabled");
  });
});
```

## Test File Organization

```
src/
  app/
    config.ts
    context.ts
  stores/
    widget-store.ts
    widget-store.test.ts        # Integration test
    index.ts
  services/
    widget-service.ts
    widget-service.test.ts      # Integration test
    index.ts
  index.ts

test/
  context.ts                     # TestContext factory
  mocks/
    external-api.ts              # Mock HTTP server for external API
    postgres.ts                  # Migrated Postgres TestContainer
    index.ts
  fixtures/
    widgets.ts                   # Test data factories
    users.ts
```

## Test Data Factories

Create reusable test data:

```typescript
// test/fixtures/widgets.ts
import type { Widget } from "../../src/types/widget.ts";

export function createWidgetFixture(overrides?: Partial<Widget>): Widget {
  return {
    id: "w-test-" + Math.random().toString(36).slice(2, 8),
    userId: "u-test-" + Math.random().toString(36).slice(2, 8),
    status: "active" as const,
    createdAt: new Date().toISOString(),
    ...overrides,
  };
}
```

## Running Tests

```bash
# Run all tests with type checking
npm test

# Run specific test file
npm run test:only src/stores/widget-store.test.ts

# Run tests matching a pattern
npm run test:only src/**/*.test.ts

# Run with verbose output
node --test --verbose src/**/*.test.ts
```

## Best Practices

1. **Real external dependencies**: Use TestContainers for databases, MSW for HTTP
2. **Setup and teardown**: Use `t.before()` and `t.after()` to manage context lifecycle
3. **Isolation**: Each test should be independent; don't share state between tests
4. **Avoid internal mocking**: Don't mock stores when testing services; test the full stack
5. **Clear test names**: Use descriptive names that explain what's being tested
6. **Single assertion focus**: Each test should verify one behavior (though multiple assertions are ok)
7. **Arrange-Act-Assert**: Structure tests as setup → action → verification
8. **Test error paths**: Don't just test the happy path

## Database Testing

Database container setup and teardown is managed exclusively within `TestContext.start()` and `TestContext.cleanup()` methods. Do not use separate global test hooks. Instead, each test suite should manage its own context lifecycle:

```typescript
// src/stores/widget-store.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { createTestContext, type TestContext } from "../../test/context.ts";

test("WidgetStore", async (t) => {
  let context: TestContext;

  t.before(async () => {
    // TestContainers will spin up a real PostgreSQL instance
    context = await createTestContext();
    await context.start(); // Container lifecycle is managed here
  });

  t.after(async () => {
    // Cleanup database connection and container
    await context.cleanup();
  });

  await t.test("should insert and retrieve a widget", async () => {
    const widget = await context.stores.widgets.create({
      userId: "u-test-456",
      status: "active",
      name: "Test Widget",
    });

    assert.ok(widget.id);
    assert.equal(widget.status, "active");

    const retrieved = await context.stores.widgets.getById(widget.id);
    assert.deepEqual(retrieved, widget);
  });
});
```

### Benefits of TestContainers

- **Real dependencies**: Actual PostgreSQL/DynamoDB instances, not mocks
- **Isolated**: Each test suite gets a clean container instance
- **No setup**: No need to install databases locally or manage test databases
- **Automatic cleanup**: Containers are removed after tests complete
- **Cross-platform**: Works on macOS, Linux, Windows with Docker
- **Better bug detection**: Integration bugs (e.g., SQL serialization, transaction issues) are caught

## CI/CD Integration

Tests run as part of the CI pipeline. See `ci-cd.md` for GitHub Actions setup.
