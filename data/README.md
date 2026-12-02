# Reference datasets

Offline reference data used by generators or archived for future phases.
Nothing here is loaded by the app at runtime — integrated datasets are
compiled into Dart source by the scripts in `mobile/tool/`.

| File | Status | Used for |
| --- | --- | --- |
| `country_codes.json` | **integrated** | ccTLD → country findings in URL analysis (`python mobile/tool/generate_country_codes.py`). Note: circa-2009 ISO snapshot; the generator applies a documented corrections layer. |
| `mime_types.json` | **integrated** | download-extension findings in URL analysis (`python mobile/tool/generate_download_types.py`). |
| `currency_codes.json` | archived | ISO 4217. Relevant only if payment QR payloads (`bitcoin:`, `epc://`, `payto:`) are ever parsed. |
| `language_codes.json` | archived | ISO 639. No current consumer; keep for future localization or content-analysis work. |
| `regex_patterns_common.json` | archived | Common validation patterns. Payload classification already has its own logic; keep as a cross-check reference. |

Datasets marked *archived* have no consumer today. They are kept because
re-collecting them is tedious, not because they are load-bearing — delete
them freely if the corresponding feature never materializes.
