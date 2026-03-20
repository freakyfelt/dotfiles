# PostgreSQL Database Reference

Store patterns, Knex.js queries, and SQL persistence.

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

## Store Implementation with Knex

```typescript
interface WidgetRow {
  id: string;
  user_id: string;
  status: string;
  created_at: string;
  updated_at: string;
}

const WidgetCodec = {
  encode(widget: Widget): Omit<WidgetRow, "id"> {
    return {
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
      status: row.status as Widget["status"],
      name: row.name,
      createdAt: row.created_at,
      updatedAt: row.updated_at,
    };
  },
};

export class WidgetStore {
  constructor(private clients: Pick<AppClients, "knex">) {}

  async create(input: Omit<Widget, "id" | "createdAt" | "updatedAt">): Promise<Widget> {
    const id = generateId("w");
    const now = new Date().toISOString();

    const result = await this.clients.knex("widgets")
      .insert({ id, ...WidgetCodec.encode({ ...input, id, createdAt: now, updatedAt: now }) })
      .returning("*");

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
    return results.map(WidgetCodec.decode);
  }

  async update(id: string, input: Partial<Widget>): Promise<Widget | null> {
    const existing = await this.getById(id);
    if (!existing) return null;

    const now = new Date().toISOString();
    const updateData: Record<string, unknown> = { updated_at: now };
    
    if (input.status !== undefined) updateData.status = input.status;
    if (input.name !== undefined) updateData.name = input.name;

    const result = await this.clients.knex("widgets")
      .where("id", id)
      .update(updateData)
      .returning("*");

    return result ? WidgetCodec.decode(result[0]) : null;
  }

  async delete(id: string): Promise<void> {
    await this.clients.knex("widgets").where("id", id).delete();
  }
}
```

## Query Patterns

### Multiple Conditions
```typescript
knex("widgets")
  .where("user_id", userId)
  .andWhere("status", "active")
  .orderBy("created_at", "desc");
```

### Joins
```typescript
knex("widgets")
  .select("w.*", "u.name as user_name")
  .join("users as u", "w.user_id", "u.id")
  .where("w.user_id", userId);
```

### Aggregation
```typescript
knex("widgets")
  .select("status")
  .count("* as count")
  .groupBy("status");
```

### Bulk Insert
```typescript
knex("widgets").insert([
  { id: "w1", user_id: "u1", name: "Widget 1", status: "active", created_at: now, updated_at: now },
]);
```

## Schema Migration

```typescript
export async function up(knex: Knex): Promise<void> {
  return knex.schema.createTable("widgets", (table) => {
    table.string("id", 20).primary();
    table.string("user_id", 20).notNullable();
    table.string("status", 20).notNullable().defaultTo("active");
    table.text("name").notNullable();
    table.timestamp("created_at").notNullable();
    table.timestamp("updated_at").notNullable();
    
    table.check(`status IN ('active', 'disabled')`);
    table.index("user_id", "idx_widgets_user_id");
    table.index("created_at", "idx_widgets_created_at");
  });
}

export async function down(knex: Knex): Promise<void> {
  return knex.schema.dropTable("widgets");
}
```

## Transactions

```typescript
async getById(id: string, trx?: Knex.Transaction): Promise<Widget | null> {
  const query = (trx ?? this.clients.knex)("widgets")
    .select("*")
    .where("id", id)
    .first();
  return query ? WidgetCodec.decode(query) : null;
}
```

## Best Practices

1. **One store per domain entity**
2. **Use codecs** for storage ↔ domain conversion
3. **Parameterized queries** - prevents SQL injection (automatic with Knex)
4. **Always maintain createdAt/updatedAt**
5. **Return null** for not-found, throw for errors
6. **Explicit field selection** - select only needed columns

## When NOT to Use PostgreSQL

- **Very high write throughput** - Consider DynamoDB for simple key-value
- **Massive datasets** - Consider data warehousing solutions
- **Simple caching** - Use Redis instead
