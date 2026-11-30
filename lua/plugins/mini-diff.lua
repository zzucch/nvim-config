local mini_diff = require("mini.diff")

mini_diff.setup({
	view = {
		overlay_style = "hunk",
	},
	mappings = {
		goto_next = "",
		goto_prev = "",
	},
})

vim.keymap.set("n", "<leader>g", function()
	mini_diff.toggle_overlay()
end, { desc = "Toggle MiniDiff overlay" })
