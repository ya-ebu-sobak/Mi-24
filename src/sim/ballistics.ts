import * as THREE from 'three';
import { clamp, heightAt } from './terrain';
import type { Targets } from './targets';

export interface RayHitResult {
  dist: number;
  id: number;
  pos: THREE.Vector3;
}

export interface LeadResult {
  pos: THREE.Vector3;
  tof: number;
}

export interface ImpactResult {
  pos: THREE.Vector3;
  tof: number;
}

const G = 9.81;
const MOTOR_G = 0.15;
const MOTOR_BLEND = 0.35;

const _prev = new THREE.Vector3();
const _p = new THREE.Vector3();
const _a = new THREE.Vector3();
const _b = new THREE.Vector3();
const _m = new THREE.Vector3();
const _vel = new THREE.Vector3();
const _rel = new THREE.Vector3();

export const Ballistics = {
  rayHit(
    from: THREE.Vector3,
    dir: THREE.Vector3,
    maxDist = 4500.0,
    targets: Targets | null = null,
  ): RayHitResult | null {
    let t = 0.0;
    _prev.copy(from);
    let step = 2.0;
    while (t < maxDist) {
      t = Math.min(t + step, maxDist);
      _p.copy(from).addScaledVector(dir, t);
      if (targets) {
        const th = targets.hitSegment(_prev, _p);
        if (th) {
          return {
            dist: from.distanceTo(th.pos),
            id: th.id,
            pos: th.pos,
          };
        }
      }
      if (_p.y <= heightAt(_p.x, _p.z)) {
        _a.copy(_prev);
        _b.copy(_p);
        for (let i = 0; i < 8; i++) {
          _m.copy(_a).lerp(_b, 0.5);
          if (_m.y <= heightAt(_m.x, _m.z)) {
            _b.copy(_m);
          } else {
            _a.copy(_m);
          }
        }
        return {
          dist: from.distanceTo(_b),
          id: -1,
          pos: _b.clone(),
        };
      }
      _prev.copy(_p);
      step = Math.max(2.0, t * 0.01);
    }
    return null;
  },

  gunElevation(v: number, r: number): number {
    if (r < 1.0 || v < 1.0) return 0.0;
    return 0.5 * Math.asin(clamp((G * r) / (v * v), -1.0, 1.0));
  },

  gunTof(v: number, r: number): number {
    return r / Math.max(v, 1.0);
  },

  leadPoint(
    targetPos: THREE.Vector3,
    targetVel: THREE.Vector3,
    shooterPos: THREE.Vector3,
    shooterVel: THREE.Vector3,
    speed: number,
  ): LeadResult {
    _rel.subVectors(targetVel, shooterVel);
    let tof = shooterPos.distanceTo(targetPos) / Math.max(speed, 1.0);
    const aim = targetPos.clone();
    for (let i = 0; i < 3; i++) {
      aim.copy(targetPos).addScaledVector(_rel, tof);
      tof = shooterPos.distanceTo(aim) / Math.max(speed, 1.0);
    }
    return { pos: aim, tof };
  },

  impactPoint(
    origin: THREE.Vector3,
    inherit: THREE.Vector3,
    dir: THREE.Vector3,
    muzzle: number,
    accel: number,
    motorT: number,
    lifetime: number,
    targets: Targets | null = null,
  ): ImpactResult | null {
    _p.copy(origin);
    _vel.set(0, 0, 0);
    let t = 0.0;
    const dt = 0.02;
    while (t < lifetime) {
      _prev.copy(_p);
      if (t < motorT) {
        const blend = 1.0 - clamp(t / MOTOR_BLEND, 0.0, 1.0);
        _vel
          .copy(inherit)
          .multiplyScalar(blend)
          .addScaledVector(dir, muzzle + accel * t);
        _vel.y -= G * MOTOR_G * t;
      } else {
        _vel.y -= G * dt;
      }
      _p.addScaledVector(_vel, dt);
      t += dt;
      if (targets) {
        const th = targets.hitSegment(_prev, _p);
        if (th) {
          return { pos: th.pos, tof: t };
        }
      }
      if (_p.y <= heightAt(_p.x, _p.z)) {
        _a.copy(_prev);
        _b.copy(_p);
        for (let i = 0; i < 8; i++) {
          _m.copy(_a).lerp(_b, 0.5);
          if (_m.y <= heightAt(_m.x, _m.z)) {
            _b.copy(_m);
          } else {
            _a.copy(_m);
          }
        }
        return { pos: _b.clone(), tof: t };
      }
    }
    return null;
  },
};
