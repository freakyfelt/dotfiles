# Runtime Dependency Injection & Application Context

This guide covers the `AppConfig`, `AppContext`, and dependency injection patterns for Node.js runtime services. These patterns enable testability, lifecycle management, and clear dependency boundaries.

## Overview

All runtime projects follow this structure:

```
┌─────────────────────────────────┐
│      AppContext                 │
├─────────────────────────────────┤
│ config: AppConfig               │
│ clients: AppClients             │
│ stores: AppStores               │
│ services: AppServices           │
│                                 │
│ start(): Promise<void>          │
│ stop(): Promise<void>           │
└─────────────────────────────────┘
```

- **AppConfig**: Typed configuration from environment variables
- **AppClients**: Database drivers, HTTP clients, SDKs, logger
- **AppStores**: Domain persistence repositories
- **AppServices**: Business logic orchestration
- **Lifecycle**: `start()` and `stop()` for resource management

## AppConfig: Typed Configuration

All configuration comes from environment variables, parsed into a typed `AppConfig` interface. **Import config types directly from client libraries** rather than defining your own—this ensures compatibility and reduces duplication:

```typescript
// src/app/config.ts
import type { DynamoDBClientConfig } from "@aws-sdk/client-dynamodb";
import type { ClientConfig as PgClientConfig } from "@pg-client/core";
import { EnvParser } from "@freakyfelt/env-parser";

// Define environment variables interface for type safety
interface AppEnv {
  SERVER_PORT: number;
  SERVER_HOST: string;
  LOG_LEVEL: "debug" | "info" | "warn" | "error";
  POSTGRES_URL?: string;
  POSTGRES_MAX_CONNECTIONS?: number;
  DYNAMODB_REGION?: string;
  DYNAMODB_ENDPOINT?: string;
}

export interface AppConfig {
  server: {
    port: number;
    host: string;
  };
  logging: {
    level: "debug" | "info" | "warn" | "error";
  };
  postgres: PgClientConfig;
  dynamodb: DynamoDBClientConfig;
}

export async function resolveConfig(overrides: Partial<AppConfig>): Promise<AppConfig> {
  // shared optional variables for easy reuse
  const env = new EnvParser<keyof AppEnv>();
  const NODE_ENV = env.str("NODE_ENV", "development")
  const isDevelopment = NODE_ENV === "development";
  const isTTY = process.stdout.isTTY;

  const config = {
    server: {
      port: env.int("SERVER_PORT", 3000),
      host: env.str("SERVER_HOST", "0.0.0.0"),
    },
    logging: {
      level: env.str<AppConfig["logging"]["level"]>("LOG_LEVEL", "info"),
    },
    postgres: {
      connectionString: env.str("POSTGRES_URL"),
      max: env.int("POSTGRES_MAX_CONNECTIONS", 10),
    } as PgClientConfig,
    dynamodb: {
      region: env.unsafe.str("DYNAMODB_REGION"),
      endpoint: env.unsafe.str("DYNAMODB_ENDPOINT"),
    } as DynamoDBClientConfig,
  };

  return merge(config, overrides)
}
```

### Key Principle

Import config types directly from dependency packages (e.g., `DynamoDBClientConfig` from `@aws-sdk/client-dynamodb`). This ensures:
- **Compatibility**: The config matches what clients expect
- **Reduced duplication**: No need to maintain duplicate type definitions
- **Type safety**: TypeScript validates config structure at build time
- **Future-proof**: When client libraries update their config, you get the changes automatically

## AppContext: Lifecycle & Dependency Container

The `AppContext` ties together all application pieces and manages their lifecycle:

```typescript
// src/app/context.ts
import type { Logger } from "pino";
import pino from "pino";
import { PgClient } from "@pg-client/core";
import { DynamoDBDocumentClient } from "@aws-sdk/lib-dynamodb";
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import type { AppConfig } from "./config.ts";
import { WidgetStore } from "../stores/widget-store.ts";
import { WidgetService } from "../services/widget-service.ts";

// Client dependencies
export interface AppClients {
  logger: Logger;
  postgres?: PgClient;
  dynamodb?: DynamoDBDocumentClient;
}

// Store dependencies
export interface AppStores {
  widgets: WidgetStore;
}

// Service dependencies
export interface AppServices {
  widgets: WidgetService;
}

export interface AppContext {
  config: AppConfig;
  clients: AppClients;
  stores: AppStores;
  services: AppServices;
  start(): Promise<void>;
  stop(): Promise<void>;
}

export async function createAppContext(config: AppConfig): Promise<AppContext> {
  // 1. Initialize clients
  const clients: AppClients = {
    logger: pino({ level: config.logging.level }),
    ...(config.postgres && {
      postgres: new PgClient(config.postgres), // Pass config directly—it's already typed
    }),
    ...(config.dynamodb && {
      dynamodb: DynamoDBDocumentClient.from(
        new DynamoDBClient(config.dynamodb) // Pass config directly—it's already typed
      ),
    }),
  };

  // 2. Initialize stores
  const stores: AppStores = {
    widgets: new WidgetStore(
      clients.postgres
        ? { postgres: clients.postgres }
        : { dynamodb: clients.dynamodb! }
    ),
  };

  // 3. Initialize services
  const services: AppServices = {
    widgets: new WidgetService({ stores: stores }),
  };

  // 4. Lifecycle management
  const context: AppContext = {
    config,
    clients,
    stores,
    services,
    async start() {
      clients.logger.info("Starting application context");

      if (clients.postgres) {
        clients.logger.info("Connecting to PostgreSQL");
        await clients.postgres.connect();
        // Run migrations if needed
        // await clients.postgres.runMigrations();
      }

      if (clients.dynamodb) {
        clients.logger.info("DynamoDB client ready");
        // DynamoDB DocumentClient is stateless; no connection needed
      }

      clients.logger.info("Application context started");
    },
    async stop() {
      clients.logger.info("Stopping application context");

      if (clients.postgres) {
        clients.logger.info("Disconnecting from PostgreSQL");
        await clients.postgres.disconnect();
      }

      // DynamoDB DocumentClient is stateless; no cleanup needed

      clients.logger.info("Application context stopped");
    },
  };

  return context;
}
```

## Dependency Injection Pattern: Pick<> Types

To make dependencies explicit and testable, stores and services declare only the dependencies they need using `Pick<>` types:

### Store Dependencies (ClientDeps)

```typescript
// src/stores/widget-store.ts
import type { AppClients } from "../app/context.ts";
import type { PgClient } from "@pg-client/core";

// Non-exported type: only this store knows what clients it needs
type ClientDeps = Pick<AppClients, "postgres">;

export class WidgetStore {
  constructor(private clients: ClientDeps) {}

  async create(input: WidgetCreateInput): Promise<Widget> {
    // Use only clients.postgres (TypeScript enforces this)
    return this.clients.postgres.query(/* ... */);
  }
}
```

Or for document stores:

```typescript
// src/stores/widget-store.ts (DynamoDB variant)
type ClientDeps = Pick<AppClients, "dynamodb">;

export class WidgetStore {
  constructor(private clients: ClientDeps) {}

  async create(input: WidgetCreateInput): Promise<Widget> {
    // Use only clients.dynamodb (TypeScript enforces this)
    return this.clients.dynamodb.put(/* ... */);
  }
}
```

### Service Dependencies (StoreDeps)

```typescript
// src/services/widget-service.ts
import type { AppStores } from "../app/context.ts";

// Non-exported type: only this service knows what stores it needs
type StoreDeps = Pick<AppStores, "widgets">;

export class WidgetService {
  constructor(private stores: StoreDeps) {}

  async getWidget(id: string): Promise<Widget | null> {
    // Use only stores.widgets (TypeScript enforces this)
    return this.stores.widgets.getById(id);
  }
}
```

## Naming Conventions

Consistency in `AppContext` keys avoids confusion in code and tests. Use the following conventions across projects and documentation:

- **Clients**: `context.clients.<name>` (e.g. `context.clients.postgres`, `context.clients.logger`)
- **Stores**: `context.stores.<plural>` (e.g. `context.stores.widgets`)
- **Services**: `context.services.<plural>` (e.g. `context.services.widgets`)

Examples in tests and docs should reference `context.services.widgets` (not `widgetService`) and `context.stores.widgets` (not `widgetStore`). Keep class and type names PascalCase (e.g. `WidgetService`, `WidgetStore`) and runtime keys lower camel case. Tests may use the sterotype name (e.g. `store` for a `WidgetStore`) if it's the subject under test (SUT).

This small convention reduces accidental mismatches between examples, tests, and real code.

## Dependency Injection Pattern: Full Objects as Positional Arguments

Stores and services receive their full dependency objects (clients, stores) as positional arguments in the constructor. This keeps instantiation simple and lets each class internally select what it needs.

### Store Dependencies

```typescript
// src/stores/widget-store.ts
import type { AppClients } from "../app/context.ts";

// Non-exported type: only this store knows what clients it needs
type ClientDeps = Pick<AppClients, "postgres">;

export class WidgetStore {
  constructor(private clients: ClientDeps) {}

  async create(input: WidgetCreateInput): Promise<Widget> {
    // Use this.clients.postgres (or whichever client this store needs)
    return this.clients.postgres.query(/* ... */);
  }
}
```

For document stores, the same pattern applies:

```typescript
// src/stores/widget-store.ts (DynamoDB variant)
// Non-exported type: only this store knows what clients it needs
type ClientDeps = Pick<AppClients, "dynamodb">;

export class WidgetStore {
  constructor(private clients: ClientDeps) {}

  async create(input: WidgetCreateInput): Promise<Widget> {
    // Use this.clients.dynamodb
    return this.clients.dynamodb.put(/* ... */);
  }
}
```

### Service Dependencies

Services receive the full stores object and optionally clients:

```typescript
// src/services/widget-service.ts
import type { AppStores } from "../app/context.ts";

// Non-exported type: only this service knows what stores it needs
type StoreDeps = Pick<AppStores, "widgets">;

export class WidgetService {
  constructor(private stores: StoreDeps) {}

  async getWidget(id: string): Promise<Widget | null> {
    // Use this.stores.widgets
    return this.stores.widgets.getById(id);
  }
}
```

In `createAppContext`, pass full objects as positional arguments:

```typescript
// src/app/context.ts
const stores: AppStores = {
  widgets: new WidgetStore(clients),
};

const services: AppServices = {
  widgets: new WidgetService(stores),
};
```

## Benefits

1. **Type Safety**: TypeScript enforces dependency declarations; circular dependencies are caught at compile time.
2. **Testability**: Easy to mock only the dependencies being tested; tests inject a partial `TestContext`.
3. **Clear Boundaries**: Each store/service declares exactly what it needs; readers don't guess hidden dependencies. Clients, stores, and services are usually a sufficient set of layers and provide clear separation of concerns.

## Extending AppConfig

To add a new data store (e.g., Redis cache):

1. **Add to AppConfig**:
   ```typescript
   import type { RedisClientOptions } from "redis"; // Import from the Redis client library

   export interface AppConfig {
     // ... existing config
     redis: RedisClientOptions;
   }
   ```

2. **Add to AppClients**:
   ```typescript
   export interface AppClients {
     // ... existing clients
     redis: RedisClient;
   }
   ```

3. **Initialize in createAppContext**:
   ```typescript
   const clients: AppClients = {
     // ... existing clients
     redis: new RedisClient(config.redis.url),
   };
   ```

4. **Stores/services declare the dependency**:
   ```typescript
   type ClientDeps = Pick<AppClients, "postgres" | "redis">;

   export class WidgetStore {
     constructor(private clients: ClientDeps) {}
     // Use this.clients.redis and this.clients.postgres
   }
   ```

## Testing

See `testing.md` for creating a `TestContext` that extends `AppContext` with test containers and mocks.

## Logging

Logging is always available via `clients.logger` (Pino instance). See `runtime-architecture.md` for logging conventions.
