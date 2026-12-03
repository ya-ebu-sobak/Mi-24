export function clamp(v: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, v));
}

export function heightAt(x: number, z: number): number {
  const len = Math.hypot(x, z);
  const f = clamp((len - 70.0) / 220.0, 0.0, 1.0);
  const s = f * f * (3.0 - 2.0 * f);
  return (
    s *
    Math.max(
      0.0,
      20.0 * Math.sin(x * 0.0055 + 1.0) * Math.cos(z * 0.0048) +
        8.0 * Math.sin(x * 0.015 + z * 0.012),
    )
  );
}
