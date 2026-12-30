-- ==============================================================================
-- Interactive Search & Replace (<leader>ro in normal/visual mode, global)
--   1. Opens a floating input bar with live match highlighting (like /)
--   2. Enter switches the same bar to Replace with live inline preview
--   3. Enter enters stepping mode with:
--        - minimal top bar:  solve -> abc   8/12
--        - bottom-right key legend box
-- ==============================================================================
local M = {}

local ns = vim.api.nvim_create_namespace("interactive_replace")
local last_search = ""
local last_replace = ""
local active_cleanup = nil

local function setup_hl()
  vim.api.nvim_set_hl(0, "InteractiveReplaceMatch", { bg = "#3d3b27", fg = "#f9e2af", default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceCurrent", { bg = "#f9e2af", fg = "#1e1e2e", bold = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplacePreview", { fg = "#a6e3a1", italic = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceBar", { fg = "#cdd6f4", bg = "#1e1e2e", default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceBorder", { fg = "#89b4fa", bg = "#1e1e2e", default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceSearch", { fg = "#f9e2af", bold = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceArrow", { fg = "#7e839b", default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceTarget", { fg = "#a6e3a1", bold = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceCount", { fg = "#89b4fa", bold = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceDesc", { fg = "#cdd6f4", default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceKeyGreen", { fg = "#a6e3a1", bold = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceKeyRed", { fg = "#f38ba8", bold = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceKeyBlue", { fg = "#89b4fa", bold = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceKeyYellow", { fg = "#f9e2af", bold = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceKeyPurple", { fg = "#cba6f7", bold = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceKeyCyan", { fg = "#94e2d5", bold = true, default = true })
  vim.api.nvim_set_hl(0, "InteractiveReplaceOff", { fg = "#7e839b", default = true })
end

local function is_word_byte(b)
  if not b then
    return false
  end
  return string.char(b):match("[%w_]") ~= nil
end

local function build_regex(query, case_sensitive, use_regex)
  if not query or query == "" then
    return nil, nil
  end
  local prefix = case_sensitive and "\\C" or "\\c"
  local pat = use_regex and (prefix .. query) or (prefix .. "\\V" .. vim.fn.escape(query, "\\"))
  local ok, rx = pcall(vim.regex, pat)
  if not ok or not rx then
    return nil, "Invalid pattern"
  end
  return rx, nil
end

local function overlaps_ignored(ignored_list, s, e)
  if not ignored_list then
    return false
  end
  for _, sp in ipairs(ignored_list) do
    if s < sp[2] and e > sp[1] then
      return true
    end
  end
  return false
end

local function find_matches(bufnr, start_line, end_line, rx, whole_word, ignored)
  local matches = {}
  local lines = vim.api.nvim_buf_get_lines(bufnr, start_line, end_line + 1, false)
  for offset, line in ipairs(lines) do
    local lnum = start_line + offset - 1
    local col = 0
    local len = #line
    local line_ignored = ignored and ignored[lnum] or nil
    while col <= len do
      local s, e = rx:match_str(line:sub(col + 1))
      if not s then
        break
      end
      local abs_s = col + s
      local abs_e = col + e
      local ok = true
      if whole_word and abs_e > abs_s then
        local before = abs_s > 0 and line:byte(abs_s) or nil
        local after = abs_e < len and line:byte(abs_e + 1) or nil
        if is_word_byte(before) or is_word_byte(after) then
          ok = false
        end
      end
      if ok and not overlaps_ignored(line_ignored, abs_s, abs_e) then
        table.insert(matches, {
          lnum = lnum,
          col = abs_s,
          end_col = abs_e,
        })
      end
      col = (abs_e <= abs_s) and (abs_s + 1) or abs_e
    end
  end
  return matches
end

local function get_visual_info()
  local mode = vim.fn.mode()
  if mode ~= "v" and mode ~= "V" and mode ~= "\22" then
    return nil, nil, nil
  end
  local s_pos = vim.fn.getpos("v")
  local e_pos = vim.fn.getpos(".")
  local s_line, s_col = s_pos[2] - 1, s_pos[3] - 1
  local e_line, e_col = e_pos[2] - 1, e_pos[3] - 1
  if s_line > e_line or (s_line == e_line and s_col > e_col) then
    s_line, e_line = e_line, s_line
    s_col, e_col = e_col, s_col
  end
  if s_line == e_line and mode == "v" then
    local line = vim.api.nvim_buf_get_lines(0, s_line, s_line + 1, false)[1] or ""
    return line:sub(s_col + 1, e_col + 1), nil, nil
  end
  return nil, s_line, e_line
end

local function trunc(s, max_len)
  s = (s or ""):gsub("\n", "\\n")
  if #s > max_len then
    return s:sub(1, max_len - 3) .. "..."
  end
  return s
end

local function deep_copy_ignored_line(list)
  if not list then
    return nil
  end
  local copy = {}
  for _, sp in ipairs(list) do
    table.insert(copy, { sp[1], sp[2] })
  end
  return copy
end

function M.start()
  -- Always cleanly close any previous session so bars/keymaps never stack
  if active_cleanup then
    active_cleanup(nil, false)
  end

  setup_hl()
  local src_buf = vim.api.nvim_get_current_buf()
  local src_win = vim.api.nvim_get_current_win()
  if not vim.bo[src_buf].modifiable or vim.bo[src_buf].buftype ~= "" then
    vim.notify("Buffer is not modifiable.", vim.log.levels.WARN, { title = "Replace" })
    return
  end

  local vis_text, scope_start, scope_end = get_visual_info()
  if vis_text or scope_start then
    local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
    vim.api.nvim_feedkeys(esc, "nx", false)
  end

  local orig_cursor = vim.api.nvim_win_get_cursor(src_win)
  local line_count = vim.api.nvim_buf_line_count(src_buf)

  local state = {
    buf = src_buf,
    win = src_win,
    orig_cursor = orig_cursor,
    range_start = scope_start or 0,
    range_end = scope_end or (line_count - 1),
    scoped = scope_start ~= nil,
    query = vis_text or "",
    replacement = "",
    case_sensitive = true,
    whole_word = false,
    use_regex = false,
    phase = "search", -- "search" | "replace" | "step"
    matches = {},
    idx = 1,
    replaced = 0,
    ignored = {}, -- lnum -> { {col, end_col}, ... }
    undo_stack = {},
    input_buf = nil,
    input_win = nil,
    top_buf = nil,
    top_win = nil,
    help_buf = nil,
    help_win = nil,
    saved_maps = {},
    closed = false,
    augroup = vim.api.nvim_create_augroup("InteractiveReplace_" .. tostring(src_buf), { clear = true }),
  }

  local step_keys = { "y", "<CR>", "d", "n", "p", "a", "u", "e", "c", "w", "r", "q", "<Esc>" }

  local function close_win_buf(win, buf)
    if win and vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
    if buf and vim.api.nvim_buf_is_valid(buf) then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
  end

  local function cleanup(msg, restore_cursor)
    if state.closed then
      return
    end
    state.closed = true
    if active_cleanup == cleanup then
      active_cleanup = nil
    end
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    close_win_buf(state.input_win, state.input_buf)
    close_win_buf(state.top_win, state.top_buf)
    close_win_buf(state.help_win, state.help_buf)
    state.input_win, state.input_buf = nil, nil
    state.top_win, state.top_buf = nil, nil
    state.help_win, state.help_buf = nil, nil

    if vim.api.nvim_buf_is_valid(state.buf) then
      pcall(vim.api.nvim_buf_clear_namespace, state.buf, ns, 0, -1)
      for _, lhs in ipairs(step_keys) do
        pcall(vim.keymap.del, "n", lhs, { buffer = state.buf })
        local old = state.saved_maps[lhs]
        if old and old.lhs then
          local restore_opts = {
            buffer = state.buf,
            noremap = old.noremap == 1,
            silent = old.silent == 1,
            expr = old.expr == 1,
            nowait = old.nowait == 1,
            desc = old.desc,
          }
          pcall(vim.keymap.set, "n", lhs, old.callback or old.rhs or "", restore_opts)
        end
      end
    end
    if vim.api.nvim_win_is_valid(state.win) then
      pcall(vim.api.nvim_set_current_win, state.win)
      if restore_cursor then
        pcall(vim.api.nvim_win_set_cursor, state.win, state.orig_cursor)
      end
    end
    pcall(vim.cmd, "stopinsert")
    if msg then
      vim.notify(msg, vim.log.levels.INFO, { title = "Replace", timeout = 1500 })
    end
  end

  local function recompute(target_pos)
    local rx, err = build_regex(state.query, state.case_sensitive, state.use_regex)
    if not rx then
      state.matches = {}
      state.idx = 0
      return err
    end
    local max_line = vim.api.nvim_buf_line_count(state.buf) - 1
    local r_end = math.min(state.range_end, max_line)
    state.matches = find_matches(state.buf, state.range_start, r_end, rx, state.whole_word, state.ignored)

    if #state.matches == 0 then
      state.idx = 0
      return nil
    end

    if target_pos then
      -- Pick first match at or after target_pos; wrap to 1 if past the last match
      local chosen = 1
      for i, m in ipairs(state.matches) do
        if m.lnum > target_pos[1] or (m.lnum == target_pos[1] and m.col >= target_pos[2]) then
          chosen = i
          break
        end
      end
      state.idx = chosen
    else
      if state.idx < 1 or state.idx > #state.matches then
        state.idx = 1
      end
    end
    return nil
  end

  local function highlight_matches(show_preview)
    if state.closed or not vim.api.nvim_buf_is_valid(state.buf) then
      return
    end
    vim.api.nvim_buf_clear_namespace(state.buf, ns, 0, -1)
    if #state.matches == 0 then
      return
    end

    for i, m in ipairs(state.matches) do
      local is_cur = (i == state.idx)
      local ext = {
        end_col = m.end_col,
        hl_group = is_cur and "InteractiveReplaceCurrent" or "InteractiveReplaceMatch",
        priority = is_cur and 5000 or 4000,
      }
      if is_cur and show_preview then
        local preview = state.replacement == "" and " (delete)" or (" -> " .. trunc(state.replacement, 30))
        ext.virt_text = { { preview, "InteractiveReplacePreview" } }
        ext.virt_text_pos = "inline"
      end
      pcall(vim.api.nvim_buf_set_extmark, state.buf, ns, m.lnum, m.col, ext)
    end

    local cur = state.matches[state.idx]
    if cur and vim.api.nvim_win_is_valid(state.win) then
      pcall(vim.api.nvim_win_set_cursor, state.win, { cur.lnum + 1, cur.col })
      pcall(vim.api.nvim_win_call, state.win, function()
        vim.cmd("normal! zz")
      end)
    end
  end

  local function update_input_title(err)
    if not state.input_win or not vim.api.nvim_win_is_valid(state.input_win) then
      return
    end
    local title
    if state.phase == "search" then
      if err then
        title = " Search (invalid pattern) "
      elseif state.query == "" then
        title = " Search "
      else
        title = string.format(" Search (%d/%d) ", state.idx, #state.matches)
      end
    else
      title = string.format(' Replace "%s" with (%d/%d) ', trunc(state.query, 24), state.idx, #state.matches)
    end
    pcall(vim.api.nvim_win_set_config, state.input_win, { title = title, title_pos = "center" })
  end

  local function render_step_bars()
    if state.closed then
      return
    end

    -- 1. Minimal top bar: ONLY  search -> replace   8/12
    local q_str = trunc(state.query, 28)
    local r_str = state.replacement == "" and '""' or trunc(state.replacement, 28)
    local c_str = string.format("%d/%d", state.idx, #state.matches)
    local top_text = " " .. q_str .. " -> " .. r_str .. "   " .. c_str .. " "
    local top_w = math.min(vim.o.columns - 4, math.max(20, #top_text))
    local top_col = math.max(0, math.floor((vim.o.columns - top_w) / 2))

    if not state.top_buf or not vim.api.nvim_buf_is_valid(state.top_buf) then
      state.top_buf = vim.api.nvim_create_buf(false, true)
      vim.bo[state.top_buf].buftype = "nofile"
      vim.bo[state.top_buf].bufhidden = "wipe"
    end
    vim.bo[state.top_buf].modifiable = true
    vim.api.nvim_buf_set_lines(state.top_buf, 0, -1, false, { top_text })
    vim.api.nvim_buf_clear_namespace(state.top_buf, ns, 0, -1)
    local col0 = 1
    pcall(vim.api.nvim_buf_add_highlight, state.top_buf, ns, "InteractiveReplaceSearch", 0, col0, col0 + #q_str)
    col0 = col0 + #q_str
    pcall(vim.api.nvim_buf_add_highlight, state.top_buf, ns, "InteractiveReplaceArrow", 0, col0, col0 + 4)
    col0 = col0 + 4
    pcall(vim.api.nvim_buf_add_highlight, state.top_buf, ns, "InteractiveReplaceTarget", 0, col0, col0 + #r_str)
    col0 = col0 + #r_str + 3
    pcall(vim.api.nvim_buf_add_highlight, state.top_buf, ns, "InteractiveReplaceCount", 0, col0, col0 + #c_str)
    vim.bo[state.top_buf].modifiable = false

    local top_opts = {
      relative = "editor",
      row = 0,
      col = top_col,
      width = top_w,
      height = 1,
      style = "minimal",
      border = "rounded",
      focusable = false,
      noautocmd = true,
      zindex = 200,
    }
    if state.top_win and vim.api.nvim_win_is_valid(state.top_win) then
      pcall(vim.api.nvim_win_set_config, state.top_win, top_opts)
    else
      state.top_win = vim.api.nvim_open_win(state.top_buf, false, top_opts)
      pcall(vim.api.nvim_set_option_value, "winhl", "Normal:InteractiveReplaceBar,FloatBorder:InteractiveReplaceBorder", { win = state.top_win })
    end

    -- 2. Bottom-right key legend box (colored keys + live ON/OFF status)
    local entries = {
      { "y / Enter", "replace", "InteractiveReplaceKeyGreen" },
      { "d", "delete", "InteractiveReplaceKeyRed" },
      { "n", "next", "InteractiveReplaceKeyBlue" },
      { "p", "prev", "InteractiveReplaceKeyBlue" },
      { "a", "replace all", "InteractiveReplaceKeyYellow" },
      { "u", "undo", "InteractiveReplaceKeyPurple" },
      { "e", "edit replace", "InteractiveReplaceKeyPurple" },
      { "c", "case", "InteractiveReplaceKeyCyan", state.case_sensitive },
      { "w", "word", "InteractiveReplaceKeyCyan", state.whole_word },
      { "r", "regex", "InteractiveReplaceKeyCyan", state.use_regex },
      { "q / Esc", "quit", "InteractiveReplaceKeyRed" },
    }
    local help_lines = {}
    local help_w = 0
    for _, e in ipairs(entries) do
      local status = ""
      if e[4] ~= nil then
        status = e[4] and " (ON)" or " (OFF)"
      end
      local line = string.format(" %-9s  %s%s ", e[1], e[2], status)
      table.insert(help_lines, line)
      if #line > help_w then
        help_w = #line
      end
    end
    local help_h = #help_lines
    local help_row = math.max(1, vim.o.lines - help_h - 4)
    local help_col = math.max(0, vim.o.columns - help_w - 2)

    if not state.help_buf or not vim.api.nvim_buf_is_valid(state.help_buf) then
      state.help_buf = vim.api.nvim_create_buf(false, true)
      vim.bo[state.help_buf].buftype = "nofile"
      vim.bo[state.help_buf].bufhidden = "wipe"
    end
    vim.bo[state.help_buf].modifiable = true
    vim.api.nvim_buf_set_lines(state.help_buf, 0, -1, false, help_lines)
    vim.api.nvim_buf_clear_namespace(state.help_buf, ns, 0, -1)
    for i, e in ipairs(entries) do
      local lnum = i - 1
      local key_end = 1 + 9
      pcall(vim.api.nvim_buf_add_highlight, state.help_buf, ns, e[3], lnum, 1, key_end)
      local desc_start = key_end + 2
      local desc_end = desc_start + #e[2]
      pcall(vim.api.nvim_buf_add_highlight, state.help_buf, ns, "InteractiveReplaceDesc", lnum, desc_start, desc_end)
      if e[4] ~= nil then
        local st_hl = e[4] and "InteractiveReplaceKeyGreen" or "InteractiveReplaceOff"
        pcall(vim.api.nvim_buf_add_highlight, state.help_buf, ns, st_hl, lnum, desc_end, #help_lines[i] - 1)
      end
    end
    vim.bo[state.help_buf].modifiable = false

    local help_opts = {
      relative = "editor",
      row = help_row,
      col = help_col,
      width = help_w,
      height = help_h,
      style = "minimal",
      border = "rounded",
      focusable = false,
      noautocmd = true,
      zindex = 200,
    }
    if state.help_win and vim.api.nvim_win_is_valid(state.help_win) then
      pcall(vim.api.nvim_win_set_config, state.help_win, help_opts)
    else
      state.help_win = vim.api.nvim_open_win(state.help_buf, false, help_opts)
      pcall(vim.api.nvim_set_option_value, "winhl", "Normal:InteractiveReplaceBar,FloatBorder:InteractiveReplaceBorder", { win = state.help_win })
    end
  end

  local open_input_bar

  local function enter_step_mode()
    if state.closed then
      return
    end
    state.phase = "step"

    -- Switch focus back to source window & exit insert BEFORE closing input float
    if vim.api.nvim_win_is_valid(state.win) then
      pcall(vim.api.nvim_set_current_win, state.win)
    end
    pcall(vim.cmd, "stopinsert")
    local old_in_win, old_in_buf = state.input_win, state.input_buf
    state.input_win, state.input_buf = nil, nil
    close_win_buf(old_in_win, old_in_buf)

    if not state.maps_saved then
      state.maps_saved = true
      for _, lhs in ipairs(step_keys) do
        local existing = vim.fn.maparg(lhs, "n", false, true)
        if existing and existing.buffer == 1 then
          state.saved_maps[lhs] = existing
        end
      end
    end

    local function render_step()
      highlight_matches(true)
      render_step_bars()
    end

    local function replace_current()
      if #state.matches == 0 then
        cleanup(string.format("Done - replaced %d occurrence(s).", state.replaced), false)
        return
      end
      local m = state.matches[state.idx]
      local old_line = vim.api.nvim_buf_get_lines(state.buf, m.lnum, m.lnum + 1, false)[1] or ""
      local new_line = old_line:sub(1, m.col) .. state.replacement .. old_line:sub(m.end_col + 1)

      table.insert(state.undo_stack, {
        lnum = m.lnum,
        old_line = old_line,
        col = m.col,
        old_ignored = deep_copy_ignored_line(state.ignored[m.lnum]),
      })

      -- Shift existing ignored spans on this line and mark the newly inserted span
      local delta = #state.replacement - (m.end_col - m.col)
      local list = state.ignored[m.lnum] or {}
      for _, sp in ipairs(list) do
        if sp[1] >= m.end_col then
          sp[1] = sp[1] + delta
          sp[2] = sp[2] + delta
        end
      end
      if #state.replacement > 0 then
        table.insert(list, { m.col, m.col + #state.replacement })
      end
      state.ignored[m.lnum] = list

      vim.api.nvim_buf_set_lines(state.buf, m.lnum, m.lnum + 1, false, { new_line })
      state.replaced = state.replaced + 1

      local err = recompute({ m.lnum, m.col + #state.replacement })
      if err then
        cleanup(err, false)
        return
      end
      if #state.matches == 0 then
        cleanup(string.format("Done - replaced %d occurrence(s).", state.replaced), false)
        return
      end
      render_step()
    end

    local function replace_all()
      if #state.matches == 0 then
        cleanup(string.format("Done - replaced %d occurrence(s).", state.replaced), false)
        return
      end
      local count = 0
      local by_line = {}
      for i = state.idx, #state.matches do
        local m = state.matches[i]
        by_line[m.lnum] = by_line[m.lnum] or {}
        table.insert(by_line[m.lnum], m)
      end
      local lnums = {}
      for lnum in pairs(by_line) do
        table.insert(lnums, lnum)
      end
      table.sort(lnums)
      for _, lnum in ipairs(lnums) do
        local list = by_line[lnum]
        table.sort(list, function(a, b)
          return a.col > b.col
        end)
        local line = vim.api.nvim_buf_get_lines(state.buf, lnum, lnum + 1, false)[1] or ""
        for _, m in ipairs(list) do
          line = line:sub(1, m.col) .. state.replacement .. line:sub(m.end_col + 1)
          count = count + 1
        end
        vim.api.nvim_buf_set_lines(state.buf, lnum, lnum + 1, false, { line })
      end
      state.replaced = state.replaced + count
      cleanup(string.format("Replaced %d occurrence(s).", state.replaced), false)
    end

    local function skip_next()
      if #state.matches == 0 then
        return
      end
      state.idx = (state.idx % #state.matches) + 1
      render_step()
    end

    local function go_prev()
      if #state.matches == 0 then
        return
      end
      state.idx = ((state.idx - 2) % #state.matches) + 1
      render_step()
    end

    local function undo_last()
      local last = table.remove(state.undo_stack)
      if not last then
        vim.notify("Nothing to undo.", vim.log.levels.WARN, { title = "Replace", timeout = 1000 })
        return
      end
      state.ignored[last.lnum] = last.old_ignored
      vim.api.nvim_buf_set_lines(state.buf, last.lnum, last.lnum + 1, false, { last.old_line })
      state.replaced = math.max(0, state.replaced - 1)
      recompute({ last.lnum, last.col })
      render_step()
    end

    local function edit_replacement()
      close_win_buf(state.top_win, state.top_buf)
      close_win_buf(state.help_win, state.help_buf)
      state.top_win, state.top_buf = nil, nil
      state.help_win, state.help_buf = nil, nil
      open_input_bar("replace", state.replacement, true)
    end

    local function toggle_flag(field)
      state[field] = not state[field]
      local cur = state.matches[state.idx]
      local pos = cur and { cur.lnum, cur.col } or nil
      local err = recompute(pos)
      if err then
        cleanup(err, false)
        return
      end
      render_step()
    end

    local function delete_current()
      local saved = state.replacement
      state.replacement = ""
      replace_current()
      state.replacement = saved
    end

    local map_opts = { buffer = state.buf, nowait = true, silent = true }
    vim.keymap.set("n", "y", replace_current, map_opts)
    vim.keymap.set("n", "<CR>", replace_current, map_opts)
    vim.keymap.set("n", "d", delete_current, map_opts)
    vim.keymap.set("n", "n", skip_next, map_opts)
    vim.keymap.set("n", "p", go_prev, map_opts)
    vim.keymap.set("n", "a", replace_all, map_opts)
    vim.keymap.set("n", "u", undo_last, map_opts)
    vim.keymap.set("n", "e", edit_replacement, map_opts)
    vim.keymap.set("n", "c", function() toggle_flag("case_sensitive") end, map_opts)
    vim.keymap.set("n", "w", function() toggle_flag("whole_word") end, map_opts)
    vim.keymap.set("n", "r", function() toggle_flag("use_regex") end, map_opts)
    vim.keymap.set("n", "q", function()
      cleanup(string.format("Done - replaced %d occurrence(s).", state.replaced), false)
    end, map_opts)
    vim.keymap.set("n", "<Esc>", function()
      cleanup(string.format("Done - replaced %d occurrence(s).", state.replaced), false)
    end, map_opts)

    render_step()
  end

  -- Open single floating input bar (matches Snacks/handle floating input style)
  open_input_bar = function(initial_phase, initial_text, return_to_step)
    state.phase = initial_phase
    local prev_replacement = state.replacement

    local input_w = math.min(60, math.max(36, vim.o.columns - 10))
    local input_col = math.max(0, math.floor((vim.o.columns - input_w) / 2))
    local input_row = math.max(0, math.floor(vim.o.lines * 0.2) - 1)

    state.input_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[state.input_buf].buftype = "nofile"
    vim.bo[state.input_buf].bufhidden = "wipe"
    vim.bo[state.input_buf].modifiable = true
    vim.bo[state.input_buf].omnifunc = ""
    vim.bo[state.input_buf].completefunc = ""
    -- Prevent blink.cmp, autopairs, and copilot from hijacking <CR> or popping up inside the bar
    vim.b[state.input_buf].completion = false
    vim.b[state.input_buf].minipairs_disable = true
    vim.b[state.input_buf].autopairs_enabled = false
    vim.b[state.input_buf].copilot_suggestion_auto_trigger = false
    vim.api.nvim_buf_set_lines(state.input_buf, 0, -1, false, { initial_text or "" })

    state.input_win = vim.api.nvim_open_win(state.input_buf, true, {
      relative = "editor",
      row = input_row,
      col = input_col,
      width = input_w,
      height = 1,
      style = "minimal",
      border = "rounded",
      title = " Search ",
      title_pos = "center",
      zindex = 200,
    })
    pcall(vim.api.nvim_set_option_value, "wrap", false, { win = state.input_win })
    pcall(vim.api.nvim_set_option_value, "winhl", "Normal:InteractiveReplaceBar,FloatBorder:InteractiveReplaceBorder", { win = state.input_win })

    local function on_input_change()
      if state.closed or not state.input_buf or not vim.api.nvim_buf_is_valid(state.input_buf) then
        return
      end
      local text = vim.api.nvim_buf_get_lines(state.input_buf, 0, 1, false)[1] or ""
      if state.phase == "search" then
        state.query = text
        local err = recompute({ state.orig_cursor[1] - 1, state.orig_cursor[2] })
        highlight_matches(false)
        update_input_title(err)
      elseif state.phase == "replace" then
        state.replacement = text
        highlight_matches(true)
        update_input_title(nil)
      end
    end

    vim.api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
      group = state.augroup,
      buffer = state.input_buf,
      callback = on_input_change,
    })

    local function submit_input()
      if state.closed or state.submitting then
        return
      end
      local text = vim.api.nvim_buf_get_lines(state.input_buf, 0, 1, false)[1] or ""
      if state.phase == "search" then
        if text == "" then
          cleanup(nil, true)
          return
        end
        state.query = text
        last_search = text
        local err = recompute({ state.orig_cursor[1] - 1, state.orig_cursor[2] })
        if err or #state.matches == 0 then
          update_input_title(err)
          vim.notify(err or string.format('No matches for "%s".', text), vim.log.levels.WARN, { title = "Replace", timeout = 1200 })
          return
        end
        -- Switch the exact same floating bar to Replace input
        state.phase = "replace"
        state.replacement = ""
        vim.api.nvim_buf_set_lines(state.input_buf, 0, -1, false, { "" })
        highlight_matches(true)
        update_input_title(nil)
        vim.schedule(function()
          if not state.closed and state.input_win and vim.api.nvim_win_is_valid(state.input_win) then
            pcall(vim.api.nvim_win_set_cursor, state.input_win, { 1, 0 })
            vim.cmd("startinsert!")
          end
        end)
      elseif state.phase == "replace" then
        state.submitting = true
        state.replacement = text
        last_replace = text
        vim.schedule(function()
          state.submitting = false
          enter_step_mode()
        end)
      end
    end

    local function cancel_input()
      if state.closed or state.submitting then
        return
      end
      if return_to_step then
        state.replacement = prev_replacement
        vim.schedule(enter_step_mode)
      else
        cleanup(nil, true)
      end
    end

    local function jump_from_input(delta)
      if #state.matches == 0 then
        return
      end
      state.idx = ((state.idx - 1 + delta) % #state.matches) + 1
      highlight_matches(state.phase == "replace")
      update_input_title(nil)
    end

    local imap_opts = { buffer = state.input_buf, nowait = true, silent = true }
    vim.keymap.set({ "i", "n" }, "<CR>", submit_input, imap_opts)
    vim.keymap.set({ "i", "n" }, "<C-n>", function() jump_from_input(1) end, imap_opts)
    vim.keymap.set({ "i", "n" }, "<C-p>", function() jump_from_input(-1) end, imap_opts)
    vim.keymap.set({ "i", "n" }, "<Esc>", cancel_input, imap_opts)
    vim.keymap.set({ "i", "n" }, "<C-c>", cancel_input, imap_opts)

    on_input_change()
    vim.cmd("startinsert!")
    if initial_text and #initial_text > 0 then
      pcall(vim.api.nvim_win_set_cursor, state.input_win, { 1, #initial_text })
    end
  end

  vim.api.nvim_create_autocmd("BufWipeout", {
    group = state.augroup,
    buffer = state.buf,
    callback = function()
      cleanup(nil, false)
    end,
  })

  active_cleanup = cleanup
  open_input_bar("search", state.query, false)
end

return M
