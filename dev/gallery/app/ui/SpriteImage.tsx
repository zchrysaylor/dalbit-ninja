import type { CSSProperties } from "react";
import type { Sprite } from "./sprites.js";

/** One sprite cut from its sheet at a pixel scale. */
export function SpriteImage({ sprite, url, scale }: { sprite: Sprite; url: string | undefined; scale: number }) {
  const { sheet, x, y, w, h } = sprite;
  const style: CSSProperties = {
    width: w * scale,
    height: h * scale,
    ...(url === undefined
      ? {}
      : {
          backgroundImage: `url(${url})`,
          backgroundSize: `${sheet.width * scale}px ${sheet.height * scale}px`,
          backgroundPosition: `${-x * scale}px ${-y * scale}px`,
        }),
  };
  return <span className={url === undefined ? "sprite loading" : "sprite"} style={style} role="img" aria-label={sprite.label} />;
}
