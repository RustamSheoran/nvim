-- Shared helper to detect whether Neovim is running in Competitive Programming mode (~/cp)
local M = {}

local cp_root = vim.fs.normalize(vim.fn.expand("~/cp"))

function M.is_path_in_cp(path)
  if not path or path == "" then
    return false
  end
  local norm = vim.fs.normalize(path)
  return norm == cp_root or norm:sub(1, #cp_root + 1) == cp_root .. "/"
end

function M.is_cp_cwd()
  return M.is_path_in_cp(vim.fn.getcwd())
end

function M.is_cp_buf(bufnr)
  bufnr = bufnr or 0
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  return M.is_path_in_cp(vim.api.nvim_buf_get_name(bufnr))
end

-- True when cwd is inside ~/cp, or a file inside ~/cp was passed on startup
function M.is_active()
  if M.is_cp_cwd() then
    return true
  end
  for i = 0, vim.fn.argc() - 1 do
    local arg = vim.fn.fnamemodify(vim.fn.argv(i), ":p")
    if M.is_path_in_cp(arg) then
      return true
    end
  end
  return M.is_cp_buf(0)
end

return M
