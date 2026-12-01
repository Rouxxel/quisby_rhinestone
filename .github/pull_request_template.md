## Summary

<!-- What does this change and why? Keep it short. -->

## Test plan

- [ ] `flutter analyze` / `ruff check` and `mypy` pass locally (whichever apply)
- [ ] Tests added or updated for the changed behavior
- [ ] `flutter test` / `pytest` pass locally
- [ ] Golden tests regenerated deliberately, if rendering changed (`flutter test --tags golden --update-goldens` on Windows, reviewed visually)

## Checklist

- [ ] No secrets, keys, keystore files, or `.env` files are committed
- [ ] New dependencies are pinned and were published long enough to be vetted; I considered their supply-chain risk
- [ ] Documentation updated where behavior or operations changed (`documentation/`, `backend/README.md`, `mobile/README.md`)
- [ ] Privacy impact considered: nothing new leaves the device without explicit user action; no server-side scan history
- [ ] Risk wording avoids guarantees ("safe", "virus-free", "guaranteed")
- [ ] QR payloads are never opened or executed automatically
