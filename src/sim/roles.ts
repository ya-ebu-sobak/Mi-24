import * as THREE from 'three';
import { InputCtl } from './ctl';
import type { PilotCommand } from './heli';
import { clamp } from './terrain';

export const Seat = {
  PILOT: 0,
  GUNNER: 1,
} as const;
export type SeatType = (typeof Seat)[keyof typeof Seat];

export interface RoleActions {
  seat: SeatType;
  pilot: PilotCommand;
  pilotActive: boolean;
  rocket: boolean;
  cannon: boolean;
  shell: number;
  aimX: number;
  aimY: number;
  resetPad: boolean;
}

const STICK_SENS = 0.0016;
const STICK_RETURN = 0.8;
const STICK_IDLE = 0.35;

export class Roles {
  readonly ctl = new InputCtl();

  private pendingAimX = 0;
  private pendingAimY = 0;
  private stick = new THREE.Vector2();
  private stickIdle = 0;
  private fPrev = false;
  shellSel = 0;

  addGunAim(dx: number, dy: number, sens: number): void {
    this.pendingAimX += -dx * sens;
    this.pendingAimY += -dy * sens;
  }

  addPilotStick(dx: number, dy: number): void {
    this.stick.x += dx * STICK_SENS;
    this.stick.y += -dy * STICK_SENS;
    if (this.stick.length() > 1.0) {
      this.stick.normalize();
    }
    this.stickIdle = 0;
  }

  private takePilotStick(dt: number): THREE.Vector2 {
    this.stickIdle += dt;
    if (this.stickIdle > STICK_IDLE) {
      const len = this.stick.length();
      const step = STICK_RETURN * dt;
      if (len <= step) {
        this.stick.set(0, 0);
      } else {
        this.stick.multiplyScalar((len - step) / len);
      }
    }
    return this.stick;
  }

  private takeShell(gunner: boolean): number {
    const fNow = this.ctl.isKey('KeyF');
    if (fNow && !this.fPrev) {
      const m = gunner ? 2 : 1;
      this.shellSel = (this.shellSel + 1) % (m + 1);
    }
    this.fPrev = fNow;
    return this.shellSel;
  }

  private firePressed(): boolean {
    return (
      this.ctl.mouseLeft ||
      this.ctl.isKey('Space') ||
      this.ctl.padButton(0)
    );
  }

  actions(dt: number, seat: SeatType): RoleActions {
    const gunner = seat === Seat.GUNNER;
    const shell = this.takeShell(gunner);
    const r = this.ctl.read(dt);
    const st = this.takePilotStick(dt);

    const aimX = this.pendingAimX;
    const aimY = this.pendingAimY;
    this.pendingAimX = 0;
    this.pendingAimY = 0;

    return {
      seat,
      pilot: {
        pit: clamp(r.pit + st.y, -1.0, 1.0),
        rol: clamp(r.rol + st.x, -1.0, 1.0),
        yaw: r.yaw,
        col_abs: r.col_abs,
        dcol: r.dcol,
        snappy: r.snappy,
      },
      pilotActive: true,
      rocket: gunner ? this.ctl.padButton(1) : this.firePressed(),
      cannon: gunner ? this.firePressed() : this.ctl.isKey('KeyG'),
      shell,
      aimX,
      aimY,
      resetPad: this.ctl.padButton(0),
    };
  }
}
