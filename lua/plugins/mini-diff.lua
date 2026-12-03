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
	if not mini_diff.get_buf_data(0) then
		vim.notify("MiniDiff is unavailable for this buffer", vim.log.levels.INFO)
		return
	end
	mini_diff.toggle_overlay()
end, { desc = "Toggle MiniDiff overlay" })
