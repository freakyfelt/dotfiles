# HTTP APIs: REST & YARPC

This guide covers HTTP API design patterns, OpenAPI 3.1 specifications, and YARPC (Yet Another RPC) for structured operation-based APIs.

## Overview

Two primary patterns for HTTP APIs:

1. **YARPC**: Operation-focused (queries/mutations) compiled to OAS 3.1
2. **REST**: Resource-based with standard HTTP verbs

Choose based on your needs:
- **YARPC**: Clear operation contracts, reduced bikeshedding (PUT vs POST), strong tooling support
- **REST**: Familiar patterns, simpler for CRUD-heavy APIs, standard HTTP semantics

## YARPC: Operation-Based APIs

YARPC specs define operations (queries and mutations) that compile to OpenAPI 3.1. This separates business intent from HTTP semantics.

### Spec Structure

```yaml
# yarpc.yaml
openapi: 3.1.0
info:
  title: Widget API
  version: "{VERSION}"
  description: API for managing widgets

servers:
  - url: http://localhost:3000
    description: Local development
  - url: https://api.example.com
    description: Production

components:
  schemas:
    Widget:
      type: object
      properties:
        id:
          type: string
        userId:
          type: string
        status:
          enum: [active, disabled]
        name:
          type: string
        createdAt:
          type: string
          format: date-time
        updatedAt:
          type: string
          format: date-time
      required: [id, userId, status, name, createdAt, updatedAt]

    CreateWidgetInput:
      type: object
      properties:
        userId:
          type: string
        status:
          enum: [active, disabled]
        name:
          type: string
      required: [userId, status, name]

    WidgetNotFound:
      type: object
      properties:
        code:
          type: string
          const: WIDGET_NOT_FOUND
        message:
          type: string
      required: [code, message]

  responses:
    WidgetNotFound:
      description: Widget not found
      content:
        application/json:
          schema:
            $ref: "#/components/schemas/WidgetNotFound"

  # YARPC custom extension: operation metadata
  operations:
    queries:
      getWidget:
        summary: Retrieve a single widget
        parameters:
          - name: id
            in: query
            schema:
              type: string
            required: true
        responses:
          "200":
            description: Widget found
            content:
              application/json:
                schema:
                  $ref: "#/components/schemas/Widget"
          "404":
            $ref: "#/components/responses/WidgetNotFound"

      listWidgetsByUser:
        summary: List all widgets for a user
        parameters:
          - name: userId
            in: query
            schema:
              type: string
            required: true
          - name: limit
            in: query
            schema:
              type: integer
              default: 20
          - name: offset
            in: query
            schema:
              type: integer
              default: 0
        responses:
          "200":
            description: List of widgets
            content:
              application/json:
                schema:
                  type: array
                  items:
                    $ref: "#/components/schemas/Widget"

    mutations:
      createWidget:
        summary: Create a new widget
        requestBody:
          required: true
          content:
            application/json:
              schema:
                $ref: "#/components/schemas/CreateWidgetInput"
        responses:
          "200":
            description: Widget created
            content:
              application/json:
                schema:
                  $ref: "#/components/schemas/Widget"

      updateWidget:
        summary: Update an existing widget
        parameters:
          - name: id
            in: query
            schema:
              type: string
            required: true
        requestBody:
          required: true
          content:
            application/json:
              schema:
                type: object
                properties:
                  status:
                    enum: [active, disabled]
                  name:
                    type: string
        responses:
          "200":
            description: Widget updated
            content:
              application/json:
                schema:
                  $ref: "#/components/schemas/Widget"
          "404":
            $ref: "#/components/responses/WidgetNotFound"

      deleteWidget:
        summary: Delete a widget
        parameters:
          - name: id
            in: query
            schema:
              type: string
            required: true
        responses:
          "204":
            description: Widget deleted
          "404":
            $ref: "#/components/responses/WidgetNotFound"
```

### YARPC CLI Transformation

Use `@freakyfelt/yarpc-cli` to transform YARPC specs into standard OAS 3.1:

```bash
# Generate OpenAPI spec
yarpc-cli --input yarpc.yaml --output openapi.yaml --format yaml
```

Add to package.json:

```json
{
  "scripts": {
    "build:spec": "yarpc-cli --input yarpc.yaml --output openapi.yaml --format yaml"
  }
}
```

The CLI:
- Moves queries to `GET /queries/{operationId}` with query parameters
- Moves mutations to `POST /mutations/{operationId}` with request body
- Preserves schema, response, and error definitions
- Outputs standard OAS 3.1 for use with code generators and documentation tools

### Serving YARPC APIs

Build HTTP handlers that map to service operations:

```typescript
// src/http/handlers.ts
import type { IncomingMessage, ServerResponse } from "http";
import type { AppContext } from "../app/context.ts";

export async function handleGetWidget(
  req: IncomingMessage,
  res: ServerResponse,
  context: AppContext
): Promise<void> {
  // Parse query parameters
  const url = new URL(req.url || "", `http://${req.headers.host}`);
  const id = url.searchParams.get("id");

  if (!id) {
    res.writeHead(400, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ error: "Missing id parameter" }));
    return;
  }

  try {
    const widget = await context.services.widgets.getWidget(id);

    if (!widget) {
      res.writeHead(404, { "Content-Type": "application/json" });
      res.end(
        JSON.stringify({
          code: "WIDGET_NOT_FOUND",
          message: `Widget ${id} not found`,
        })
      );
      return;
    }

    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify(widget));
  } catch (error) {
    context.clients.logger.error(error, "Error fetching widget");
    res.writeHead(500, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ error: "Internal server error" }));
  }
}

export async function handleCreateWidget(
  req: IncomingMessage,
  res: ServerResponse,
  context: AppContext
): Promise<void> {
  // Parse request body
  let body = "";
  for await (const chunk of req) {
    body += chunk.toString();
  }

  const input = JSON.parse(body);

  try {
    const widget = await context.services.widgets.createWidget(input);

    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify(widget));
  } catch (error) {
    context.clients.logger.error(error, "Error creating widget");
    res.writeHead(500, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ error: "Internal server error" }));
  }
}
```

### HTTP Server Setup

```typescript
// src/http/server.ts
import http from "http";
import type { AppContext } from "../app/context.ts";
import { handleGetWidget, handleCreateWidget } from "./handlers.ts";

export function createHttpServer(context: AppContext): http.Server {
  const server = http.createServer(async (req, res) => {
    const url = new URL(req.url || "", `http://${req.headers.host}`);

    // Route to handlers based on path and method
    if (url.pathname === "/queries/getWidget" && req.method === "GET") {
      await handleGetWidget(req, res, context);
    } else if (url.pathname === "/mutations/createWidget" && req.method === "POST") {
      await handleCreateWidget(req, res, context);
    } else {
      res.writeHead(404, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ error: "Not found" }));
    }
  });

  return server;
}
```

### YARPC Benefits

- **Clear semantics**: Queries are reads; mutations are writes
- **No bikeshedding**: No debating PUT vs POST or resource naming
- **Strong tooling**: OpenAPI tooling works on generated specs
- **Versioning**: Easy to add operation versions without path proliferation
- **API documentation**: Auto-generated from schema

## REST: Resource-Based APIs

For simpler CRUD-heavy APIs, traditional REST is appropriate:

```yaml
# openapi.yaml (REST style)
openapi: 3.1.0
info:
  title: Widget API
  version: "{VERSION}"

paths:
  /widgets:
    get:
      summary: List all widgets
      parameters:
        - name: userId
          in: query
          schema:
            type: string
      responses:
        "200":
          description: List of widgets
          content:
            application/json:
              schema:
                type: array
                items:
                  $ref: "#/components/schemas/Widget"

    post:
      summary: Create a widget
      requestBody:
        required: true
        content:
          application/json:
            schema:
              $ref: "#/components/schemas/CreateWidgetInput"
      responses:
        "201":
          description: Widget created
          content:
            application/json:
              schema:
                $ref: "#/components/schemas/Widget"

  /widgets/{id}:
    get:
      summary: Get a widget by ID
      parameters:
        - name: id
          in: path
          required: true
          schema:
            type: string
      responses:
        "200":
          description: Widget found
          content:
            application/json:
              schema:
                $ref: "#/components/schemas/Widget"
        "404":
          description: Widget not found

    put:
      summary: Update a widget
      parameters:
        - name: id
          in: path
          required: true
          schema:
            type: string
      requestBody:
        required: true
        content:
          application/json:
            schema:
              type: object
              properties:
                status:
                  enum: [active, disabled]
                name:
                  type: string
      responses:
        "200":
          description: Widget updated
          content:
            application/json:
              schema:
                $ref: "#/components/schemas/Widget"
        "404":
          description: Widget not found

    delete:
      summary: Delete a widget
      parameters:
        - name: id
          in: path
          required: true
          schema:
            type: string
      responses:
        "204":
          description: Widget deleted
        "404":
          description: Widget not found
```

Implement with standard HTTP verbs and resource paths.

## OpenAPI Documentation

Generate interactive API documentation from specs:

```bash
# Using swagger-ui (static documentation)
npm install --save-dev swagger-ui-express

# Or use OpenAPI online viewer
# https://editor.swagger.io/ → File → Import URL → https://your-api.com/openapi.yaml
```

Serve specs:

```typescript
// src/http/server.ts
import swaggerUi from "swagger-ui-express";
import YAML from "yaml";
import fs from "fs";

const openApiSpec = YAML.parse(fs.readFileSync("./openapi.yaml", "utf8"));

server.use("/api-docs", swaggerUi.serve, swaggerUi.setup(openApiSpec));
```

## Choosing Between YARPC and REST

| Aspect | YARPC | REST |
|--------|-------|------|
| **Model** | Operations (queries/mutations) | Resources (CRUD) |
| **Best for** | Complex business operations, mixed read/write | Simple CRUD, RESTful services |
| **HTTP methods** | GET (queries), POST (mutations) | GET, POST, PUT, DELETE |
| **Routing** | `/queries/{op}`, `/mutations/{op}` | `/resources/{id}` |
| **Versioning** | Operation-level | Path-level (`/v2/...`) |
| **Complexity** | Slight build step (YARPC CLI) | None; just HTTP verbs |
| **Familiarity** | Less common (requires explanation) | Very familiar |

**Recommendation**: Use YARPC for services with complex, business-domain-focused operations. Use REST for simple CRUD layers or when team familiarity is higher.

## Validation & Error Handling

Validate inputs against schema and return standard errors:

```typescript
// src/http/validation.ts
import Ajv from "ajv";
import type { JTDSchemaType } from "ajv/dist/types.js";

const ajv = new Ajv();

type CreateWidgetInputSchema = {
  userId: string;
  status: "active" | "disabled";
  name: string;
};

const createWidgetSchema: JTDSchemaType<CreateWidgetInputSchema> = {
  properties: {
    userId: { type: "string" },
    status: { enum: ["active", "disabled"] },
    name: { type: "string" },
  },
};

const validate = ajv.compile(createWidgetSchema);

export function validateCreateWidgetInput(
  data: unknown
): { valid: false; error: string } | { valid: true; data: CreateWidgetInputSchema } {
  if (validate(data)) {
    return { valid: true, data };
  }
  return { valid: false, error: validate.errorsText() };
}
```

## See Also

- `runtime-di.md`: Application context and dependency injection
- `testing.md`: Testing HTTP handlers and API contracts
- `database.md`: Persistence layer for API data
