-- One row per PNG in the repo's art/ folder. `pieces` is JSON: [{name,x,y,w,h}].
CREATE TABLE sheets (
  path TEXT PRIMARY KEY NOT NULL,
  origin TEXT NOT NULL,
  width INTEGER NOT NULL,
  height INTEGER NOT NULL,
  hash TEXT NOT NULL,
  pieces TEXT NOT NULL,
  png TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
