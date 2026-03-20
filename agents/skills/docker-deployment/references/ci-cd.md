# CI/CD Reference

GitHub Actions, conventional commits, and release automation.

## Conventional Commits

Format: `<type>[optional scope]: <description>`

### Commit Types
- **feat**: New feature
- **fix**: Bug fix
- **docs**: Documentation
- **style**: Formatting
- **refactor**: Code change
- **perf**: Performance
- **test**: Tests
- **ci**: CI configuration
- **chore**: Maintenance
- **revert**: Revert

### Breaking Changes
```
feat!: remove deprecated API
feat(auth)!: change response format
```

## GitHub Actions - Build & Push

```yaml
name: Build & Push

on:
  push:
    branches: [main]
    tags: ['v*']

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: docker/setup-buildx-action@v3
      - uses: docker/login-action@v3
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - uses: docker/build-push-action@v5
        with:
          context: .
          push: ${{ github.event_name != 'pull_request' }}
          tags: ghcr.io/${{ github.repository }}:${{ github.sha }}
```

## Semantic Versioning

| Change | Version Bump |
|--------|--------------|
| feat | 1.0.0 → 1.1.0 |
| fix | 1.0.0 → 1.0.1 |
| feat! | 1.0.0 → 2.0.0 |

## Pre-commit Hooks

```bash
npm install --save-dev husky @commitlint/config-conventional @commitlint/cli
npx husky install
npx husky add .husky/commit-msg 'npx commitlint --edit "$1"'
```

```javascript
// commitlint.config.js
export default {
  extends: ["@commitlint/config-conventional"],
  rules: {
    "type-enum": [2, "always", ["feat", "fix", "docs", "style", "refactor", "perf", "test", "ci", "chore", "revert"]],
  },
};
```

## Troubleshooting

| Issue | Solution |
|-------|----------|
| CI fails on build | Check Node.js version in CI matches local |
| Docker build fails in CI | Ensure Docker buildx is set up |
| Commit rejected | Run `npx commitlint --from HEAD~1` locally first |
| Image pull fails | Check registry credentials in CI secrets |
```
