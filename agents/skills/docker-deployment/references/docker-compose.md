# Docker Compose Reference

Local development environments with Docker Compose.

## Development Setup

```yaml
version: "3.9"
services:
  app:
    build:
      context: .
      dockerfile: Dockerfile.dev
    ports:
      - "3000:3000"
    environment:
      NODE_ENV: development
      POSTGRES_URL: postgresql://postgres:postgres@postgres:5432/dev_db
    depends_on:
      postgres:
        condition: service_healthy
    volumes:
      - .:/app
      - /app/node_modules
    command: npm run dev

  postgres:
    image: postgres:16
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: dev_db
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
      interval: 10s
    volumes:
      - postgres_data:/var/lib/postgresql/data

volumes:
  postgres_data:
```

## Common Commands

```bash
# Start all services
docker compose up -d

# View logs
docker compose logs -f app

# Execute command in container
docker compose exec app npm test

# Stop all services
docker compose down

# Rebuild and start
docker compose up -d --build

# Remove volumes too
docker compose down -v
```

## Health Checks for Dependencies

Always use `condition: service_healthy` for dependencies your app needs:

```yaml
depends_on:
  postgres:
    condition: service_healthy
  redis:
    condition: service_started
```

Define health checks in the service:
```yaml
postgres:
  image: postgres:16
  healthcheck:
    test: ["CMD-SHELL", "pg_isready -U postgres"]
    interval: 10s
    timeout: 5s
    retries: 5
```

## Troubleshooting

| Issue | Solution |
|-------|----------|
| Container won't start | Check `condition: service_healthy` dependency |
| Port already in use | Change host port mapping (`"3001:3000"`) |
| Volume permission errors | Ensure proper `chown` in Dockerfile |
| Changes not reflected | Remove anonymous volume: `docker compose down -v` |
