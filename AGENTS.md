# AGENT.md - Dotfiles Configuration

This repository stores user preferences and configurations that can be shared across workspaces, including shell RC files and agent skills.

## Repository Structure

```
.
├── AGENT.md              # This file
├── bin/                  # Executable scripts
│   ├── compress-images.sh
│   └── transform-image-metadata
├── agents/               # Agent skills and SDKs
│   └── skills/
│       └── ts-nodejs/    # TypeScript Node.js development skill
│           ├── SKILL.md
│           └── references/
├── vimrc                 # Vim configuration
├── zshrc                 # Zsh configuration
├── gitconfig             # Git configuration
├── install-vim.sh        # Vim installation script
└── config-git.sh         # Git configuration script
```

## RC Files

### zshrc
Zsh shell configuration. Includes:
- Aliases (ls, ll, la, grep colors)
- PATH additions (~/bin, ~/go/bin)
- History configuration
- Shell options

### vimrc
Vim editor configuration. Includes:
- General settings (line numbers, syntax highlighting, etc.)
- Key mappings
- Plugin configurations

### gitconfig
Git configuration with:
- User info (name, email)
- Aliases (st, co, br, lg, etc.)
- Diff and merge settings

## Agent Skills

### ts-nodejs
Located in `agents/skills/ts-nodejs/`, this skill provides guidance for TypeScript Node.js project development including:
- Project setup (ESM, tsup, Prettier + ESLint)
- Runtime architecture (layered architecture, DI pattern)
- HTTP APIs (Fastify, YARPC/REST patterns)
- Database (store interfaces, timestamps)
- Testing (integration tests, testcontainers)
- Docker and CI/CD

## Bin Scripts

### compress-images.sh
Image compression utility script.

### transform-image-metadata
Tool for transforming image metadata.

## Installation

### Vim
Run `./install-vim.sh` to set up Vim configuration.

### Git
Run `./config-git.sh` to configure Git with user settings.

## Notes for Agents

- This is a configuration repository, not a software project
- Changes to RC files (vimrc, zshrc, gitconfig) affect local shell/editor behavior
- Agent skills in `agents/skills/` provide project-specific guidance when working on codebases
- The bin/ directory contains utility scripts that may be added to PATH
