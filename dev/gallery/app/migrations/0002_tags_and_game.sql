-- Tags live only here, never in the repo. `sprite` is a sprite id such as 'joseon-weapons/hwando'.
CREATE TABLE sprite_tags (
  sprite TEXT NOT NULL,
  tag TEXT NOT NULL,
  PRIMARY KEY (sprite, tag)
) WITHOUT ROWID;
CREATE INDEX sprite_tags_by_tag ON sprite_tags (tag);

-- One row: the art files listed by art/loaded.txt on the repo's main branch.
CREATE TABLE game_art (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  paths TEXT NOT NULL,
  checked_at INTEGER NOT NULL
);
