# Test Runner Implementation

Detailed guide for orchestrator agents.

## Project Detection

Before running tests, verify the project is a Node.js project:

```bash
test -f package.json && echo "Node.js project" || echo "Not a Node.js project"
```

## Running Tests

### Basic Run

```bash
node --test
```

### With Specific Files

```bash
node --test "src/**/*.test.ts"
```

### With Timeout

```bash
node --test --test-timeout=30000
```

## Parsing Output

### Using Node.js Built-in JSON

```bash
node --test --test-reporter=json
```

Output:

```json
{
  "name": "test:api",
  "suites": [...],
  "tests": [...],
  "pending": [...],
  "failures": [...],
  "skipped": [...],
  "errors": [...],
  "duration": 1234,
  "testResults": [...]
}
```

### Custom Parsing Script

```typescript
import { spawn } from "node:child_process";

interface TestResult {
  success: boolean;
  exitCode: number;
  stdout: string;
  stderr: string;
  duration: number;
}

async function runTests(cwd: string): Promise<TestResult> {
  return new Promise((resolve) => {
    const start = Date.now();
    const proc = spawn("node", ["--test"], { cwd });
    let stdout = "";
    let stderr = "";

    proc.stdout.on("data", (d) => (stdout += d));
    proc.stderr.on("data", (d) => (stderr += d));

    proc.on("close", (code) => {
      resolve({
        success: code === 0,
        exitCode: code ?? -1,
        stdout,
        stderr,
        duration: Date.now() - start,
      });
    });
  });
}
```

## Handling Failures

### Extract Failure Details

```bash
node --test 2>&1 | grep -A5 "FAIL"
```

### Get Failed Test Names

```typescript
function parseFailures(output: string): string[] {
  const failures: string[] = [];
  const lines = output.split("\n");
  let inFailure = false;

  for (const line of lines) {
    if (line.includes("✖")) {
      inFailure = true;
      failures.push(line.replace("✖", "").trim());
    }
  }

  return failures;
}
```

## TypeScript Projects

For TypeScript projects, run typecheck first:

```bash
npx tsc --noEmit && node --test
```

If typecheck fails, skip tests and report type errors.
