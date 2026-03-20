# Runtime Architecture Reference

Dependency injection, AppContext, logging, and lifecycle management.

## AppContext Structure

```
AppContext: { config, clients, stores, services, start(), stop() }
```

- **config**: Typed configuration from environment
- **clients**: Database drivers, HTTP clients, logger
- **stores**: Domain persistence repositories
- **services**: Business logic orchestration
- **start()/stop()**: Lifecycle management

## AppConfig

Import config types directly from client libraries:

```typescript
import type { DynamoDBClientConfig } from "@aws-sdk/client-dynamodb";
import type { ClientConfig as PgClientConfig } from "@pg-client/core";

export interface AppConfig {
  server: { port: number; host: string };
  logging: { level: "debug" | "info" | "warn" | "error" };
  postgres: PgClientConfig;
  dynamodb: DynamoDBClientConfig;
}

export async function resolveConfig(): Promise<AppConfig> {
  const env = new EnvParser<keyof AppEnv>();
  return {
    server: { port: env.int("SERVER_PORT", 3000), host: env.str("SERVER_HOST", "0.0.0.0") },
    logging: { level: env.str("LOG_LEVEL", "info") },
    postgres: { connectionString: env.str("POSTGRES_URL") },
    dynamodb: { region: env.str("DYNAMODB_REGION") },
  };
}
```

## AppContext Implementation

```typescript
export async function createAppContext(config: AppConfig): Promise<AppContext> {
  // 1. Initialize clients
  const clients: AppClients = {
    logger: pino({ level: config.logging.level }),
    ...(config.postgres && { postgres: new PgClient(config.postgres) }),
  };

  // 2. Initialize stores
  const stores: AppStores = {
    widgets: new WidgetStore({ postgres: clients.postgres }),
  };

  // 3. Initialize services
  const services: AppServices = {
    widgets: new WidgetService({ stores }),
  };

  // 4. Lifecycle
  const context: AppContext = {
    config, clients, stores, services,
    async start() {
      clients.logger.info("Starting");
      if (clients.postgres) await clients.postgres.connect();
    },
    async stop() {
      clients.logger.info("Stopping");
      if (clients.postgres) await clients.postgres.disconnect();
    },
  };

  return context;
}
```

## Dependency Injection with Pick Types

### Store Dependencies
```typescript
type ClientDeps = Pick<AppClients, "postgres">;

export class WidgetStore {
  constructor(private clients: ClientDeps) {}
}
```

### Service Dependencies
```typescript
type StoreDeps = Pick<AppStores, "widgets">;

export class WidgetService {
  constructor(private stores: StoreDeps) {}
}
```

## Logging with Pino

```typescript
const logger = pino({
  level: config.logging.level,
  transport: config.logging.pretty
    ? { target: "pino-pretty", options: { colorize: true } }
    : undefined,
});
```

### Log Levels
- **debug**: Detailed diagnostics
- **info**: Normal events
- **warn**: Recoverable issues
- **error**: Failures

### Structured Logging
```typescript
logger.info({ userId: input.userId }, "Creating widget");
logger.error({ error: err.message }, "Failed to create");
```

## Server Lifecycle

```typescript
async function main() {
  const config = await resolveConfig();
  const context = await createAppContext(config);

  await context.start();

  const server = createHttpServer(context);
  server.listen(config.server.port, () => {
    logger.info({ port: config.server.port }, "Server started");
  });

  // Graceful shutdown
  const shutdown = async () => {
    server.close(async () => {
      await context.stop();
      process.exit(0);
    });
  };

  process.on("SIGTERM", shutdown);
  process.on("SIGINT", shutdown);
}
```

## Naming Conventions

| Category | Pattern | Example |
|----------|---------|---------|
| Clients | `context.clients.<name>` | `context.clients.postgres` |
| Stores | `context.stores.<plural>` | `context.stores.widgets` |
| Services | `context.services.<plural>` | `context.services.widgets` |

Class names: PascalCase (`WidgetStore`)
Runtime keys: camelCase (`stores.widgets`)

## Troubleshooting

| Issue | Solution |
|-------|----------|
| `TypeError: Cannot read property of undefined` | Check DI wiring in createAppContext |
| Circular dependency | Use lazy initialization or split modules |
| Logger not available | Initialize logger before creating context |
| Context not starting | Check client connections in start() method |
