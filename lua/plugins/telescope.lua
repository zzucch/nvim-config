local builtin = require("telescope.builtin")
local hunk_highlight_ns = vim.api.nvim_create_namespace("telescope_unstaged_hunk")

local function hunk_previewer(conf)
	return require("telescope.previewers").new_buffer_previewer({
		title = "File preview",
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
				vim.api.nvim_buf_clear_namespace(buf, hunk_highlight_ns, 0, -1)
				if hunk.line_count == nil then
					return
				end
				local line_count = vim.api.nvim_buf_line_count(buf)
				local first = math.min(hunk.lnum, line_count)
				local last = math.min(first + math.max(1, hunk.line_count) - 1, line_count)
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

local function show_unstaged_changes(root, entries)
	local conf = require("telescope.config").values
	local opts = {
		cwd = root,
		path_display = function(_, path)
			return vim.fn.strtrans(vim.fs.relpath(root, path) or path)
		end,
	}
	require("telescope.pickers").new(opts, {
		prompt_title = "Unstaged changes",
		finder = require("telescope.finders").new_table({
			results = entries,
			entry_maker = require("telescope.make_entry").gen_from_quickfix(opts),
		}),
		previewer = hunk_previewer(conf),
		sorter = conf.generic_sorter(opts),
	}):find()
end

local function collect_unstaged_changes(callback)
	local dir = vim.fn.getcwd()
	if vim.bo.filetype == "oil" then
		dir = require("oil").get_current_dir() or dir
	elseif vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= "" then
		dir = vim.fs.dirname(vim.api.nvim_buf_get_name(0))
	end
	local root = vim.fs.root(dir, ".git")
	if not root then
		vim.notify("Not in a Git working tree", vim.log.levels.INFO)
		callback()
		return
	end

	vim.system({
		"git", "diff", "--patch-with-raw", "-z", "--unified=0", "--inter-hunk-context=0",
		"--no-ext-diff", "--no-textconv", "--no-color", "--no-renames", "--no-relative",
		"--ignore-submodules=all", "--diff-filter=AM",
	}, { cwd = root }, vim.schedule_wrap(function(result)
		if result.code ~= 0 then
			vim.notify(vim.trim(result.stderr), vim.log.levels.ERROR)
			callback()
			return
		end

		local entries = {}
		local raw, patch = result.stdout:match("^(.-)%z%z(.*)$")
		if raw then
			local records = vim.split(raw, "\0", { plain = true })
			local files_with_hunks = {}
			local file, entry, has_added = 0, nil, false
			for line in patch:gmatch("[^\n]+") do
				local row, count = line:match("^@@ %-%d+,?%d* %+(%d+)(,?%d*) @@")
				if vim.startswith(line, "diff --git ") then
					file, entry = file + 1, nil
				elseif row then
					files_with_hunks[file] = true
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
			for path_index = 2, #records, 2 do
				if not files_with_hunks[path_index / 2] then
					entries[#entries + 1] = {
						filename = vim.fs.joinpath(root, records[path_index]),
						lnum = 1,
						col = 1,
						text = "[Modified]",
					}
				end
			end
		end

		vim.system(
			{ "git", "ls-files", "--others", "--exclude-standard", "-z" },
			{ cwd = root },
			vim.schedule_wrap(function(untracked)
				if untracked.code ~= 0 then
					vim.notify(vim.trim(untracked.stderr), vim.log.levels.ERROR)
					callback()
					return
				end
				for path in untracked.stdout:gmatch("[^%z]+") do
					entries[#entries + 1] = {
						filename = vim.fs.joinpath(root, path),
						lnum = 1,
						col = 1,
						text = "[Untracked]",
					}
				end
				if #entries == 0 then
					vim.notify("No unstaged changes in files you can open", vim.log.levels.INFO)
					callback()
					return
				end
				table.sort(entries, function(a, b)
					if a.filename == b.filename then
						return a.lnum < b.lnum
					end
					return a.filename < b.filename
				end)
				callback(root, entries)
			end)
		)
	end))
end

local function find_unstaged_changes()
	collect_unstaged_changes(function(root, entries)
		if entries then
			show_unstaged_changes(root, entries)
		end
	end)
end

local pending_jump

local function jump_to_unstaged_change()
	local win = vim.api.nvim_get_current_win()
	local buf = vim.api.nvim_get_current_buf()
	if pending_jump and pending_jump.win == win and pending_jump.buf == buf then
		pending_jump.count = pending_jump.count + vim.v.count1
		return
	end

	local jump = { win = win, buf = buf, count = vim.v.count1 }
	pending_jump = jump
	collect_unstaged_changes(function(_, entries)
		if pending_jump ~= jump then
			return
		end
		pending_jump = nil
		if not entries or vim.api.nvim_get_current_win() ~= win or vim.api.nvim_get_current_buf() ~= buf then
			return
		end

		local filename = vim.api.nvim_buf_get_name(buf)
		local row = vim.api.nvim_win_get_cursor(win)[1]
		local line_count = vim.api.nvim_buf_line_count(buf)
		local next_index = 1
		for index, entry in ipairs(entries) do
			local later_in_file = entry.filename == filename and math.min(entry.lnum, line_count) > row
			if entry.filename > filename or later_in_file then
				next_index = index
				break
			end
		end

		local entry = entries[(next_index + jump.count - 2) % #entries + 1]
		vim.cmd("normal! m'")
		if entry.filename ~= filename then
			local target_buf = vim.fn.bufadd(entry.filename)
			vim.bo[target_buf].buflisted = true
			vim.cmd.buffer(target_buf)
		end
		local target_row = math.min(entry.lnum, vim.api.nvim_buf_line_count(0))
		vim.api.nvim_win_set_cursor(win, { target_row, entry.col - 1 })
		vim.cmd("normal! zv")
	end)
end

vim.keymap.set("n", "<C-p>", builtin.find_files, {})
vim.keymap.set("n", "<C-g>", find_unstaged_changes, { desc = "Find unstaged Git changes" })
vim.keymap.set("n", "<C-h>", jump_to_unstaged_change, { desc = "Jump to next unstaged Git change" })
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
