local gitsigns = require("gitsigns")

gitsigns.setup({
	blame_formatter = function(_, info, context)
		return {
			{ info.abbrev_sha, context.hash_hl_group },
			{ "  " },
			{ info.summary or "", "Comment" },
			{ "  " .. info.author .. " " .. os.date("%Y-%m-%d", info.author_time) },
		}, false
	end,
})

vim.keymap.set("n", "<leader>og", function()
	local async = require("gitsigns.async")
	local bufnr = vim.api.nvim_get_current_buf()
	local lnum = vim.api.nvim_win_get_cursor(0)[1]
	local entry = require("gitsigns.cache").cache[bufnr]
	if not entry then
		return
	end

	async.run(function()
		local info = entry:get_blame(lnum)
		if not info then
			return
		end
		local sha = info.commit.sha
		if sha:match("^0+$") then
			vim.notify("Line not committed yet", vim.log.levels.WARN)
			return
		end

		local diffthis = require("gitsigns.actions.diffthis")
		local shown
		if diffthis.create_revision_buf then
			shown = diffthis.show(sha, { bufnr = bufnr, path = info.filename, open = "tabnew" })
		else
			vim.cmd.tabnew()
			shown = diffthis.show(bufnr, sha, info.filename)
		end
		if shown then
			local line = math.min(info.orig_lnum or lnum, vim.api.nvim_buf_line_count(0))
			vim.api.nvim_win_set_cursor(0, { line, 0 })
		end
	end)
end, { silent = true, desc = "Open file from blamed commit" })

vim.keymap.set("n", "<leader>S", function()
	if #(gitsigns.get_hunks() or {}) > 0 then
		gitsigns.stage_buffer()
	else
		gitsigns.reset_buffer_index()
	end
end, { silent = true, desc = "Toggle stage buffer" })

vim.keymap.set("n", "<leader>s", function()
	gitsigns.stage_hunk()
end, { silent = true, desc = "Toggle stage hunk" })
