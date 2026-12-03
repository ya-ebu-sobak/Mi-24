import * as THREE from 'three';
import { SeededRng } from './rng';
import { clamp, heightAt } from './terrain';

export type TargetKind = 'tank' | 'truck';

interface TargetCfg {
  hp: number;
  radius: number;
  speed: number;
}

const KINDS: Record<TargetKind, TargetCfg> = {
  tank: { hp: 160.0, radius: 3.2, speed: 4.0 },
  truck: { hp: 60.0, radius: 2.6, speed: 9.0 },
};

const PLAN: Array<[TargetKind, number]> = [
  ['tank', 8],
  ['truck', 8],
];

export interface TargetEntity {
  id: number;
  kind: TargetKind;
  hp: number;
  maxHp: number;
  radius: number;
  centerX: number;
  centerZ: number;
  rPath: number;
  phase: number;
  omega: number;
  pos: THREE.Vector3;
  dir: THREE.Vector3;
  alive: boolean;
  tint: number;
  group: THREE.Group;
  meshes: THREE.Mesh[];
}

export interface HitSegmentResult {
  id: number;
  pos: THREE.Vector3;
}

const _ab = new THREE.Vector3();
const _c = new THREE.Vector3();
const _q = new THREE.Vector3();
const _lookMat = new THREE.Matrix4();
const _up = new THREE.Vector3(0, 1, 0);
const _targetPos = new THREE.Vector3();

export class Targets {
  readonly root = new THREE.Group();
  clock = 0;
  targets: TargetEntity[] = [];
  seedUsed = 12345;

  onDestroyed?: (id: number, killer: number, pos: THREE.Vector3) => void;

  private readonly wreckMat = new THREE.MeshStandardMaterial({
    color: new THREE.Color(0.08, 0.08, 0.07),
    roughness: 1.0,
    metalness: 0.1,
  });

  spawn(worldSeed: number): void {
    this.seedUsed = worldSeed;
    const rng = new SeededRng(worldSeed + 777);
    for (const [kind, count] of PLAN) {
      const cfg = KINDS[kind];
      for (let k = 0; k < count; k++) {
        const angle = rng.next() * Math.PI * 2;
        const dist = rng.range(350.0, 2200.0);
        const phase = rng.next() * Math.PI * 2;
        let rPath = 0;
        let omega = 0;
        if (rng.next() < 0.6) {
          rPath = rng.range(25.0, 110.0);
          omega = (cfg.speed / rPath) * (rng.next() < 0.5 ? 1.0 : -1.0);
        }
        const tint = rng.range(0.85, 1.1);
        const { group, meshes } = this.buildMesh(kind, tint);
        this.root.add(group);
        const tg: TargetEntity = {
          id: this.targets.length,
          kind,
          hp: cfg.hp,
          maxHp: cfg.hp,
          radius: cfg.radius,
          centerX: Math.cos(angle) * dist,
          centerZ: Math.sin(angle) * dist,
          rPath,
          phase,
          omega,
          pos: new THREE.Vector3(),
          dir: new THREE.Vector3(0, 0, -1),
          alive: true,
          tint,
          group,
          meshes,
        };
        this.targets.push(tg);
        this.place(tg);
      }
    }
  }

  respawn(): void {
    for (const tg of this.targets) {
      this.root.remove(tg.group);
      for (const m of tg.meshes) {
        m.geometry.dispose();
        if (Array.isArray(m.material)) {
          m.material.forEach((mat) => mat.dispose());
        } else {
          m.material.dispose();
        }
      }
    }
    this.targets = [];
    this.clock = 0;
    this.spawn(this.seedUsed);
  }

  private buildMesh(kind: TargetKind, k: number): { group: THREE.Group; meshes: THREE.Mesh[] } {
    const group = new THREE.Group();
    const meshes: THREE.Mesh[] = [];
    const addBox = (w: number, h: number, d: number, x: number, y: number, z: number, color: THREE.Color) => {
      const geo = new THREE.BoxGeometry(w, h, d);
      const mat = new THREE.MeshStandardMaterial({ color, roughness: 0.78, metalness: 0.15 });
      const mesh = new THREE.Mesh(geo, mat);
      mesh.position.set(x, y, z);
      mesh.castShadow = true;
      mesh.receiveShadow = true;
      group.add(mesh);
      meshes.push(mesh);
    };

    if (kind === 'tank') {
      const g = new THREE.Color(0.28 * k, 0.33 * k, 0.2 * k);
      const d = new THREE.Color(0.18 * k, 0.2 * k, 0.14 * k);
      addBox(0.8, 0.9, 7.4, -1.5, 0.45, 0, d);
      addBox(0.8, 0.9, 7.4, 1.5, 0.45, 0, d);
      addBox(3.0, 0.9, 6.8, 0, 1.0, 0, g);
      addBox(2.3, 0.8, 3.0, 0, 1.85, 0.4, g);
      addBox(0.2, 0.2, 3.6, 0, 1.9, -2.2, d);
    } else {
      const g = new THREE.Color(0.35 * k, 0.37 * k, 0.26 * k);
      const d = new THREE.Color(0.15 * k, 0.15 * k, 0.12 * k);
      addBox(2.4, 0.4, 6.5, 0, 0.8, 0, d);
      addBox(2.4, 1.5, 1.8, 0, 1.75, -2.2, g);
      addBox(2.5, 1.8, 3.8, 0, 1.9, 1.2, g);
      addBox(2.6, 0.7, 0.7, 0, 0.35, -2.0, d);
      addBox(2.6, 0.7, 0.7, 0, 0.35, 2.2, d);
    }
    return { group, meshes };
  }

  step(dt: number): void {
    this.clock += dt;
    for (const tg of this.targets) {
      if (tg.alive) {
        this.place(tg);
      }
    }
  }

  private place(tg: TargetEntity): void {
    const a = tg.phase + tg.omega * this.clock;
    const x = tg.centerX + Math.cos(a) * tg.rPath;
    const z = tg.centerZ + Math.sin(a) * tg.rPath;
    tg.pos.set(x, heightAt(x, z), z);
    if (tg.omega !== 0) {
      const s = Math.sign(tg.omega);
      tg.dir.set(-Math.sin(a) * s, 0, Math.cos(a) * s);
    } else {
      tg.dir.set(Math.cos(tg.phase), 0, Math.sin(tg.phase));
    }
    tg.group.position.copy(tg.pos);
    // Orient -Z along tg.dir (matches Godot Basis.looking_at(tg.dir, Vector3.UP))
    _targetPos.copy(tg.pos).add(tg.dir);
    _lookMat.lookAt(tg.pos, _targetPos, _up);
    tg.group.quaternion.setFromRotationMatrix(_lookMat);
  }

  hitSegment(a: THREE.Vector3, b: THREE.Vector3): HitSegmentResult | null {
    let best: HitSegmentResult | null = null;
    let bestT = 2.0;
    _ab.subVectors(b, a);
    const l2 = _ab.lengthSq();
    for (const tg of this.targets) {
      if (!tg.alive) continue;
      _c.set(tg.pos.x, tg.pos.y + tg.radius * 0.55, tg.pos.z);
      const t = l2 < 0.000001 ? 0.0 : clamp(_q.subVectors(_c, a).dot(_ab) / l2, 0.0, 1.0);
      _q.copy(a).addScaledVector(_ab, t);
      if (_q.distanceTo(_c) <= tg.radius && t < bestT) {
        bestT = t;
        best = { id: tg.id, pos: _q.clone() };
      }
    }
    return best;
  }

  hit(id: number, dmg: number, killer = 0): void {
    if (id < 0 || id >= this.targets.length) return;
    const tg = this.targets[id];
    if (!tg.alive) return;
    tg.hp -= dmg;
    if (tg.hp <= 0.0) {
      this.destroyTarget(tg);
      this.onDestroyed?.(id, killer, tg.pos.clone());
    }
  }

  splash(p: THREE.Vector3, radius: number, dmg: number, killer = 0): void {
    for (const tg of this.targets) {
      if (!tg.alive) continue;
      _c.set(tg.pos.x, tg.pos.y + tg.radius * 0.55, tg.pos.z);
      const d = _c.distanceTo(p);
      const f = 1.0 - clamp((d - tg.radius) / radius, 0.0, 1.0);
      if (f > 0.0) {
        this.hit(tg.id, dmg * f, killer);
      }
    }
  }

  private destroyTarget(tg: TargetEntity): void {
    tg.alive = false;
    tg.hp = 0;
    for (const m of tg.meshes) {
      m.material = this.wreckMat;
    }
  }

  getPos(id: number): THREE.Vector3 {
    return this.targets[id].pos;
  }

  targetVel(id: number, out = new THREE.Vector3()): THREE.Vector3 {
    if (id < 0 || id >= this.targets.length) return out.set(0, 0, 0);
    const tg = this.targets[id];
    if (!tg.alive) return out.set(0, 0, 0);
    return out.copy(tg.dir).multiplyScalar(Math.abs(tg.rPath * tg.omega));
  }

  total(): number {
    return this.targets.length;
  }

  aliveCount(): number {
    let n = 0;
    for (const tg of this.targets) {
      if (tg.alive) n++;
    }
    return n;
  }
}
