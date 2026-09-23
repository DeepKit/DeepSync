# CI/CD Automation Setup

## Overview

This directory contains GitHub Actions workflows for automated building, testing, and releasing of DeepSync.

## Toolchain

- **Delphi / RAD Studio 13.1 Florence (BDS 37.0)** — this is the only supported compiler.
  The workflow and all local build entries fail fast on anything else; there is no
  Athens/12.0 fallback path.
- **.NET Framework 4.x msbuild.exe** — used to drive `DeepSync.dproj`.
- **DeepBase** — a *separate private* repository (`DeepKit/DeepBase`, branch
  `upgrade/delphi-13`) that is **not** vendored into this repo and is **not** a git
  submodule. DeepSync cannot compile without it: `dcc32`/`dcc64` resolve its units from
  the paths declared in `scripts/env/delphi-13.1.bat`.

## Prerequisites

### For GitHub Actions (Standard Runners)

Standard `windows-latest` runners have no Delphi preinstalled. The workflow uses
`delphi-github-actions/setup-rad-studio@v1` to provision 13.1 Florence, then resolves
`%BDS%` explicitly and **fails fast** if no RAD Studio root is found — `rsvars.bat`
swallows failures, so an empty `%BDS%` previously made msbuild fall back to whatever
compiler was on `PATH` and produce a false pass.

### The DeepBase dependency in CI

`actions/checkout` for DeepBase requires a PAT; `secrets.GITHUB_TOKEN` is scoped to this
repo only and cannot read another private repository. Add a **`DEEPBASE_PAT`** repository
secret with read access to `DeepKit/DeepBase`, or run the `test` job on a self-hosted
runner that already has a sibling `DeepBase` checkout.

The workflow verifies `../DeepBase\Core` exists before compiling and aborts with an
explanatory error otherwise.

### Recommended: Self-Hosted Runner Setup

```bash
# Runner requirements:
# - Windows 10/11 x64
# - RAD Studio 13.1 Florence (BDS 37.0)
# - DeepBase checked out as a SIBLING of the DeepSync checkout (../DeepBase)
# - Git
# - 16GB+ RAM
```

## Workflows

### build.yml

Main CI/CD workflow that:
- Builds the project on push/PR to master/dev
- Runs the DUnitX suite and publishes `Tests/dunitx-results-ci.xml`
- Creates a **draft** release on master branch pushes (only `DeepSync.exe`, never the
  test runner binary)
- Supports manual workflow dispatch for custom builds

Both the build and test jobs delegate to the canonical in-repo entry points
(`build.bat`, `run_tests.bat`) so CI and local builds share a single truth source:
one env script, one unit-path list, one set of fail-fast guards. Do not re-introduce a
hand-rolled `dcc64.exe` invocation in the workflow — the previous copy omitted the
`Persistence`, `CloudServices`, `Libs` and `include` unit paths and drifted from
`run_tests.bat` immediately.

## Local Build

For local development, use `build.bat`:

```batch
REM Build Release Win64 (default)
build.bat

REM Build Debug Win64
build.bat Debug Win64

REM Build Release Win32
build.bat Release Win32
```

Run the test suite with:

```batch
REM Core fixtures only (excludes Subprocess / CrossProcess / SlowIntegration)
run_tests.bat

REM Same, plus an NUnit XML artifact for CI
run_tests.bat "%CD%\Tests\dunitx-results-ci.xml"
```

Both scripts resolve the compiler from `scripts/env/delphi-13.1.bat` and refuse to run
when `%BDS%` does not contain `dcc32.exe`/`dcc64.exe`, so a stale env script surfaces
immediately instead of silently building with the wrong compiler.

## Troubleshooting

### "BDS is empty - env script did not run"

The vendored env script did not execute or found no install. Either fix
`scripts/env/delphi-13.1.bat` (it honors a pre-set `%BDS%`) or set `BDS` before calling
`build.bat`. Do not delete the guard to make the build "pass".

### "DeepBase not found"

Set `DEEPBASE_ROOT` to the DeepBase checkout, or place it at `..\DeepBase` relative to
this repo. `scripts/env/delphi-13.1.bat` derives the source paths from it.

### DUnitX CLI flag names

Only these XML/exit-behavior forms are accepted: `--xmlfile:<path>` or `-xml:<path>`,
and `--exitbehavior:Continue` or `-exit:Continue`. A single-dash `-xmlfile:` is silently
ignored (no file is written), which is how the CI results upload once failed.

### License Issues

Delphi requires a valid license for command-line builds. Ensure:
- RAD Studio is properly licensed
- License is activated on the build machine

## Future Enhancements

- [ ] Add code quality checks (linting)
- [ ] Add security scanning
- [ ] Add unit test coverage reporting
- [ ] Configure auto-versioning based on git tags
