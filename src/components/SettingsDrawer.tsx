import { useEffect, useState } from 'react';
import type { GameEngine, UiSnapshot } from '../engine/engine';
import { AXIS_NAMES, AXIS_ORDER, AXIS_SHORT, type AxisName } from '../sim/ctl';

interface Props {
  engine: GameEngine;
  ui: UiSnapshot;
}

export function SettingsDrawer({ engine, ui }: Props) {
  const [, setTick] = useState(0);

  useEffect(() => {
    if (!ui.menuOpen) return;
    const id = window.setInterval(() => {
      engine.roles.ctl.updateBind();
      setTick((t) => t + 1);
    }, 60);
    return () => window.clearInterval(id);
  }, [engine, ui.menuOpen]);

  if (!ui.menuOpen) return null;

  const ctl = engine.roles.ctl;

  const updateOffset = (
    target: 'pilot' | 'gunnerSeat' | 'gunnerEye',
    axisIdx: 0 | 1 | 2,
    val: number,
  ) => {
    const v =
      target === 'pilot'
        ? engine.pilotEyeOff
        : target === 'gunnerSeat'
          ? engine.gunnerSeatOff
          : engine.gunnerEyeOff;
    if (axisIdx === 0) v.x = val;
    else if (axisIdx === 1) v.y = val;
    else v.z = val;
    engine.saveCameraSettings();
    engine.emitUi();
  };

  return (
    <div className="settings-anchor">
      <div className="settings-panel">
        <div className="settings-header">
          <h2>Настройка управления и камеры</h2>
          <button
            type="button"
            className="btn-small"
            onClick={() => engine.toggleMenu()}
          >
            Закрыть (F1)
          </button>
        </div>

        <div className="settings-scroll">
          <section className="settings-sec">
            <h3>Джойстик (Gamepad API)</h3>
            <button
              type="button"
              className="btn-full"
              onClick={() => {
                ctl.nextDevice();
                setTick((t) => t + 1);
              }}
            >
              Устройство: {ctl.deviceName()} (нажми, чтобы сменить)
            </button>

            <div className="axis-monitor">
              {Array.from({ length: 6 }, (_, i) => {
                const v = ctl.raw(i);
                const tags = AXIS_ORDER.filter((a) => ctl.map[a].axis === i)
                  .map((a) => AXIS_SHORT[a])
                  .join(' ');
                const barLeft = v >= 0 ? 50 : 50 + v * 50;
                const barWidth = Math.abs(v) * 50;
                return (
                  <div key={i} className="mon-row">
                    <span className="mon-lbl">ось {i}</span>
                    <div className="mon-track">
                      <div className="mon-center" />
                      <div
                        className="mon-fill"
                        style={{ left: `${barLeft}%`, width: `${barWidth}%` }}
                      />
                    </div>
                    <span className="mon-val">
                      {v >= 0 ? `+${v.toFixed(2)}` : v.toFixed(2)} {tags}
                    </span>
                  </div>
                );
              })}
            </div>

            <p className="hint-text">
              Нажми «Назначить» и подвигай нужной осью: она определится сама.
            </p>

            {AXIS_ORDER.map((a: AxisName) => (
              <div key={a} className="bind-row">
                <span className="bind-name">{AXIS_NAMES[a]}</span>
                <button
                  type="button"
                  className="btn-small"
                  onClick={() => {
                    ctl.beginBind(a);
                    setTick((t) => t + 1);
                  }}
                >
                  {ctl.binding === a
                    ? 'Двигайте ось…'
                    : `Назначить (ось ${ctl.map[a].axis})`}
                </button>
                <label className="chk-lbl">
                  <input
                    type="checkbox"
                    checked={ctl.map[a].inv}
                    onChange={(e) => {
                      ctl.map[a].inv = e.target.checked;
                      ctl.saveCfg();
                      setTick((t) => t + 1);
                    }}
                  />
                  инверсия
                </label>
              </div>
            ))}

            <div className="form-row">
              <span>Режим шага</span>
              <select
                value={ctl.colAbs ? '0' : '1'}
                onChange={(e) => {
                  ctl.colAbs = e.target.value === '0';
                  ctl.saveCfg();
                  setTick((t) => t + 1);
                }}
              >
                <option value="0">Шаг: абсолютный (рычаг газа)</option>
                <option value="1">Шаг: скоростной (ручка вверх/вниз)</option>
              </select>
            </div>

            <div className="form-row">
              <span>Мёртвая зона ({ctl.dead.toFixed(2)})</span>
              <input
                type="range"
                min={0}
                max={0.3}
                step={0.01}
                value={ctl.dead}
                onChange={(e) => {
                  ctl.dead = Number(e.target.value);
                  ctl.saveCfg();
                  setTick((t) => t + 1);
                }}
              />
            </div>
          </section>

          <section className="settings-sec">
            <h3>Камера и прицел</h3>
            {([
              ['Пилот (X / Y / Z)', 'pilot', ui.pilotOff],
              ['Кресло стрелка (X / Y / Z)', 'gunnerSeat', ui.gunnerSeatOff],
              ['Прицел стрелка (X / Y / Z)', 'gunnerEye', ui.gunnerEyeOff],
            ] as const).map(([label, key, vec]) => (
              <div key={key} className="cam-group">
                <div className="cam-title">{label}</div>
                <div className="cam-sliders">
                  {(['X', 'Y', 'Z'] as const).map((ax, idx) => (
                    <label key={ax} className="cam-slider">
                      <span>
                        {ax}: {vec[idx].toFixed(2)}
                      </span>
                      <input
                        type="range"
                        min={-1.0}
                        max={1.0}
                        step={0.01}
                        value={vec[idx]}
                        onChange={(e) =>
                          updateOffset(key, idx as 0 | 1 | 2, Number(e.target.value))
                        }
                      />
                    </label>
                  ))}
                </div>
              </div>
            ))}
            <button
              type="button"
              className="btn-small"
              onClick={() => engine.resetCameraOffsets()}
            >
              Сбросить сдвиги камер
            </button>
          </section>

          <section className="settings-sec">
            <h3>Действия и режим</h3>
            <div className="action-grid">
              <button
                type="button"
                className="btn-small"
                onClick={() => engine.toggleExterior()}
              >
                Обшивка (F2): {ui.exteriorVisible ? 'ВКЛ' : 'ВЫКЛ'}
              </button>
              <button
                type="button"
                className="btn-small"
                onClick={() => engine.togglePanel()}
              >
                Приборы (F4): {ui.showPanel ? 'ВКЛ' : 'ВЫКЛ'}
              </button>
              <button
                type="button"
                className="btn-small"
                onClick={() => engine.toggleMute()}
              >
                Звук: {ui.muted ? 'ВЫКЛ' : 'ВКЛ'}
              </button>
              <button
                type="button"
                className="btn-small"
                onClick={() => engine.resetHeli()}
              >
                Сброс вертолёта (R)
              </button>
              <button
                type="button"
                className="btn-small"
                onClick={() => engine.respawnTargets()}
              >
                Цели заново (F5)
              </button>
              <button
                type="button"
                className="btn-small"
                onClick={() => {
                  engine.sim.heli.setHardcore(!ui.hardcore);
                  engine.emitUi();
                }}
              >
                Режим: {ui.hardcore ? 'Хардкор' : 'Аркадный'}
              </button>
            </div>
            <p className="hint-text" style={{ marginTop: 8 }}>
              Одиночный режим с переключением мест Пилот / Стрелок (TAB). Сетевой
              ENet-кооп (UDP) не переносится в браузерную среду без релейного сервера.
            </p>
          </section>
        </div>
      </div>
    </div>
  );
}
