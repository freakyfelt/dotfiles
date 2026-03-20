---
name: nodejs-test-runner
version: 1.0.0
description: Mode for running NodeJS tests with machine-readable JSON output. Use when: orchestrator agents need to execute tests and parse results programmatically. Not for interactive test development.
tags: ["nodejs", "testing", "orchestrator", "machine-readable"]
---

## When NOT to Use This Skill

- **Interactive test development** - Use standard `npm run test` with watch mode
- **Manual test runs** - Use the project's test scripts directly

# NodeJS Test Runner

Machine-readable test execution for orchestrator agents.

## Activation

This skill must be activated within a Node.js project directory containing:
- `package.json` with test scripts
- Test files (`.test.ts`, `.test.js`, or `*test*.ts`)

## Output Format

### JSON Output (Default)

```bash
npm run test -- --test-reporter=spec
```

For machine-readable output, use the built-in Node.js reporter:

```bash
node --test --test-reporter=spec
```

Or with custom JSON reporter:

```bash
node --test --test-reporter=json
```

### Machine-Readable Output Schema

```json
{
  "success": true,
  "summary": {
    "total": 10,
    "passed": 10,
    "failed": 0,
    "skipped": 0,
    "durationMs": 1500
  },
  "tests": [
    {
      "name": "should create widget",
      "file": "src/stores/widget-store.test.ts",
      "status": "passed",
      "durationMs": 45
    }
  ],
  "failures": []
}
```

## Usage for Orchestrators

### Step 1: Verify Project Context

```bash
ls package.json
```

### Step 2: Run TypeCheck First (Recommended)

```bash
npx tsc --noEmit
```

Exit code 0 = proceed to tests. Exit code non-zero = type errors found.

### Step 3: Run Tests

```bash
node --test
```

### Step 4: Parse Results

Exit codes:
- `0` = all tests passed
- `1` = tests failed

## Custom JSON Reporter

For fully machine-parsable output, create a reporter:

```typescript
// test-reporter.ts
import { Writable } from "node:stream";

class JSONReporter extends Writable {
  constructor(private results: any[] = []) {
    super({ objectMode: true });
  }

  _write(event: any, _encoding: any, cb: any) {
    if (event.type === "test") {
      this.results.push({
        name: event.data?.name,
        status: event.data?.details?.error ? "failed" : "passed",
        durationMs: event.data?.details?.duration_ms,
      });
    }
    cb();
  }

  _final(cb: any) {
    console.log(JSON.stringify(this.results));
    cb();
  }
}

export { JSONReporter };
```

Run with:

```bash
node --test --test-reporter=./test-reporter.ts
```

## Common Test Runners

| Command | Use When |
|---------|----------|
| `node --test` | Node.js built-in test runner |
| `npm test` | Project's configured test script |
| `npx vitest` | Vitest projects |

## Exit Codes

| Code | Meaning |
|------|---------|
| 0 | All tests passed |
| 1 | One or more tests failed |
| 2 | Test runner error (syntax, missing deps) |

## Integration with Orchestrators

```typescript
async function runTests(projectPath: string): Promise<TestResult> {
  const { stdout, stderr, exitCode } = await execa("node", ["--test"], {
    cwd: projectPath,
    reject: false,
  });

  return {
    success: exitCode === 0,
    output: stdout,
    exitCode,
  };
}
```

---

## Maintenance

- Last updated: 2026-03
- Node.js test runner: https://nodejs.org/api/test.html
