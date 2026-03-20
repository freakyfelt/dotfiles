# Database Persistence Reference

Store patterns, SQL queries, and data codecs for PostgreSQL.

## Timestamps

```typescript
export type ISO8601Timestamp = string; // "2026-03-20T12:34:56.789Z"

export interface Widget {
  id: string;
  createdAt: ISO8601Timestamp;
  updatedAt: ISO8601Timestamp;
}
```

## Store Interface Pattern

```typescript
export class WidgetStore {
  async create(input: WidgetCreateInput): Promise<Widget> { /* ... */ }
  async getById(id: string): Promise<Widget | null> { /* ... */ }
  async listByUserId(userId: string): Promise<Widget[]> { /* ... */ }
  async update(id: string, input: WidgetUpdateInput): Promise<Widget | null> { /* ... */ }
  async delete(id: string): Promise<void> { /* ... */ }
}
```

## PostgreSQL with Knex.js

See [references/database-postgres.md](references/database-postgres.md)

### Quick Reference

```typescript
// Codec for storage ↔ domain conversion
const WidgetCodec = {
  encode(widget: Widget): WidgetRow { /* ... */ },
  decode(row: WidgetRow): Widget { /* ... */ },
};

// Store with Knex
class WidgetStore {
  constructor(private clients: Pick<AppClients, "knex">) {}
}
```

## DynamoDB

See [references/database-dynamodb.md](references/database-dynamodb.md)

### Quick Reference

```typescript
// Key design
pk: WIDGET#{id}, sk: WIDGET#{userId}

// Store with DynamoDB
class WidgetStore {
  constructor(private clients: Pick<AppClients, "dynamodb">) {}
}
```

## Best Practices

1. **One store per domain entity**
2. **Use codecs** for storage ↔ domain conversion
3. **Parameterized queries** - prevents SQL injection
4. **Always maintain createdAt/updatedAt**
5. **Return null** for not-found, throw for errors
