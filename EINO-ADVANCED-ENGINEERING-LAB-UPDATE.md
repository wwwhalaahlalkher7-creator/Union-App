# Eino Advanced Engineering Lab

Adds a second, focused educational lab inside the student Eino learning center.

## Included modules
- **Symmetric triangular truss:** reactions and axial forces in the two inclined members and bottom tie, from joint equilibrium. Assumes a centered vertical apex load, ideal pin joints, symmetric geometry, and a pin/roller support pair.
- **Parallel DC resistors:** equivalent resistance, branch currents, branch voltages, and current-sum check for an ideal voltage source.
- **Quadratic calculus explorer:** graph of `f(x)=ax²+bx+c`, its exact derivative, and analytical definite integral from 0 to the selected x.
- **Projectile motion:** trajectory, flight time, range, and peak height with equal launch/landing elevations and no air resistance.
- **Simply supported beam:** reactions, peak absolute shear, and maximum midspan bending moment for a centered point load.

The new screen is opened from the existing Eino learning center. It is implemented with Flutter widgets and `CustomPainter`; it adds no backend routes, migrations, network services, paid dependencies, offline model runtime, or manual model selection.

## Validation
Backend API contract, schema, and integrity checks pass. Node API tests are run as part of the handoff. Flutter/Dart analysis and widget tests could not be run in this environment because the Flutter/Dart SDK is not installed.

These modules are bounded educational demonstrations, not professional structural/electrical design tools. Each model states its assumptions and exclusions in the UI.
