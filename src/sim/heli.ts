import * as THREE from 'three';
import { Damage } from './damage';
import { clamp, heightAt } from './terrain';

export interface PilotCommand {
  pit: number;
  rol: number;
  yaw: number;
  col_abs: number;
  dcol: number;
  snappy: boolean;
}

export const NEUTRAL_CMD: PilotCommand = {
  pit: 0,
  rol: 0,
  yaw: 0,
  col_abs: -1,
  dcol: 0,
  snappy: false,
};

const _invRot = new THREE.Quaternion();
const _vb = new THREE.Vector3();
const _ab = new THREE.Vector3();
const _upv = new THREE.Vector3();
const _fw = new THREE.Vector3();
const _rt = new THREE.Vector3();
const _axis = new THREE.Vector3();
const _dq = new THREE.Quaternion();
const _lv = new THREE.Quaternion();
const _yAxis = new THREE.Vector3(0, 1, 0);

export class Heli {
  static readonly G = 9.81;
  static readonly GEAR = 1.9;
  static readonly TAIL_AUTO = 1.0;

  pos = new THREE.Vector3(0, Heli.GEAR, 0);
  vel = new THREE.Vector3();
  rot = new THREE.Quaternion();
  w = new THREE.Vector3();

  i_col = 0;
  i_pit = 0;
  i_rol = 0;
  i_yaw = 0;

  e_pit = 0;
  e_rol = 0;
  e_yaw = 0;
  e_col = 0;

  isCrashed = false;
  hardcore = false;
  crashMsg = '';
  readonly dmg = new Damage();

  onCrashed?: (msg: string) => void;
  onReset?: () => void;

  reset(spawn = new THREE.Vector3(0, Heli.GEAR, 0)): void {
    this.pos.copy(spawn);
    this.vel.set(0, 0, 0);
    this.rot.identity();
    this.w.set(0, 0, 0);
    this.i_col = 0;
    this.i_pit = 0;
    this.i_rol = 0;
    this.i_yaw = 0;
    this.e_pit = 0;
    this.e_rol = 0;
    this.e_yaw = 0;
    this.e_col = 0;
    this.isCrashed = false;
    this.crashMsg = '';
    this.dmg.reset();
    this.onReset?.();
  }

  private crash(msg: string): void {
    this.isCrashed = true;
    this.crashMsg = msg;
    this.onCrashed?.(msg);
  }

  forward(out = new THREE.Vector3()): THREE.Vector3 {
    return out.set(0, 0, -1).applyQuaternion(this.rot);
  }

  right(out = new THREE.Vector3()): THREE.Vector3 {
    return out.set(1, 0, 0).applyQuaternion(this.rot);
  }

  agl(): number {
    return Math.max(0.0, this.pos.y - Heli.GEAR - heightAt(this.pos.x, this.pos.z));
  }

  pitchRad(): number {
    this.forward(_fw);
    return Math.asin(clamp(_fw.y, -1.0, 1.0));
  }

  rollRad(): number {
    this.right(_rt);
    return Math.asin(clamp(-_rt.y, -1.0, 1.0));
  }

  headingDeg(): number {
    this.forward(_fw);
    const deg = THREE.MathUtils.radToDeg(Math.atan2(_fw.x, -_fw.z));
    return ((deg % 360) + 360) % 360;
  }

  speedKmh(): number {
    return this.vel.length() * 3.6;
  }

  setHardcore(on: boolean): void {
    this.hardcore = on;
  }

  step(dt: number, cmd: PilotCommand): void {
    if (this.isCrashed) return;
    this.applyCmd(dt, cmd);
    this.integrate(dt);
  }

  private applyCmd(dt: number, cmd: PilotCommand): void {
    const rate = cmd.snappy
      ? this.hardcore
        ? 5.0
        : 25.0
      : this.hardcore
        ? 1.1
        : 4.0;
    const k = 1.0 - Math.exp(-dt * rate);
    this.i_pit += (cmd.pit - this.i_pit) * k;
    this.i_rol += (cmd.rol - this.i_rol) * k;
    this.i_yaw += (cmd.yaw - this.i_yaw) * k;
    if (cmd.col_abs >= 0.0) {
      this.i_col = cmd.col_abs;
    } else {
      this.i_col = clamp(this.i_col + cmd.dcol * dt, 0.0, 1.0);
    }
  }

  private integrate(dt: number): void {
    const tauCol = this.hardcore ? 1.1 : 0.15;
    this.e_col += (this.i_col - this.e_col) * (1.0 - Math.exp(-dt / tauCol));
    const col = this.e_col;

    const tauCyc = this.hardcore ? 0.5 : 0.15;
    const tauPed = this.hardcore ? 0.3 : 0.10;
    this.e_pit += (this.i_pit - this.e_pit) * (1.0 - Math.exp(-dt / tauCyc));
    this.e_rol += (this.i_rol - this.e_rol) * (1.0 - Math.exp(-dt / tauCyc));
    this.e_yaw += (this.i_yaw - this.e_yaw) * (1.0 - Math.exp(-dt / tauPed));

    _invRot.copy(this.rot).invert();
    _vb.copy(this.vel).applyQuaternion(_invRot);
    const hs = Math.hypot(_vb.x, _vb.z);
    const vf = Math.max(0.0, -_vb.z);
    const aglM = this.pos.y - Heli.GEAR - heightAt(this.pos.x, this.pos.z);

    let T = col * (this.hardcore ? 13.0 : 20.0) * (1.0 + 0.1 * Math.min(1.0, hs / 18.0));
    T *= 1.0 + 0.15 * Math.exp(-Math.max(aglM, 0.0) / 5.0);
    if (_vb.y < -8.0 && hs < 12.0) {
      T *= Math.max(0.45, 1.0 - (-_vb.y - 8.0) * 0.07);
    }
    T *= this.dmg.thrustFactor() * this.dmg.rotorFactor();

    const dx = this.hardcore ? 0.0035 : 0.012;
    const dy = this.hardcore ? 0.015 : 0.06;
    const dz = this.hardcore ? 0.0004 : 0.0012;
    const dzc = this.hardcore ? 0.006 : 0.03;

    _ab.set(
      -(dx * Math.abs(_vb.x) + dy) * _vb.x,
      T + 0.0008 * vf * vf - (0.04 * Math.abs(_vb.y) + 0.08) * _vb.y,
      -(dz * Math.abs(_vb.z) + dzc) * _vb.z,
    );
    _ab.applyQuaternion(this.rot);
    _ab.y -= Heli.G;
    this.vel.addScaledVector(_ab, dt);
    this.pos.addScaledVector(this.vel, dt);

    const ef = 0.35 + 0.65 * Math.min(1.0, col / (this.hardcore ? 0.75 : 0.5));
    const dPit = this.hardcore ? 0.45 : 1.4;
    const dRol = this.hardcore ? 0.55 : 1.8;
    const mPit = this.hardcore ? 0.6 : 1.7;
    const mRol = this.hardcore ? 0.8 : 2.4;

    const rf = this.dmg.rotorFactor();
    this.w.x += (-this.e_pit * mPit * ef * rf - dPit * this.w.x) * dt;
    this.w.z += (-this.e_rol * mRol * ef * rf - dRol * this.w.z) * dt;
    if (this.hardcore) {
      this.w.x = clamp(this.w.x, -0.55, 0.55);
      this.w.z = clamp(this.w.z, -0.8, 0.8);
    }
    // Damaged tail weakens the pedals; a destroyed tail rotor leaves the
    // main-rotor torque uncompensated and the helicopter spins.
    const tf = this.dmg.tailFactor();
    this.w.y +=
      (-this.e_yaw * 1.8 * tf -
        (col - 0.49) * 2.5 * (1.0 - Heli.TAIL_AUTO * tf) -
        1.1 * this.w.y -
        0.01 * clamp(_vb.x, -30.0, 30.0) -
        (1.0 - tf) * 2.2 * col) *
      dt;

    const ang = this.w.length() * dt;
    if (ang > 1e-8) {
      _axis.copy(this.w).normalize();
      _dq.setFromAxisAngle(_axis, ang);
      this.rot.multiply(_dq).normalize();
    }

    const gh = heightAt(this.pos.x, this.pos.z) + Heli.GEAR;
    if (this.pos.y < gh) {
      _upv.set(0, 1, 0).applyQuaternion(this.rot);
      const tilt = Math.acos(clamp(_upv.y, -1.0, 1.0));
      const h2 = Math.hypot(this.vel.x, this.vel.z);
      const im = -this.vel.y;
      if (im > 5.5) {
        this.crash(`Жёсткая посадка: вертикальная скорость ${im.toFixed(1)} м/с.`);
        return;
      } else if (tilt > 0.6) {
        this.crash('Касание с большим креном или тангажем.');
        return;
      } else if (h2 > 15.0) {
        this.crash(`Слишком высокая скорость при касании: ${Math.trunc(h2 * 3.6)} км/ч.`);
        return;
      }
      this.pos.y = gh;
      if (this.vel.y < 0.0) this.vel.y = 0.0;
      const f = Math.exp(-dt * 1.5);
      this.vel.x *= f;
      this.vel.z *= f;
      this.w.multiplyScalar(Math.exp(-dt * 3.0));
      if (col < 0.42) {
        this.forward(_fw);
        _lv.setFromAxisAngle(_yAxis, Math.atan2(-_fw.x, -_fw.z));
        this.rot.slerp(_lv, 1.0 - Math.exp(-dt * 2.0));
      }
    }
  }
}
