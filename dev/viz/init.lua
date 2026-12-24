-- From the project root run :luafile dev/viz/init.lua. No installation or game process needed.
-- Press Enter on Npc, search /aimAtReturnHome, then compare p (call) with gd (helper).
local api = vim.api
local dir = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
local root = vim.fs.dirname(vim.fs.dirname(dir))
local index = dofile(dir .. "/index.lua")
local pages = dofile(dir .. "/pages.lua")
local views = pages(index(root))
local history, rows, current = {}, {}, "home"
local code, info, previewBuffer, summaryBuffer

vim.cmd.tabnew()
local map, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
local function scratch(buf)
    local bo = vim.bo[buf]
    bo.buftype, bo.bufhidden, bo.buflisted, bo.swapfile = "nofile", "wipe", false, false
end
scratch(map)
local wo = vim.wo[win]
wo.number, wo.relativenumber, wo.signcolumn, wo.foldcolumn = false, false, "no", "0"
wo.cursorline, wo.wrap, wo.linebreak, wo.breakindent = true, true, true, true
local ns = api.nvim_create_namespace("dalbit-viz")
local function paint(buf, i, start, stop, group)
    api.nvim_buf_set_extmark(buf, ns, i - 1, start, { end_col = stop, hl_group = group })
end

local function render(id, cursor, focus)
    current = views[id] and id or "home"
    local view = views[current]
    local title = current == "home" and view.title or "Dalbit  ›  " .. view.title
    local lines = {
        "  " .. title,
        "  " .. view.caption,
        "  Enter follow   p code   gd definition   - back   R refresh   q close",
        "",
    }
    rows = {}
    local maxLabel, maxBadge = 0, 0
    for _, row in ipairs(view.rows) do
        if row.source or (row.hint and row.hint ~= "") then
            local w = vim.fn.strdisplaywidth("  " .. row.label)
            if w > maxLabel then
                maxLabel = w
            end
        end
        if row.badge and row.badge ~= "" then
            local bw = vim.fn.strdisplaywidth(row.badge)
            if bw > maxBadge then
                maxBadge = bw
            end
        end
    end
    local col = math.min(54, math.max(current == "home" and 20 or 32, maxLabel + 2))
    local hintCol = maxBadge > 0 and (col + maxBadge + 2) or col
    local spans = {}
    local first
    for _, row in ipairs(view.rows) do
        if not row.source and #lines > 4 then
            table.insert(lines, "")
        end
        local line = "  " .. row.label
        local labelEnd = #line
        local badgeStart, badgeEnd
        if row.badge and row.badge ~= "" then
            line = line .. string.rep(" ", math.max(2, col - vim.fn.strdisplaywidth(line)))
            badgeStart = #line
            line = line .. row.badge
            badgeEnd = #line
        end
        local hintStart
        local hint = (row.hint or ""):gsub("%s+", " ")
        if hint ~= "" then
            local targetCol = row.source and hintCol or col
            line = line .. string.rep(" ", math.max(2, targetCol - vim.fn.strdisplaywidth(line)))
            hintStart = #line
            line = line .. hint
        end
        table.insert(lines, line)
        rows[#lines] = row
        spans[#lines] = {
            labelEnd = labelEnd,
            badgeStart = badgeStart,
            badgeEnd = badgeEnd,
            hintStart = hintStart,
        }
        if row.source and (not first or row.source == focus) then
            first = #lines
        end
    end
    vim.bo[map].modifiable = true
    api.nvim_buf_clear_namespace(map, ns, 0, -1)
    api.nvim_buf_set_lines(map, 0, -1, false, lines)
    vim.bo[map].modifiable = false
    paint(map, 1, 0, #lines[1], "Title")
    paint(map, 2, 0, #lines[2], view.caption:find("STALE", 1, true) and "DiagnosticWarn" or "Comment")
    paint(map, 3, 0, #lines[3], "Special")
    for i, row in pairs(rows) do
        local span = spans[i]
        local stop = span.labelEnd
        if row.hl then
            paint(map, i, 2, stop, row.hl)
        elseif not row.source or row.target or row.source.calls then
            local color = not row.source and "Title" or row.label:match("^ ") and "Normal" or "Directory"
            paint(map, i, 2, stop, color)
        end
        local arrow = lines[i]:find("→") or lines[i]:find("⇢")
        if arrow and arrow <= stop then
            local paren = lines[i]:find("  (", arrow, true)
            local arrowEnd = (paren and paren <= stop) and (paren - 1) or stop
            paint(map, i, arrow - 1, arrowEnd, row.label:find("?", 1, true) and "DiagnosticWarn" or "String")
            if paren and paren <= stop then
                paint(map, i, paren - 1, stop, "Function")
            end
        end
        if span.badgeStart then
            paint(map, i, span.badgeStart, span.badgeEnd, row.badgeHl or "Number")
        end
        if span.hintStart then
            paint(map, i, span.hintStart, #lines[i], "Comment")
        end
    end
    local line = math.min(cursor or first or 1, #lines)
    api.nvim_win_set_cursor(win, { line, 2 })
    local height = api.nvim_win_get_height(win)
    local top = (#lines <= height or not (cursor or focus)) and 1 or math.max(1, line - math.floor(height / 2))
    vim.fn.winrestview({ topline = top })
end

-- If the user repurposes a split, it no longer belongs to the viewer.
local function owned(w, buf)
    return w and api.nvim_win_is_valid(w) and api.nvim_win_get_buf(w) == buf
end
local function closePreview()
    if owned(info, summaryBuffer) then
        api.nvim_win_close(info, false)
    end
    if owned(code, previewBuffer) then
        api.nvim_win_close(code, false)
    end
end

local function inspect(loc, enter, row)
    if not loc then
        return
    end
    local file = root .. "/" .. loc.path
    if vim.fn.filereadable(file) == 0 then
        return vim.notify("No source file for " .. loc.path, vim.log.levels.WARN)
    end
    local buf = vim.fn.bufadd(file)
    if api.nvim_buf_is_loaded(buf) and not vim.bo[buf].modified then
        vim.cmd("silent checktime " .. buf)
    end
    vim.fn.bufload(buf)
    if not owned(code, previewBuffer) then
        closePreview()
        local side = api.nvim_win_get_width(win) >= 112 and "right" or "below"
        code = api.nvim_open_win(buf, false, { split = side, win = win })
    else
        api.nvim_win_set_buf(code, buf)
    end
    previewBuffer = buf
    if not owned(info, summaryBuffer) then
        summaryBuffer = api.nvim_create_buf(false, true)
        scratch(summaryBuffer)
        info = api.nvim_open_win(summaryBuffer, false, { split = "above", win = code })
    end
    local doc = summaryBuffer
    local heading = loc.path .. ":" .. loc.line
    local description = (loc.doc and loc.doc ~= "") and loc.doc or loc.owner or loc.name or "Source"
    if row and row.definition and row.definition.calls then
        description = "gd  ›  " .. row.definition.name .. "   " .. row.definition.doc
    end
    vim.bo[doc].modifiable = true
    api.nvim_buf_set_lines(doc, 0, -1, false, { heading, description })
    vim.bo[doc].modifiable = false
    api.nvim_buf_clear_namespace(doc, ns, 0, -1)
    paint(doc, 1, 0, #heading, "Directory")
    local summary = vim.wo[info]
    summary.number, summary.relativenumber, summary.wrap, summary.linebreak = false, false, true, true
    summary.cursorline, summary.signcolumn = false, "no"
    api.nvim_win_set_height(info, math.min(6, api.nvim_win_text_height(info, {}).all))
    local source = vim.wo[code]
    source.number, source.cursorline, source.foldenable = true, true, false
    api.nvim_win_set_cursor(code, { math.min(loc.line, api.nvim_buf_line_count(buf)), 0 })
    api.nvim_win_call(code, function()
        vim.fn.winrestview({ topline = math.max(1, loc.line - (loc.calls and 0 or 3)) })
    end)
    if enter then
        api.nvim_set_current_win(code)
    end
end

local function bind(key, fn)
    vim.keymap.set("n", key, function()
        local i = api.nvim_win_get_cursor(win)[1]
        fn(rows[i] or {}, i)
    end, { buffer = map, silent = true, nowait = true })
end
bind("<CR>", function(row, i)
    if row.target and views[row.target] then
        closePreview()
        table.insert(history, { current, i })
        render(row.target, nil, row.focus)
    else
        inspect(row.source, true, row)
    end
end)
bind("p", function(row)
    inspect(row.source, false, row)
end)
bind("gd", function(row)
    inspect(row.definition or row.source)
end)
bind("-", function()
    closePreview()
    local prev = table.remove(history)
    if prev then
        render(prev[1], prev[2])
    end
end)
bind("R", function(_, i)
    local fresh = pages(index(root))
    closePreview()
    views = fresh
    render(current, i)
end)
bind("q", function()
    closePreview()
    vim.cmd.quit()
end)
render("home")
