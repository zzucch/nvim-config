local builtin = require("telescope.builtin")
local hunk_highlight_ns = vim.api.nvim_create_namespace("telescope_unstaged_hunk")

local function hunk_previewer(conf)
	return require("telescope.previewers").new_buffer_previewer({
		title = "Hunk preview",
		get_buffer_by_name = function(_, entry)
			return entry.filename
		end,
		define_preview = function(self, entry)
			local buf = self.state.bufnr
			local win = self.state.winid
			self.state.hunk = entry.value
			local function highlight()
				if not self.state or self.state.bufnr ~= buf or not vim.api.nvim_win_is_valid(win) then
					return
				end
				local hunk = self.state.hunk
				local line_count = vim.api.nvim_buf_line_count(buf)
				local first = math.min(hunk.lnum, line_count)
				local last = math.min(first + math.max(1, hunk.line_count) - 1, line_count)
				vim.api.nvim_buf_clear_namespace(buf, hunk_highlight_ns, 0, -1)
				vim.api.nvim_buf_set_extmark(buf, hunk_highlight_ns, first - 1, 0, {
					end_row = last,
					end_col = 0,
					hl_group = hunk.line_count == 0 and "DiffDelete" or "DiffAdd",
					hl_eol = true,
					priority = 120,
				})
				vim.api.nvim_win_set_cursor(win, { first, 0 })
				vim.api.nvim_win_call(win, function()
					vim.cmd("normal! zz")
				end)
			end

			if self.state.bufname == entry.filename then
				if vim.b[buf].telescope_hunk_ready then
					highlight()
				end
				return
			end
			conf.buffer_previewer_maker(entry.filename, buf, {
				winid = win,
				callback = function()
					if vim.api.nvim_buf_is_valid(buf) then
						vim.b[buf].telescope_hunk_ready = true
						highlight()
					end
				end,
			})
		end,
	})
end

local function unstaged_hunks()
	local dir = vim.fn.getcwd()
	if vim.bo.filetype == "oil" then
		dir = require("oil").get_current_dir() or dir
	elseif vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= "" then
		dir = vim.fs.dirname(vim.api.nvim_buf_get_name(0))
	end
	local root = vim.fs.root(dir, ".git")
	if not root then
		vim.notify("Not in a Git working tree", vim.log.levels.INFO)
		return
	end

	vim.system({
		"git", "diff", "--patch-with-raw", "-z", "--unified=0", "--inter-hunk-context=0",
		"--no-ext-diff", "--no-textconv", "--no-color", "--no-renames", "--no-relative",
		"--ignore-submodules=all", "--diff-filter=AM",
	}, { cwd = root }, vim.schedule_wrap(function(result)
		if result.code ~= 0 then
			vim.notify(vim.trim(result.stderr), vim.log.levels.ERROR)
			return
		end

		local entries = {}
		local raw, patch = result.stdout:match("^(.-)%z%z(.*)$")
		if raw then
			local records = vim.split(raw, "\0", { plain = true })
			local file, entry, has_added = 0, nil, false
			for line in patch:gmatch("[^\n]+") do
				local row, count = line:match("^@@ %-%d+,?%d* %+(%d+)(,?%d*) @@")
				if vim.startswith(line, "diff --git ") then
					file, entry = file + 1, nil
				elseif row then
					entry = {
						filename = vim.fs.joinpath(root, records[file * 2]),
						lnum = math.max(1, tonumber(row)),
						line_count = tonumber(count:sub(2)) or 1,
						col = 1,
						text = "",
					}
					entries[#entries + 1] = entry
					has_added = false
				elseif entry and not has_added and line:sub(1, 1) == "+" then
					entry.text, has_added = vim.fn.strtrans(line), true
				elseif entry and entry.text == "" and line:sub(1, 1) == "-" then
					entry.text = vim.fn.strtrans(line)
				end
			end
		end

		if #entries == 0 then
			vim.notify("No unstaged hunks in files you can open", vim.log.levels.INFO)
			return
		end
		local conf = require("telescope.config").values
		local opts = {
			cwd = root,
			path_display = function(_, path)
				return vim.fn.strtrans(vim.fs.relpath(root, path) or path)
			end,
		}
		require("telescope.pickers").new(opts, {
			prompt_title = "Unstaged hunks",
			finder = require("telescope.finders").new_table({
				results = entries,
				entry_maker = require("telescope.make_entry").gen_from_quickfix(opts),
			}),
			previewer = hunk_previewer(conf),
			sorter = conf.generic_sorter(opts),
		}):find()
	end))
end

vim.keymap.set("n", "<C-p>", builtin.find_files, {})
vim.keymap.set("n", "<C-h>", unstaged_hunks, { desc = "Find unstaged Git hunks" })
vim.keymap.set("n", "<leader><leader>", builtin.git_files, {})
vim.keymap.set("n", "<C-f>", builtin.live_grep, {})
vim.keymap.set("n", "<C-S-f>", function()
	builtin.live_grep({ glob_pattern = "!*_test.go" })
end, { desc = "Search excluding Go test files" })
vim.keymap.set("n", "<leader>tg", builtin.diagnostics, {})

require("telescope").setup({
	pickers = {
		live_grep = {
			file_ignore_patterns = { "node_modules", ".git", ".venv" },
			additional_args = function(_)
				return { "--hidden" }
			end,
		},
	},
	extensions = {
		["ui-select"] = {
			require("telescope.themes").get_dropdown({}),
		},
	},
})

require("telescope").load_extension("ui-select")
