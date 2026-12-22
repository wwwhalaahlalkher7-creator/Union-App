#!/usr/bin/env python3
import pathlib
import tomllib

root = pathlib.Path(__file__).resolve().parents[1]
config = tomllib.loads((root / 'services/api/wrangler.toml').read_text())
obs = config.get('observability', {})
assert obs.get('enabled') is True, 'Workers Logs must be enabled'
assert obs.get('head_sampling_rate') == 1.0, 'Expected complete log sampling'
assert obs.get('redact_query_string') is True, 'Query strings must be redacted'
print('WORKER LOG OBSERVABILITY CHECK PASSED')
