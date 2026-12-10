# Cinematic renderer comparison, 10 December 2026

Each image shows the Compatibility renderer on `main` on the left, with Bloom, SSAO
and High shadows (`--gallery-max`). On the right is the new Cinematic Forward+ path
with the High preset (`--gallery-preset=high`). Both were captured by
`tests/visual_gallery.gd` at 1600 × 900 on an AMD Ryzen 7 5700U (Radeon Vega 8 iGPU).

- [station-sun-before-after.jpg](station-sun-before-after.jpg): station departure and the sun view.
- [combat-before-after.jpg](combat-before-after.jpg): laser combat and a ship explosion.

Measured frame rates are in [PERFORMANCE.md](../../PERFORMANCE.md#cinematic-renderer-10-december-2026).
