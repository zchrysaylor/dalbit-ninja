import type { LabelsValue } from "../schema.js";
import type { Filter, Sprite } from "./sprites.js";
import { accepts, UNTAGGED } from "./sprites.js";

const ORIGINS = [
  { key: "all", label: "All art" },
  { key: "joseon", label: "Joseon" },
  { key: "ninja", label: "Ninja Adventure" },
  { key: "custom", label: "Custom" },
];
const GAME = [
  { key: "all", label: "All" },
  { key: "yes", label: "In the game" },
  { key: "no", label: "Not in the game" },
];

const ago = (time: number): string => {
  const minutes = Math.round((Date.now() - time) / 60_000);
  if (minutes < 1) return "just now";
  if (minutes < 60) return `${minutes} min ago`;
  if (minutes < 60 * 24) return `${Math.round(minutes / 60)} h ago`;
  return `${Math.round(minutes / 1440)} days ago`;
};

function Rows(props: {
  title: string;
  options: readonly { key: string; label: string }[];
  value: string;
  disabled?: boolean;
  count: (key: string) => number;
  onChange: (key: string) => void;
}) {
  return (
    <section role="group" aria-label={props.title}>
      <h2>{props.title}</h2>
      {props.options.map(({ key, label }) => (
        <button
          key={key}
          type="button"
          className="row"
          disabled={props.disabled}
          aria-pressed={key === props.value}
          onClick={() => props.onChange(key)}
        >
          <span>{label}</span>
          {props.disabled !== true && <small>{props.count(key)}</small>}
        </button>
      ))}
    </section>
  );
}

/** Every count answers "how many would I see if I clicked this?" under the other filters. */
export function Filters(props: {
  sprites: readonly Sprite[];
  game: LabelsValue["game"];
  /** False until tags and game art have arrived, so an empty list is not mistaken for "none". */
  ready: boolean;
  filter: Filter;
  onChange: (change: Partial<Filter>) => void;
}) {
  const { sprites, game, filter, onChange } = props;
  const count = (change: Partial<Filter>) => {
    const next = { ...filter, ...change };
    return sprites.filter((sprite) => accepts(sprite, next)).length;
  };

  const shown = sprites.filter((sprite) => accepts(sprite, filter));
  const counts = new Map(filter.tags.map((tag) => [tag, shown.length]));
  for (const sprite of shown) {
    for (const tag of sprite.tags) if (!filter.tags.includes(tag)) counts.set(tag, (counts.get(tag) ?? 0) + 1);
  }
  const tags = [...counts].filter(([tag]) => tag !== UNTAGGED).sort(([a], [b]) => a.localeCompare(b));
  const untagged = count({ tags: [UNTAGGED] });
  const toggle = (tag: string) =>
    onChange({
      tags: filter.tags.includes(tag)
        ? filter.tags.filter((other) => other !== tag)
        : tag === UNTAGGED
          ? [tag]
          : [...filter.tags.filter((other) => other !== UNTAGGED), tag],
    });

  return (
    <>
      <Rows
        title="Origin"
        options={ORIGINS}
        value={filter.origin}
        count={(origin) => count({ origin })}
        onChange={(origin) => onChange({ origin })}
      />
      <Rows
        title="Game"
        options={GAME}
        value={filter.game}
        disabled={game === undefined}
        count={(key) => count({ game: key })}
        onChange={(key) => onChange({ game: key })}
      />
      {props.ready && (
        <p className="note">
          {game === undefined
            ? "Available once art/loaded.txt is on GitHub’s main branch."
            : `From GitHub’s main branch, checked ${ago(game.checkedAt)}.`}
        </p>
      )}
      <section role="group" aria-label="Tags">
        <h2>
          Tags
          {filter.tags.length > 0 && <button type="button" onClick={() => onChange({ tags: [] })}>Clear</button>}
        </h2>
        <div className="tags">
          {tags.map(([tag, total]) => (
            <button key={tag} type="button" className="tag" aria-pressed={filter.tags.includes(tag)} onClick={() => toggle(tag)}>
              {tag} <small>{total}</small>
            </button>
          ))}
          {props.ready && (untagged > 0 || filter.tags.includes(UNTAGGED)) && (
            <button type="button" className="tag plain" aria-pressed={filter.tags.includes(UNTAGGED)} onClick={() => toggle(UNTAGGED)}>
              No tags <small>{untagged}</small>
            </button>
          )}
        </div>
      </section>
    </>
  );
}
