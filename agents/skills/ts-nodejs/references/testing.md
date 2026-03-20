# Testing Reference

TestContext, integration tests, and testing patterns.

## Philosophy

- **Integration tests** over unit tests
- **Mock on edges** (HTTP, external APIs), not internal boundaries
- Use **real containerized databases** via testcontainers

## When to Use Which Test Runner

| Runner | Use When |
|--------|----------|
| node:test | Simple projects, minimal deps, Node.js built-in |
| Vitest | React/Vue projects, need JSX support, faster watch mode |

## Dependencies

```json
{
  "devDependencies": {
    "msw": "^2.0.0",
    "testcontainers": "^10.0.0",
    "@types/node": "^20.0.0"
  }
}
```

## PostgreSQL Test Helper

```typescript
// test/mocks/postgres.ts
import { PostgresContainer } from "testcontainers";

export async function setupTestDB(): Promise<{
  config: PgClientConfig;
  container: PostgresContainer;
}> {
  const container = await new PostgresContainer()
    .withDatabase("test_db")
    .withUsername("test")
    .withPassword("test")
    .start();

  return {
    config: { connectionString: container.getConnectionUri(), max: 5 },
    container,
  };
}
```

## TestContext

```typescript
// test/context.ts
export async function createTestContext(overrides?: Partial<AppConfig>): Promise<TestContext> {
  const { config: pgConfig, container } = await setupTestDB();

  const config = { ...defaultConfig, postgres: pgConfig, ...overrides };
  const context = await createAppContext(config);

  const mockServer = setupServer(
    rest.get("/api/external", (req, res, ctx) => res(ctx.json({ ok: true })))
  );

  return {
    ...context,
    mocks: { postgres: container, externalApi: mockServer },
    async cleanup() {
      await context.stop();
      mockServer.close();
      await container.stop();
    }
  };
}
```

## Integration Test Example

```typescript
import { test } from "node:test";
import assert from "node:assert";
import { createTestContext } from "../../test/context.ts";

test("WidgetService", async (t) => {
  const context = await createTestContext();
  await context.start();

  t.after(() => context.cleanup());

  await t.test("should create and retrieve widget", async () => {
    const created = await context.services.widgets.createWidget({
      userId: "u-123",
      status: "active",
    });

    assert.ok(created.id);
    assert.equal(created.status, "active");

    const retrieved = await context.stores.widgets.getById(created.id);
    assert.deepEqual(retrieved, created);
  });
});
```

## HTTP Mocking with MSW

```typescript
test("should handle API error", async (t) => {
  const context = await createTestContext();
  await context.start();
  t.after(() => context.cleanup());

  // Override handler for this test
  context.mocks.externalApi.server.use(
    rest.get("/api/external", () =>
      res(ctx.status(503), ctx.json({ error: "Service down" }))
    )
  );

  await assert.rejects(
    () => context.services.external.fetch(),
    /Service down/
  );
});
```

## Store Test Example

```typescript
import { test } from "node:test";
import assert from "node:assert";
import { createTestContext } from "../../test/context.ts";

test("WidgetStore", async (t) => {
  const context = await createTestContext();
  await context.start();
  t.after(() => context.cleanup());

  await t.test("should insert and retrieve", async () => {
    const widget = await context.stores.widgets.create({
      userId: "u-test",
      status: "active",
      name: "Test",
    });

    assert.ok(widget.id);
    const retrieved = await context.stores.widgets.getById(widget.id);
    assert.deepEqual(retrieved, widget);
  });
});
```

## Test File Organization

```
src/
  stores/
    widget-store.ts
    widget-store.test.ts
  services/
    widget-service.ts
    widget-service.test.ts
test/
  context.ts
  mocks/
    postgres.ts
```

## Package.json Scripts

```json
{
  "scripts": {
    "test": "npm run typecheck && node --test",
    "test:watch": "node --test --watch",
    "typecheck": "tsc --noEmit"
  }
}
```
