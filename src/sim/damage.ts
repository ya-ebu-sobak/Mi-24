import * as THREE from 'three';

export const Part = {
  ENGINE_L: 0,
  ENGINE_R: 1,
  ROTOR: 2,
  TAIL: 3,
  TURRET: 4,
} as const;
export type PartIndex = (typeof Part)[keyof typeof Part];

export const PART_COUNT = 5;

// Damage model of the airframe: two engines, main rotor, tail boom (with tail
// rotor) and the chin turret. Condition is 0..1 per part; hits subtract
// damage scaled by part HP. Body-frame anchor points select parts for
// proximity blasts (forward is -Z, right is +X, up is +Y).
export class Damage {
  static readonly PART_HP: readonly number[] = [80.0, 80.0, 140.0, 100.0, 50.0];
  static readonly PART_NAMES: readonly string[] = [
    'ДВ ЛЕВ',
    'ДВ ПР',
    'РОТОР',
    'ХВОСТ',
    'ТУРЕЛЬ',
  ];
  static readonly PART_POS: readonly THREE.Vector3[] = [
    new THREE.Vector3(-1.15, 0.7, -0.6),
    new THREE.Vector3(1.15, 0.7, -0.6),
    new THREE.Vector3(0.0, 1.9, -1.0),
    new THREE.Vector3(0.0, 0.7, 6.8),
    new THREE.Vector3(0.0, -0.75, -4.3),
  ];
  // Emergency rating of the single surviving engine.
  static readonly ENGINE_SURGE = 1.15;
  static readonly JAM_THRESHOLD = 0.05;

  cond: number[] = [1.0, 1.0, 1.0, 1.0, 1.0];

  reset(): void {
    this.cond = [1.0, 1.0, 1.0, 1.0, 1.0];
  }

  hit(part: number, dmg: number): void {
    this.cond[part] = Math.max(0.0, this.cond[part] - dmg / Damage.PART_HP[part]);
  }

  hitNear(local: THREE.Vector3, radius: number, dmg: number): boolean {
    let any = false;
    for (let p = 0; p < PART_COUNT; p++) {
      const d = local.distanceTo(Damage.PART_POS[p]);
      if (d < radius) {
        this.hit(p, dmg * (1.0 - d / radius));
        any = true;
      }
    }
    return any;
  }

  intact(): boolean {
    for (let p = 0; p < PART_COUNT; p++) {
      if (this.cond[p] < 1.0) return false;
    }
    return true;
  }

  // Available engine power 0..1: average condition of both engines; the sole
  // survivor runs at the emergency rating, so one engine out still flies.
  thrustFactor(): number {
    let c = (this.cond[Part.ENGINE_L] + this.cond[Part.ENGINE_R]) * 0.5;
    if ((this.cond[Part.ENGINE_L] <= 0.0) !== (this.cond[Part.ENGINE_R] <= 0.0)) {
      c *= Damage.ENGINE_SURGE;
    }
    return c;
  }

  rotorFactor(): number {
    return this.cond[Part.ROTOR];
  }

  tailFactor(): number {
    return this.cond[Part.TAIL];
  }

  // Turret drive health 0..1 (slower slew when damaged).
  turretFactor(): number {
    return this.cond[Part.TURRET];
  }

  turretJammed(): boolean {
    return this.cond[Part.TURRET] <= Damage.JAM_THRESHOLD;
  }

  failedText(): string {
    const parts: string[] = [];
    if (this.cond[Part.ENGINE_L] <= 0.0) parts.push('ДВ ЛЕВ ОТКАЗ');
    if (this.cond[Part.ENGINE_R] <= 0.0) parts.push('ДВ ПР ОТКАЗ');
    if (this.cond[Part.ROTOR] <= 0.0) parts.push('РОТОР ПОВРЕЖДЁН');
    if (this.cond[Part.TAIL] <= 0.0) parts.push('ХВОСТ РАЗРУШЕН');
    if (this.turretJammed()) parts.push('ТУРЕЛЬ ЗАКЛИНИЛО');
    return parts.join(' · ');
  }
}
