# Project Setup Reference

Detailed guidance for initializing TypeScript Node.js projects.

## Core Principles

- **Language**: Always TypeScript with strict type checking
- **Package Manager**: npm (pnpm for monorepos)
- **Module System**: ESM with `type: "module"`
- **Build Tools**: tsdown for bundling
- **Code Quality**: Prettier + ESLint

## Project Types

### Library
Shared package published to npm. Needs broad compatibility (CJS + ESM exports).

### Runtime
Service/application. May be containerized. Most common for API services.

### Monorepo
Multiple packages. Use pnpm workspaces. Shared code across projects.

## When to Use Which Type

| Project Type | Use When |
|-------------|----------|
| Runtime | Building APIs, services, CLIs |
| Library | Shared utilities, SDKs, internal packages |
| Monorepo | Multiple related services or shared configs |

## Essential package.json

```json
{
  "name": "@scope/my-project",
  "type": "module",
  "version": "1.0.0",
  "description": "...",
  "main": "dist/index.js",
  "types": "dist/index.d.ts",
  "exports": {
    ".": {
      "import": "./dist/index.mjs",
      "require": "./dist/index.js",
      "types": "./dist/index.d.ts"
    }
  },
  "scripts": {
    "build": "tsdown src/index.ts",
    "build:spec": "yarpc-cli --input yarpc.yaml --output openapi.yaml --format yaml",
    "ci": "npm run clean && npm run lint && npm run test && npm run build",
    "clean": "rm -rf dist/",
    "dev": "tsx src/index.ts",
    "format": "prettier --write src/",
    "format:check": "prettier --check src/",
    "typecheck": "tsc --noEmit",
    "lint": "npm run typecheck && eslint .",
    "lint:fix": "npm run typecheck && eslint . --fix",
    "test": "npm run typecheck && node --test",
    "test:only": "node --test"
  },
  "engines": {
    "node": ">=18"
  },
  "devDependencies": {
    "@tsconfig/node20": "^20.1.2",
    "@types/node": "^20.11.0",
    "eslint": "^8.56.0",
    "prettier": "^3.2.0",
    "tsdown": "^0.60.0",
    "typescript": "^5.3.0"
  }
}
```

## tsconfig.json

```json
{
  "extends": "@tsconfig/node20/tsconfig.json",
  "compilerOptions": {
    "outDir": "dist",
    "rootDir": "src"
  },
  "include": ["src/**/*.ts"]
}
```

## Development Workflow

```bash
# Install dependencies
npm install

# Type check
npm run typecheck

# Lint & format
npm run lint
npm run format

# Build
npm run build

# Test
npm test

# Run locally
npm run dev
```

## Runtime Project Additional Files

- `src/app/config.ts` - Typed configuration
- `src/app/context.ts` - AppContext factory
- `Dockerfile` - Container definition
- `.env.example` - Environment variables

## Library Project Additional Files

- `tsdown.config.ts` - Build configuration
- `README.md` - Documentation
