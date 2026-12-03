import * as THREE from 'three';
import { Ballistics } from '../sim/ballistics';
import type { Damage } from '../sim/damage';
import { Roles, Seat, type SeatType } from '../sim/roles';
import { Sim } from '../sim/sim';
import { clamp, heightAt } from '../sim/terrain';
import { PYLONS, SHELL_NAMES, Weapons } from '../sim/weapons';
import { HeliAudio } from './audio';
import { Cockpit } from './cockpit';
import { buildWorld, type WorldHandles } from './world';

const WORLD_SEED = 12345;
const FIXED_DT = 1 / 120;
const CFG_VER = 6;
const CAM_CFG_KEY = 'mi24_camera_cfg_v1';

const EYE = new THREE.Vector3(-0.028, 0.41, -3.5);
const GUNNER_SEAT = new THREE.Vector3(0, 0.32, -4.05);

// 21-point sight glass contour in body space (from Mi-35M.obj)
const SIGHT_GLASS: THREE.Vector3[] = [
  new THREE.Vector3(0.075, 0.361, -3.992),
  new THREE.Vector3(-0.13, 0.361, -3.992),
  new THREE.Vector3(-0.13, 0.443, -3.951),
  new THREE.Vector3(-0.128, 0.459, -3.942),
  new THREE.Vector3(-0.124, 0.474, -3.934),
  new THREE.Vector3(-0.116, 0.488, -3.926),
  new THREE.Vector3(-0.106, 0.501, -3.919),
  new THREE.Vector3(-0.093, 0.512, -3.912),
  new THREE.Vector3(-0.079, 0.52, -3.907),
  new THREE.Vector3(-0.063, 0.527, -3.903),
  new THREE.Vector3(-0.045, 0.531, -3.901),
  new THREE.Vector3(-0.027, 0.532, -3.9),
  new THREE.Vector3(-0.009, 0.531, -3.901),
  new THREE.Vector3(0.008, 0.527, -3.903),
  new THREE.Vector3(0.024, 0.52, -3.907),
  new THREE.Vector3(0.039, 0.512, -3.912),
  new THREE.Vector3(0.051, 0.501, -3.919),
  new THREE.Vector3(0.062, 0.488, -3.926),
  new THREE.Vector3(0.069, 0.474, -3.934),
  new THREE.Vector3(0.074, 0.459, -3.942),
  new THREE.Vector3(0.075, 0.443, -3.951),
];

const SHAKE = 0.1;
const SHAKE_HZ = 12.0;
const NECK = new THREE.Vector3(0, -0.1, 0.12);
const HEAD_YAW = 2.1;
const HEAD_UP = 0.75;
const HEAD_DOWN = 0.55;
const HEAD_SIDE = 0.35;
const HEAD_SIDE_STOP = 1.92;
const HEAD_SIDE_STOP_GUNNER_L = 1.658;
const HEAD_SIDE_STOP_GUNNER_R = 1.571;
const HEAD_DIP = 0.12;
const HEAD_LEAN = 0.3;
const GUNNER_RAISE = 0.15;

const GUN_SENS = 0.0016;
const FOV_PILOT = 80.0;
const FOV_MIN = 8.0;
const FOV_MAX = 60.0;
const ZOOM_FOV = 30.0;
const GUN_FOV0 = 35.0;

export interface HudMarker {
  x: number;
  y: number;
  d: number;
  hp: number;
  kind: string;
}

export interface HudFrameState {
  pitch: number;
  roll: number;
  speed: number;
  alt: number;
  vs: number;
  hdg: number;
  col: number;
  crashMsg: string;
  showPanel: boolean;
  ammo: number;
  ammoMax: number;
  seat: SeatType;
  gunAmmo: number;
  gunCap: number;
  gunYaw: number;
  gunPitch: number;
  gunLimited: boolean;
  shellName: string;
  atgm: number;
  atgmCap: number;
  freeLook: boolean;
  fov: number;
  tgtAlive: number;
  tgtTotal: number;
  killsTotal: number;
  gunCam: boolean;
  hasGamepad: boolean;
  markers: HudMarker[];
  rngValid: boolean;
  rngDist: number;
  tof: number;
  ballVis: boolean;
  ballX: number;
  ballY: number;
  ballKind: string;
  leadVis: boolean;
  leadX: number;
  leadY: number;
  lockVis: boolean;
  lockX: number;
  lockY: number;
  reticleVisible: boolean;
  glassPoly: Array<{ x: number; y: number }>;
  headDegX: number;
  headDegY: number;
  dmg: Damage;
}

export interface UiSnapshot {
  started: boolean;
  menuOpen: boolean;
  crashMsg: string;
  seat: SeatType;
  hardcore: boolean;
  exteriorVisible: boolean;
  showPanel: boolean;
  muted: boolean;
  pointerLocked: boolean;
  pilotOff: [number, number, number];
  gunnerSeatOff: [number, number, number];
  gunnerEyeOff: [number, number, number];
}

const _camForward = new THREE.Vector3();
const _toPoint = new THREE.Vector3();
const _proj = new THREE.Vector3();
const _hb = new THREE.Quaternion();
const _hbEuler = new THREE.Euler(0, 0, 0, 'YXZ');
const _camQuat = new THREE.Quaternion();
const _leanV = new THREE.Vector3();
const _negNeck = new THREE.Vector3();
const _eye = new THREE.Vector3();
const _tmpV = new THREE.Vector3();
const _tmpV2 = new THREE.Vector3();
const _tmpQ = new THREE.Quaternion();
const _rightAxis = new THREE.Vector3();
const _worldRight = new THREE.Vector3(1, 0, 0);

function detectSoftwareGl(): boolean {
  try {
    const probe = document.createElement('canvas');
    const gl = probe.getContext('webgl2');
    if (!gl) return true;
    const ext = gl.getExtension('WEBGL_debug_renderer_info');
    const param = ext ? ext.UNMASKED_RENDERER_WEBGL : gl.RENDERER;
    const gpu = String(gl.getParameter(param));
    gl.getExtension('WEBGL_lose_context')?.loseContext();
    return /SwiftShader|llvmpipe|softpipe|Software|Basic Render/i.test(gpu);
  } catch {
    return false;
  }
}

export class GameEngine {
  readonly sim = new Sim();
  readonly roles = new Roles();
  readonly cockpit = new Cockpit();
  readonly audio = new HeliAudio();

  private readonly container: HTMLElement;
  private readonly renderer: THREE.WebGLRenderer;
  private readonly scene = new THREE.Scene();
  private readonly camera: THREE.PerspectiveCamera;
  private readonly world: WorldHandles;
  private readonly isSoftwareGl: boolean;

  private frameId = 0;
  private disposed = false;
  private lastTime = performance.now();
  private accumulator = 0;

  started = false;
  menuOpen = false;
  showPanel = true;
  seat: SeatType = Seat.PILOT;

  gunFov = GUN_FOV0;
  pilotFov = FOV_PILOT;
  seatFov = FOV_PILOT;
  rmbZoom = false;
  gunCamOn = false;

  gunnerSeatOff = new THREE.Vector3(0, -0.51, -0.7);
  gunnerEyeOff = new THREE.Vector3(-0.053, -0.149, -0.054);
  pilotEyeOff = new THREE.Vector3(0, 0.07, 0.05);

  headX = 0;
  headY = 0;
  freeLook = false;
  private hatActive = false;
  private shakeT = 0;

  onHudFrame?: (frame: HudFrameState) => void;
  onUiChange?: (ui: UiSnapshot) => void;

  private lastUiEmit = 0;
  private cockpitReady = false;

  constructor(container: HTMLElement) {
    this.container = container;
    this.isSoftwareGl = detectSoftwareGl();

    this.renderer = new THREE.WebGLRenderer({
      antialias: !this.isSoftwareGl,
      powerPreference: 'high-performance',
    });
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.05;
    this.renderer.setPixelRatio(
      this.isSoftwareGl ? 1 : Math.min(window.devicePixelRatio, 2),
    );
    this.renderer.shadowMap.enabled = !this.isSoftwareGl;
    this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    this.renderer.setSize(container.clientWidth || window.innerWidth, container.clientHeight || window.innerHeight);

    this.renderer.domElement.style.display = 'block';
    this.renderer.domElement.style.width = '100%';
    this.renderer.domElement.style.height = '100%';
    container.appendChild(this.renderer.domElement);

    const aspect = (container.clientWidth || window.innerWidth) / Math.max(1, container.clientHeight || window.innerHeight);
    this.camera = new THREE.PerspectiveCamera(FOV_PILOT, aspect, 0.03, 9000);
    this.camera.layers.enable(0);
    this.camera.layers.enable(1);

    this.world = buildWorld(this.scene, this.renderer, WORLD_SEED, this.isSoftwareGl);
    this.scene.add(this.sim.targets.root);
    this.scene.add(this.sim.weapons.root);
    this.scene.add(this.cockpit.root);
    this.sim.spawn(WORLD_SEED);

    this.loadCameraSettings();

    this.sim.heli.onCrashed = () => this.emitUi();
    this.sim.heli.onReset = () => this.emitUi();

    void this.cockpit.build().then((ok) => {
      if (this.disposed) return;
      this.cockpitReady = ok;
      if (ok) {
        this.sim.weapons.muzzleOf = (right) => this.cockpit.gunMuzzleBody(right);
        this.sim.weapons.flashOf = (right) => this.cockpit.flashMuzzle(right);
      }
    });

    if (!this.isSoftwareGl) {
      this.renderer.compile(this.scene, this.camera);
    }

    this.bindEvents();
    this.emitUi();
    this.startLoop();
  }

  private bindEvents(): void {
    window.addEventListener('resize', this.handleResize);
    window.addEventListener('keydown', this.handleKeyDown);
    window.addEventListener('keyup', this.handleKeyUp);
    window.addEventListener('mousemove', this.handleMouseMove);
    window.addEventListener('mousedown', this.handleMouseDown);
    window.addEventListener('mouseup', this.handleMouseUp);
    window.addEventListener('wheel', this.handleWheel, { passive: true });
    window.addEventListener('contextmenu', this.handleContextMenu);
    document.addEventListener('pointerlockchange', this.handlePointerLockChange);
  }

  private unbindEvents(): void {
    window.removeEventListener('resize', this.handleResize);
    window.removeEventListener('keydown', this.handleKeyDown);
    window.removeEventListener('keyup', this.handleKeyUp);
    window.removeEventListener('mousemove', this.handleMouseMove);
    window.removeEventListener('mousedown', this.handleMouseDown);
    window.removeEventListener('mouseup', this.handleMouseUp);
    window.removeEventListener('wheel', this.handleWheel);
    window.removeEventListener('contextmenu', this.handleContextMenu);
    document.removeEventListener('pointerlockchange', this.handlePointerLockChange);
  }

  private handleResize = (): void => {
    const w = this.container.clientWidth || window.innerWidth;
    const h = Math.max(1, this.container.clientHeight || window.innerHeight);
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(w, h);
  };

  private handlePointerLockChange = (): void => {
    this.emitUi();
  };

  requestPointerLock(): void {
    if (this.started && !this.menuOpen && document.pointerLockElement !== this.renderer.domElement) {
      this.renderer.domElement.requestPointerLock?.();
    }
  }

  private exitPointerLock(): void {
    if (document.pointerLockElement) {
      document.exitPointerLock?.();
    }
  }

  startMode(hard: boolean): void {
    this.audio.start();
    if (this.started) return;
    this.started = true;
    this.sim.heli.setHardcore(hard);
    this.requestPointerLock();
    this.emitUi();
  }

  toggleMenu(): void {
    if (!this.started) return;
    this.menuOpen = !this.menuOpen;
    this.roles.ctl.binding = '';
    if (this.menuOpen) {
      this.exitPointerLock();
      this.roles.ctl.keysDown.clear();
      this.roles.ctl.mouseLeft = false;
    } else {
      this.requestPointerLock();
    }
    this.emitUi();
  }

  toggleExterior(): void {
    this.cockpit.setExteriorVisible(!this.cockpit.exteriorVisible);
    this.emitUi();
  }

  togglePanel(): void {
    this.showPanel = !this.showPanel;
    this.emitUi();
  }

  toggleMute(): void {
    this.audio.setMuted(!this.audio.muted);
    this.emitUi();
  }

  resetHeli(): void {
    this.sim.reset();
    this.emitUi();
  }

  respawnTargets(): void {
    this.sim.respawn();
    this.emitUi();
  }

  private handleContextMenu = (e: MouseEvent): void => {
    if (this.started) {
      e.preventDefault();
    }
  };

  private handleKeyDown = (e: KeyboardEvent): void => {
    if (!this.started) return;

    if (e.code === 'F1' || e.code === 'Escape') {
      if (e.code === 'Escape' && document.pointerLockElement) {
        // Browser exits pointer lock on Escape automatically; open menu too
        if (!this.menuOpen) {
          this.toggleMenu();
        }
        return;
      }
      e.preventDefault();
      this.toggleMenu();
      return;
    }

    if (e.code === 'F2') {
      e.preventDefault();
      this.toggleExterior();
      return;
    }

    if (e.code === 'F4') {
      e.preventDefault();
      this.togglePanel();
      return;
    }

    if (e.code === 'F5') {
      e.preventDefault();
      this.respawnTargets();
      return;
    }

    if (!e.repeat) {
      if (e.code === 'AltLeft') {
        e.preventDefault();
        this.freeLook = !this.freeLook;
        if (!this.freeLook) {
          this.headX = 0;
          this.headY = 0;
        }
      } else if (e.code === 'Tab' && !this.menuOpen) {
        e.preventDefault();
        this.seat = this.seat === Seat.PILOT ? Seat.GUNNER : Seat.PILOT;
        this.rmbZoom = false;
        this.gunCamOn = false;
        this.emitUi();
      } else if (e.code === 'KeyR' && !this.menuOpen) {
        this.resetHeli();
      } else if (e.code === 'KeyC' && !this.menuOpen) {
        this.resetView();
      } else if (!this.menuOpen && /^Digit[1-5]$/.test(e.code)) {
        // Debug: damage one node (engines, rotor, tail, turret)
        this.sim.heli.dmg.hit(Number(e.code.slice(5)) - 1, 100.0);
      }
    }

    if (!this.menuOpen) {
      this.roles.ctl.keysDown.add(e.code);
    }
  };

  private handleKeyUp = (e: KeyboardEvent): void => {
    this.roles.ctl.keysDown.delete(e.code);
  };

  private handleMouseMove = (e: MouseEvent): void => {
    if (!this.started || this.menuOpen) return;
    const locked = document.pointerLockElement === this.renderer.domElement;
    if (!locked) return;

    const dx = e.movementX;
    const dy = e.movementY;
    if (this.seat === Seat.GUNNER && this.gunCamOn) {
      const sens = GUN_SENS * (this.camera.fov / FOV_PILOT);
      this.roles.addGunAim(dx, dy, sens);
    } else if (this.freeLook) {
      this.applyLook(dx, dy);
    } else if (this.seat === Seat.PILOT) {
      this.roles.addPilotStick(dx, dy);
    } else {
      this.applyLook(dx, dy);
    }
  };

  private handleMouseDown = (e: MouseEvent): void => {
    if (!this.started || this.menuOpen) return;
    const target = e.target as HTMLElement | null;
    if (target && target !== this.renderer.domElement) return;

    this.audio.start();
    if (document.pointerLockElement !== this.renderer.domElement) {
      this.requestPointerLock();
    }

    if (e.button === 0) {
      this.roles.ctl.mouseLeft = true;
    } else if (e.button === 2) {
      if (this.seat === Seat.GUNNER) {
        this.gunCamOn = !this.gunCamOn;
      } else {
        this.rmbZoom = !this.rmbZoom;
      }
    } else if (e.button === 1) {
      e.preventDefault();
      this.headX = 0;
      this.headY = 0;
    }
  };

  private handleMouseUp = (e: MouseEvent): void => {
    if (e.button === 0) {
      this.roles.ctl.mouseLeft = false;
    }
  };

  private handleWheel = (e: WheelEvent): void => {
    if (!this.started || this.menuOpen) return;
    const f = e.deltaY < 0 ? 0.85 : 1.0 / 0.85;
    if (this.seat === Seat.GUNNER && this.gunCamOn) {
      this.gunFov = clamp(this.gunFov * f, FOV_MIN, FOV_MAX);
    } else if (this.seat === Seat.GUNNER) {
      this.seatFov = clamp(this.seatFov * f, FOV_MIN, FOV_PILOT);
    } else {
      this.pilotFov = clamp(this.pilotFov * f, FOV_MIN, FOV_PILOT);
    }
  };

  private applyLook(dx: number, dy: number): void {
    this.hatActive = false;
    this.headX = clamp(this.headX - dx * 0.0022, -HEAD_YAW, HEAD_YAW);
    this.headY = clamp(this.headY - dy * 0.0022, -HEAD_DOWN, HEAD_UP);
  }

  resetView(): void {
    this.headX = 0;
    this.headY = 0;
    this.pilotFov = FOV_PILOT;
    this.seatFov = FOV_PILOT;
    this.gunFov = GUN_FOV0;
    this.rmbZoom = false;
    this.gunCamOn = false;
  }

  saveCameraSettings(): void {
    try {
      localStorage.setItem(
        CAM_CFG_KEY,
        JSON.stringify({
          version: CFG_VER,
          gunnerOff: this.gunnerEyeOff.toArray(),
          pilotOff: this.pilotEyeOff.toArray(),
          gunnerSeat: this.gunnerSeatOff.toArray(),
          seatFov: this.seatFov,
        }),
      );
    } catch {
      // Ignore storage failures
    }
  }

  loadCameraSettings(): void {
    try {
      const raw = localStorage.getItem(CAM_CFG_KEY);
      if (!raw) return;
      const d = JSON.parse(raw);
      if (d.version !== CFG_VER) return;
      if (Array.isArray(d.gunnerOff)) this.gunnerEyeOff.fromArray(d.gunnerOff);
      if (Array.isArray(d.pilotOff)) this.pilotEyeOff.fromArray(d.pilotOff);
      if (Array.isArray(d.gunnerSeat)) this.gunnerSeatOff.fromArray(d.gunnerSeat);
      if (typeof d.seatFov === 'number') this.seatFov = d.seatFov;
    } catch {
      // Ignore malformed storage
    }
  }

  resetCameraOffsets(): void {
    this.gunnerSeatOff.set(0, -0.51, -0.7);
    this.gunnerEyeOff.set(-0.053, -0.149, -0.054);
    this.pilotEyeOff.set(0, 0.07, 0.05);
    this.saveCameraSettings();
    this.emitUi();
  }

  private startLoop(): void {
    const tick = () => {
      if (this.disposed) return;
      const now = performance.now();
      const dt = Math.min(0.05, Math.max(0.001, (now - this.lastTime) / 1000));
      this.lastTime = now;

      this.stepFrame(dt, now);
      this.renderer.render(this.scene, this.camera);

      if (this.isSoftwareGl) {
        this.afterDraw(tick);
      } else {
        this.frameId = requestAnimationFrame(tick);
      }
    };

    if (this.isSoftwareGl) {
      this.frameId = window.setTimeout(tick, 16);
    } else {
      this.frameId = requestAnimationFrame(tick);
    }
  }

  private afterDraw(cb: () => void): void {
    const gl = this.renderer.getContext() as WebGL2RenderingContext;
    if (!gl || typeof gl.fenceSync !== 'function') {
      this.frameId = window.setTimeout(cb, 80);
      return;
    }
    const sync = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0);
    gl.flush();
    const poll = () => {
      if (this.disposed) {
        if (sync) gl.deleteSync(sync);
        return;
      }
      const state = sync && gl.getSyncParameter(sync, gl.SYNC_STATUS);
      if (state === gl.UNSIGNALED) {
        this.frameId = window.setTimeout(poll, 5);
      } else {
        if (sync) gl.deleteSync(sync);
        this.frameId = window.setTimeout(cb, 80);
      }
    };
    this.frameId = window.setTimeout(poll, 5);
  }

  private stepFrame(dt: number, now: number): void {
    if (this.started && !this.menuOpen) {
      this.accumulator += dt;
      while (this.accumulator >= FIXED_DT) {
        if (this.cockpitReady) {
          this.cockpit.setGunPose(this.sim.weapons.gunYaw, this.sim.weapons.gunPitch);
        }
        const acts = this.roles.actions(FIXED_DT, this.seat);
        this.sim.step(FIXED_DT, acts);
        this.accumulator -= FIXED_DT;
      }
    }

    this.updateView(dt);

    if (now - this.lastUiEmit > 150) {
      this.lastUiEmit = now;
      this.emitUi();
    }
  }

  private updateView(d: number): void {
    const heli = this.sim.heli;
    const weapons = this.sim.weapons;
    const targets = this.sim.targets;

    if (this.menuOpen) {
      this.roles.ctl.updateBind();
    }

    const vib = heli.isCrashed
      ? 0.0
      : (0.003 * heli.i_col + 0.00004 * heli.vel.length()) * SHAKE;

    const hv = this.roles.ctl.hat();
    if (hv.x !== 0 || hv.y !== 0) {
      this.hatActive = true;
      const targetX = -hv.x * HEAD_YAW * 0.85;
      const targetY = hv.y * (hv.y > 0 ? HEAD_UP : HEAD_DOWN);
      this.headX = moveToward(this.headX, targetX, 4.0 * d);
      this.headY = moveToward(this.headY, targetY, 3.0 * d);
    } else if (this.hatActive) {
      this.headX = moveToward(this.headX, 0, 3.0 * d);
      this.headY = moveToward(this.headY, 0, 3.0 * d);
      if (Math.hypot(this.headX, this.headY) < 0.01) {
        this.hatActive = false;
      }
    }

    const gunner = this.seat === Seat.GUNNER;
    const gunCam = gunner && this.gunCamOn;
    const tfov = gunCam
      ? this.gunFov
      : gunner
        ? this.seatFov
        : this.seat === Seat.PILOT && this.rmbZoom
          ? ZOOM_FOV
          : this.pilotFov;
    const nextFov = THREE.MathUtils.lerp(this.camera.fov, tfov, 1.0 - Math.exp(-d * 10.0));
    if (Math.abs(nextFov - this.camera.fov) > 0.005) {
      this.camera.fov = nextFov;
      this.camera.updateProjectionMatrix();
    }

    if (gunCam) {
      this.camera.layers.disable(1);
    } else {
      this.camera.layers.enable(1);
    }

    if (this.cockpitReady) {
      this.cockpit.setOpticVisible(!gunCam);
    }

    const rot = heli.rot;
    const pos = heli.pos;

    const ax = Math.abs(this.headX);
    let stop = HEAD_SIDE_STOP;
    if (gunner) {
      stop = this.headX > 0 ? HEAD_SIDE_STOP_GUNNER_L : HEAD_SIDE_STOP_GUNNER_R;
    }
    const edgeStop = clamp((ax - HEAD_YAW * 0.6) / (stop - HEAD_YAW * 0.6), 0.0, 1.0);
    const axStop = Math.min(ax, stop);
    const dip = gunner ? 0.0 : (clamp(-this.headX, 0.0, HEAD_YAW) / HEAD_YAW) * HEAD_DIP;

    _hbEuler.set(this.headY - dip, this.headX, 0.0, 'YXZ');
    _hb.setFromEuler(_hbEuler);
    _leanV.set(
      (-Math.sign(this.headX) * axStop * HEAD_SIDE * edgeStop) / HEAD_YAW,
      0.0,
      -edgeStop * HEAD_LEAN,
    );

    if (gunCam) {
      if (this.cockpitReady) {
        _eye.copy(this.cockpit.opticCamBody()).add(this.gunnerEyeOff);
      } else {
        _eye.copy(Weapons.GUN_MOUNT);
      }
      _eye.applyQuaternion(rot).add(pos);
    } else if (gunner) {
      const raise = (axStop / HEAD_YAW) * GUNNER_RAISE;
      _eye
        .copy(GUNNER_SEAT)
        .add(this.gunnerSeatOff)
        .add(NECK)
        .add(_leanV);
      _eye.y += raise;
      _eye.applyQuaternion(rot).add(pos);
      _camQuat.copy(rot).multiply(_hb);
      _negNeck.copy(NECK).negate().applyQuaternion(_camQuat);
      _eye.add(_negNeck);
    } else {
      _eye
        .copy(EYE)
        .add(this.pilotEyeOff)
        .add(NECK)
        .add(_leanV);
      _eye.applyQuaternion(rot).add(pos);
      _camQuat.copy(rot).multiply(_hb);
      _negNeck.copy(NECK).negate().applyQuaternion(_camQuat);
      _eye.add(_negNeck);
    }

    this.shakeT += d;
    _eye.x += Math.sin(this.shakeT * Math.PI * 2 * SHAKE_HZ) * 0.5 * vib;
    _eye.y += Math.sin(this.shakeT * Math.PI * 2 * (SHAKE_HZ * 1.27)) * vib;
    _eye.z += Math.sin(this.shakeT * Math.PI * 2 * (SHAKE_HZ * 0.83)) * 0.4 * vib;
    _eye.y = Math.max(_eye.y, heightAt(_eye.x, _eye.z) + 0.3);

    this.camera.position.copy(_eye);
    if (gunCam) {
      weapons.gunBasis(_tmpQ);
      this.camera.quaternion.copy(rot).multiply(_tmpQ);
    } else {
      this.camera.quaternion.copy(rot).multiply(_hb);
    }
    this.camera.updateMatrixWorld();

    // Update shadow frustum to follow helicopter
    const sx = Math.round(pos.x / 10) * 10;
    const sz = Math.round(pos.z / 10) * 10;
    this.world.sun.position.set(sx + 160, pos.y + 240, sz + 120);
    this.world.sun.target.position.set(sx, pos.y, sz);
    this.world.sun.target.updateMatrixWorld();

    this.cockpit.root.position.copy(pos);
    this.cockpit.root.quaternion.copy(rot);
    this.cockpit.update(heli.i_col, heli.isCrashed, d);

    this.audio.update(heli.i_col, heli.isCrashed);

    // Project 3D elements for 2D HUD
    const vpW = this.renderer.domElement.clientWidth || window.innerWidth;
    const vpH = this.renderer.domElement.clientHeight || window.innerHeight;

    const markers: HudMarker[] = [];
    for (const tg of targets.targets) {
      if (!tg.alive) continue;
      _tmpV.set(tg.pos.x, tg.pos.y + 2.5, tg.pos.z);
      const p2 = this.projectPoint(_tmpV, vpW, vpH);
      if (!p2) continue;
      const dist = this.camera.position.distanceTo(_tmpV);
      if (dist > 3500.0) continue;
      markers.push({
        x: p2.x,
        y: p2.y,
        d: dist,
        hp: tg.hp / tg.maxHp,
        kind: tg.kind,
      });
    }

    let reticleVisible = false;
    const glassPoly: Array<{ x: number; y: number }> = [];
    if (this.seat === Seat.PILOT) {
      let allFront = true;
      for (const v of SIGHT_GLASS) {
        _tmpV.copy(v).applyQuaternion(rot).add(pos);
        const p2 = this.projectPoint(_tmpV, vpW, vpH);
        if (!p2) {
          allFront = false;
          break;
        }
        glassPoly.push(p2);
      }
      reticleVisible = allFront;
    }

    let rngValid = false;
    let rngDist = -1;
    let tof = 0;
    let ballVis = false;
    let ballX = 0;
    let ballY = 0;
    let ballKind = '';
    let leadVis = false;
    let leadX = 0;
    let leadY = 0;
    let lockVis = false;
    let lockX = 0;
    let lockY = 0;

    if (!heli.isCrashed) {
      if (gunCam) {
        const origin = weapons.gunMuzzleWorld(_tmpV);
        const dir = weapons.gunDirWorld(_tmpV2);
        const res = Ballistics.rayHit(origin, dir, 4500.0, targets);
        if (res) {
          rngValid = true;
          rngDist = res.dist;
          const rh = res.dist * Math.sqrt(Math.max(0.0001, 1.0 - dir.y * dir.y));
          const v0 = Weapons.GUN_SPEED + Math.max(0.0, heli.vel.dot(dir));
          ballKind = 'ПУШКА';
          tof = Ballistics.gunTof(v0, res.dist);
          const elev = Ballistics.gunElevation(v0, rh);
          _rightAxis.copy(_worldRight).applyQuaternion(rot);
          _tmpQ.setFromAxisAngle(_rightAxis, elev);
          const pip = origin
            .clone()
            .add(dir.clone().applyQuaternion(_tmpQ).normalize().multiplyScalar(res.dist));
          const pip2 = this.projectPoint(pip, vpW, vpH);
          if (pip2) {
            ballVis = true;
            ballX = pip2.x;
            ballY = pip2.y;
          }
          if (res.id >= 0) {
            const lt = targets.getPos(res.id).clone();
            lt.y += 1.6;
            const lt2 = this.projectPoint(lt, vpW, vpH);
            if (lt2) {
              lockVis = true;
              lockX = lt2.x;
              lockY = lt2.y;
            }
            const tVel = targets.targetVel(res.id);
            const lead = Ballistics.leadPoint(lt, tVel, origin, heli.vel, v0);
            const ld2 = this.projectPoint(lead.pos, vpW, vpH);
            if (ld2) {
              leadVis = true;
              leadX = ld2.x;
              leadY = ld2.y;
            }
          }
        }
      } else {
        const fwd = _tmpV.set(0, 0, -1).applyQuaternion(rot);
        const up = _tmpV2.set(0, 1, 0).applyQuaternion(rot);
        const rdir = fwd.addScaledVector(up, Weapons.LAUNCH_ELEV).normalize().clone();
        const launch = PYLONS[0].clone().add(PYLONS[1]).multiplyScalar(0.5).applyQuaternion(rot).add(pos);
        const rsol = Ballistics.impactPoint(
          launch,
          heli.vel,
          rdir,
          Weapons.MUZZLE_SPEED,
          Weapons.MOTOR_ACCEL,
          Weapons.MOTOR_TIME,
          Weapons.LIFETIME,
          targets,
        );
        if (rsol) {
          const p2 = this.projectPoint(rsol.pos, vpW, vpH);
          if (p2) {
            ballVis = true;
            ballX = p2.x;
            ballY = p2.y;
            ballKind = 'С-8';
            tof = rsol.tof;
          }
        }
      }
    }

    this.onHudFrame?.({
      pitch: heli.pitchRad(),
      roll: heli.rollRad(),
      speed: heli.speedKmh(),
      alt: heli.agl(),
      vs: heli.vel.y,
      hdg: heli.headingDeg(),
      col: heli.i_col,
      crashMsg: heli.crashMsg,
      showPanel: this.showPanel,
      ammo: weapons.ammoTotal(),
      ammoMax: weapons.capacity(),
      seat: this.seat,
      gunAmmo: weapons.gunPool(),
      gunCap: weapons.gunCap(),
      gunYaw: weapons.gunYaw,
      gunPitch: weapons.gunPitch,
      gunLimited:
        Math.abs(weapons.gunYaw) >= Weapons.GUN_YAW_LIM - 0.005 ||
        weapons.gunPitch <= Weapons.GUN_PITCH_MIN + 0.005 ||
        weapons.gunPitch >= weapons.gunPitchMax() - 0.005,
      shellName: SHELL_NAMES[clamp(weapons.shellType, 0, SHELL_NAMES.length - 1)],
      atgm: weapons.atgmAmmo,
      atgmCap: Weapons.ATGM_AMMO,
      freeLook: this.freeLook,
      fov: this.camera.fov,
      tgtAlive: targets.aliveCount(),
      tgtTotal: targets.total(),
      killsTotal: this.sim.kills[0] + this.sim.kills[1],
      gunCam,
      hasGamepad: this.roles.ctl.device() >= 0,
      markers,
      rngValid,
      rngDist,
      tof,
      ballVis,
      ballX,
      ballY,
      ballKind,
      leadVis,
      leadX,
      leadY,
      lockVis,
      lockX,
      lockY,
      reticleVisible,
      glassPoly,
      headDegX: THREE.MathUtils.radToDeg(this.headX),
      headDegY: THREE.MathUtils.radToDeg(this.headY),
      dmg: heli.dmg,
    });
  }

  private projectPoint(
    worldPos: THREE.Vector3,
    vpW: number,
    vpH: number,
  ): { x: number; y: number } | null {
    this.camera.getWorldDirection(_camForward);
    _toPoint.subVectors(worldPos, this.camera.position);
    if (_toPoint.dot(_camForward) <= 0.01) return null;
    _proj.copy(worldPos).project(this.camera);
    return {
      x: (_proj.x * 0.5 + 0.5) * vpW,
      y: (-_proj.y * 0.5 + 0.5) * vpH,
    };
  }

  emitUi(): void {
    this.onUiChange?.({
      started: this.started,
      menuOpen: this.menuOpen,
      crashMsg: this.sim.heli.crashMsg,
      seat: this.seat,
      hardcore: this.sim.heli.hardcore,
      exteriorVisible: this.cockpit.exteriorVisible,
      showPanel: this.showPanel,
      muted: this.audio.muted,
      pointerLocked: document.pointerLockElement === this.renderer.domElement,
      pilotOff: [this.pilotEyeOff.x, this.pilotEyeOff.y, this.pilotEyeOff.z],
      gunnerSeatOff: [this.gunnerSeatOff.x, this.gunnerSeatOff.y, this.gunnerSeatOff.z],
      gunnerEyeOff: [this.gunnerEyeOff.x, this.gunnerEyeOff.y, this.gunnerEyeOff.z],
    });
  }

  dispose(): void {
    this.disposed = true;
    cancelAnimationFrame(this.frameId);
    clearTimeout(this.frameId);
    this.unbindEvents();
    this.audio.dispose();
    this.world.dispose();
    this.renderer.dispose();
    if (this.renderer.domElement.parentElement === this.container) {
      this.container.removeChild(this.renderer.domElement);
    }
  }
}

function moveToward(current: number, target: number, maxDelta: number): number {
  if (Math.abs(target - current) <= maxDelta) return target;
  return current + Math.sign(target - current) * maxDelta;
}
