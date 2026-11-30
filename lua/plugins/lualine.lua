local p = require("palette")

vim.g.lualine_laststatus = vim.o.laststatus
vim.o.statusline = " "

require("lualine").setup({
    options = {
        theme = {
            normal = {
                a = { fg = p.bg, bg = p.red, gui = "bold" },
                b = { fg = p.fg, bg = p.bg_alt },
                c = { fg = p.comment, bg = p.bg_alt },
            },
            insert = {
                a = { fg = p.bg, bg = p.gold, gui = "bold" },
            },
            visual = {
                a = { fg = p.bg, bg = p.magenta, gui = "bold" },
            },
            replace = {
                a = { fg = p.bg, bg = p.purple, gui = "bold" },
            },
            command = {
                a = { fg = p.bg, bg = p.cyan, gui = "bold" },
            },
            inactive = {
                a = { fg = p.comment, bg = p.bg_alt },
                b = { fg = p.comment, bg = p.bg_alt },
                c = { fg = p.comment, bg = p.bg_alt },
            },
        },
    },
    sections = {
        lualine_a = { "mode" },
        lualine_b = { "branch", "diff" },
        lualine_c = {
            { "diagnostics" },
            { "filename", separator = "", padding = { left = 1, right = 0 } },
        },
        lualine_x = {},
        lualine_y = {
            { "location", padding = { left = 0, right = 1 } },
        },
        lualine_z = {},
    },
})
