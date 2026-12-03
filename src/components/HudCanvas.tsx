import { useEffect, useRef } from 'react';
import type { GameEngine, HudFrameState } from '../engine/engine';
import { Damage } from '../sim/damage';
import { Seat } from '../sim/roles';

interface Props {
  engine: GameEngine | null;
  started: boolean;
  menuOpen: boolean;
  pointerLocked: boolean;
}

interface Pt {
  x: number;
  y: number;
}

const AMBER = '#ffb000';

function pointInPoly(p: Pt, poly: Pt[]): boolean {
  let inside = false;
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    const xi = poly[i].x;
    const yi = poly[i].y;
    const xj = poly[j].x;
    const yj = poly[j].y;
    const intersect =
      yi > p.y !== yj > p.y &&
      p.x < ((xj - xi) * (p.y - yi)) / (yj - yi + 1e-9) + xi;
    if (intersect) inside = !inside;
  }
  return inside;
}

function clipSeg(a: Pt, b: Pt, poly: Pt[]): [Pt, Pt] | null {
  const n = poly.length;
  if (n < 3) return null;
  let cx = 0;
  let cy = 0;
  for (const p of poly) {
    cx += p.x;
    cy += p.y;
  }
  cx /= n;
  cy /= n;

  let t0 = 0;
  let t1 = 1;
  const dx = b.x - a.x;
  const dy = b.y - a.y;

  for (let i = 0; i < n; i++) {
    const v0 = poly[i];
    const v1 = poly[(i + 1) % n];
    const ex = v1.x - v0.x;
    const ey = v1.y - v0.y;
    let nx = ey;
    let ny = -ex;
    if ((cx - v0.x) * nx + (cy - v0.y) * ny < 0) {
      nx = -nx;
      ny = -ny;
    }
    const den = dx * nx + dy * ny;
    const num = (v0.x - a.x) * nx + (v0.y - a.y) * ny;
    if (Math.abs(den) < 1e-6) {
      if (num > 0) return null;
      continue;
    }
    const tt = num / den;
    if (den > 0) t0 = Math.max(t0, tt);
    else t1 = Math.min(t1, tt);
  }
  if (t0 > t1) return null;
  return [
    { x: a.x + dx * t0, y: a.y + dy * t0 },
    { x: a.x + dx * t1, y: a.y + dy * t1 },
  ];
}

function drawClipSeg(
  ctx: CanvasRenderingContext2D,
  a: Pt,
  b: Pt,
  poly: Pt[],
  color: string,
  width: number,
): void {
  const seg = clipSeg(a, b, poly);
  if (!seg) return;
  ctx.strokeStyle = color;
  ctx.lineWidth = width;
  ctx.beginPath();
  ctx.moveTo(seg[0].x, seg[0].y);
  ctx.lineTo(seg[1].x, seg[1].y);
  ctx.stroke();
}

function drawClipCircle(
  ctx: CanvasRenderingContext2D,
  c: Pt,
  r: number,
  poly: Pt[],
  color: string,
  width: number,
): void {
  const steps = 32;
  ctx.strokeStyle = color;
  ctx.lineWidth = width;
  for (let i = 0; i < steps; i++) {
    const a0 = (Math.PI * 2 * i) / steps;
    const a1 = (Math.PI * 2 * (i + 1)) / steps;
    const seg = clipSeg(
      { x: c.x + Math.cos(a0) * r, y: c.y + Math.sin(a0) * r },
      { x: c.x + Math.cos(a1) * r, y: c.y + Math.sin(a1) * r },
      poly,
    );
    if (seg) {
      ctx.beginPath();
      ctx.moveTo(seg[0].x, seg[0].y);
      ctx.lineTo(seg[1].x, seg[1].y);
      ctx.stroke();
    }
  }
}

export function HudCanvas({ engine, started, menuOpen, pointerLocked }: Props) {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const flagsRef = useRef({ started, menuOpen, pointerLocked });
  flagsRef.current = { started, menuOpen, pointerLocked };

  useEffect(() => {
    if (!engine) return;
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const renderHud = (f: HudFrameState) => {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      const w = window.innerWidth;
      const h = window.innerHeight;
      if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
        canvas.width = Math.round(w * dpr);
        canvas.height = Math.round(h * dpr);
      }
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, w, h);
      ctx.font = '13px monospace';

      // Pilot sight glass + CCIP reticle
      if (!f.crashMsg && f.reticleVisible && f.seat === Seat.PILOT && f.glassPoly.length >= 3) {
        ctx.strokeStyle = 'rgba(179, 255, 179, 0.45)';
        ctx.lineWidth = 1.5;
        ctx.beginPath();
        ctx.moveTo(f.glassPoly[0].x, f.glassPoly[0].y);
        for (let i = 1; i < f.glassPoly.length; i++) {
          ctx.lineTo(f.glassPoly[i].x, f.glassPoly[i].y);
        }
        ctx.closePath();
        ctx.stroke();

        if (f.ballVis) {
          const bc = 'rgba(255, 217, 51, 0.92)';
          const bp = { x: f.ballX, y: f.ballY };
          drawClipCircle(ctx, bp, 6.0, f.glassPoly, bc, 1.5);
          if (pointInPoly(bp, f.glassPoly)) {
            ctx.fillStyle = bc;
            ctx.beginPath();
            ctx.arc(bp.x, bp.y, 1.8, 0, Math.PI * 2);
            ctx.fill();
            ctx.font = 'bold 12px monospace';
            ctx.fillText('С-8', bp.x + 15, bp.y - 5);
          }
          drawClipSeg(
            ctx,
            { x: bp.x - 13, y: bp.y },
            { x: bp.x - 8, y: bp.y },
            f.glassPoly,
            bc,
            1.5,
          );
          drawClipSeg(
            ctx,
            { x: bp.x + 8, y: bp.y },
            { x: bp.x + 13, y: bp.y },
            f.glassPoly,
            bc,
            1.5,
          );
        }
      }

      // Target brackets
      for (const m of f.markers) {
        const s = Math.max(6, Math.min(16, 900 / Math.max(m.d, 1)));
        ctx.strokeStyle = '#ff6a4a';
        ctx.lineWidth = 1.5;
        ctx.strokeRect(m.x - s, m.y - s, s * 2, s * 2);
        ctx.fillStyle = '#ff6a4a';
        ctx.fillRect(m.x - s, m.y + s + 3, s * 2 * m.hp, 3);
        ctx.font = '12px monospace';
        ctx.fillText(`${m.kind} ${Math.trunc(m.d)} м`, m.x + s + 4, m.y + 4);
      }

      // Gunner optic camera HUD
      if (f.seat === Seat.GUNNER && f.gunCam) {
        const scx = w * 0.5;
        const scy = h * 0.5;
        const gc = 'rgba(77, 255, 77, 0.88)';
        ctx.strokeStyle = gc;
        ctx.lineWidth = 1.5;
        ctx.beginPath();
        ctx.arc(scx, scy, 60, 0, Math.PI * 2);
        ctx.stroke();

        ctx.fillStyle = gc;
        ctx.beginPath();
        ctx.arc(scx, scy, 1.5, 0, Math.PI * 2);
        ctx.fill();

        for (const sgn of [-1, 1]) {
          ctx.beginPath();
          ctx.moveTo(scx + 12 * sgn, scy);
          ctx.lineTo(scx + 90 * sgn, scy);
          ctx.moveTo(scx, scy + 12 * sgn);
          ctx.lineTo(scx, scy + 90 * sgn);
          ctx.stroke();
        }

        const ppr = h / Math.max((f.fov * Math.PI) / 180, 0.001);
        ctx.font = '11px monospace';
        ctx.textAlign = 'center';
        for (const mr of [-0.03, -0.02, -0.01, 0.01, 0.02, 0.03]) {
          const tx = scx + mr * ppr;
          ctx.beginPath();
          ctx.moveTo(tx, scy - 5);
          ctx.lineTo(tx, scy + 5);
          ctx.stroke();
          ctx.fillText(String(Math.round(Math.abs(mr) * 1000)), tx, scy + 19);
        }
        for (const mr of [-0.02, -0.01, 0.01, 0.02]) {
          ctx.beginPath();
          ctx.moveTo(scx - 5, scy + mr * ppr);
          ctx.lineTo(scx + 5, scy + mr * ppr);
          ctx.stroke();
        }
        ctx.textAlign = 'left';

        if (f.ballVis) {
          const bc = 'rgba(255, 217, 51, 0.92)';
          ctx.strokeStyle = bc;
          ctx.lineWidth = 1.5;
          ctx.beginPath();
          ctx.arc(f.ballX, f.ballY, 5, 0, Math.PI * 2);
          ctx.stroke();
          ctx.beginPath();
          ctx.moveTo(f.ballX - 11, f.ballY);
          ctx.lineTo(f.ballX - 6, f.ballY);
          ctx.moveTo(f.ballX + 6, f.ballY);
          ctx.lineTo(f.ballX + 11, f.ballY);
          ctx.stroke();
        }

        if (f.lockVis) {
          const lc = 'rgba(255, 102, 51, 0.95)';
          const hb = 18;
          ctx.strokeStyle = lc;
          ctx.lineWidth = 2;
          for (const sx of [-1, 1]) {
            for (const sy of [-1, 1]) {
              const cx = f.lockX + hb * sx;
              const cy = f.lockY + hb * sy;
              ctx.beginPath();
              ctx.moveTo(cx, cy);
              ctx.lineTo(cx - 8 * sx, cy);
              ctx.moveTo(cx, cy);
              ctx.lineTo(cx, cy - 8 * sy);
              ctx.stroke();
            }
          }
          ctx.fillStyle = lc;
          ctx.font = '12px monospace';
          ctx.fillText(`${Math.trunc(f.rngDist)} м`, f.lockX + hb + 5, f.lockY - hb + 12);
        }

        if (f.leadVis) {
          ctx.fillStyle = '#fff233';
          ctx.beginPath();
          ctx.arc(f.leadX, f.leadY, 2.5, 0, Math.PI * 2);
          ctx.fill();
          ctx.font = '11px monospace';
          ctx.fillText('У', f.leadX + 6, f.leadY - 4);
        }

        if (f.rngValid) {
          ctx.fillStyle = 'rgba(77, 255, 77, 0.92)';
          ctx.font = '14px monospace';
          ctx.textAlign = 'center';
          ctx.fillText(`Д ${Math.trunc(f.rngDist)} м · t ${f.tof.toFixed(1)} с`, scx, 54);
          ctx.textAlign = 'left';
        }
      }

      // Bottom-center Mi-35M Instrument Panel
      if (f.showPanel) {
        const x0 = w * 0.5 - 230;
        const y0 = h - 154;
        ctx.fillStyle = 'rgba(15, 19, 14, 0.86)';
        ctx.fillRect(x0, y0, 460, 140);
        ctx.strokeStyle = '#3b4632';
        ctx.lineWidth = 2;
        ctx.strokeRect(x0, y0, 460, 140);

        // ADI Artificial Horizon
        const ax = x0 + 10;
        const ay = y0 + 10;
        const asize = 120;
        ctx.save();
        ctx.beginPath();
        ctx.rect(ax, ay, asize, asize);
        ctx.clip();

        const cx = ax + asize * 0.5;
        const cy = ay + asize * 0.5;
        const off = f.pitch * 70.0;

        ctx.save();
        ctx.translate(cx, cy);
        ctx.rotate(-f.roll);
        ctx.fillStyle = '#5b86a8';
        ctx.fillRect(-300, -600 + off, 600, 600);
        ctx.fillStyle = '#6b5232';
        ctx.fillRect(-300, off, 600, 600);
        ctx.strokeStyle = '#ffffff';
        ctx.lineWidth = 2;
        ctx.beginPath();
        ctx.moveTo(-300, off);
        ctx.lineTo(300, off);
        ctx.stroke();

        for (const deg of [-20, -10, 10, 20]) {
          const ly = off - ((deg * Math.PI) / 180) * 70.0;
          ctx.beginPath();
          ctx.moveTo(-14, ly);
          ctx.lineTo(14, ly);
          ctx.stroke();
        }
        ctx.restore();

        // Fixed aircraft reference wings
        ctx.strokeStyle = AMBER;
        ctx.lineWidth = 3;
        ctx.beginPath();
        ctx.moveTo(cx - 35, cy);
        ctx.lineTo(cx - 14, cy);
        ctx.lineTo(cx, cy + 7);
        ctx.lineTo(cx + 14, cy);
        ctx.lineTo(cx + 35, cy);
        ctx.stroke();
        ctx.restore();

        // Digital readouts
        const rows: Array<[string, string]> = [
          ['Скорость, км/ч', String(Math.trunc(f.speed))],
          ['Высота, м', String(Math.trunc(f.alt))],
          ['Верт. ск., м/с', f.vs.toFixed(1)],
          ['Курс, °', String(Math.trunc(f.hdg))],
        ];
        for (let i = 0; i < 4; i++) {
          const ry = y0 + 30 + i * 28;
          ctx.fillStyle = '#b79a4a';
          ctx.font = '13px monospace';
          ctx.textAlign = 'left';
          ctx.fillText(rows[i][0], x0 + 144, ry);
          ctx.fillStyle = AMBER;
          ctx.font = 'bold 20px monospace';
          ctx.textAlign = 'right';
          ctx.fillText(rows[i][1], x0 + 352, ry);
        }
        ctx.textAlign = 'left';

        // Collective bar
        ctx.strokeStyle = '#6b7a45';
        ctx.lineWidth = 2;
        ctx.strokeRect(x0 + 390, y0 + 14, 18, 100);
        ctx.fillStyle = AMBER;
        ctx.fillRect(x0 + 390, y0 + 114 - f.col * 100, 18, f.col * 100);
        ctx.strokeStyle = '#ffffff';
        ctx.beginPath();
        ctx.moveTo(x0 + 385, y0 + 65);
        ctx.lineTo(x0 + 413, y0 + 65);
        ctx.stroke();
        ctx.fillStyle = AMBER;
        ctx.font = '12px monospace';
        ctx.textAlign = 'center';
        ctx.fillText(`шаг ${Math.trunc(f.col * 100)}%`, x0 + 399, y0 + 132);
        ctx.textAlign = 'left';
      }

      // Node survivability panel (engines, rotor, tail, turret)
      const dmg = f.dmg;
      if (dmg && !dmg.intact()) {
        const px0 = w * 0.5 - 230;
        const py0 = h - 154;

        ctx.textAlign = 'center';
        ctx.fillStyle = '#ff7a5c';
        ctx.font = 'bold 15px monospace';
        ctx.fillText(`ОТКАЗ: ${dmg.failedText()}`, w * 0.5, py0 - 12);
        ctx.textAlign = 'left';

        if (f.showPanel) {
          const bx = px0 + 470;
          ctx.fillStyle = 'rgba(15, 19, 14, 0.86)';
          ctx.fillRect(bx, py0, 150, 140);
          ctx.strokeStyle = '#3b4632';
          ctx.lineWidth = 2;
          ctx.strokeRect(bx, py0, 150, 140);
          ctx.fillStyle = '#b79a4a';
          ctx.font = '12px monospace';
          ctx.fillText('ЖИВУЧЕСТЬ УЗЛОВ', bx + 10, py0 + 22);
          for (let i = 0; i < dmg.cond.length; i++) {
            const c = dmg.cond[i];
            const ry = py0 + 44 + i * 20;
            ctx.fillStyle = '#b79a4a';
            ctx.font = '12px monospace';
            ctx.fillText(Damage.PART_NAMES[i], bx + 10, ry);
            ctx.strokeStyle = '#6b7a45';
            ctx.lineWidth = 1;
            ctx.strokeRect(bx + 82, ry - 9, 58, 9);
            if (c > 0.0) {
              ctx.fillStyle =
                c > 0.5
                  ? AMBER
                  : c > Damage.JAM_THRESHOLD
                    ? '#ff9a6a'
                    : '#ff7a5c';
              ctx.fillRect(bx + 82, ry - 9, 58 * c, 9);
            }
          }
        }
      }

      // Top controls hint & status
      ctx.font = '13px monospace';
      ctx.fillStyle = 'rgba(220, 214, 190, 0.9)';
      ctx.fillText(
        'F1 настройки · W/S шаг · Стрелки циклик · A/D педали · Alt обзор · TAB пилот/стрелок · ПКМ зум/прицел · F снаряд · R сброс · 1—5 урон узлов',
        14,
        24,
      );

      if (!f.hasGamepad) {
        ctx.fillStyle = '#ff9a6a';
        ctx.fillText('Джойстик не найден — клавиатура и мышь активны', 14, 44);
      }

      if (f.freeLook) {
        ctx.fillStyle = '#9fe0ff';
        ctx.font = 'bold 15px monospace';
        ctx.textAlign = 'center';
        ctx.fillText('СВОБОДНЫЙ ОБЗОР', w * 0.5, 76);
        ctx.textAlign = 'left';
      }

      if (f.seat === Seat.GUNNER && !f.gunCam && f.gunLimited) {
        ctx.fillStyle = AMBER;
        ctx.font = 'bold 16px monospace';
        ctx.textAlign = 'center';
        ctx.fillText('ПРЕДЕЛ НАВОДКИ', w * 0.5, h * 0.5 + 110);
        ctx.textAlign = 'left';
      }

      // Top-right targets & kills
      ctx.textAlign = 'right';
      ctx.font = 'bold 16px monospace';
      ctx.fillStyle = '#ff9a6a';
      ctx.fillText(`Цели: ${f.tgtAlive} / ${f.tgtTotal}`, w - 16, 26);
      ctx.font = '14px monospace';
      ctx.fillStyle = '#ffd08a';
      ctx.fillText(`Сбито: ${f.killsTotal}`, w - 16, 46);
      ctx.textAlign = 'left';

      // Bottom-left weapons
      ctx.font = 'bold 19px monospace';
      ctx.fillStyle = f.ammo > 0 ? AMBER : '#ff7a5c';
      ctx.fillText(`РАКЕТЫ С-8: ${f.ammo} / ${f.ammoMax}`, 14, h - 20);

      ctx.fillStyle = f.gunAmmo > 0 ? AMBER : '#ff7a5c';
      ctx.fillText(`ПУШКА [${f.shellName}]: ${f.gunAmmo} / ${f.gunCap}`, 14, h - 46);

      if (f.seat === Seat.GUNNER) {
        ctx.fillStyle = f.atgm > 0 ? AMBER : '#ff7a5c';
        ctx.fillText(`ПТУР: ${f.atgm} / ${f.atgmCap}`, 14, h - 72);
      }

      // Bottom seat bar
      ctx.textAlign = 'center';
      ctx.font = '13px monospace';
      if (f.seat === Seat.GUNNER && f.gunCam) {
        const az = ((f.gunYaw * 180) / Math.PI).toFixed(0);
        const el = ((f.gunPitch * 180) / Math.PI).toFixed(0);
        ctx.fillStyle = 'rgba(77, 255, 77, 0.9)';
        ctx.fillText(
          `СТРЕЛОК · камера пушки · зум x${(80 / f.fov).toFixed(1)} · азимут ${az}° возв. ${el}° · ЛКМ огонь · F снаряд/ПТУР · ПКМ — назад`,
          w * 0.5,
          h - 170,
        );
      } else if (f.seat === Seat.GUNNER) {
        ctx.fillStyle = 'rgba(77, 255, 77, 0.85)';
        ctx.fillText(
          'СТРЕЛОК · в кабине · ПКМ — камера из пушки · ЛКМ пушка/ПТУР · F снаряд · TAB к пилоту',
          w * 0.5,
          h - 170,
        );
      } else {
        ctx.fillStyle = 'rgba(77, 255, 77, 0.85)';
        ctx.fillText(
          'ПИЛОТ · мышь — управление · ЛКМ/пробел ракеты · G пушка · F снаряд · ПКМ зум · TAB к стрелку',
          w * 0.5,
          h - 170,
        );
      }
      ctx.textAlign = 'left';

      // Pointer lock prompt when playing without pointer lock
      const fl = flagsRef.current;
      if (fl.started && !fl.menuOpen && !fl.pointerLocked && !f.crashMsg) {
        ctx.fillStyle = 'rgba(15, 20, 14, 0.78)';
        ctx.fillRect(w * 0.5 - 210, 62, 420, 34);
        ctx.strokeStyle = 'rgba(255, 176, 0, 0.7)';
        ctx.lineWidth = 1.5;
        ctx.strokeRect(w * 0.5 - 210, 62, 420, 34);
        ctx.fillStyle = '#ffdf8c';
        ctx.font = '13px monospace';
        ctx.textAlign = 'center';
        ctx.fillText('Кликните по окну для захвата мыши (управление/прицел)', w * 0.5, 84);
        ctx.textAlign = 'left';
      }

      // Crash overlay
      if (f.crashMsg) {
        ctx.fillStyle = 'rgba(40, 8, 5, 0.8)';
        ctx.fillRect(0, 0, w, h);
        ctx.textAlign = 'center';
        ctx.fillStyle = '#ff7a5c';
        ctx.font = 'bold 42px monospace';
        ctx.fillText('Авария', w * 0.5, h * 0.5 - 24);
        ctx.fillStyle = '#ffffff';
        ctx.font = '18px monospace';
        ctx.fillText(f.crashMsg, w * 0.5, h * 0.5 + 18);
        ctx.fillStyle = '#e5d8b2';
        ctx.font = '15px monospace';
        ctx.fillText('Нажмите R или кнопку 1 на джойстике — взлететь снова', w * 0.5, h * 0.5 + 54);
        ctx.textAlign = 'left';
      }
    };

    engine.onHudFrame = renderHud;
    return () => {
      engine.onHudFrame = undefined;
    };
  }, [engine]);

  return (
    <canvas
      ref={canvasRef}
      style={{
        position: 'fixed',
        inset: 0,
        width: '100vw',
        height: '100vh',
        pointerEvents: 'none',
        zIndex: 10,
      }}
    />
  );
}
