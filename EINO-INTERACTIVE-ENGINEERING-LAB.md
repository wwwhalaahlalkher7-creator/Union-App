# Eino Interactive Engineering Lab

## Delivered

- Added an interactive quadratic-function plot (`y = ax² + bx + c`) with live coefficient sliders and a lightweight `CustomPainter` grid/curve renderer.
- Added a resistor circuit simulator with series/parallel topology switching, adjustable resistor values, equivalent-resistance calculations, and an ideal 12V total-current estimate.
- Added a symmetric triangular-truss equilibrium demonstration with an adjustable central vertical load and calculated equal support reactions (`RA = RB = P/2`).
- Integrated the lab into Eino's Learning Center without adding a third-party charting dependency or any paid service.
- Added a widget test covering all three lab modes.

## Scope and safety

- Visualizations are lightweight and update locally as sliders move.
- The circuit assumes ideal wires and an ideal 12V source; it does not model heating, tolerances, transient behavior, or source internal resistance.
- The truss panel demonstrates global vertical equilibrium only. It does not solve member forces, buckling, joints, or structural adequacy.
- This is educational software, not engineering design approval or a substitute for professional verification.
- No local/offline model execution or manual model selection was introduced.
- No production deployment, production migration, or backend version change was performed.

## Validation

- `npm --prefix services/api run check` — PASS.
- `node --test services/api/test/*.test.mjs` — 28/28 PASS.
- `python3 ci/backend_api_contract_check.py` — PASS (64 routes; 74 Flutter API paths checked).
- `python3 ci/backend_schema_check.py` — PASS (50 migrations; 65 tables; 215 indexes).
- `python3 ci/backend_api_integrity_check.py` — PASS.
- Flutter Analyze / Flutter widget tests were not run because Flutter/Dart SDK is unavailable in this environment.
