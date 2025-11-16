# Runtime Architecture Guide for TypeScript Node.js Projects

This guide covers the core architecture and logging patterns for Node.js runtime services.

**For dependency injection (AppContext, AppConfig, AppClients, AppStores, DI patterns), see `runtime-di.md`.**

## Layered Architecture

Node.js runtimes are organized into layered architecture with protocol-agnostic core layers:

```
┌─────────────────────────────────────┐
│   HTTP / Adapter Layer              │
│  (REST, YARPC, gRPC, CLI handlers)  │
│  (Protocol-specific adapters)       │
└──────────────┬──────────────────────┘
               │
┌──────────────▼──────────────────────┐
│        Services                     │
│  (orchestrate business logic)       │
│  (protocol-agnostic)                │
└──────────────┬──────────────────────┘
               │
┌──────────────▼──────────────────────┐
│        Stores                       │
│  (domain persistence repositories)  │
│  (protocol-agnostic)                │
└──────────────┬──────────────────────┘
               │
┌──────────────▼──────────────────────┐
│        Clients                      │
│  (database drivers, HTTP clients)   │
└──────────────┬──────────────────────┘
               │
        External Systems
```

**Key principle**: Stores and services are protocol-agnostic. The HTTP/adapter layer sits on top, translating incoming requests to service calls and responses back to the appropriate format (REST, YARPC, gRPC, etc.)

## Logging with Pino

All runtime services use Pino for structured logging. The logger is always available via `context.clients.logger`.

### Logger Setup

Pino is initialized in `createAppContext` based on `config.logging`:

```typescript
// src/app/context.ts
import pino from "pino";
import type { Logger } from "pino";

const logger = pino({
  level: config.logging.level, // "debug" | "info" | "warn" | "error"
  transport: config.logging.pretty
    ? {
        target: "pino-pretty",
        options: { colorize: true },
      }
    : undefined,
});

export interface AppClients {
  logger: Logger;
  // ...other clients
}
```

### Logging Patterns

**Structured logging at entry/exit**:

```typescript
export class WidgetService {
  constructor(
    private stores: StoreDeps,
    private clients: ClientDeps
  ) {}

  async createWidget(input: CreateWidgetInput): Promise<Widget> {
    this.clients.logger.info(
      { userId: input.userId },
      "Creating widget"
    );

    const widget = await this.stores.widgets.create(input);

    this.clients.logger.info({ widgetId: widget.id }, "Widget created");
    return widget;
  }

  async getWidget(id: string): Promise<Widget | null> {
    const widget = await this.stores.widgets.getById(id);

    if (!widget) {
      this.clients.logger.warn({ widgetId: id }, "Widget not found");
      return null;
    }

    this.clients.logger.debug({ widgetId: id }, "Widget retrieved");
    return widget;
  }
}
```

**Error logging**:

```typescript
async function handleCreateWidget(
  req: IncomingMessage,
  res: ServerResponse,
  context: AppContext
): Promise<void> {
  try {
    const body = JSON.parse(/* ... */);
    const widget = await context.services.widgets.createWidget(body);
    res.writeHead(200);
    res.end(JSON.stringify(widget));
  } catch (error) {
    context.clients.logger.error(
      { error: error instanceof Error ? error.message : String(error) },
      "Failed to create widget"
    );
    res.writeHead(500);
    res.end(JSON.stringify({ error: "Internal server error" }));
  }
}
```

### Log Levels

- **debug**: Detailed information for diagnostics; use sparingly in hot paths
- **info**: Normal application events (service startup, user actions)
- **warn**: Unexpected but recoverable situations (not found, validation error)
- **error**: Errors that need attention (DB connection failed, service error)

## HTTP Handlers & Protocol Adapters

HTTP handlers translate HTTP requests to service calls:

```typescript
// src/http/handlers.ts
import type { IncomingMessage, ServerResponse } from "http";
import type { AppContext } from "../app/context.ts";

export async function handleGetWidget(
  req: IncomingMessage,
  res: ServerResponse,
  context: AppContext
): Promise<void> {
  const url = new URL(req.url || "", `http://${req.headers.host}`);
  const id = url.searchParams.get("id");

  if (!id) {
    context.clients.logger.warn("Missing id parameter");
    res.writeHead(400);
    res.end(JSON.stringify({ error: "Missing id parameter" }));
    return;
  }

  try {
    const widget = await context.services.widgets.getWidget(id);

    if (!widget) {
      res.writeHead(404);
      res.end(
        JSON.stringify({
          code: "WIDGET_NOT_FOUND",
          message: `Widget ${id} not found`,
        })
      );
      return;
    }

    res.writeHead(200);
    res.end(JSON.stringify(widget));
  } catch (error) {
    context.clients.logger.error(error, "Error fetching widget");
    res.writeHead(500);
    res.end(JSON.stringify({ error: "Internal server error" }));
  }
}
```

Create a handler for each operation (query/mutation in YARPC, endpoint in REST):

```typescript
// src/http/server.ts
import http from "http";
import type { AppContext } from "../app/context.ts";
import { handleGetWidget } from "./handlers.ts";

export function createHttpServer(context: AppContext): http.Server {
  return http.createServer(async (req, res) => {
    const url = new URL(req.url || "", `http://${req.headers.host}`);

    try {
      if (url.pathname === "/queries/getWidget" && req.method === "GET") {
        await handleGetWidget(req, res, context);
      } else {
        res.writeHead(404);
        res.end(JSON.stringify({ error: "Not found" }));
      }
    } catch (error) {
      context.clients.logger.error(error, "Unhandled HTTP error");
      res.writeHead(500);
      res.end(JSON.stringify({ error: "Internal server error" }));
    }
  });
}
```

## Server Lifecycle

The main entry point manages server and context lifecycle:

```typescript
// src/index.ts
import { resolveConfig } from "./app/config.ts";
import { createAppContext } from "./app/context.ts";
import { createHttpServer } from "./http/server.ts";

async function main() {
  const config = await resolveConfig();
  const context = await createAppContext(config);

  try {
    await context.start();

    const server = createHttpServer(context);
    const port = config.server.port;
    const host = config.server.host;

    server.listen(port, host, () => {
      context.clients.logger.info(
        { host, port },
        "HTTP server listening"
      );
    });

    // Graceful shutdown
    const shutdown = async () => {
      context.clients.logger.info("Shutting down");
      server.close(async () => {
        await context.stop();
        process.exit(0);
      });
    };

    process.on("SIGTERM", shutdown);
    process.on("SIGINT", shutdown);
  } catch (error) {
    console.error("Fatal error:", error);
    process.exit(1);
  }
}

main();
```

## Run locally

A minimal, copy-paste example to run the service locally using the provided `createAppContext` and `createHttpServer` helpers. Add these `scripts` to `package.json` for convenience:

```json
{
  "scripts": {
    "dev": "ts-node --esm src/index.ts",
    "build": "tsup src/index.ts",
    "start": "node dist/index.js"
  }
}
```

Run locally (example):

```bash
# install deps
npm install

# run in dev mode (requires ts-node / dev deps)
npm run dev

# or build + start
npm run build
npm start
```

Tips:
- Provide runtime configuration via environment variables or a `.env` file (see `runtime-di.md` for `resolveConfig()` usage).
- To test DB-backed flows locally, run a local Postgres instance (Docker) and set `POSTGRES_URL` accordingly.

## See Also

- `runtime-di.md`: AppContext, AppConfig, dependency injection patterns
- `database.md`: Store patterns, persistence, codecs, timestamps
- `http.md`: HTTP APIs, YARPC, OpenAPI, REST
- `testing.md`: TestContext, integration testing, containers, mocks
