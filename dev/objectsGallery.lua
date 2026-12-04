#!/usr/bin/env lua
---Generate an HTML preview gallery of all PNG sprites in `art/sprites/objects/`.
---Usage:
---    lua dev/objectsGallery.lua          -- generates dev/out/objects-gallery.html
---    lua dev/objectsGallery.lua --open   -- generates and opens it in the default browser

local OBJECTS_DIR = "art/sprites/objects"
local OUTPUT_DIR = "dev/out"
local OUTPUT_FILE = OUTPUT_DIR .. "/objects-gallery.html"
local REL_IMAGE_PREFIX = "../../" .. OBJECTS_DIR .. "/"
local NINJA_PREFIX = "ninja-"

---@class GallerySprite
---@field filename string File name including extension (e.g. "ninja-crate.png").
---@field category "ninja"|"custom" Asset origin group derived from the `ninja-` prefix.
---@field width integer Image width in pixels.
---@field height integer Image height in pixels.

---Escape HTML special characters.
---@param value string
---@return string
local function escapeHtml(value)
    local escaped = value
        :gsub("&", "&amp;")
        :gsub("<", "&lt;")
        :gsub(">", "&gt;")
        :gsub("\"", "&quot;")
        :gsub("'", "&#39;")
    return escaped
end

---Read PNG width and height directly from the 24-byte IHDR header.
---@param path string Path to the PNG file.
---@return integer width
---@return integer height
local function readPngSize(path)
    local file = assert(io.open(path, "rb"), "Failed to open PNG: " .. path)
    local header = file:read(24)
    file:close()

    assert(
        header and #header == 24 and header:sub(1, 8) == "\137PNG\r\n\26\n",
        "Invalid PNG header: " .. path
    )

    local w1, w2, w3, w4 = header:byte(17, 20)
    local h1, h2, h3, h4 = header:byte(21, 24)
    local width = ((w1 * 256 + w2) * 256 + w3) * 256 + w4
    local height = ((h1 * 256 + h2) * 256 + h3) * 256 + h4
    return width, height
end

---List all `.png` files in `dir` sorted alphabetically.
---@param dir string Directory path relative to project root.
---@return GallerySprite[]
local function collectSprites(dir)
    local cmd = string.format("ls -1 %q 2>/dev/null", dir)
    local pipe = assert(io.popen(cmd, "r"), "Failed to list directory: " .. dir)
    local filenames = {}
    for entry in pipe:lines() do
        if entry:sub(-4):lower() == ".png" then
            filenames[#filenames + 1] = entry
        end
    end
    pipe:close()

    table.sort(filenames)

    local sprites = {}
    for i = 1, #filenames do
        local filename = filenames[i]
        local width, height = readPngSize(dir .. "/" .. filename)
        local isNinja = filename:sub(1, #NINJA_PREFIX) == NINJA_PREFIX
        sprites[#sprites + 1] = {
            filename = filename,
            category = isNinja and "ninja" or "custom",
            width = width,
            height = height,
        }
    end
    return sprites
end

---Build the HTML markup for every sprite card.
---@param sprites GallerySprite[]
---@return string
local function buildCardsHtml(sprites)
    local parts = {}
    for i = 1, #sprites do
        local sprite = sprites[i]
        local safeName = escapeHtml(sprite.filename)
        local src = escapeHtml(REL_IMAGE_PREFIX .. sprite.filename)
        local dim = string.format("%dx%d", sprite.width, sprite.height)
        parts[#parts + 1] = string.format(
            "      <button type=\"button\" class=\"card\" data-cat=\"%s\" data-name=\"%s\" "
                .. "title=\"Click to copy %s (%s)\">\n"
                .. "        <div class=\"stage\">\n"
                .. "          <img src=\"%s\" alt=\"%s\" width=\"%d\" height=\"%d\" "
                .. "data-w=\"%d\" data-h=\"%d\" loading=\"lazy\">\n"
                .. "        </div>\n"
                .. "        <span class=\"label\">%s</span>\n"
                .. "        <span class=\"dims\">%s</span>\n"
                .. "      </button>",
            sprite.category,
            escapeHtml(sprite.filename:lower()),
            safeName,
            dim,
            src,
            safeName,
            sprite.width,
            sprite.height,
            sprite.width,
            sprite.height,
            safeName,
            dim
        )
    end
    return table.concat(parts, "\n")
end

---Assemble the complete self-contained HTML document.
---@param sprites GallerySprite[]
---@return string
local function buildHtml(sprites)
    local ninjaCount = 0
    local customCount = 0
    for i = 1, #sprites do
        if sprites[i].category == "ninja" then
            ninjaCount = ninjaCount + 1
        else
            customCount = customCount + 1
        end
    end

    local cardsHtml = buildCardsHtml(sprites)
    local lines = {
        "<!DOCTYPE html>",
        "<html lang=\"en\">",
        "<head>",
        "  <meta charset=\"utf-8\">",
        "  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">",
        "  <title>Objects Sprite Gallery</title>",
        "  <style>",
        "    :root {",
        "      --bg: #090a14;",
        "      --surface: #151d28;",
        "      --surface-hover: #202e37;",
        "      --border: #253a5e;",
        "      --accent: #e8c170;",
        "      --text: #ebede9;",
        "      --muted: #819796;",
        "      --stage-bg: #10141f;",
        "      --zoom: 2;",
        "    }",
        "    * { box-sizing: border-box; }",
        "    body {",
        "      margin: 0;",
        "      background: var(--bg);",
        "      color: var(--text);",
        "      font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;",
        "      font-size: 13px;",
        "    }",
        "    header {",
        "      position: sticky;",
        "      top: 0;",
        "      z-index: 10;",
        "      display: flex;",
        "      flex-wrap: wrap;",
        "      align-items: center;",
        "      gap: 12px;",
        "      padding: 12px 16px;",
        "      background: var(--surface);",
        "      border-bottom: 1px solid var(--border);",
        "    }",
        "    h1 {",
        "      margin: 0;",
        "      font-size: 15px;",
        "      font-weight: 600;",
        "      color: var(--accent);",
        "      margin-right: 4px;",
        "    }",
        "    .group {",
        "      display: inline-flex;",
        "      align-items: center;",
        "      gap: 4px;",
        "    }",
        "    .pill {",
        "      appearance: none;",
        "      border: 1px solid var(--border);",
        "      background: var(--bg);",
        "      color: var(--text);",
        "      font: inherit;",
        "      font-size: 12px;",
        "      padding: 5px 10px;",
        "      border-radius: 6px;",
        "      cursor: pointer;",
        "    }",
        "    .pill:hover { background: var(--surface-hover); }",
        "    .pill.active {",
        "      background: var(--border);",
        "      border-color: var(--accent);",
        "      color: var(--accent);",
        "    }",
        "    .search {",
        "      background: var(--bg);",
        "      border: 1px solid var(--border);",
        "      color: var(--text);",
        "      font: inherit;",
        "      font-size: 12px;",
        "      padding: 5px 10px;",
        "      border-radius: 6px;",
        "      width: 210px;",
        "    }",
        "    .search:focus { outline: none; border-color: var(--accent); }",
        "    .swatch {",
        "      width: 20px;",
        "      height: 20px;",
        "      border-radius: 4px;",
        "      border: 1px solid var(--border);",
        "      cursor: pointer;",
        "      padding: 0;",
        "    }",
        "    .swatch.active { border: 2px solid var(--accent); }",
        "    .swatch-checker {",
        "      background-image:",
        "        linear-gradient(45deg, #394a50 25%, transparent 25%),",
        "        linear-gradient(-45deg, #394a50 25%, transparent 25%),",
        "        linear-gradient(45deg, transparent 75%, #394a50 75%),",
        "        linear-gradient(-45deg, transparent 75%, #394a50 75%);",
        "      background-size: 8px 8px;",
        "      background-position: 0 0, 0 4px, 4px -4px, -4px 0;",
        "      background-color: #202e37;",
        "    }",
        "    .status {",
        "      margin-left: auto;",
        "      color: var(--muted);",
        "      font-size: 12px;",
        "    }",
        "    main {",
        "      padding: 16px;",
        "    }",
        "    .grid {",
        "      display: grid;",
        "      grid-template-columns: repeat(auto-fill, minmax(144px, 1fr));",
        "      gap: 10px;",
        "    }",
        "    .card {",
        "      appearance: none;",
        "      display: flex;",
        "      flex-direction: column;",
        "      align-items: center;",
        "      gap: 6px;",
        "      padding: 10px 8px 8px;",
        "      background: var(--surface);",
        "      border: 1px solid var(--border);",
        "      border-radius: 8px;",
        "      color: var(--text);",
        "      font: inherit;",
        "      cursor: pointer;",
        "      text-align: center;",
        "    }",
        "    .card:hover {",
        "      background: var(--surface-hover);",
        "      border-color: var(--accent);",
        "    }",
        "    .card.hidden { display: none; }",
        "    .stage {",
        "      width: 100%;",
        "      min-height: 76px;",
        "      padding: 8px;",
        "      display: flex;",
        "      align-items: flex-end;",
        "      justify-content: center;",
        "      background: var(--stage-bg);",
        "      border-radius: 5px;",
        "      overflow: auto;",
        "    }",
        "    body.bg-checker .stage {",
        "      background-image:",
        "        linear-gradient(45deg, #394a50 25%, transparent 25%),",
        "        linear-gradient(-45deg, #394a50 25%, transparent 25%),",
        "        linear-gradient(45deg, transparent 75%, #394a50 75%),",
        "        linear-gradient(-45deg, transparent 75%, #394a50 75%);",
        "      background-size: 12px 12px;",
        "      background-position: 0 0, 0 6px, 6px -6px, -6px 0;",
        "      background-color: #202e37;",
        "    }",
        "    .stage img {",
        "      image-rendering: pixelated;",
        "      image-rendering: crisp-edges;",
        "      display: block;",
        "    }",
        "    .label {",
        "      font-size: 11px;",
        "      line-height: 1.3;",
        "      word-break: break-all;",
        "      color: var(--text);",
        "    }",
        "    .dims {",
        "      font-size: 10px;",
        "      color: var(--muted);",
        "    }",
        "    .empty {",
        "      display: none;",
        "      padding: 48px 16px;",
        "      text-align: center;",
        "      color: var(--muted);",
        "    }",
        "    .empty.visible { display: block; }",
        "    .toast {",
        "      position: fixed;",
        "      right: 16px;",
        "      bottom: 16px;",
        "      padding: 8px 12px;",
        "      border-radius: 6px;",
        "      background: var(--border);",
        "      border: 1px solid var(--accent);",
        "      color: var(--accent);",
        "      font-size: 12px;",
        "      opacity: 0;",
        "      pointer-events: none;",
        "      transition: opacity 0.15s ease;",
        "    }",
        "    .toast.show { opacity: 1; }",
        "  </style>",
        "</head>",
        "<body>",
        "  <header>",
        "    <h1>art/sprites/objects</h1>",
        "    <div class=\"group\" role=\"group\" aria-label=\"Origin filter\">",
        string.format(
            "      <button type=\"button\" class=\"pill active\" data-filter=\"all\">All (%d)</button>",
            #sprites
        ),
        string.format(
            "      <button type=\"button\" class=\"pill\" data-filter=\"custom\">Custom (%d)</button>",
            customCount
        ),
        string.format(
            "      <button type=\"button\" class=\"pill\" data-filter=\"ninja\">Ninja (%d)</button>",
            ninjaCount
        ),
        "    </div>",
        "    <input class=\"search\" id=\"search\" type=\"search\" placeholder=\"Filter by filename...\" "
            .. "aria-label=\"Filter by filename\">",
        "    <div class=\"group\" role=\"group\" aria-label=\"Zoom\">",
        "      <button type=\"button\" class=\"pill\" data-zoom=\"1\">1x</button>",
        "      <button type=\"button\" class=\"pill active\" data-zoom=\"2\">2x</button>",
        "      <button type=\"button\" class=\"pill\" data-zoom=\"3\">3x</button>",
        "      <button type=\"button\" class=\"pill\" data-zoom=\"4\">4x</button>",
        "    </div>",
        "    <div class=\"group\" role=\"group\" aria-label=\"Stage background\">",
        "      <button type=\"button\" class=\"swatch active\" data-bg=\"#10141f\" "
            .. "style=\"background:#10141f\" title=\"Dark\"></button>",
        "      <button type=\"button\" class=\"swatch swatch-checker\" data-bg=\"checker\" "
            .. "title=\"Checkerboard\"></button>",
        "      <button type=\"button\" class=\"swatch\" data-bg=\"#468232\" "
            .. "style=\"background:#468232\" title=\"Grass\"></button>",
        "      <button type=\"button\" class=\"swatch\" data-bg=\"#c7cfcc\" "
            .. "style=\"background:#c7cfcc\" title=\"Light\"></button>",
        "    </div>",
        string.format("    <span class=\"status\" id=\"status\">Showing %d of %d</span>", #sprites, #sprites),
        "  </header>",
        "  <main>",
        "    <div class=\"grid\" id=\"grid\">",
        cardsHtml,
        "    </div>",
        "    <p class=\"empty\" id=\"empty\">No objects match this filter.</p>",
        "  </main>",
        "  <div class=\"toast\" id=\"toast\" role=\"status\" aria-live=\"polite\"></div>",
        "  <script>",
        "    (function () {",
        "      var cards = Array.prototype.slice.call(document.querySelectorAll('.card'));",
        "      var filterBtns = Array.prototype.slice.call(document.querySelectorAll('[data-filter]'));",
        "      var zoomBtns = Array.prototype.slice.call(document.querySelectorAll('[data-zoom]'));",
        "      var bgBtns = Array.prototype.slice.call(document.querySelectorAll('[data-bg]'));",
        "      var searchInput = document.getElementById('search');",
        "      var statusEl = document.getElementById('status');",
        "      var emptyEl = document.getElementById('empty');",
        "      var toastEl = document.getElementById('toast');",
        "      var activeFilter = 'all';",
        "      var activeZoom = 2;",
        "      var toastTimer = null;",
        "",
        "      function applyFilter() {",
        "        var query = searchInput.value.trim().toLowerCase();",
        "        var shown = 0;",
        "        for (var i = 0; i < cards.length; i++) {",
        "          var card = cards[i];",
        "          var matchCat = activeFilter === 'all' || card.dataset.cat === activeFilter;",
        "          var matchText = !query || card.dataset.name.indexOf(query) !== -1;",
        "          var visible = matchCat && matchText;",
        "          card.classList.toggle('hidden', !visible);",
        "          if (visible) shown++;",
        "        }",
        "        statusEl.textContent = 'Showing ' + shown + ' of ' + cards.length;",
        "        emptyEl.classList.toggle('visible', shown === 0);",
        "      }",
        "",
        "      function applyZoom(zoom) {",
        "        activeZoom = zoom;",
        "        var imgs = document.querySelectorAll('.stage img');",
        "        for (var i = 0; i < imgs.length; i++) {",
        "          var img = imgs[i];",
        "          img.style.width = (Number(img.dataset.w) * zoom) + 'px';",
        "          img.style.height = (Number(img.dataset.h) * zoom) + 'px';",
        "        }",
        "        var grid = document.getElementById('grid');",
        "        var minCol = Math.max(128, 48 * zoom + 28);",
        "        grid.style.gridTemplateColumns = 'repeat(auto-fill, minmax(' + minCol + 'px, 1fr))';",
        "      }",
        "",
        "      filterBtns.forEach(function (btn) {",
        "        btn.addEventListener('click', function () {",
        "          activeFilter = btn.dataset.filter;",
        "          filterBtns.forEach(function (b) { b.classList.toggle('active', b === btn); });",
        "          applyFilter();",
        "        });",
        "      });",
        "",
        "      zoomBtns.forEach(function (btn) {",
        "        btn.addEventListener('click', function () {",
        "          zoomBtns.forEach(function (b) { b.classList.toggle('active', b === btn); });",
        "          applyZoom(Number(btn.dataset.zoom));",
        "        });",
        "      });",
        "",
        "      bgBtns.forEach(function (btn) {",
        "        btn.addEventListener('click', function () {",
        "          bgBtns.forEach(function (b) { b.classList.toggle('active', b === btn); });",
        "          if (btn.dataset.bg === 'checker') {",
        "            document.body.classList.add('bg-checker');",
        "          } else {",
        "            document.body.classList.remove('bg-checker');",
        "            document.documentElement.style.setProperty('--stage-bg', btn.dataset.bg);",
        "          }",
        "        });",
        "      });",
        "",
        "      searchInput.addEventListener('input', applyFilter);",
        "",
        "      cards.forEach(function (card) {",
        "        card.addEventListener('click', function () {",
        "          var name = card.querySelector('.label').textContent;",
        "          if (navigator.clipboard && navigator.clipboard.writeText) {",
        "            navigator.clipboard.writeText(name);",
        "          }",
        "          toastEl.textContent = 'Copied ' + name;",
        "          toastEl.classList.add('show');",
        "          clearTimeout(toastTimer);",
        "          toastTimer = setTimeout(function () { toastEl.classList.remove('show'); }, 1200);",
        "        });",
        "      });",
        "",
        "      applyZoom(activeZoom);",
        "    })();",
        "  </script>",
        "</body>",
        "</html>",
    }
    return table.concat(lines, "\n") .. "\n"
end

---Entrypoint: scan `art/sprites/objects/`, write `dev/out/objects-gallery.html`, and optionally open it.
local function main()
    local shouldOpen = false
    for i = 1, #arg do
        if arg[i] == "--open" then
            shouldOpen = true
        end
    end

    local sprites = collectSprites(OBJECTS_DIR)
    local mkdirOk = os.execute(string.format("mkdir -p %q", OUTPUT_DIR))
    assert(mkdirOk == true or mkdirOk == 0, "Failed to create " .. OUTPUT_DIR)

    local html = buildHtml(sprites)
    local out = assert(io.open(OUTPUT_FILE, "w"), "Failed to write " .. OUTPUT_FILE)
    out:write(html)
    out:close()

    local ninjaCount = 0
    for i = 1, #sprites do
        if sprites[i].category == "ninja" then
            ninjaCount = ninjaCount + 1
        end
    end
    local customCount = #sprites - ninjaCount
    print(string.format(
        "Wrote %s (%d objects: %d custom, %d ninja)",
        OUTPUT_FILE,
        #sprites,
        customCount,
        ninjaCount
    ))

    if shouldOpen then
        os.execute(string.format("open %q", OUTPUT_FILE))
    end
end

main()
