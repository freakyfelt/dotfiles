# HTTP APIs Reference

Fastify server setup, REST, and YARPC patterns.

## Fastify Server

```typescript
import Fastify from "fastify";

export function createHttpServer(context: AppContext) {
  const fastify = Fastify({ logger: true });

  fastify.get<{ Querystring: { id: string } }>(
    "/queries/getWidget",
    {
      schema: {
        querystring: {
          type: "object",
          properties: { id: { type: "string" } },
          required: ["id"],
        },
      },
    },
    async (request, reply) => {
      const widget = await context.services.widgets.getWidget(request.query.id);
      if (!widget) {
        return reply.code(404).send({
          code: "WIDGET_NOT_FOUND",
          message: `Widget ${request.query.id} not found`,
        });
      }
      return widget;
    }
  );

  fastify.post<{ Body: { userId: string; status: string; name: string } }>(
    "/mutations/createWidget",
    {
      schema: {
        body: {
          type: "object",
          properties: {
            userId: { type: "string" },
            status: { enum: ["active", "disabled"] },
            name: { type: "string" },
          },
          required: ["userId", "status", "name"],
        },
      },
    },
    async (request, reply) => {
      const widget = await context.services.widgets.createWidget(request.body);
      return reply.code(200).send(widget);
    }
  );

  return fastify;
}
```

## API Patterns

### YARPC (Operation-Based)
- Queries: `GET /queries/{operationId}`
- Mutations: `POST /mutations/{operationId}`
- Focus on business operations

### REST (Resource-Based)
- `GET /resources` - list
- `GET /resources/{id}` - get
- `POST /resources` - create
- `PUT /resources/{id}` - update
- `DELETE /resources/{id}` - delete

## OpenAPI/YARPC Spec

```yaml
openapi: 3.1.0
info:
  title: Widget API
  version: "{VERSION}"

components:
  schemas:
    Widget:
      type: object
      properties:
        id: { type: string }
        userId: { type: string }
        status: { type: string }
        name: { type: string }
        createdAt: { type: string, format: date-time }

paths:
  /queries/getWidget:
    get:
      operationId: getWidget
      parameters:
        - name: id
          in: query
          required: true
          schema: { type: string }
      responses:
        "200":
          content:
            application/json:
              schema:
                $ref: "#/components/schemas/Widget"

  /mutations/createWidget:
    post:
      operationId: createWidget
      requestBody:
        content:
          application/json:
            schema:
              type: object
              properties:
                userId: { type: string }
                status: { type: string }
                name: { type: string }
      responses:
        "200":
          content:
            application/json:
              schema:
                $ref: "#/components/schemas/Widget"
```

## Error Handling

### Response Format
```typescript
{ "code": "WIDGET_NOT_FOUND", "message": "Widget abc123 not found" }
```

### Status Codes
| Code | Use |
|------|-----|
| 200 | Success |
| 201 | Created |
| 400 | Bad Request |
| 404 | Not Found |
| 500 | Internal Error |

## Health Check Endpoint

```typescript
if (url.pathname === "/health" && req.method === "GET") {
  res.writeHead(200);
  res.end(JSON.stringify({ status: "healthy" }));
}
```

## Troubleshooting

| Issue | Solution |
|-------|----------|
| 404 on route | Check Fastify route registration order |
| Request body undefined | Add schema validation or use `request.body` |
| CORS errors | Install `@fastify/cors` and configure |
| Slow requests | Check logger level, add request timeout |
