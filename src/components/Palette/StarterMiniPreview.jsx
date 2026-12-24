import WidgetSymbol from '../WidgetSymbol';

export function StarterMiniPreview({ preview }) {
  return (
    <div className="preset-mini-preview" aria-hidden="true">
      {preview.hasWings && (
        <div className="preset-mini-wings">
          <span className="preset-mini-wing preset-mini-wing-left">
            {preview.leftWing.map((item, i) => (
              <span className="mini-keycap" key={item.id || `lw-${i}`} title={item.label}>
                <WidgetSymbol name={item.iconKey} size={11} />
              </span>
            ))}
          </span>
          <span className="preset-mini-notch" />
          <span className="preset-mini-wing preset-mini-wing-right">
            {preview.rightWing.map((item, i) => (
              <span className="mini-keycap" key={item.id || `rw-${i}`} title={item.label}>
                <WidgetSymbol name={item.iconKey} size={11} />
              </span>
            ))}
          </span>
        </div>
      )}
      <div className="preset-mini-main">
        {preview.mainRow.map((item, i) => (
          <span className="mini-keycap" key={item.id || `mr-${i}`} title={item.label}>
            <WidgetSymbol name={item.iconKey} size={11} />
          </span>
        ))}
      </div>
    </div>
  );
}

export default StarterMiniPreview;
