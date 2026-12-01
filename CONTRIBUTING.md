# Contributing

## Local verification

Run these before pushing — CI enforces all of them.

### Mobile (`mobile/`)

```bash
flutter pub get
dart format --set-exit-if-changed .
flutter analyze
flutter test --exclude-tags golden   # golden references use Windows fonts; run goldens locally for visual review
flutter build apk --debug            # Android build check
```

### Backend (`backend/`)

```bash
pip install -e ".[dev]"
ruff check .
ruff format --check .
mypy .
pytest
```

Browser integration tests require Playwright Chromium: `playwright install chromium --with-deps`
(or just `--with-deps` once per machine). On Ubuntu 23.10+, if Chromium fails with
`No usable sandbox!`, run `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0` —
do not disable the Chromium sandbox, as tests must exercise the production configuration.

## Branch protection (repository settings — cannot be set by workflow files)

On `main`, require these status checks before merging:

- Mobile: `analyze-test`, `android-build`, `ios-build`
- Backend: `lint-typecheck-test`, `docker`
- Security: `gitleaks`

**Warning:** if a workflow job is renamed, the required-check entry silently stops gating —
update branch protection in the same PR as any rename.

## Supply-chain rules

- All GitHub Actions are pinned by **commit SHA** with the version in a trailing comment.
  Dependabot updates them weekly.
- Prefer dependency versions published at least 7 days ago; avoid floating ranges.
- Never weaken security gates (Trivy, pip-audit, gitleaks) to make CI pass — fix the
  dependency or document an accepted risk in an ADR instead.

## Release process

1. Ensure CI is green on `main`.
2. Tag a semantic version: `git tag v1.0.0 && git push origin v1.0.0`.
3. The release workflow validates the tag, builds the release APK/AAB (signed if the
   `KEYSTORE_BASE64`/`KEYSTORE_PASSWORD`/`KEY_ALIAS`/`KEY_PASSWORD` secrets are configured),
   pushes api/worker images to ghcr.io, and creates the GitHub release with a generated
   changelog.

## Documentation conventions

- **Diagrams use [Mermaid](https://mermaid.js.org/)** in fenced ```` ```mermaid ```` blocks so they render
  on GitHub. Use `flowchart TD/LR` for architecture and data flow, `sequenceDiagram` for
  interactions, `stateDiagram-v2` for lifecycle states, and `erDiagram` for schemas.
- Avoid ASCII-art diagrams in new documentation; convert them when editing nearby content.
  Plain-text file-tree listings (` ```text ` blocks showing directory layouts) are fine.
- Keep diagrams small enough to read on GitHub without zooming (roughly under 15 nodes).
- Validate new diagrams by previewing the file on GitHub or with the Mermaid live editor
  before committing; broken Mermaid renders as an error box.
- When implementation reality changes, update both the design-time narrative and the
  post-implementation addenda in the same file.
