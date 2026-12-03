import * as THREE from 'three';
import { Ballistics } from './ballistics';
import { Heli } from './heli';
import { SeededRng } from './rng';
import type { Targets } from './targets';
import { clamp, heightAt } from './terrain';

export const SHELL_HE = 0;
export const SHELL_AP = 1;
export const SHELL_ATGM = 2;
export const SHELL_NAMES = ['ФУГАС', 'БРОНЕБОЙНЫЙ', 'ПТУР'] as const;

export const PYLONS = [
  new THREE.Vector3(-2.3, -0.35, -1.2),
  new THREE.Vector3(2.3, -0.35, -1.2),
];
export const ATGM_RAILS = [
  new THREE.Vector3(-3.4, -0.2, -1.6),
  new THREE.Vector3(3.4, -0.2, -1.6),
];

interface Bullet {
  pos: THREE.Vector3;
  vel: THREE.Vector3;
  age: number;
  shooter: number;
  shell: number;
  mesh: THREE.Mesh | null;
}

interface Rocket {
  pos: THREE.Vector3;
  vel: THREE.Vector3;
  age: number;
  node: THREE.Group;
  flame: THREE.Mesh;
  dir: THREE.Vector3;
  inherit: THREE.Vector3;
  guided: boolean;
  shooter: number;
  trailTimer: number;
}

interface PuffParticle {
  mesh: THREE.Mesh;
  vel: THREE.Vector3;
  gravity: number;
  age: number;
  maxAge: number;
  startScale: number;
  endScale: number;
  startOpacity: number;
}

interface FlashFx {
  group: THREE.Group;
  mat: THREE.MeshBasicMaterial;
  light: THREE.PointLight;
  age: number;
  maxAge: number;
  maxScale: number;
  maxEnergy: number;
}

const _fwd = new THREE.Vector3();
const _up = new THREE.Vector3();
const _rt = new THREE.Vector3();
const _dir = new THREE.Vector3();
const _prev = new THREE.Vector3();
const _a = new THREE.Vector3();
const _b = new THREE.Vector3();
const _aim = new THREE.Vector3();
const _to = new THREE.Vector3();
const _desired = new THREE.Vector3();
const _worldUp = new THREE.Vector3(0, 1, 0);
const _worldRight = new THREE.Vector3(1, 0, 0);
const _lookMat = new THREE.Matrix4();
const _lookTarget = new THREE.Vector3();
const _euler = new THREE.Euler(0, 0, 0, 'YXZ');
const _tmpQ = new THREE.Quaternion();
const _tmpV = new THREE.Vector3();

export class Weapons {
  static readonly POD_CAPACITY = 20;
  static readonly FIRE_INTERVAL = 0.12;
  static readonly MUZZLE_SPEED = 40.0;
  static readonly MOTOR_ACCEL = 170.0;
  static readonly MOTOR_TIME = 1.1;
  static readonly MOTOR_BLEND = 0.35;
  static readonly MOTOR_G = 0.15;
  static readonly LIFETIME = 9.0;
  static readonly SPREAD = 0.004;
  static readonly LAUNCH_ELEV = 0.0175;
  static readonly GRAVITY = 9.81;
  static readonly REARM_RATE = 8.0;
  static readonly PAD_RADIUS = 14.0;

  static readonly ROCKET_DMG = 90.0;
  static readonly ROCKET_SPLASH = 12.0;
  static readonly GUN_MOUNT = new THREE.Vector3(0, -0.75, -4.3);
  static readonly GUN_AMMO = 400;
  static readonly GUN_AP_AMMO = 400;
  static readonly GUN_INTERVAL = 0.05;
  static readonly GUN_SPEED = 715.0;
  static readonly GUN_LIFETIME = 2.5;

  static readonly HE_DMG = 14.0;
  static readonly HE_SPLASH = 4.0;
  static readonly AP_DMG = 26.0;
  static readonly ATGM_SPEED = 300.0;
  static readonly ATGM_TURN = 6.0;
  static readonly ATGM_LIFE = 12.0;
  static readonly ATGM_DMG = 190.0;
  static readonly ATGM_SPLASH = 8.0;
  static readonly ATGM_AMMO = 8;
  static readonly ATGM_INTERVAL = 1.2;
  static readonly ATGM_MUZZLE = 70.0;
  static readonly ATGM_REARM_RATE = 2.0;
  static readonly ATGM_G = 0.1;

  static readonly GUN_YAW_LIM = 1.606;
  static readonly GUN_PITCH_MIN = -1.05;
  static readonly GUN_YAW_FLAT = 1.117;
  static readonly GUN_PITCH_UP = 0.384;
  static readonly GUN_PITCH_AT_YAW_LIM = -0.1222;
  static readonly GUN_REARM_RATE = 40.0;
  static readonly TRACER_EVERY = 3;

  static readonly SELF_SPLASH_R = 9.0;
  static readonly SELF_SPLASH_DMG = 70.0;

  readonly root = new THREE.Group();
  heli!: Heli;
  targets: Targets | null = null;

  pods: [number, number] = [Weapons.POD_CAPACITY, Weapons.POD_CAPACITY];
  rockets: Rocket[] = [];
  bullets: Bullet[] = [];
  puffs: PuffParticle[] = [];
  flashes: FlashFx[] = [];

  nextPod = 0;
  nextRail = 0;
  cooldown = 0;
  locked = false;
  rearmAcc = 0;
  rng = new SeededRng(4242);

  gunYaw = 0;
  gunPitch = 0;
  gunAmmo = Weapons.GUN_AMMO;
  gunAmmoAp = Weapons.GUN_AP_AMMO;
  gunCd = 0;
  gunAcc = 0;
  gunBarrel = 0;
  shellType = SHELL_HE;
  atgmAmmo = Weapons.ATGM_AMMO;
  atgmAcc = 0;

  laserPoint = new THREE.Vector3();
  laserValid = false;
  tracerN = 0;

  muzzleOf: ((right: boolean) => THREE.Vector3) | null = null;
  flashOf: ((right: boolean) => void) | null = null;

  private readonly rocketGeo = new THREE.CylinderGeometry(0.06, 0.06, 1.6, 6);
  private readonly rocketMat = new THREE.MeshStandardMaterial({
    color: 0x5a5f50,
    roughness: 0.65,
    metalness: 0.35,
  });
  private readonly flameGeo = new THREE.SphereGeometry(0.14, 8, 5);
  private readonly flameMat = new THREE.MeshBasicMaterial({ color: 0xffbf4d });
  private readonly puffGeo = new THREE.SphereGeometry(0.5, 6, 4);
  private readonly tracerGeo = new THREE.BoxGeometry(0.07, 0.07, 3.0);
  private readonly tracerMat = new THREE.MeshBasicMaterial({ color: 0xffd959 });
  private readonly flashGeo = new THREE.SphereGeometry(1.0, 10, 6);

  capacity(): number {
    return Weapons.POD_CAPACITY * PYLONS.length;
  }

  gunPool(): number {
    return this.shellType === SHELL_HE ? this.gunAmmo : this.gunAmmoAp;
  }

  gunCap(): number {
    return this.shellType === SHELL_HE ? Weapons.GUN_AMMO : Weapons.GUN_AP_AMMO;
  }

  ammoTotal(): number {
    return this.pods[0] + this.pods[1];
  }

  private muzzleBody(right: boolean): THREE.Vector3 {
    if (this.muzzleOf) return this.muzzleOf(right);
    return Weapons.GUN_MOUNT;
  }

  gunMuzzleWorld(out = new THREE.Vector3()): THREE.Vector3 {
    if (this.muzzleOf) {
      const r = this.muzzleOf(true);
      const l = this.muzzleOf(false);
      out.copy(r).add(l).multiplyScalar(0.5);
    } else {
      out.copy(Weapons.GUN_MOUNT);
    }
    return out.applyQuaternion(this.heli.rot).add(this.heli.pos);
  }

  gunBasis(out = new THREE.Quaternion()): THREE.Quaternion {
    _euler.set(this.gunPitch, this.gunYaw, 0, 'YXZ');
    return out.setFromEuler(_euler);
  }

  gunDirBody(out = new THREE.Vector3()): THREE.Vector3 {
    this.gunBasis(_tmpQ);
    return out.set(0, 0, -1).applyQuaternion(_tmpQ);
  }

  gunDirWorld(out = new THREE.Vector3()): THREE.Vector3 {
    return this.gunDirBody(out).applyQuaternion(this.heli.rot);
  }

  reload(): void {
    this.pods = [Weapons.POD_CAPACITY, Weapons.POD_CAPACITY];
    this.gunAmmo = Weapons.GUN_AMMO;
    this.gunAmmoAp = Weapons.GUN_AP_AMMO;
    this.atgmAmmo = Weapons.ATGM_AMMO;
    this.locked = true;
    this.cooldown = 0;
  }

  gunPitchMax(): number {
    const a = Math.abs(this.gunYaw);
    if (a <= Weapons.GUN_YAW_FLAT) return Weapons.GUN_PITCH_UP;
    const slope =
      (Weapons.GUN_PITCH_AT_YAW_LIM - Weapons.GUN_PITCH_UP) /
      (Weapons.GUN_YAW_LIM - Weapons.GUN_YAW_FLAT);
    return clamp(
      Weapons.GUN_PITCH_UP + (a - Weapons.GUN_YAW_FLAT) * slope,
      Weapons.GUN_PITCH_AT_YAW_LIM,
      Weapons.GUN_PITCH_UP,
    );
  }

  private yawMaxForPitch(pitch: number): number {
    if (pitch <= Weapons.GUN_PITCH_AT_YAW_LIM) return Weapons.GUN_YAW_LIM;
    const slope =
      (Weapons.GUN_PITCH_AT_YAW_LIM - Weapons.GUN_PITCH_UP) /
      (Weapons.GUN_YAW_LIM - Weapons.GUN_YAW_FLAT);
    return clamp(
      Weapons.GUN_YAW_FLAT + (pitch - Weapons.GUN_PITCH_UP) / slope,
      Weapons.GUN_YAW_FLAT,
      Weapons.GUN_YAW_LIM,
    );
  }

  aimGun(dyaw: number, dpitch: number): void {
    if (this.heli.dmg.turretJammed()) return;
    const slew = this.heli.dmg.turretFactor();
    dyaw *= slew;
    dpitch *= slew;
    const side =
      this.gunYaw !== 0 ? Math.sign(this.gunYaw) : dyaw !== 0 ? Math.sign(dyaw) : 1.0;
    const a = Math.abs(this.gunYaw);
    const da = side * dyaw;
    const s =
      (Weapons.GUN_PITCH_AT_YAW_LIM - Weapons.GUN_PITCH_UP) /
      (Weapons.GUN_YAW_LIM - Weapons.GUN_YAW_FLAT);
    let a2 = a + da;
    let p2 = this.gunPitch + dpitch;
    if (
      da >= 0.0 &&
      p2 > Weapons.GUN_PITCH_AT_YAW_LIM &&
      a2 > this.yawMaxForPitch(p2) &&
      dpitch > s * da
    ) {
      const k = 1.0 / (1.0 + s * s);
      const w = (da + dpitch * s) * k;
      a2 = clamp(a + w, Weapons.GUN_YAW_FLAT, Weapons.GUN_YAW_LIM);
      p2 = clamp(this.gunPitch + w * s, Weapons.GUN_PITCH_AT_YAW_LIM, Weapons.GUN_PITCH_UP);
    } else {
      a2 = clamp(a2, 0.0, Weapons.GUN_YAW_LIM);
      p2 = clamp(p2, Weapons.GUN_PITCH_MIN, Weapons.GUN_PITCH_UP);
    }
    this.gunYaw = side * a2;
    this.gunPitch = clamp(p2, Weapons.GUN_PITCH_MIN, this.gunPitchMax());
  }

  step(
    dt: number,
    trigger: boolean,
    gunTrigger = false,
    rocketShooter = 0,
    gunShooter = 0,
  ): void {
    this.cooldown = Math.max(0, this.cooldown - dt);
    if (!trigger) this.locked = false;
    if (trigger && !this.locked && this.cooldown <= 0 && !this.heli.isCrashed) {
      this.launchRocket(rocketShooter);
    }

    this.gunCd = Math.max(0, this.gunCd - dt);
    if (gunTrigger && this.gunCd <= 0 && !this.heli.isCrashed) {
      if (this.shellType === SHELL_ATGM) {
        this.fireAtgm(gunShooter);
      } else {
        this.fireGun(gunShooter);
      }
    }

    this.stepVisuals(dt);
    this.rearm(dt);
    this.rearmGun(dt);
    this.rearmAtgm(dt);
  }

  stepVisuals(dt: number): void {
    this.updateLaser();
    this.updateRockets(dt);
    this.updateBullets(dt);
    this.updateFx(dt);
  }

  private updateLaser(): void {
    this.laserValid = false;
    if (this.heli.isCrashed) return;
    const origin = this.gunMuzzleWorld(_a);
    const dir = this.gunDirWorld(_b);
    const res = Ballistics.rayHit(origin, dir, 4500.0, this.targets);
    if (!res) return;
    this.laserPoint.copy(res.pos);
    this.laserValid = true;
  }

  private launchRocket(shooter: number): void {
    let p = this.nextPod;
    if (this.pods[p] <= 0) p = 1 - p;
    if (this.pods[p] <= 0) {
      this.cooldown = 0.3;
      return;
    }
    this.pods[p] -= 1;
    this.nextPod = 1 - p;
    this.cooldown = Weapons.FIRE_INTERVAL;

    const rot = this.heli.rot;
    _fwd.set(0, 0, -1).applyQuaternion(rot);
    _up.set(0, 1, 0).applyQuaternion(rot);
    _rt.set(1, 0, 0).applyQuaternion(rot);

    const spreadY = Weapons.LAUNCH_ELEV + this.rng.gaussian(0, Weapons.SPREAD);
    const spreadX = this.rng.gaussian(0, Weapons.SPREAD);
    _dir
      .copy(_fwd)
      .addScaledVector(_up, spreadY)
      .addScaledVector(_rt, spreadX)
      .normalize();

    const rp = PYLONS[p].clone().applyQuaternion(rot).add(this.heli.pos);
    const rv = this.heli.vel.clone().addScaledVector(_dir, Weapons.MUZZLE_SPEED);
    this.spawnRocket(rp, rv, _dir.clone(), this.heli.vel.clone(), false, shooter);
  }

  private fireGun(shooter: number): void {
    if (this.gunPool() <= 0 || this.heli.dmg.turretJammed()) {
      this.gunCd = 0.3;
      return;
    }
    if (this.shellType === SHELL_HE) {
      this.gunAmmo -= 1;
    } else {
      this.gunAmmoAp -= 1;
    }
    this.gunCd = Weapons.GUN_INTERVAL;

    const rot = this.heli.rot;
    const dir = this.gunDirWorld(_dir);
    const right = this.gunBarrel === 0;
    const muzzle = this.muzzleBody(right).clone().applyQuaternion(rot).add(this.heli.pos);
    this.gunBarrel = 1 - this.gunBarrel;

    this.flashOf?.(right);
    this.spawnMuzzleSmoke(muzzle);

    const vel = this.heli.vel.clone().addScaledVector(dir, Weapons.GUN_SPEED);
    this.spawnBullet(muzzle, vel, shooter, this.shellType);
  }

  private fireAtgm(shooter: number): void {
    if (this.atgmAmmo <= 0) {
      this.gunCd = 0.3;
      return;
    }
    this.atgmAmmo -= 1;
    this.gunCd = Weapons.ATGM_INTERVAL;

    const rot = this.heli.rot;
    const dir = this.gunDirWorld(_dir).clone();
    const rail = ATGM_RAILS[this.nextRail];
    this.nextRail = 1 - this.nextRail;
    const muzzle = rail.clone().applyQuaternion(rot).add(this.heli.pos);
    const vel = this.heli.vel.clone().addScaledVector(dir, Weapons.ATGM_MUZZLE);
    this.spawnRocket(muzzle, vel, dir, this.heli.vel.clone(), true, shooter);
  }

  private spawnRocket(
    pos: THREE.Vector3,
    vel: THREE.Vector3,
    dir: THREE.Vector3,
    inherit: THREE.Vector3,
    guided: boolean,
    shooter: number,
  ): void {
    const node = new THREE.Group();
    const body = new THREE.Mesh(this.rocketGeo, this.rocketMat);
    body.rotation.x = Math.PI / 2;
    node.add(body);
    const flame = new THREE.Mesh(this.flameGeo, this.flameMat);
    flame.position.set(0, 0, 0.9);
    node.add(flame);
    this.root.add(node);

    const r: Rocket = {
      pos,
      vel,
      age: 0,
      node,
      flame,
      dir,
      inherit,
      guided,
      shooter,
      trailTimer: 0,
    };
    this.orientObject(r.node, r.pos, r.vel);
    this.rockets.push(r);
  }

  private spawnBullet(pos: THREE.Vector3, vel: THREE.Vector3, shooter: number, shell: number): void {
    this.tracerN++;
    let mesh: THREE.Mesh | null = null;
    if (this.tracerN % Weapons.TRACER_EVERY === 0) {
      mesh = new THREE.Mesh(this.tracerGeo, this.tracerMat);
      this.root.add(mesh);
      this.orientObject(mesh, pos, vel);
    }
    this.bullets.push({
      pos,
      vel,
      age: 0,
      shooter,
      shell: clamp(shell, SHELL_HE, SHELL_AP),
      mesh,
    });
  }

  private orientObject(obj: THREE.Object3D, pos: THREE.Vector3, vel: THREE.Vector3): void {
    if (vel.lengthSq() < 1e-8) return;
    _tmpV.copy(vel).normalize();
    const upv = Math.abs(_tmpV.y) < 0.99 ? _worldUp : _worldRight;
    obj.position.copy(pos);
    _lookTarget.copy(pos).add(_tmpV);
    _lookMat.lookAt(pos, _lookTarget, upv);
    obj.quaternion.setFromRotationMatrix(_lookMat);
  }

  private updateRockets(dt: number): void {
    for (let i = this.rockets.length - 1; i >= 0; i--) {
      const r = this.rockets[i];
      r.age += dt;
      if (r.guided) {
        this.guideAtgm(r, dt);
        r.vel.y -= Weapons.GRAVITY * Weapons.ATGM_G * dt;
        if (r.age >= Weapons.MOTOR_TIME && r.flame.visible) {
          r.flame.visible = false;
        }
      } else if (r.age < Weapons.MOTOR_TIME) {
        const blend = 1.0 - clamp(r.age / Weapons.MOTOR_BLEND, 0.0, 1.0);
        r.vel
          .copy(r.inherit)
          .multiplyScalar(blend)
          .addScaledVector(r.dir, Weapons.MUZZLE_SPEED + Weapons.MOTOR_ACCEL * r.age);
        r.vel.y -= Weapons.GRAVITY * Weapons.MOTOR_G * r.age;
      } else {
        if (r.flame.visible) r.flame.visible = false;
        r.vel.y -= Weapons.GRAVITY * dt;
      }

      if (r.age < Weapons.MOTOR_TIME) {
        r.trailTimer += dt;
        if (r.trailTimer >= 0.03) {
          r.trailTimer = 0;
          this.spawnPuff(
            r.pos,
            new THREE.Vector3((Math.random() - 0.5) * 0.6, 0.4 + Math.random() * 0.4, (Math.random() - 0.5) * 0.6),
            0.2,
            1.4,
            0.55,
            1.15,
            0xd9d9d9,
            0.55,
            0,
          );
        }
      }

      _prev.copy(r.pos);
      r.pos.addScaledVector(r.vel, dt);

      let hit: THREE.Vector3 | null = null;
      if (this.targets) {
        const th = this.targets.hitSegment(_prev, r.pos);
        if (th) hit = th.pos;
      }
      if (!hit) {
        hit = this.groundHit(_prev, r.pos);
      }
      if (hit) {
        this.explode(hit, r.guided ? 1.2 : 1.0);
        if (this.targets) {
          if (r.guided) {
            this.targets.splash(hit, Weapons.ATGM_SPLASH, Weapons.ATGM_DMG, r.shooter);
          } else {
            this.targets.splash(hit, Weapons.ROCKET_SPLASH, Weapons.ROCKET_DMG, r.shooter);
          }
        }
        this.root.remove(r.node);
        this.rockets.splice(i, 1);
        continue;
      }

      const life = r.guided ? Weapons.ATGM_LIFE : Weapons.LIFETIME;
      if (r.age > life || Math.abs(r.pos.x) > 4500 || Math.abs(r.pos.z) > 4500) {
        this.root.remove(r.node);
        this.rockets.splice(i, 1);
        continue;
      }

      this.orientObject(r.node, r.pos, r.vel);
    }
  }

  private guideAtgm(r: Rocket, dt: number): void {
    const origin = this.gunMuzzleWorld(_a);
    const adir = this.gunDirWorld(_b);
    if (this.laserValid) {
      _aim.copy(this.laserPoint);
    } else {
      const along = Math.max(30.0, _tmpV.subVectors(r.pos, origin).dot(adir));
      _aim.copy(origin).addScaledVector(adir, along);
    }
    _to.subVectors(_aim, r.pos);
    const dist = _to.length();
    const vdes = clamp(dist * 3.0, 80.0, Weapons.ATGM_SPEED);
    _desired.copy(_to).multiplyScalar(vdes / Math.max(dist, 0.001));
    r.vel.lerp(_desired, Math.min(1.0, Weapons.ATGM_TURN * dt));
  }

  private updateBullets(dt: number): void {
    for (let i = this.bullets.length - 1; i >= 0; i--) {
      const b = this.bullets[i];
      b.age += dt;
      b.vel.y -= Weapons.GRAVITY * dt;
      _prev.copy(b.pos);
      b.pos.addScaledVector(b.vel, dt);
      let dead = false;

      if (this.targets) {
        const th = this.targets.hitSegment(_prev, b.pos);
        if (th) {
          if (b.shell === SHELL_HE) {
            this.targets.splash(th.pos, Weapons.HE_SPLASH, Weapons.HE_DMG, b.shooter);
            this.explode(th.pos, 0.55);
          } else {
            this.targets.hit(th.id, Weapons.AP_DMG, b.shooter);
            this.spawnSpark(th.pos);
          }
          dead = true;
        }
      }

      if (!dead) {
        const g = this.groundHit(_prev, b.pos);
        if (g) {
          if (b.shell === SHELL_HE) {
            this.explode(g, 0.55);
          } else if (b.shell === SHELL_AP) {
            this.spawnDirt(g);
          } else {
            this.spawnSpark(g);
          }
          dead = true;
        }
      }

      if (dead || b.age > Weapons.GUN_LIFETIME) {
        if (b.mesh) this.root.remove(b.mesh);
        this.bullets.splice(i, 1);
        continue;
      }

      if (b.mesh) {
        this.orientObject(b.mesh, b.pos, b.vel);
      }
    }
  }

  private groundHit(a: THREE.Vector3, b: THREE.Vector3): THREE.Vector3 | null {
    const n = Math.max(1, Math.ceil(a.distanceTo(b) / 2.0));
    for (let k = 1; k <= n; k++) {
      _tmpV.copy(a).lerp(b, k / n);
      const h = heightAt(_tmpV.x, _tmpV.z);
      if (_tmpV.y <= h) {
        return new THREE.Vector3(_tmpV.x, h, _tmpV.z);
      }
    }
    return null;
  }

  explode(p: THREE.Vector3, power = 1.0): void {
    // Own blasts damage the airframe when they go off close to it.
    _tmpQ.copy(this.heli.rot).invert();
    _tmpV.copy(p).sub(this.heli.pos).applyQuaternion(_tmpQ);
    this.heli.dmg.hitNear(
      _tmpV,
      Weapons.SELF_SPLASH_R * power,
      Weapons.SELF_SPLASH_DMG * power,
    );

    const group = new THREE.Group();
    group.position.set(p.x, p.y + 0.5, p.z);
    const mat = new THREE.MeshBasicMaterial({
      color: new THREE.Color(1.0, 0.7, 0.25),
      transparent: true,
      opacity: 0.9,
      depthWrite: false,
    });
    const sphere = new THREE.Mesh(this.flashGeo, mat);
    group.add(sphere);
    const light = new THREE.PointLight(0xffa64d, 8.0 * power, 40.0 * power, 1.5);
    group.add(light);
    this.root.add(group);
    this.flashes.push({
      group,
      mat,
      light,
      age: 0,
      maxAge: 0.45,
      maxScale: 6.0 * power,
      maxEnergy: 8.0 * power,
    });

    for (let i = 0; i < 18; i++) {
      const ang = Math.random() * Math.PI * 2;
      const spd = (4.0 + Math.random() * 9.0) * power;
      const up = (5.0 + Math.random() * 9.0) * power;
      this.spawnPuff(
        p,
        new THREE.Vector3(Math.cos(ang) * spd, up, Math.sin(ang) * spd),
        -3.0,
        2.2,
        1.8 * power,
        4.6 * power,
        0x594d40,
        0.75,
        0,
      );
    }
  }

  private spawnDirt(p: THREE.Vector3): void {
    for (let i = 0; i < 10; i++) {
      const ang = Math.random() * Math.PI * 2;
      const spd = 1.5 + Math.random() * 3.0;
      const up = 4.5 + Math.random() * 5.0;
      this.spawnPuff(
        p,
        new THREE.Vector3(Math.cos(ang) * spd, up, Math.sin(ang) * spd),
        -16.0,
        1.1,
        0.5,
        1.3,
        0x6b5438,
        0.85,
        0,
      );
    }
  }

  private spawnSpark(p: THREE.Vector3): void {
    for (let i = 0; i < 5; i++) {
      const ang = Math.random() * Math.PI * 2;
      const spd = 2.0 + Math.random() * 3.5;
      const up = 2.0 + Math.random() * 3.5;
      this.spawnPuff(
        p,
        new THREE.Vector3(Math.cos(ang) * spd, up, Math.sin(ang) * spd),
        -6.0,
        0.55,
        0.3,
        0.75,
        0x806b4d,
        0.8,
        1, // layer 1: hidden from gun cam
      );
    }
  }

  private spawnMuzzleSmoke(p: THREE.Vector3): void {
    for (let i = 0; i < 3; i++) {
      this.spawnPuff(
        p,
        new THREE.Vector3(
          (Math.random() - 0.5) * 1.4,
          0.4 + Math.random() * 0.8,
          (Math.random() - 0.5) * 1.4,
        ),
        0.8,
        0.75,
        0.15,
        0.35,
        0xbfbfbf,
        0.26,
        0,
      );
    }
  }

  private spawnPuff(
    pos: THREE.Vector3,
    vel: THREE.Vector3,
    gravity: number,
    maxAge: number,
    startScale: number,
    endScale: number,
    colorHex: number,
    startOpacity: number,
    layer: number,
  ): void {
    if (this.puffs.length > 260) {
      const old = this.puffs.shift()!;
      this.root.remove(old.mesh);
      (old.mesh.material as THREE.Material).dispose();
    }
    const mat = new THREE.MeshStandardMaterial({
      color: colorHex,
      roughness: 1.0,
      transparent: true,
      opacity: startOpacity,
      depthWrite: false,
    });
    const mesh = new THREE.Mesh(this.puffGeo, mat);
    mesh.position.copy(pos);
    mesh.scale.setScalar(startScale);
    mesh.layers.set(layer);
    this.root.add(mesh);
    this.puffs.push({
      mesh,
      vel,
      gravity,
      age: 0,
      maxAge,
      startScale,
      endScale,
      startOpacity,
    });
  }

  private updateFx(dt: number): void {
    for (let i = this.flashes.length - 1; i >= 0; i--) {
      const f = this.flashes[i];
      f.age += dt;
      const t = clamp(f.age / f.maxAge, 0, 1);
      if (t >= 1) {
        this.root.remove(f.group);
        f.mat.dispose();
        this.flashes.splice(i, 1);
        continue;
      }
      f.group.scale.setScalar(1.0 + (f.maxScale - 1.0) * t);
      f.mat.opacity = 0.9 * (1.0 - t);
      f.light.intensity = f.maxEnergy * (1.0 - t);
    }

    for (let i = this.puffs.length - 1; i >= 0; i--) {
      const p = this.puffs[i];
      p.age += dt;
      const t = p.age / p.maxAge;
      if (t >= 1) {
        this.root.remove(p.mesh);
        (p.mesh.material as THREE.Material).dispose();
        this.puffs.splice(i, 1);
        continue;
      }
      p.vel.y += p.gravity * dt;
      p.mesh.position.addScaledVector(p.vel, dt);
      p.mesh.scale.setScalar(THREE.MathUtils.lerp(p.startScale, p.endScale, t));
      (p.mesh.material as THREE.MeshStandardMaterial).opacity = p.startOpacity * (1.0 - t);
    }
  }

  private onPad(): boolean {
    return (
      !this.heli.isCrashed &&
      Math.hypot(this.heli.pos.x, this.heli.pos.z) < Weapons.PAD_RADIUS &&
      this.heli.agl() < 0.5 &&
      this.heli.vel.length() < 1.5
    );
  }

  private rearm(dt: number): void {
    if (this.ammoTotal() >= this.capacity() || !this.onPad()) {
      this.rearmAcc = 0;
      return;
    }
    this.rearmAcc += Weapons.REARM_RATE * dt;
    while (this.rearmAcc >= 1.0 && this.ammoTotal() < this.capacity()) {
      this.rearmAcc -= 1.0;
      const j = this.pods[0] <= this.pods[1] ? 0 : 1;
      this.pods[j] += 1;
    }
  }

  private rearmGun(dt: number): void {
    if (
      (this.gunAmmo >= Weapons.GUN_AMMO && this.gunAmmoAp >= Weapons.GUN_AP_AMMO) ||
      !this.onPad()
    ) {
      this.gunAcc = 0;
      return;
    }
    this.gunAcc += Weapons.GUN_REARM_RATE * dt;
    while (
      this.gunAcc >= 1.0 &&
      (this.gunAmmo < Weapons.GUN_AMMO || this.gunAmmoAp < Weapons.GUN_AP_AMMO)
    ) {
      this.gunAcc -= 1.0;
      if (this.gunAmmo < Weapons.GUN_AMMO) this.gunAmmo += 1;
      else this.gunAmmoAp += 1;
    }
  }

  private rearmAtgm(dt: number): void {
    if (this.atgmAmmo >= Weapons.ATGM_AMMO || !this.onPad()) {
      this.atgmAcc = 0;
      return;
    }
    this.atgmAcc += Weapons.ATGM_REARM_RATE * dt;
    while (this.atgmAcc >= 1.0 && this.atgmAmmo < Weapons.ATGM_AMMO) {
      this.atgmAcc -= 1.0;
      this.atgmAmmo += 1;
    }
  }
}
