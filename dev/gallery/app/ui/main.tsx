import { useAppQuery } from "apps/react";
import { useDeferredValue, useEffect, useMemo, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import { catalogAtom, labelsAtom, loadImages, useImages } from "./data.js";
import { Detail } from "./Detail.js";
import { Filters } from "./Filters.js";
import { SpriteImage } from "./SpriteImage.js";
import { accepts, buildSections, buildSprites, findSprite, type Filter, type Sprite } from "./sprites.js";
import { sheetName } from "../schema.js";
import "./style.css";

const ZOOMS = [1, 2, 3, 4];
const GROUNDS = ["grass", "hanji", "night", "checker"];
/** Larger art shrinks to fit the grid; the detail panel shows it at full size. */
const MAX_TILE = 336;

/** A view choice kept in the URL, so a view can be linked, or in local storage, so it is remembered. */
function useUrlState(key: string, fallback: string) {
  const [value, setValue] = useState(() => new URLSearchParams(location.search).get(key) ?? fallback);
  useEffect(() => {
    const params = new URLSearchParams(location.search);
    if (value === fallback) params.delete(key);
    else params.set(key, value);
    const query = params.toString();
    history.replaceState(null, "", query === "" ? location.pathname : `?${query}`);
  }, [key, value, fallback]);
  return [value, setValue] as const;
}
function useStored(key: string, fallback: string) {
  const [value, setValue] = useState(() => localStorage.getItem(key) ?? fallback);
  useEffect(() => localStorage.setItem(key, value), [key, value]);
  return [value, setValue] as const;
}

const since = (time: number): string => {
  const days = Math.floor((Date.now() - time) / 86_400_000);
  if (days < 1) return "today";
  if (days < 2) return "yesterday";
  if (days < 30) return `${days} days ago`;
  return new Date(time).toLocaleDateString(undefined, { month: "short", year: "numeric" });
};

function Choice<T extends string | number>(props: {
  label: string;
  options: readonly { key: T; label: React.ReactNode; title?: string }[];
  value: T;
  onChange: (value: T) => void;
  className?: string;
}) {
  return (
    <div className={`choice ${props.className ?? ""}`} role="group" aria-label={props.label}>
      {props.options.map((option) => (
        <button
          key={option.key}
          type="button"
          title={option.title}
          aria-label={option.title}
          aria-pressed={option.key === props.value}
          onClick={() => props.onChange(option.key)}
        >
          {option.label}
        </button>
      ))}
    </div>
  );
}

function App() {
  const { data: sheets, error } = useAppQuery(catalogAtom);
  const { data: labels } = useAppQuery(labelsAtom);
  const imageOf = useImages();
  const [origin, setOrigin] = useUrlState("origin", "all");
  const [game, setGame] = useUrlState("game", "all");
  const [tagList, setTagList] = useUrlState("tags", "");
  const [text, setText] = useUrlState("q", "");
  const [openId, setOpenId] = useUrlState("sprite", "");
  const [zoom, setZoom] = useStored("zoom", "2");
  const [ground, setGround] = useStored("ground", "grass");
  const [order, setOrder] = useStored("order", "newest");
  const [showFilters, setShowFilters] = useState(false);
  const search = useRef<HTMLInputElement>(null);

  const query = useDeferredValue(text.trim());
  const filter = useMemo<Filter>(
    () => ({
      origin,
      // Until the game's art is known, a linked ?game= filter would hide everything.
      game: labels?.game === undefined ? "all" : game,
      tags: tagList === "" ? [] : tagList.split(","),
      text: query,
    }),
    [origin, game, labels?.game, tagList, query],
  );
  const changeFilter = (change: Partial<Filter>) => {
    if (change.origin !== undefined) setOrigin(change.origin);
    if (change.game !== undefined) setGame(change.game);
    if (change.tags !== undefined) setTagList(change.tags.join(","));
  };
  const active = Number(filter.origin !== "all") + Number(filter.game !== "all") + filter.tags.length;

  const all = useMemo(() => buildSprites(sheets ?? [], labels), [sheets, labels]);
  const knownTags = useMemo(() => [...new Set(all.flatMap((sprite) => sprite.tags))].sort(), [all]);
  const sections = useMemo(
    () => buildSections(all.filter((sprite) => accepts(sprite, filter)), order === "newest"),
    [all, filter, order],
  );
  const sprites = useMemo(() => sections.flatMap((section) => section.sprites), [sections]);
  const open = openId === "" ? undefined : findSprite(all, openId);

  useEffect(() => {
    const ordered = [...new Set(sprites.map((sprite) => sprite.sheet))];
    void loadImages(open === undefined ? ordered : [open.sheet, ...ordered.filter((sheet) => sheet !== open.sheet)]);
  }, [sprites, open?.sheet]);

  const step = (by: number) => {
    if (sprites.length === 0) return;
    const at = sprites.findIndex((sprite) => sprite.id === openId);
    const next = sprites[at === -1 ? 0 : (at + by + sprites.length) % sprites.length];
    if (next === undefined) return;
    setOpenId(next.id);
    document.getElementById(next.id)?.scrollIntoView({ block: "nearest" });
  };

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.metaKey || event.ctrlKey || event.altKey) return;
      const typing = event.target instanceof HTMLInputElement;
      if (event.key === "/" && !typing) {
        event.preventDefault();
        search.current?.focus();
      } else if (event.key === "Escape") {
        if (openId !== "") setOpenId("");
        else if (typing) search.current?.blur();
      } else if (!typing && openId !== "" && (event.key === "ArrowLeft" || event.key === "ArrowRight")) {
        event.preventDefault();
        step(event.key === "ArrowLeft" ? -1 : 1);
      }
    };
    addEventListener("keydown", onKey);
    return () => removeEventListener("keydown", onKey);
  });

  const tile = (sprite: Sprite) => {
    const scale = Math.min(Number(zoom), MAX_TILE / sprite.w, MAX_TILE / sprite.h);
    return (
      <button
        key={sprite.id}
        id={sprite.id}
        type="button"
        className="tile"
        title={sprite.id}
        aria-pressed={sprite.id === openId}
        onClick={() => setOpenId(sprite.id === openId ? "" : sprite.id)}
      >
        <SpriteImage sprite={sprite} url={imageOf(sprite.sheet)} scale={scale} />
        <span className="name">{sprite.label.replace(/^(ninja|joseon)-/, "")}</span>
      </button>
    );
  };

  return (
    <div className={open === undefined ? "page" : "page with-detail"} data-ground={ground}>
      <header className="bar">
        <h1>Dalbit Gallery</h1>
        <input
          ref={search}
          type="search"
          value={text}
          onChange={(event) => setText(event.target.value)}
          placeholder="Search names, folders and tags"
          aria-label="Search names, folders and tags"
        />
        <button type="button" className="toggle" aria-expanded={showFilters} onClick={() => setShowFilters(!showFilters)}>
          Filters{active > 0 && ` (${active})`}
        </button>
        <div className="view">
          <Choice
            label="Order"
            value={order}
            onChange={setOrder}
            options={[{ key: "newest", label: "Newest" }, { key: "name", label: "A–Z" }]}
          />
          <Choice
            label="Zoom"
            value={Number(zoom)}
            onChange={(value) => setZoom(String(value))}
            options={ZOOMS.map((key) => ({ key, label: `${key}×` }))}
          />
          <Choice
            label="Background"
            className="grounds"
            value={ground}
            onChange={setGround}
            options={GROUNDS.map((key) => ({
              key,
              label: <i data-ground={key} className="ground" />,
              title: `${key[0]?.toUpperCase()}${key.slice(1)} background`,
            }))}
          />
        </div>
      </header>
      <nav className={showFilters ? "filters shown" : "filters"} aria-label="Filters">
        <Filters sprites={all} game={labels?.game} ready={labels !== undefined} filter={filter} onChange={changeFilter} />
      </nav>
      <main className="ground">
        {sections.map((section) => (
          <section key={section.key}>
            <h2>
              {section.title}
              <small>{section.sprites.length} · {section.folder} · {since(section.updatedAt)}</small>
              {section.sheet !== undefined && (
                <button type="button" onClick={() => setOpenId(sheetName(section.sheet!.path))}>Whole sheet</button>
              )}
            </h2>
            <div className="tiles">{section.sprites.map(tile)}</div>
          </section>
        ))}
        {sections.length === 0 && (
          <div className="empty">
            {error !== undefined
              ? `The gallery could not load: ${error}`
              : sheets === undefined
                ? "Loading sprites…"
                : sheets.length === 0
                  ? "No art yet. Run dev/gallery/push in the repo to fill the gallery."
                  : (
                    <>
                      <p>No sprites match{text === "" ? " these filters" : ` “${text}”${active > 0 ? " and these filters" : ""}`}.</p>
                      <button
                        type="button"
                        onClick={() => {
                          changeFilter({ origin: "all", game: "all", tags: [] });
                          setText("");
                        }}
                      >
                        Show everything
                      </button>
                    </>
                  )}
          </div>
        )}
      </main>
      {open !== undefined && (
        <Detail
          sprite={open}
          url={imageOf(open.sheet)}
          knownTags={knownTags}
          onClose={() => setOpenId("")}
          onStep={step}
          onOpenSheet={() => setOpenId(sheetName(open.sheet.path))}
        />
      )}
    </div>
  );
}

const root = document.getElementById("root");
if (root !== null) createRoot(root).render(<App />);
