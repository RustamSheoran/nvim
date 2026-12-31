-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

-- ==================== Copilot & Contest Mode Menu (<leader>t) ====================
local copilot_enabled = false

-- <leader>tc: Fast Contest Mode toggle
vim.keymap.set("n", "<leader>tc", function()
  local client_ok, client = pcall(require, "copilot.client")
  local is_disabled = client_ok and client.is_disabled and client.is_disabled()
  if is_disabled == nil then
    is_disabled = not copilot_enabled
  end

  if not is_disabled then
    vim.cmd("Copilot disable")
    copilot_enabled = false
    pcall(function()
      require("copilot.suggestion").clear_preview()
    end)
    vim.notify("Copilot disabled (Contest Mode: AI Off)", vim.log.levels.WARN, { title = "Contest Mode" })
  else
    vim.cmd("Copilot enable")
    copilot_enabled = true
    vim.notify("Copilot enabled (Ghost Suggestions Active)", vim.log.levels.INFO, { title = "Copilot" })
  end
end, { desc = "Toggle Copilot (Contest Mode)" })

-- <leader>ta: Toggle Auto-Trigger (Auto popup vs Manual on-demand)
vim.keymap.set("n", "<leader>ta", function()
  local ok, suggestion = pcall(require, "copilot.suggestion")
  if ok and suggestion.toggle_auto_trigger then
    suggestion.toggle_auto_trigger()
    local state = vim.b.copilot_suggestion_auto_trigger
    if state == false then
      vim.notify("Auto-trigger: OFF (Manual on-demand)", vim.log.levels.WARN, { title = "Copilot" })
    else
      vim.notify("Auto-trigger: ON (Inline ghost text)", vim.log.levels.INFO, { title = "Copilot" })
    end
  else
    vim.notify("Copilot suggestion module not loaded", vim.log.levels.ERROR, { title = "Copilot" })
  end
end, { desc = "Toggle Auto-Trigger" })

-- <leader>ts: Copilot Status (Auth, Connection, Model)
vim.keymap.set("n", "<leader>ts", function()
  vim.cmd("Copilot status")
end, { desc = "Copilot Status" })

-- <leader>tp: Suggestions Panel (10 alternatives)
vim.keymap.set("n", "<leader>tp", function()
  vim.cmd("Copilot panel")
end, { desc = "Copilot Suggestions Panel" })

-- <leader>te: Force Enable Copilot
vim.keymap.set("n", "<leader>te", function()
  vim.cmd("Copilot enable")
  copilot_enabled = true
  vim.notify("Copilot enabled", vim.log.levels.INFO, { title = "Copilot" })
end, { desc = "Enable Copilot" })

-- <leader>td: Force Disable Copilot
vim.keymap.set("n", "<leader>td", function()
  vim.cmd("Copilot disable")
  copilot_enabled = false
  pcall(function()
    require("copilot.suggestion").clear_preview()
  end)
  vim.notify("Copilot disabled", vim.log.levels.WARN, { title = "Copilot" })
end, { desc = "Disable Copilot" })

-- <leader>tr: Refresh / Trigger suggestion manually
vim.keymap.set("n", "<leader>tr", function()
  local client_ok, client = pcall(require, "copilot.client")
  local is_disabled = client_ok and client.is_disabled and client.is_disabled()
  if is_disabled == nil then
    is_disabled = not copilot_enabled
  end

  if is_disabled then
    vim.notify("Cannot trigger: Copilot is disabled (Contest Mode). Press <leader>tc to enable.", vim.log.levels.WARN, { title = "Contest Mode" })
    return
  end

  local ok, suggestion = pcall(require, "copilot.suggestion")
  if ok and suggestion.next then
    suggestion.next()
    vim.notify("Requested Copilot suggestion", vim.log.levels.INFO, { title = "Copilot" })
  end
end, { desc = "Trigger Copilot Suggestion" })

-- <leader>tl: Copilot Login (GitHub Device Code Flow)
local function copilot_login()
  local client_ok, client = pcall(require, "copilot.client")
  if client_ok and client.is_disabled and client.is_disabled() then
    vim.cmd("Copilot enable")
    copilot_enabled = true
  end
  vim.cmd("Copilot auth")
end

vim.keymap.set("n", "<leader>tl", copilot_login, { desc = "Copilot Login (GitHub Auth)" })

-- <leader>to: Copilot Logout (Sign Out)
local function copilot_logout()
  vim.cmd("Copilot auth signout")
  pcall(function()
    require("copilot.suggestion").clear_preview()
  end)
  vim.notify("Signed out of GitHub Copilot.", vim.log.levels.WARN, { title = "Copilot Logout" })
end

vim.keymap.set("n", "<leader>to", copilot_logout, { desc = "Copilot Logout (Sign Out)" })

-- ==================== Auto-Format on Save Flip Switch (<leader>tf) ====================
-- Strictly global toggle: controls vim.g.autoformat for all files and buffers.
-- Disables any buffer-local override completely. Only a single lowercase key is kept.
local function clear_buffer_autoformat()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) then
      vim.b[buf].autoformat = nil
    end
  end
end

-- Ensure newly opened buffers never carry a buffer-local override
vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile" }, {
  group = vim.api.nvim_create_augroup("GlobalAutoFormatOnly", { clear = true }),
  callback = function(args)
    vim.b[args.buf].autoformat = nil
  end,
})

-- Remove all uppercase F format keymaps (no duplicate or buffer toggles)
pcall(vim.keymap.del, "n", "<leader>tF")
pcall(vim.keymap.del, "n", "<leader>uF")

local function toggle_global_format()
  local new_val = not (vim.g.autoformat == true)
  vim.g.autoformat = new_val
  clear_buffer_autoformat()
  if new_val then
    vim.notify("Auto-format on save: ON", vim.log.levels.INFO, { title = "Format Flip" })
  else
    vim.notify("Auto-format on save: OFF", vim.log.levels.WARN, { title = "Format Flip" })
  end
  return new_val
end

if Snacks and Snacks.toggle then
  local format_toggle = Snacks.toggle({
    name = "Format on Save",
    get = function()
      return vim.g.autoformat == true
    end,
    set = function(state)
      vim.g.autoformat = state
      clear_buffer_autoformat()
    end,
  })

  -- Only single lowercase toggle key
  format_toggle:map("<leader>tf")
  format_toggle:map("<leader>uf")
else
  vim.keymap.set("n", "<leader>tf", toggle_global_format, { desc = "Toggle Format on Save" })
  vim.keymap.set("n", "<leader>uf", toggle_global_format, { desc = "Toggle Format on Save" })
end

-- Global toggle command
vim.api.nvim_create_user_command("FormatToggle", toggle_global_format, { desc = "Toggle auto-format on save globally" })

vim.api.nvim_create_user_command("Format", function()
  if LazyVim and LazyVim.format then
    LazyVim.format({ force = true })
  else
    pcall(require("conform").format, { force = true })
  end
end, { desc = "Format current buffer on demand" })

-- Register WhichKey group description
pcall(function()
  local wk = require("which-key")
  wk.add({
    { "<leader>t", group = "Toggles / Copilot" },
  })
end)

-- Skip extensionless compiled ELF binaries (e.g. C++ executables with no extension)
local function skip_extensionless_binary(item)
  local file = item.file or ""
  local name = file:match("[^/]+$")
  if not name or name:find(".", 1, true) then
    return item
  end
  local uv = vim.uv or vim.loop
  local full = (file:sub(1, 1) == "/") and file or ((item.cwd and (item.cwd .. "/") or "") .. file)
  local st = uv.fs_stat(full)
  if not st or st.type ~= "file" or bit.band(st.mode, 73) == 0 then
    return item
  end
  local f = io.open(full, "rb")
  if not f then
    return item
  end
  local head = f:read(4)
  f:close()
  if head == "\127ELF" then
    return false
  end
  return item
end

-- Find Files in Current Dir (<leader><leader>) and Global Home (<leader>f~)
vim.keymap.set("n", "<leader><leader>", function()
  Snacks.picker.files({
    cwd = vim.fn.getcwd(),
    hidden = false,
    transform = skip_extensionless_binary,
  })
end, { desc = "Find Files (Current Dir)" })

vim.keymap.set("n", "<leader>f~", function()
  Snacks.picker.files({
    cwd = vim.fn.expand("~"),
    hidden = false,
    transform = skip_extensionless_binary,
  })
end, { desc = "Find Files (Home ~)" })

-- Interactive CP Snippets Picker (<leader>rt or rt)
local function open_snippets_picker()
  local json_path = vim.fn.expand("~/.config/nvim/snippets/cpp.json")
  if vim.fn.filereadable(json_path) == 0 then
    vim.notify("Snippets file not found", vim.log.levels.ERROR)
    return
  end
  local content = vim.fn.readfile(json_path)
  local ok, data = pcall(vim.fn.json_decode, table.concat(content, "\n"))
  if not ok or type(data) ~= "table" then
    vim.notify("Failed to parse snippets", vim.log.levels.ERROR)
    return
  end

  local items = {}
  for name, snippet in pairs(data) do
    local prefixes = type(snippet.prefix) == "table" and snippet.prefix or { snippet.prefix or "" }
    local prefix_str = table.concat(prefixes, ", ")
    local body_lines = type(snippet.body) == "table" and snippet.body or { snippet.body or "" }
    local body_text = table.concat(body_lines, "\n")
    local desc = snippet.description or name

    local preview_header = string.format("// %s\n// Trigger shortcut: %s\n// Description: %s\n// %s\n\n", name, prefix_str, desc, string.rep("-", 50))

    table.insert(items, {
      text = name .. " " .. prefix_str .. " " .. desc,
      name = name,
      prefix = prefix_str,
      desc = desc,
      body = body_text,
      preview = {
        text = preview_header .. body_text,
        ft = "cpp",
      },
    })
  end

  table.sort(items, function(a, b)
    return a.name:lower() < b.name:lower()
  end)

  Snacks.picker.pick({
    source = "snippets",
    title = "CP Snippets",
    items = items,
    format = function(item)
      return {
        { " ", "Special" },
        { " ", "Normal" },
        { string.format("%-28s", item.name), "Function" },
        { " ", "Normal" },
        { "[" .. item.prefix .. "]", "DiagnosticInfo" },
      }
    end,
    preview = "preview",
    layout = {
      preset = "default",
      width = 0.9,
      min_width = 110,
      height = 0.85,
    },
    actions = {
      confirm = function(picker, item)
        picker:close()
        if item and item.body then
          vim.schedule(function()
            if vim.snippet and vim.snippet.expand then
              vim.snippet.expand(item.body)
            else
              local lines = vim.split(item.body, "\n")
              vim.api.nvim_put(lines, "l", true, true)
            end
          end)
        end
      end,
    },
  })
end

vim.keymap.set("n", "<leader>rt", open_snippets_picker, { desc = "CP Snippets" })
vim.keymap.set("n", "rt", open_snippets_picker, { desc = "CP Snippets" })
vim.keymap.set("n", "<leader>sp", open_snippets_picker, { desc = "CP Snippets" })

-- Interactive Search & Replace (<leader>ro in normal and visual mode, global)
vim.keymap.set({ "n", "x" }, "<leader>ro", function()
  require("config.replace").start()
end, { desc = "Interactive Search & Replace" })

-- Format only the function enclosing the cursor (<leader>cg)
local func_node_types = {
  function_definition = true,
  method_definition = true,
  function_declaration = true,
  function_item = true,
  function_statement = true,
  local_function = true,
  method_declaration = true,
  constructor_declaration = true,
}

vim.keymap.set("n", "<leader>cg", function()
  local ok_ts, node = pcall(vim.treesitter.get_node)
  if not ok_ts or not node then
    vim.notify("No Treesitter parser available for this buffer.", vim.log.levels.WARN, { title = "Format Function" })
    return
  end

  local func_node = nil
  local cur = node
  while cur do
    if func_node_types[cur:type()] then
      func_node = cur
      break
    end
    cur = cur:parent()
  end

  if not func_node then
    vim.notify("Cursor is not inside a function.", vim.log.levels.WARN, { title = "Format Function" })
    return
  end

  local sr, _, er, ec = func_node:range()
  local ok_cf, conform = pcall(require, "conform")
  if ok_cf then
    conform.format({
      bufnr = vim.api.nvim_get_current_buf(),
      async = false,
      lsp_format = "fallback",
      range = {
        start = { sr + 1, 0 },
        ["end"] = { er + 1, ec },
      },
    })
  else
    vim.notify("conform.nvim is not available.", vim.log.levels.ERROR, { title = "Format Function" })
  end
end, { desc = "Format Current Function" })
