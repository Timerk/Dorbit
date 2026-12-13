# Cinematic renderer comparison, 10 December 2026

Each image shows the Compatibility renderer on `main` on the left, with Bloom, SSAO
and High shadows (`--gallery-max`). On the right is the new Cinematic Forward+ path
with the High preset (`--gallery-preset=high`). Both were captured by
`tests/visual_gallery.gd` at 1600 × 900 on an AMD Ryzen 7 5700U (Radeon Vega 8 iGPU).

- [station-sun-before-after.jpg](station-sun-before-after.jpg): station departure and the sun view.
- [combat-before-after.jpg](combat-before-after.jpg): laser combat and a ship explosion.
- [compatibility-parity.jpg](compatibility-parity.jpg), 13 December 2026: the asteroid
  field, the alien and nebula, and the sun view (rows), with the earlier per-channel
  Compatibility grade, the hue-preserving grade refitted to the rebuilt sector art, and
  Cinematic (columns), all with the High preset. The Compatibility path is also what the
  browser build uses.

Measured frame rates are in [PERFORMANCE.md](../../PERFORMANCE.md#cinematic-renderer-10-december-2026).
