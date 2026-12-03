import { useEffect, useRef, useState } from 'react';
import { HudCanvas } from './components/HudCanvas';
import { SettingsDrawer } from './components/SettingsDrawer';
import { StartOverlay } from './components/StartOverlay';
import { GameEngine, type UiSnapshot } from './engine/engine';
import { Seat } from './sim/roles';

const INITIAL_UI: UiSnapshot = {
  started: false,
  menuOpen: false,
  crashMsg: '',
  seat: Seat.PILOT,
  hardcore: false,
  exteriorVisible: true,
  showPanel: true,
  muted: false,
  pointerLocked: false,
  pilotOff: [0, 0.07, 0.05],
  gunnerSeatOff: [0, -0.51, -0.7],
  gunnerEyeOff: [-0.053, -0.149, -0.054],
};

export function App() {
  const mountRef = useRef<HTMLDivElement | null>(null);
  const engineRef = useRef<GameEngine | null>(null);
  const [engine, setEngine] = useState<GameEngine | null>(null);
  const [ui, setUi] = useState<UiSnapshot>(INITIAL_UI);

  useEffect(() => {
    const el = mountRef.current;
    if (!el) return;

    const eng = new GameEngine(el);
    engineRef.current = eng;
    eng.onUiChange = (snap) => setUi(snap);
    eng.emitUi();
    setEngine(eng);

    return () => {
      eng.dispose();
      engineRef.current = null;
      setEngine(null);
    };
  }, []);

  return (
    <div className="app-root">
      <div ref={mountRef} className="webgl-mount" />
      <HudCanvas
        engine={engine}
        started={ui.started}
        menuOpen={ui.menuOpen}
        pointerLocked={ui.pointerLocked}
      />
      {!ui.started && (
        <StartOverlay
          onSelectMode={(hard) => engineRef.current?.startMode(hard)}
        />
      )}
      {engine && <SettingsDrawer engine={engine} ui={ui} />}
    </div>
  );
}

export default App;
