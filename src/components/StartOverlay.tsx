interface Props {
  onSelectMode: (hardcore: boolean) => void;
}

export function StartOverlay({ onSelectMode }: Props) {
  return (
    <div className="start-backdrop">
      <div className="start-panel">
        <h1 className="start-title">МИ-35М</h1>
        <p className="start-sub">Выбери режим полёта</p>
        <div className="start-actions">
          <button
            type="button"
            className="btn-mode"
            onClick={() => onSelectMode(false)}
          >
            Аркадный
          </button>
          <button
            type="button"
            className="btn-mode"
            onClick={() => onSelectMode(true)}
          >
            Хардкор (сильная инерция, реалистичный полёт)
          </button>
        </div>
        <div className="start-hints">
          <span>W / S — общий шаг</span>
          <span>Стрелки / Мышь — циклик</span>
          <span>A / D — педали</span>
          <span>TAB — пилот / стрелок</span>
          <span>F1 — настройки и джойстик</span>
        </div>
      </div>
    </div>
  );
}
