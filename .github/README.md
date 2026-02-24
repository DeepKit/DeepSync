# CI/CD Automation Setup

## Overview

This directory contains GitHub Actions workflows for automated building, testing, and releasing of OmniSync.

## Prerequisites

### For GitHub Actions (Standard Runners)

**Important**: Standard GitHub Actions runners (`windows-latest`) do not have Delphi/RAD Studio installed. You have two options:

1. **Self-hosted Runner**: Set up a Windows runner with RAD Studio 12 Athens installed
2. **Delphi CI Action**: Use `delphi-github-actions/setup-rad-studio@v1` (if available)

### Recommended: Self-Hosted Runner Setup

```bash
# Install GitHub Actions runner on a Windows machine with RAD Studio
# See: https://docs.github.com/en/actions/hosting-your-own-runners

# Runner requirements:
# - Windows 10/11 x64
# - RAD Studio 12 Athens (or compatible version)
# - Git
# - 16GB+ RAM
```

## Workflows

### build.yml

Main CI/CD workflow that:
- Builds the project on push/PR to master/dev
- Runs tests (when test runner is configured)
- Creates releases on master branch pushes
- Supports manual workflow dispatch for custom builds

### Manual Build

You can trigger builds manually:
1. Go to Actions tab
2. Select "CI/CD Build"
3. Click "Run workflow"
4. Choose Configuration (Debug/Release) and Platform (Win32/Win64)

## Local Build

For local development, use `build.bat`:

```batch
# Build Release Win64 (default)
build.bat

# Build Debug Win64
build.bat Debug Win64

# Build Release Win32
build.bat Release Win32
```

## Troubleshooting

### "RAD Studio environment not found"

Ensure you're running from RAD Studio command prompt:
```batch
"C:\Program Files (x86)\Embarcadero\Studio\12.0\bin\rsvars.bat"
build.bat
```

### License Issues

Delphi requires a valid license for command-line builds. Ensure:
- RAD Studio is properly licensed
- License is activated on the build machine

## Future Enhancements

- [ ] Add code quality checks (linting)
- [ ] Add security scanning
- [ ] Add unit test coverage reporting
- [ ] Configure auto-versioning based on git tags
