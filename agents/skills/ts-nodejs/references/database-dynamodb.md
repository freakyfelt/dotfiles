# DynamoDB Database Reference

Store patterns and document persistence with DynamoDB.

## Timestamps

```typescript
export type ISO8601Timestamp = string; // "2026-03-20T12:34:56.789Z"

export interface Widget {
  id: string;
  userId: string;
  status: "active" | "disabled";
  name: string;
  createdAt: ISO8601Timestamp;
  updatedAt: ISO8601Timestamp;
}
```

## Key Design

Use composite keys for access patterns:

```typescript
interface WidgetDocument extends Widget {
  pk: string;  // WIDGET#{id} - partition key
  sk: string;  // WIDGET#{userId} - sort key for user access pattern
  _schema: "20251116";  // schema version for migrations
}
```

## Store Implementation

```typescript
import type { DynamoDBDocumentClient } from "@aws-sdk/lib-dynamodb";

type WidgetIdentifier = Pick<Widget, "id" | "userId">;

const WidgetCodec = {
  encode(widget: Widget): WidgetDocument {
    return {
      pk: `WIDGET#${widget.id}`,
      sk: `WIDGET#${widget.userId}`,
      _schema: "20251116",
      ...widget,
    };
  },
  decode(doc: WidgetDocument): Widget {
    return {
      id: doc.id,
      userId: doc.userId,
      status: doc.status,
      name: doc.name,
      createdAt: doc.createdAt,
      updatedAt: doc.updatedAt,
    };
  },
};

export class WidgetStore {
  private tableName = "widgets";

  constructor(private clients: Pick<AppClients, "dynamodb">) {}

  async create(input: Omit<Widget, "id" | "createdAt" | "updatedAt">): Promise<Widget> {
    const id = generateId("w");
    const now = new Date().toISOString();

    const widget: Widget = { id, ...input, createdAt: now, updatedAt: now };

    await this.clients.dynamodb.put({
      TableName: this.tableName,
      Item: WidgetCodec.encode(widget),
    });

    return widget;
  }

  async getById(identifier: WidgetIdentifier): Promise<Widget | null> {
    const result = await this.clients.dynamodb.get({
      TableName: this.tableName,
      Key: { pk: `WIDGET#${identifier.id}`, sk: `WIDGET#${identifier.userId}` },
    });

    return result.Item ? WidgetCodec.decode(result.Item as WidgetDocument) : null;
  }

  async listByUserId(userId: string): Promise<Widget[]> {
    const result = await this.clients.dynamodb.query({
      TableName: this.tableName,
      IndexName: "byUser",
      KeyConditionExpression: "sk = :userId",
      ExpressionAttributeValues: { ":userId": `WIDGET#${userId}` },
      ScanIndexForward: false,
    });

    return ((result.Items as WidgetDocument[]) ?? []).map(WidgetCodec.decode);
  }

  async update(
    identifier: WidgetIdentifier,
    input: Partial<Omit<Widget, "id" | "createdAt">>
  ): Promise<Widget | null> {
    const existing = await this.getById(identifier);
    if (!existing) return null;

    const now = new Date().toISOString();
    const updateFields = Object.keys(input).filter(
      (key) => input[key as keyof typeof input] !== undefined
    );

    if (updateFields.length === 0) return existing;

    const setClauses: string[] = [];
    const exprValues: Record<string, unknown> = {};

    updateFields.forEach((field, i) => {
      setClauses.push(`#f${i} = :v${i}`);
      exprValues[`:v${i}`] = (input as any)[field];
    });

    setClauses.push("#updatedAt = :updatedAt");
    exprValues[":updatedAt"] = now;

    const exprNames: Record<string, string> = {};
    updateFields.forEach((field, i) => { exprNames[`#f${i}`] = field; });
    exprNames["#updatedAt"] = "updatedAt";

    const result = await this.clients.dynamodb.update({
      TableName: this.tableName,
      Key: { pk: `WIDGET#${identifier.id}`, sk: `WIDGET#${identifier.userId}` },
      UpdateExpression: `SET ${setClauses.join(", ")}`,
      ExpressionAttributeValues: exprValues,
      ExpressionAttributeNames: exprNames,
      ReturnValues: "ALL_NEW",
    });

    return WidgetCodec.decode(result.Attributes as WidgetDocument);
  }

  async delete(identifier: WidgetIdentifier): Promise<void> {
    await this.clients.dynamodb.delete({
      TableName: this.tableName,
      Key: { pk: `WIDGET#${identifier.id}`, sk: `WIDGET#${identifier.userId}` },
    });
  }
}
```

## Best Practices

1. **One store per domain entity**
2. **Use codecs** for storage ↔ domain conversion
3. **Partition key design** - use entity type and ID (e.g., `WIDGET#{id}`)
4. **Schema versioning** - include `_schema` field for migrations
5. **Denormalization** - store related data together
6. **Understand access patterns** - structure keys accordingly
7. **Return null** for not-found, throw for errors

## When NOT to Use DynamoDB

- **Complex queries** - PostgreSQL handles joins/aggregations better
- **Relational data** - Use PostgreSQL for normalized schemas
- **Full-text search** - Use PostgreSQL + pgvector or Elasticsearch
