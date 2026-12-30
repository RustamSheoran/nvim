-- Cross-OS theme config:
--   - On Omarchy (where ~/.local/state/omarchy/current/theme/neovim.lua exists),
--     delegate to the live Omarchy theme so hot-reloading keeps working.
--   - On plain Arch / other OSes, fall back to Catppuccin Mocha with the exact
--     same palette and highlight overrides (zero Omarchy-only dependencies).
local omarchy_theme = vim.fn.expand("~/.local/state/omarchy/current/theme/neovim.lua")
if vim.fn.filereadable(omarchy_theme) == 1 then
  return dofile(omarchy_theme)
end

return {
  {
    "catppuccin/nvim",
    name = "catppuccin",
    priority = 1000,
    opts = {
      flavour = "mocha",
      transparent_background = true,
      custom_highlights = function()
        return {
          CursorLine = { bg = "#2c2d3e" },
          Comment = { fg = "#7e839b", italic = true },
          SpecialComment = { fg = "#7e839b", italic = true },
        }
      end,
    },
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "catppuccin-mocha",
    },
  },
}
