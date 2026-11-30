require("codediff").setup({
	explorer = {
		width = 50,
		auto_open_on_cursor = true,
		view_mode = "tree",
		line_stats = { enabled = true },
	},
	diff = {
		compact = true,
		compact_context_lines = 8,
		compact_sync_folds = true,
	},
	keymaps = {
		view = {
			next_hunk = false,
			prev_hunk = false,
		},
	},
})

vim.keymap.set("n", "<leader>gv", "<cmd>CodeDiff<cr>", { silent = true, desc = "Toggle CodeDiff" })
vim.keymap.set("n", "<leader>gh", "<cmd>CodeDiff history %<cr>", { silent = true, desc = "File history (current file)" })
vim.keymap.set("n", "<leader>gH", "<cmd>CodeDiff history<cr>", { silent = true, desc = "File history (repo)" })
