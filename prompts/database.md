# Database & Persistence Guide for TypeScript Node.js Runtime Projects

This guide covers database store implementations and persistence patterns for both relational (SQL) and document-based storage.

## Core Concepts

### Domain Types & Timestamps

All timestamps in domain types use the `ISO8601Timestamp` type alias:

```typescript
export type ISO8601Timestamp = string; // ISO 8601 format: "2025-11-16T12:34:56.789Z"

export interface Widget {
  id: string;
  userId: string;
  status: "active" | "disabled";
  name: string;
  createdAt: ISO8601Timestamp;
  updatedAt: ISO8601Timestamp;
}
```

### Storage Mapping & Codecs

Different persistence layers store data differently; stores define **codecs** to handle conversion between storage and domain representations:

**PostgreSQL**: Database `TIMESTAMP` → ISO string in domain objects
```typescript
// Codec: convert between storage and domain
export const WidgetCodec = {
  encode(widget: Widget): PostgresRow {
    return {
      ...widget,
      created_at: widget.createdAt,
      updated_at: widget.updatedAt,
    };
  },
  decode(row: PostgresRow): Widget {
    return {
      ...row,
      createdAt: row.created_at.toISOString(),
      updatedAt: row.updated_at.toISOString(),
    };
  },
};
```

**DynamoDB**: Store ISO strings directly
```typescript
export const WidgetCodec = {
  encode(widget: Widget): WidgetDocument {
    return {
      pk: `WIDGET#${widget.id}`,
      sk: `WIDGET#${widget.userId}`,
      ...widget,
      createdAt: widget.createdAt,
      updatedAt: widget.updatedAt,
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
```

Use codecs at store boundaries: apply `encode()` before persistence, `decode()` after retrieval.

---

## SQL Stores (PostgreSQL)

SQL stores persist relational data with strong schema enforcement. Use Knex.js for safe, parameterized query generation.

### Store Implementation with Knex.js

```typescript
// src/stores/widget-store.ts
import type { Knex } from "knex";

export interface Widget {
  id: string;
  userId: string;
  status: "active" | "disabled";
  name: string;
  createdAt: ISO8601Timestamp;
  updatedAt: ISO8601Timestamp;
}

export type WidgetCreateInput = Omit<Widget, "id" | "createdAt" | "updatedAt">;
export type WidgetUpdateInput = Partial<Omit<Widget, "id" | "createdAt">>;

// Storage representation
interface WidgetRow {
  id: string;
  user_id: string;
  status: "active" | "disabled";
  name: string;
  created_at: string;
  updated_at: string;
}

// Codec: convert between storage and domain representation
const WidgetCodec = {
  encode(widget: Widget): Omit<WidgetRow, "id"> & { id?: string } {
    return {
      id: widget.id,
      user_id: widget.userId,
      status: widget.status,
      name: widget.name,
      created_at: widget.createdAt,
      updated_at: widget.updatedAt,
    };
  },
  decode(row: WidgetRow): Widget {
    return {
      id: row.id,
      userId: row.user_id,
      status: row.status,
      name: row.name,
      createdAt: row.created_at,
      updatedAt: row.updated_at,
    };
  },
};

type ClientDeps = Pick<AppClients, "knex">;

export class WidgetStore {
  constructor(private clients: ClientDeps) {}

  async create(input: WidgetCreateInput): Promise<Widget> {
    const id = generateId("w");
    const now = new Date().toISOString();

    const result = await this.clients.knex("widgets")
      .insert({
        id,
        user_id: input.userId,
        status: input.status,
        name: input.name,
        created_at: now,
        updated_at: now,
      })
      .returning(["id", "user_id", "status", "name", "created_at", "updated_at"]);

    return WidgetCodec.decode(result[0]);
  }

  async getById(id: string): Promise<Widget | null> {
    const result = await this.clients.knex("widgets")
      .select("id", "user_id", "status", "name", "created_at", "updated_at")
      .where("id", id)
      .first();

    return result ? WidgetCodec.decode(result) : null;
  }

  async listByUserId(userId: string): Promise<Widget[]> {
    const results = await this.clients.knex("widgets")
      .select("id", "user_id", "status", "name", "created_at", "updated_at")
      .where("user_id", userId)
      .orderBy("created_at", "desc");

    return results.map((row) => WidgetCodec.decode(row));
  }

  async update(id: string, input: WidgetUpdateInput): Promise<Widget | null> {
    const existing = await this.getById(id);
    if (!existing) return null;

    const now = new Date().toISOString();

    const updateData: Record<string, unknown> = { updated_at: now };
    if (input.status !== undefined) {
      updateData.status = input.status;
    }
    if (input.name !== undefined) {
      updateData.name = input.name;
    }

    const result = await this.clients.knex("widgets")
      .where("id", id)
      .update(updateData)
      .returning(["id", "user_id", "status", "name", "created_at", "updated_at"]);

    return WidgetCodec.decode(result[0]);
  }

  async delete(id: string): Promise<void> {
    await this.clients.knex("widgets")
      .where("id", id)
      .delete();
  }
}
```

### Query Patterns with Knex.js

**Multiple conditions:**
```typescript
await knex("widgets")
  .select("*")
  .where("user_id", userId)
  .andWhere("status", "active")
  .orderBy("created_at", "desc");
```

**Joins:**
```typescript
await knex("widgets")
  .select("widgets.*", "users.name as user_name")
  .join("users", "widgets.user_id", "users.id")
  .where("widgets.user_id", userId);
```

**Aggregation:**
```typescript
await knex("widgets")
  .select("status")
  .count("* as count")
  .groupBy("status");
```

**Bulk insert:**
```typescript
await knex("widgets").insert([
  { id: "w1", user_id: "u1", name: "Widget 1", status: "active", created_at: now, updated_at: now },
  { id: "w2", user_id: "u2", name: "Widget 2", status: "active", created_at: now, updated_at: now },
]);
```

**Raw queries (when needed):**
```typescript
await knex.raw(
  "UPDATE widgets SET updated_at = ? WHERE created_at < ?",
  [now, cutoffDate]
);
```

### SQL Schema Design

Define schema in migrations using Knex schema builder:

```typescript
// migrations/001_create_widgets_table.ts
import type { Knex } from "knex";

export async function up(knex: Knex): Promise<void> {
  return knex.schema.createTable("widgets", (table) => {
    table.string("id", 20).primary();
    table.string("user_id", 20).notNullable();
    table.string("status", 20).notNullable().defaultTo("active");
    table.text("name").notNullable();
    table.timestamp("created_at").notNullable();
    table.timestamp("updated_at").notNullable();
    
    // Constraints
    table.check(`status IN ('active', 'disabled')`);
    table.foreign("user_id").references("users.id");
    
    // Indexes
    table.index("user_id", "idx_widgets_user_id");
    table.index("created_at", "idx_widgets_created_at");
  });
}

export async function down(knex: Knex): Promise<void> {
  return knex.schema.dropTable("widgets");
}
```

Alter existing tables:

```typescript
// migrations/002_add_widget_description.ts
import type { Knex } from "knex";

export async function up(knex: Knex): Promise<void> {
  return knex.schema.alterTable("widgets", (table) => {
    table.text("description").nullable();
  });
}

export async function down(knex: Knex): Promise<void> {
  return knex.schema.alterTable("widgets", (table) => {
    table.dropColumn("description");
  });
}
```

### Running Migrations

Knex provides CLI commands for migration management:

```bash
# Run pending migrations
npx knex migrate:latest

# Rollback last batch
npx knex migrate:rollback

# Rollback all migrations
npx knex migrate:rollback --all

# Create a new migration file
npx knex migrate:make migration_name
```

Add to package.json:

```json
{
  "scripts": {
    "db:migrate": "knex migrate:latest",
    "db:rollback": "knex migrate:rollback",
    "db:migrate:make": "knex migrate:make"
  }
}
```

---

## Document Stores (DynamoDB, Fireproof)

Document stores persist unstructured or semi-structured data without enforced schemas.

### DynamoDB Store

For NoSQL document storage with partition/sort keys:

```typescript
// src/stores/widget-store.ts (DynamoDB variant)
import type { DynamoDBDocumentClient } from "@aws-sdk/lib-dynamodb";

interface Widget {
  id: string;
  userId: string;
  status: "active" | "disabled";
  name: string;
  createdAt: ISO8601Timestamp;
  updatedAt: ISO8601Timestamp;
}

// Storage representation (include schema version for migrations)
interface WidgetDocument extends Widget {
  pk: string; // WIDGET#{id} - partition key
  sk: string; // WIDGET#{userId} - sort key for user access pattern
  _schema: "20251116";
}

// Identifier for DynamoDB key composition
type WidgetIdentifier = Pick<Widget, "id" | "userId">;

export type CreateWidgetInput = Omit<Widget, "id" | "createdAt" | "updatedAt">;

// Codec: convert between domain and storage representation
const WidgetCodec = {
  encode(widget: Widget): WidgetDocument {
    return {
      pk: `WIDGET#${widget.id}`,
      sk: `WIDGET#${widget.userId}`,
      id: widget.id,
      userId: widget.userId,
      status: widget.status,
      name: widget.name,
      createdAt: widget.createdAt,
      updatedAt: widget.updatedAt,
      _schema: "20251116",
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

type ClientDeps = Pick<AppClients, "dynamodb">;

export class WidgetStore {
  private tableName = "widgets";

  constructor(private clients: ClientDeps) {}

  async create(input: CreateWidgetInput): Promise<Widget> {
    const id = generateId("w");
    const now = new Date().toISOString();

    const widget: Widget = {
      id,
      ...input,
      createdAt: now,
      updatedAt: now,
    };

    const doc = WidgetCodec.encode(widget);

    await this.clients.dynamodb.put({
      TableName: this.tableName,
      Item: doc,
    });

    return widget;
  }

  async getByIdAndUserId(identifier: WidgetIdentifier): Promise<Widget | null> {
    const result = await this.clients.dynamodb.get({
      TableName: this.tableName,
      Key: { pk: `WIDGET#${identifier.id}`, sk: `WIDGET#${identifier.userId}` },
    });

    if (!result.Item) return null;
    return WidgetCodec.decode(result.Item as WidgetDocument);
  }

  async listByUserId(userId: string): Promise<Widget[]> {
    const result = await this.clients.dynamodb.query({
      TableName: this.tableName,
      IndexName: "byUser",
      KeyConditionExpression: "sk = :userId",
      ExpressionAttributeValues: {
        ":userId": `WIDGET#${userId}`,
      },
      ScanIndexForward: false,
    });

    return ((result.Items as WidgetDocument[]) ?? []).map((doc) =>
      WidgetCodec.decode(doc)
    );
  }
</parameter>

  async update(
    identifier: WidgetIdentifier,
    input: Partial<Omit<Widget, "id" | "createdAt">>
  ): Promise<Widget> {
    const now = new Date().toISOString();
    const updateFields = Object.keys(input).filter(
      (key) => input[key as keyof typeof input] !== undefined
    );

    if (updateFields.length === 0) {
      return this.getByIdAndUserId(identifier) as Promise<Widget>;
    }

    const setClauses: string[] = [];
    const expressionAttributeValues: Record<string, unknown> = {};

    updateFields.forEach((field, i) => {
      const placeholder = `:v${i}`;
      setClauses.push(`#f${i} = ${placeholder}`);
      expressionAttributeValues[placeholder] = (input as any)[field];
    });

    setClauses.push(`#updatedAt = :updatedAt`);
    expressionAttributeValues[":updatedAt"] = now;

    const expressionAttributeNames: Record<string, string> = {};
    updateFields.forEach((field, i) => {
      expressionAttributeNames[`#f${i}`] = field;
    });
    expressionAttributeNames[`#updatedAt`] = "updatedAt";

    const result = await this.clients.dynamodb.update({
      TableName: this.tableName,
      Key: { pk: `WIDGET#${identifier.id}`, sk: `WIDGET#${identifier.userId}` },
      UpdateExpression: `SET ${setClauses.join(", ")}`,
      ExpressionAttributeValues: expressionAttributeValues,
      ExpressionAttributeNames: expressionAttributeNames,
      ReturnValues: "ALL_NEW",
    });

    return WidgetCodec.decode(result.Attributes as WidgetDocument);
  }
</parameter>

  async delete(identifier: WidgetIdentifier): Promise<void> {
    await this.clients.dynamodb.delete({
      TableName: this.tableName,
      Key: { pk: `WIDGET#${identifier.id}`, sk: `WIDGET#${identifier.userId}` },
    });
  }
</parameter>

</parameter>
}
```

### Fireproof Store

For local-first, in-memory document storage:

```typescript
// src/stores/widget-store.ts (Fireproof variant)
import type { DocumentStore } from "@fireproof/core";

interface Widget {
  id: string;
  userId: string;
  status: "active" | "disabled";
  name: string;
  createdAt: ISO8601Timestamp;
  updatedAt: ISO8601Timestamp;
}

interface WidgetDocument extends Widget {
  _id: string;
  _type: "widget";
}

type ClientDeps = Pick<AppClients, "documentStore">;

export type CreateWidgetInput = Omit<Widget, "id" | "createdAt" | "updatedAt">;
export type WidgetIdentifier = Pick<Widget, "id">;

export class WidgetStore {
  constructor(private clients: ClientDeps) {}

  async create(input: CreateWidgetInput): Promise<Widget> {
    const widget: Widget = {
      id: generateId("w"),
      ...input,
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString(),
    };

    const doc: WidgetDocument = WidgetCodec.encode(widget);

    await this.clients.documentStore.put(doc);
    return widget;
  }

  async getById(identifier: WidgetIdentifier): Promise<Widget | null> {
    try {
      const doc = (await this.clients.documentStore.get(identifier.id)) as WidgetDocument;
      return WidgetCodec.decode(doc);
    } catch {
      return null;
    }
  }

  async listByUserId(userId: string): Promise<Widget[]> {
    const results = await this.clients.documentStore.query(
      (doc) => doc._type === "widget" && doc.userId === userId
    );
    return results.map((doc) => WidgetCodec.decode(doc as WidgetDocument));
  }

  async update(
    identifier: WidgetIdentifier,
    input: Partial<Omit<Widget, "id" | "createdAt">>
  ): Promise<Widget | null> {
    const doc = (await this.clients.documentStore.get(identifier.id)) as WidgetDocument;
    if (!doc) return null;

    const widget: Widget = {
      ...doc,
      ...input,
      id: doc.id,
      updatedAt: new Date().toISOString(),
    };

    const updated = WidgetCodec.encode(widget);
    await this.clients.documentStore.put(updated);
    return WidgetCodec.decode(updated);
  }

  async delete(identifier: WidgetIdentifier): Promise<void> {
    await this.clients.documentStore.remove(identifier.id);
  }
}

// Codec: convert between domain and storage representation
const WidgetCodec = {
  encode(widget: Widget): WidgetDocument {
    return {
      ...widget,
      _id: widget.id,
      _type: "widget",
    } as WidgetDocument;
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
```

---

## Store Design Best Practices

### General Principles

1. **One store per domain entity** - Keep stores focused on a single entity type
2. **Typed inputs/outputs** - Use explicit TypeScript types for all operations
3. **Dependency injection** - Inject database clients via constructor, never globals
4. **Consistent interface** - All stores provide `create()`, `getById()`, `list*()`, `update()`, `delete()`
5. **Error handling** - Return null for not-found, throw for logic errors
6. **Timestamp tracking** - Always maintain `createdAt` and `updatedAt` fields

### SQL-Specific Best Practices

1. **Parameterized queries** - Always use parameters to prevent SQL injection (automatic with Knex)
2. **Explicit field selection** - Select only needed columns, avoid `SELECT *`
3. **Eager loading** - Fetch relationships upfront, avoid N+1 queries
4. **Indexes** - Create indexes on frequently queried fields (user_id, timestamps)
5. **Constraints** - Use CHECK, FOREIGN KEY to enforce data integrity at the database level

### Document Store Best Practices

1. **Partition key design** - Use entity type and ID in keys (e.g., `WIDGET#{id}`)
2. **Schema versioning** - Include `_schema` field for tracking document structure migrations
3. **Denormalization** - Store related data together to avoid joins
4. **Query patterns** - Understand access patterns upfront; structure keys accordingly
5. **Transactions** - Be aware of transaction limitations in document stores

---

## Multi-Store Operations

When services coordinate multiple stores, declare dependencies explicitly:

```typescript
// src/services/widget-service.ts
export type StoreDeps = Pick<AppStores, "widgets" | "users">;

export class WidgetService {
  constructor(private stores: StoreDeps) {}

  async transferWidget(widgetId: string, toUserId: string): Promise<Widget> {
    // Verify target user exists
    const user = await this.stores.users.getById(toUserId);
    if (!user) throw new Error("User not found");

    // Update widget ownership
    return this.stores.widgets.update(widgetId, { userId: toUserId });
  }
}
```

Use `Pick<>` to make store dependencies explicit and testable.

### Transactions and Multi-Store Operations

For SQL stores using Knex.js, pass optional transaction objects to coordinate operations across stores:

```typescript
// src/services/widget-service.ts
export type StoreDeps = Pick<AppStores, "widgets" | "users">;

export class WidgetService {
  constructor(private stores: StoreDeps) {}

  async transferWidgetInTransaction(
    widgetId: string,
    toUserId: string,
    trx?: Knex.Transaction
  ): Promise<Widget> {
    // Verify target user exists (use transaction if provided)
    const user = await this.stores.users.getById(toUserId, trx);
    if (!user) throw new NotFoundError("User", toUserId);

    // Update widget ownership in same transaction
    return this.stores.widgets.update(widgetId, { userId: toUserId }, trx);
  }
}
```

Store methods may also accept an optional `trx` parameter (Knex.Transaction). If provided, all queries use that transaction; otherwise they use the default connection:

```typescript
// src/stores/widget-store.ts
export class WidgetStore {
  constructor(private clients: ClientDeps) {}

  async getById(id: string, trx?: Knex.Transaction): Promise<Widget | null> {
    const query = (trx ?? this.clients.knex)("widgets")
      .select("id", "user_id", "status", "name", "created_at", "updated_at")
      .where("id", id)
      .first();

    const result = await query;
    return result ? this.decode(result) : null;
  }

  async update(
    id: string,
    input: WidgetUpdateInput,
    trx?: Knex.Transaction
  ): Promise<Widget> {
    const now = new Date().toISOString();
    const updateData: Record<string, unknown> = { updated_at: now };
    
    if (input.status !== undefined) updateData.status = input.status;
    if (input.name !== undefined) updateData.name = input.name;

    const result = await (trx ?? this.clients.knex)("widgets")
      .where("id", id)
      .update(updateData)
      .returning(["id", "user_id", "status", "name", "created_at", "updated_at"]);

    return this.decode(result[0]);
  }
}
```

Document stores (DynamoDB, Fireproof) have limited transaction support; plan data access patterns accordingly.
