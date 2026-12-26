import { useState } from "react";
import { tagName } from "../schema.js";
import { saveTags } from "./data.js";
import type { Sprite } from "./sprites.js";

/** The tags of one sprite, editable in place. Mounted per sprite, so its state never leaks to the next. */
export function Tags({ sprite, known }: { sprite: Sprite; known: readonly string[] }) {
  const [text, setText] = useState("");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const name = tagName(text);

  const save = async (change: { add?: string[]; remove?: string[] }) => {
    setSaving(true);
    setError("");
    try {
      await saveTags(sprite.id, change);
      setText("");
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "The tag was not saved. Try again.");
    } finally {
      setSaving(false);
    }
  };

  return (
    <section>
      <h3>Tags</h3>
      <div className="tags">
        {sprite.tags.map((tag) => (
          <span key={tag} className="tag">
            {tag}
            <button type="button" disabled={saving} aria-label={`Remove ${tag}`} onClick={() => void save({ remove: [tag] })}>×</button>
          </span>
        ))}
        <form
          onSubmit={(event) => {
            event.preventDefault();
            if (name !== "" && !saving) void save({ add: [name] });
          }}
        >
          <input
            value={text}
            onChange={(event) => setText(event.target.value)}
            list="known-tags"
            placeholder="Add a tag"
            aria-label="Add a tag"
            autoCapitalize="none"
          />
          {name !== "" && <button type="submit" disabled={saving}>{known.includes(name) ? "Add" : "Create"}</button>}
        </form>
        <datalist id="known-tags">
          {known.filter((tag) => !sprite.tags.includes(tag)).map((tag) => <option key={tag} value={tag} />)}
        </datalist>
      </div>
      {error !== "" && <p className="error" role="alert">{error}</p>}
    </section>
  );
}
