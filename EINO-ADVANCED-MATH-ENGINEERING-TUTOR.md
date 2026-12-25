# Eino Advanced Math, Engineering & Interactive Tutor

## Delivered

- Added authenticated `POST /api/v1/eino/math/advanced` endpoint.
- Added deterministic polynomial differentiation/integration for coefficient arrays (constant term first, up to degree five), real/complex-status quadratic classification, and 2x2/3x3 determinant calculations.
- Added expanded engineering calculations: electrical power, series/parallel resistance, normal stress, axial strain, force moment, rectangle area/perimeter, and concrete volume.
- Exposed advanced polynomial and quadratic tools in the student Learning Hub.
- Expanded the Engineering Lab selector with the new calculation modes.
- Added a guided interactive tutor dialog with selectable learner level, topic, turn-by-turn questioning, and conversation persistence using the existing Eino conversation API.

## Safety and scope

- Math and engineering operations are deterministic and do not evaluate user-provided code.
- Inputs and result magnitudes are bounded; malformed matrices and unsupported operations are rejected.
- These are educational calculators, not professional engineering design, structural approval, or safety certification.
- Symbolic math is intentionally limited to polynomial operations and quadratic roots; it is not a general-purpose CAS. Polynomial integration returns coefficients with zero integration constant; users should append `+ C`.
- The interactive tutor uses the existing automatically routed Eino chat service. It does not add manual model selection or local/offline model execution.

## Validation

- `npm --prefix services/api run check` — PASS.
- `node --test services/api/test/*.test.mjs` — 28/28 PASS.
- `python3 ci/backend_api_contract_check.py` — PASS.
- `python3 ci/backend_schema_check.py` — PASS.
- `python3 ci/backend_api_integrity_check.py` — PASS.
- Flutter Analyze / Flutter tests were not run because Flutter/Dart SDK is unavailable in the execution environment.

No production deployment or production database migration was performed.
