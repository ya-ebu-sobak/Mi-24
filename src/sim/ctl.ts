import type { PilotCommand } from './heli';
import { clamp } from './terrain';

export type AxisName = 'rol' | 'pit' | 'yaw' | 'col';

export const AXIS_ORDER: AxisName[] = ['rol', 'pit', 'yaw', 'col'];
export const AXIS_NAMES: Record<AxisName, string> = {
  rol: 'Крен (ручка влево/вправо)',
  pit: 'Тангаж (ручка вперёд/назад)',
  yaw: 'Педали (твист / руддер)',
  col: 'Общий шаг (газ)',
};
export const AXIS_SHORT: Record<AxisName, string> = {
  rol: 'крен',
  pit: 'тангаж',
  yaw: 'педали',
  col: 'шаг',
};

const MAXAX = 10;
const CFG_KEY = 'mi24_joystick_cfg_v1';
const KBD_COL_SPEED = 0.5;
const KBD_DCOL_SPEED = 0.3;
const KBD_RELEASE_EPS = 0.05;
const CALIB_MAX_RAW = 0.5;

export interface AxisBinding {
  axis: number;
  inv: boolean;
}

export class InputCtl {
  dev = -1;
  map: Record<AxisName, AxisBinding> = {
    rol: { axis: 0, inv: false },
    pit: { axis: 1, inv: true },
    yaw: { axis: 2, inv: false },
    col: { axis: 3, inv: true },
  };
  colAbs = true;
  dead = 0.05;
  binding: AxisName | '' = '';
  private base: number[] = [];
  private center: number[] = new Array(MAXAX).fill(0);
  private calibrated = false;
  private calibratedDevice = -1;

  private kbdCol = 0;
  private kbdActive = false;
  private kbdJoyRef = 0;

  readonly keysDown = new Set<string>();
  mouseLeft = false;

  constructor() {
    this.loadCfg();
  }

  private getPads(): Gamepad[] {
    if (typeof navigator === 'undefined' || !navigator.getGamepads) return [];
    const list = navigator.getGamepads();
    const out: Gamepad[] = [];
    for (let i = 0; i < list.length; i++) {
      const gp = list[i];
      if (gp && gp.connected) out.push(gp);
    }
    return out;
  }

  device(): number {
    const pads = this.getPads();
    if (pads.length === 0) return -1;
    if (pads.some((p) => p.index === this.dev)) return this.dev;
    return pads[0].index;
  }

  private activePad(): Gamepad | null {
    const d = this.device();
    if (d < 0) return null;
    const pads = navigator.getGamepads?.();
    return pads?.[d] ?? null;
  }

  deviceName(): string {
    const pad = this.activePad();
    return pad ? `${pad.index}: ${pad.id}` : 'джойстик не найден';
  }

  nextDevice(): void {
    const pads = this.getPads();
    if (pads.length === 0) return;
    const idx = pads.findIndex((p) => p.index === this.device());
    this.dev = pads[(idx + 1) % pads.length].index;
    this.calibrated = false;
  }

  raw(a: number): number {
    const pad = this.activePad();
    if (!pad || a < 0 || a >= MAXAX || a >= pad.axes.length) return 0.0;
    return pad.axes[a] ?? 0.0;
  }

  padButton(b: number): boolean {
    const pad = this.activePad();
    if (!pad || b < 0 || b >= pad.buttons.length) return false;
    return Boolean(pad.buttons[b]?.pressed);
  }

  beginBind(a: AxisName): void {
    this.binding = a;
    this.base = [];
    for (let i = 0; i < MAXAX; i++) {
      this.base.push(this.raw(i));
    }
  }

  updateBind(): boolean {
    if (!this.binding || this.base.length < MAXAX) return false;
    for (let i = 0; i < MAXAX; i++) {
      if (Math.abs(this.raw(i) - this.base[i]) > 0.5) {
        this.map[this.binding].axis = i;
        this.binding = '';
        this.saveCfg();
        return true;
      }
    }
    return false;
  }

  private dz(v: number): number {
    if (Math.abs(v) < this.dead) return 0.0;
    return Math.sign(v) * ((Math.abs(v) - this.dead) / (1.0 - this.dead));
  }

  calibrate(): void {
    for (let i = 0; i < MAXAX; i++) {
      this.center[i] = this.raw(i);
    }
    this.calibrated = true;
    this.calibratedDevice = this.device();
  }

  private ensureCalibrated(): void {
    const d = this.device();
    if (this.calibrated && this.calibratedDevice === d) return;
    for (let i = 0; i < MAXAX; i++) {
      if (Math.abs(this.raw(i)) > CALIB_MAX_RAW) return;
    }
    this.calibrate();
  }

  private rawCentered(a: number): number {
    return this.raw(a) - (this.center[a] ?? 0.0);
  }

  private val(a: AxisName): number {
    let v = this.rawCentered(this.map[a].axis);
    if (this.map[a].inv) v = -v;
    return this.dz(v);
  }

  isKey(code: string): boolean {
    return this.keysDown.has(code);
  }

  read(dt = 1 / 60): PilotCommand & { pad: boolean } {
    if (dt <= 0) dt = 1 / 60;
    if (!this.binding) this.ensureCalibrated();

    const r = {
      pit: 0.0,
      rol: 0.0,
      yaw: 0.0,
      col_abs: -1.0,
      dcol: 0.0,
      pad: false,
      snappy: false,
    };

    const wS = (this.isKey('KeyW') ? 1 : 0) - (this.isKey('KeyS') ? 1 : 0);

    if (this.device() >= 0) {
      r.pad = true;
      r.snappy = true;
      r.rol = this.val('rol');
      r.pit = this.val('pit');
      r.yaw = this.val('yaw');

      let c = this.rawCentered(this.map.col.axis);
      if (this.map.col.inv) c = -c;

      if (this.colAbs) {
        const joyCol = clamp((c + 1.0) * 0.5, 0.0, 1.0);
        if (wS !== 0) {
          if (!this.kbdActive) {
            this.kbdCol = joyCol;
            this.kbdJoyRef = joyCol;
            this.kbdActive = true;
          }
          this.kbdCol = clamp(this.kbdCol + KBD_COL_SPEED * wS * dt, 0.0, 1.0);
          r.col_abs = this.kbdCol;
        } else if (this.kbdActive) {
          if (Math.abs(joyCol - this.kbdJoyRef) > KBD_RELEASE_EPS) {
            this.kbdActive = false;
            r.col_abs = joyCol;
          } else {
            r.col_abs = this.kbdCol;
          }
        } else {
          r.col_abs = joyCol;
        }
      } else {
        r.dcol = this.dz(c) * 0.5 + KBD_DCOL_SPEED * wS;
      }
    } else {
      r.dcol = KBD_DCOL_SPEED * wS;
    }

    r.pit = clamp(
      r.pit + (this.isKey('ArrowUp') ? 1 : 0) - (this.isKey('ArrowDown') ? 1 : 0),
      -1.0,
      1.0,
    );
    r.rol = clamp(
      r.rol + (this.isKey('ArrowRight') ? 1 : 0) - (this.isKey('ArrowLeft') ? 1 : 0),
      -1.0,
      1.0,
    );
    r.yaw = clamp(
      r.yaw + (this.isKey('KeyD') ? 1 : 0) - (this.isKey('KeyA') ? 1 : 0),
      -1.0,
      1.0,
    );

    return r;
  }

  hat(): { x: number; y: number } {
    const pad = this.activePad();
    if (!pad) return { x: 0, y: 0 };
    const x = (this.padButton(15) ? 1 : 0) - (this.padButton(14) ? 1 : 0);
    const y = (this.padButton(12) ? 1 : 0) - (this.padButton(13) ? 1 : 0);
    return { x, y };
  }

  saveCfg(): void {
    try {
      localStorage.setItem(
        CFG_KEY,
        JSON.stringify({
          map: this.map,
          colAbs: this.colAbs,
          dead: this.dead,
        }),
      );
    } catch {
      // Ignore storage errors in sandboxed iframes
    }
  }

  loadCfg(): void {
    try {
      const raw = localStorage.getItem(CFG_KEY);
      if (!raw) return;
      const parsed = JSON.parse(raw);
      if (parsed.map) {
        for (const a of AXIS_ORDER) {
          if (parsed.map[a]) {
            this.map[a] = {
              axis: Number(parsed.map[a].axis ?? this.map[a].axis),
              inv: Boolean(parsed.map[a].inv),
            };
          }
        }
      }
      if (typeof parsed.colAbs === 'boolean') this.colAbs = parsed.colAbs;
      if (typeof parsed.dead === 'number') this.dead = parsed.dead;
    } catch {
      // Ignore malformed storage
    }
  }
}
