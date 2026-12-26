import { useEffect, useState } from "react";
import { SpriteImage } from "./SpriteImage.js";
import type { Sprite } from "./sprites.js";
import { Tags } from "./Tags.js";

/** Colours used inside the sprite's rectangle, most used first. */
async function readColors(sprite: Sprite, url: string): Promise<string[]> {
  const image = new Image();
  image.src = url;
  await image.decode();
  const canvas = document.createElement("canvas");
  canvas.width = sprite.w;
  canvas.height = sprite.h;
  const context = canvas.getContext("2d");
  if (context === null) return [];
  context.drawImage(image, -sprite.x, -sprite.y);
  const { data } = context.getImageData(0, 0, sprite.w, sprite.h);
  const counts = new Map<string, number>();
  for (let i = 0; i < data.length; i += 4) {
    if (data[i + 3] === 0) continue;
    const hex = `#${[data[i], data[i + 1], data[i + 2]].map((v) => (v ?? 0).toString(16).padStart(2, "0")).join("")}`;
    counts.set(hex, (counts.get(hex) ?? 0) + 1);
  }
  return [...counts].sort((a, b) => b[1] - a[1]).map(([hex]) => hex);
}

function Copy({ value, className, children }: { value: string; className?: string; children: React.ReactNode }) {
  const [copied, setCopied] = useState(false);
  useEffect(() => {
    if (!copied) return;
    const timer = setTimeout(() => setCopied(false), 1200);
    return () => clearTimeout(timer);
  }, [copied]);
  return (
    <button
      type="button"
      className={className ?? "copy"}
      title={`Copy ${value}`}
      onClick={() => void navigator.clipboard.writeText(value).then(() => setCopied(true))}
    >
      {copied ? "Copied" : children}
    </button>
  );
}

export function Detail(props: {
  sprite: Sprite;
  url: string | undefined;
  knownTags: readonly string[];
  onClose: () => void;
  onStep: (by: number) => void;
  onOpenSheet: () => void;
}) {
  const { sprite, url, knownTags, onClose, onStep, onOpenSheet } = props;
  const { sheet, x, y, w, h } = sprite;
  const isPiece = w !== sheet.width || h !== sheet.height;
  const [colors, setColors] = useState<string[]>([]);
  useEffect(() => {
    if (url === undefined) return;
    let current = true;
    void readColors(sprite, url).then((found) => current && setColors(found));
    return () => {
      current = false;
    };
  }, [sprite.id, url]);

  const scale = Math.max(1, Math.min(10, Math.floor(Math.min(320 / w, 280 / h))));
  const sheetScale = Math.min(320 / sheet.width, 2);
  const onGrid = x % 16 === 0 && y % 16 === 0 && w % 16 === 0 && h % 16 === 0;
  return (
    <aside className="detail" aria-label={sprite.label}>
      <header>
        <h2>{sprite.label}</h2>
        <button type="button" onClick={() => onStep(-1)} aria-label="Previous sprite">←</button>
        <button type="button" onClick={() => onStep(1)} aria-label="Next sprite">→</button>
        <button type="button" onClick={onClose} aria-label="Close">×</button>
      </header>
      <div className="stage ground">
        <SpriteImage sprite={sprite} url={url} scale={scale} />
      </div>
      <dl>
        <dt>Size</dt>
        <dd>{w} × {h} px</dd>
        {isPiece && (
          <>
            <dt>At</dt>
            <dd>{onGrid ? `c${x / 16 + 1}r${y / 16 + 1} (${x}, ${y})` : `${x}, ${y}`}</dd>
          </>
        )}
        <dt>Updated</dt>
        <dd>{new Date(sheet.updatedAt).toLocaleDateString(undefined, { dateStyle: "medium" })}</dd>
        {sprite.inGame !== undefined && (
          <>
            <dt>In game</dt>
            <dd>{sprite.inGame ? "Yes" : "No"}</dd>
          </>
        )}
        <dt>Id</dt>
        <dd><Copy value={sprite.id}>{sprite.id}</Copy></dd>
        <dt>File</dt>
        <dd><Copy value={sheet.path}>{sheet.path}</Copy></dd>
      </dl>
      {(isPiece || sheet.pieces.length === 0) && <Tags key={sprite.id} sprite={sprite} known={knownTags} />}
      <section>
        <h3>{colors.length} colours</h3>
        <div className="colors">
          {colors.map((hex) => (
            <Copy key={hex} value={hex} className="color">
              <span style={{ background: hex }} />
              <span className="sr">{hex}</span>
            </Copy>
          ))}
        </div>
      </section>
      {isPiece && (
        <section>
          <h3>On the sheet</h3>
          <button type="button" className="mini ground" onClick={onOpenSheet} title="Open the whole sheet">
            <SpriteImage
              sprite={{ ...sprite, label: "Whole sheet", x: 0, y: 0, w: sheet.width, h: sheet.height }}
              url={url}
              scale={sheetScale}
            />
            <i style={{ left: x * sheetScale, top: y * sheetScale, width: w * sheetScale, height: h * sheetScale }} />
          </button>
        </section>
      )}
    </aside>
  );
}
