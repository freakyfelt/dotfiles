# CI/CD Guide for TypeScript Node.js Projects

This guide covers GitHub Actions setup, release-please configuration, conventional commits, and continuous integration pipelines.

## Conventional Commits

All commits must follow the [Conventional Commits](https://www.conventionalcommits.org/) specification:

```
<type>[optional scope]: <description>

[optional body]

[optional footer(s)]
```

### Commit Types

- **feat**: A new feature
- **fix**: A bug fix
- **docs**: Documentation only changes
- **style**: Changes that don't affect code meaning (formatting, missing semicolons, etc.)
- **refactor**: Code change that neither fixes a bug nor adds a feature
- **perf**: Code change that improves performance
- **test**: Adding missing tests or correcting existing tests
- **ci**: Changes to CI configuration files and scripts
- **chore**: Changes to build process, dependencies, or tooling
- **revert**: Revert a previous commit

### Examples

```
feat(auth): add OAuth2 support
fix(api): prevent race condition in widget creation
docs: update installation instructions
test(store): add test for concurrent updates
chore(deps): update typescript to 5.0
```

### Breaking Changes

Indicate breaking changes with `!`:

```
feat!: remove deprecated widget API endpoint
feat(api)!: change response format for listWidgets
```

## Release-Please Configuration

[Release-Please](https://github.com/googleapis/release-please) automates versioning and changelog generation from conventional commits.

### Setup

1. **Create release-please config** (`release-please-config.json`):

```json
{
  "$schema": "https://raw.githubusercontent.com/googleapis/release-please/main/schemas/config.json",
  "packages": {
    ".": {
      "changelog-path": "CHANGELOG.md",
      "version-file": "package.json",
      "release-type": "node"
    }
  },
  "changelog-sections": [
    {
      "type": "feat",
      "section": "Features",
      "hidden": false
    },
    {
      "type": "fix",
      "section": "Bug Fixes",
      "hidden": false
    },
    {
      "type": "docs",
      "section": "Documentation",
      "hidden": false
    },
    {
      "type": "perf",
      "section": "Performance",
      "hidden": false
    },
    {
      "type": "test",
      "section": "Tests",
      "hidden": true
    },
    {
      "type": "chore",
      "section": "Miscellaneous",
      "hidden": true
    }
  ],
  "prerelease": false
}
```

2. **Initialize CHANGELOG.md**:

```markdown
# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/),
and this project adheres to [Semantic Versioning](https://semver.org/).

Unreleased changes will be listed below.
```

### Monorepo Configuration

For monorepos with multiple packages:

```json
{
  "packages": {
    "packages/core": {
      "changelog-path": "packages/core/CHANGELOG.md",
      "version-file": "packages/core/package.json",
      "release-type": "node"
    },
    "packages/cli": {
      "changelog-path": "packages/cli/CHANGELOG.md",
      "version-file": "packages/cli/package.json",
      "release-type": "node"
    }
  }
}
```

## GitHub Actions Workflow

### Main CI Workflow

Create `.github/workflows/ci.yml`:

```yaml
name: CI

on:
  push:
    branches: [main, develop]
  pull_request:
    branches: [main, develop]

jobs:
  lint:
    name: Lint & Format
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: "20"
          cache: "npm"

      - name: Install dependencies
        run: npm ci

      - name: Check formatting
        run: npm run format -- --check

      - name: Lint code
        run: npm run lint

  typecheck:
    name: Type Check
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: "20"
          cache: "npm"

      - name: Install dependencies
        run: npm ci

      - name: Type check
        run: npm run typecheck

  test:
    name: Test
    runs-on: ubuntu-latest
    services:
      postgres:
        image: postgres:16-alpine
        env:
          POSTGRES_USER: test
          POSTGRES_PASSWORD: test
          POSTGRES_DB: test_db
        options: >-
          --health-cmd pg_isready
          --health-interval 10s
          --health-timeout 5s
          --health-retries 5
        ports:
          - 5432:5432

    steps:
      - uses: actions/checkout@v4

      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: "20"
          cache: "npm"

      - name: Install dependencies
        run: npm ci

      - name: Run tests
        run: npm test
        env:
          POSTGRES_URL: postgres://test:test@localhost:5432/test_db
          NODE_ENV: test

  build:
    name: Build
    runs-on: ubuntu-latest
    needs: [lint, typecheck, test]
    steps:
      - uses: actions/checkout@v4

      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: "20"
          cache: "npm"

      - name: Install dependencies
        run: npm ci

      - name: Build distribution
        run: npm run build

      - name: Upload artifact
        uses: actions/upload-artifact@v4
        with:
          name: dist
          path: dist/
```

### Release Workflow

Create `.github/workflows/release.yml`:

```yaml
name: Release

on:
  push:
    branches: [main]

permissions:
  contents: write
  pull-requests: write

jobs:
  release-please:
    name: Release Please
    runs-on: ubuntu-latest
    if: github.ref == 'refs/heads/main'
    outputs:
      releases_created: ${{ steps.release.outputs.releases_created }}
      tag_name: ${{ steps.release.outputs.tag_name }}
      version: ${{ steps.release.outputs.version }}
    steps:
      - uses: googleapis/release-please-action@v4
        id: release
        with:
          token: ${{ secrets.GITHUB_TOKEN }}
          release-type: node
          changelog-sections: |
            - type: feat
              section: Features
            - type: fix
              section: Bug Fixes
            - type: perf
              section: Performance

  publish:
    name: Publish to npm
    runs-on: ubuntu-latest
    needs: release-please
    if: needs.release-please.outputs.releases_created == 'true'
    steps:
      - uses: actions/checkout@v4
        with:
          ref: ${{ needs.release-please.outputs.tag_name }}

      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: "20"
          registry-url: "https://registry.npmjs.org"
          cache: "npm"

      - name: Install dependencies
        run: npm ci

      - name: Build distribution
        run: npm run build

      - name: Publish to npm
        run: npm publish
        env:
          NODE_AUTH_TOKEN: ${{ secrets.NPM_TOKEN }}

      - name: Create GitHub Release
        uses: softprops/action-gh-release@v1
        with:
          files: |
            dist/**
          tag_name: ${{ needs.release-please.outputs.tag_name }}
          generate_release_notes: true
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

### Scheduled Tasks

For maintenance tasks (e.g., dependency updates):

Create `.github/workflows/maintenance.yml`:

```yaml
name: Maintenance

on:
  schedule:
    - cron: "0 2 * * 1" # Weekly on Monday at 2am UTC

permissions:
  contents: write
  pull-requests: write

jobs:
  dependencies:
    name: Update Dependencies
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: "20"
          cache: "npm"

      - name: Update dependencies
        run: npm update

      - name: Create Pull Request
        uses: peter-evans/create-pull-request@v5
        with:
          commit-message: "chore(deps): update dependencies"
          title: "chore: update dependencies"
          body: |
            Automated dependency update.
            Review and merge if all checks pass.
          branch: deps/automated-update
          delete-branch: true
```

## Branch Protection Rules

Configure in GitHub repository settings:

1. **Require pull request reviews before merging**
   - Require at least 1 approval
   - Dismiss stale pull request approvals

2. **Require status checks to pass**
   - Lint & Format
   - Type Check
   - Test
   - Build

3. **Require branches to be up to date before merging**

4. **Require code reviews from code owners** (if using CODEOWNERS)

## Commit Message Validation

Add pre-commit hook to enforce conventional commits locally:

### Using husky and commitlint

```bash
npm install --save-dev husky @commitlint/config-conventional @commitlint/cli
npx husky install
npx husky add .husky/commit-msg 'npx --no -- commitlint --edit "$1"'
```

Create `commitlint.config.js`:

```javascript
export default {
  extends: ["@commitlint/config-conventional"],
  rules: {
    "type-enum": [
      2,
      "always",
      [
        "feat",
        "fix",
        "docs",
        "style",
        "refactor",
        "perf",
        "test",
        "ci",
        "chore",
        "revert",
      ],
    ],
    "subject-case": [2, "never", ["upper-case"]],
    "subject-empty": [2, "never"],
    "subject-period": [2, "never"],
  },
};
```

## Versioning Strategy

### Semantic Versioning

Given a version `MAJOR.MINOR.PATCH`:

- **MAJOR**: Breaking changes (feat!, fix!)
- **MINOR**: New features (feat)
- **PATCH**: Bug fixes (fix), documentation, non-breaking improvements

### Examples

```
1.0.0 → 1.1.0  (feat: new endpoint)
1.1.0 → 1.1.1  (fix: handle edge case)
1.1.1 → 2.0.0  (feat!: remove deprecated API)
```

Release-Please automatically determines version bumps from commit types.

## Publishing

### NPM Package Publication

Ensure `package.json` is properly configured:

```json
{
  "name": "@freakyfelt/my-package",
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
  "files": ["dist"],
  "engines": {
    "node": ">=18"
  },
  "publishConfig": {
    "access": "public"
  }
}
```

### Auth Token

Set `NPM_TOKEN` secret in GitHub repository settings with your npm token:

```bash
npm token create --read-only
```

## Local Development

### Pre-commit Checks

Always run before pushing:

```bash
npm run format:fix   # Fix formatting
npm run lint:fix     # Fix linting issues
npm run typecheck    # Check types
npm test             # Run tests
npm run build        # Build distribution
```

### Git Workflow

```bash
# Create feature branch
git checkout -b feat/my-feature

# Make changes, commit with conventional messages
git commit -m "feat(api): add new endpoint"

# Push and create PR
git push origin feat/my-feature

# After approval and CI passes, merge to main
# Release-Please will automatically create a release PR
```

## Monorepo CI/CD

For pnpm workspaces, update workflows:

```yaml
- name: Install dependencies
  run: pnpm install --frozen-lockfile

- name: Build
  run: pnpm -r build

- name: Test
  run: pnpm -r test
```

Update release-please config to handle multiple packages.

## Troubleshooting

### Release-Please not creating releases
- Verify commits follow conventional commits format
- Check `.github/workflows/release.yml` is in the main branch
- Review GitHub Actions logs for errors

### npm publish failing
- Verify `NPM_TOKEN` is set in GitHub secrets
- Check `package.json` name is correct (`@freakyfelt/...`)
- Ensure distribution files are generated (`npm run build`)

### Tests failing in CI but passing locally
- Check Node.js version matches (use nvm: `nvm use`)
- Verify environment variables are set (`.env.example`)
- Run with same database setup (use Docker locally)
