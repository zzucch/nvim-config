local p = require("palette")

require("rose-pine").setup({
    variant = "main",
    disable_background = true,
    palette = {
        main = {
            base           = p.bg,
            surface        = p.bg_alt,
            overlay        = p.bg_float,
            muted          = p.comment,
            subtle         = p.fg_dim,
            text           = p.fg,
            love           = p.red,
            gold           = p.gold,
            rose           = p.magenta,
            pine           = p.cyan,
            foam           = p.purple,
            iris           = p.blue,
            highlight_low  = p.black,
            highlight_med  = p.selection,
            highlight_high = p.black_bright,
        },
    },
})

vim.cmd.colorscheme("rose-pine")

local groups = { "Normal", "NormalNC", "CursorLine", "CursorLineNC" }
for _, group in ipairs(groups) do
    vim.api.nvim_set_hl(0, group, { bg = "none" })
end
