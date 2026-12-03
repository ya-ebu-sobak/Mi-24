import { Heli } from './heli';
import type { RoleActions } from './roles';
import { Targets } from './targets';
import { Weapons } from './weapons';

export class Sim {
  readonly heli = new Heli();
  readonly weapons = new Weapons();
  readonly targets = new Targets();
  kills: [number, number] = [0, 0];

  constructor() {
    this.weapons.heli = this.heli;
    this.weapons.targets = this.targets;
    this.heli.onReset = () => this.weapons.reload();
    this.targets.onDestroyed = (_id, killer, pos) => {
      this.weapons.explode(pos, 1.0);
      if (killer === 0 || killer === 1) {
        this.kills[killer] += 1;
      }
    };
  }

  spawn(worldSeed: number): void {
    this.targets.spawn(worldSeed);
  }

  step(dt: number, a: RoleActions): void {
    if (a.aimX !== 0 || a.aimY !== 0) {
      this.weapons.aimGun(a.aimX, a.aimY);
    }
    this.weapons.shellType = a.shell;
    this.weapons.step(dt, a.rocket, a.cannon, a.seat, a.seat);
    this.targets.step(dt);
    if (this.heli.isCrashed) {
      if (a.resetPad) {
        this.heli.reset();
      }
      return;
    }
    this.heli.step(dt, a.pilot);
  }

  reset(): void {
    this.heli.reset();
  }

  respawn(): void {
    this.targets.respawn();
    this.kills = [0, 0];
  }
}
