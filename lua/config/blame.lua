local blame_group = vim.api.nvim_create_augroup("git_blame_sidebar", { clear = true })
local blame_namespace = vim.api.nvim_create_namespace("git_blame_sidebar")
local oil_commit_cache = {}
local oil_pending_paths = {}
local author_colors = {
	"#ff6b6b",
	"#ff7f50",
	"#ff922b",
	"#ffa94d",
	"#ffd43b",
	"#d8f13a",
	"#a9e34b",
	"#7bdc3c",
	"#51cf66",
	"#2fcb7c",
	"#20c997",
	"#20c9ad",
	"#22b8cf",
	"#3bc9db",
	"#4dabf7",
	"#339af0",
	"#5c7cfa",
	"#748ffc",
	"#845ef7",
	"#9775fa",
	"#be4bdb",
	"#da77f2",
	"#e64980",
	"#f06595",
}

vim.api.nvim_set_hl(0, "GitBlameToday", { fg = "#2dd4bf", bold = true })
vim.api.nvim_set_hl(0, "GitBlameRecent", { fg = "#cba6f7", bold = true })
vim.api.nvim_set_hl(0, "GitBlameUncommitted", { fg = "#6e6a86" })
vim.api.nvim_set_hl(0, "GitBlameHash", { fg = "#6e6a86" })
for index, color in ipairs(author_colors) do
	vim.api.nvim_set_hl(0, "GitBlameAuthor" .. index, { fg = color })
end

local function author_highlight(author)
	local hash = 0
	for index = 1, #author do
		hash = (hash * 31 + author:byte(index)) % #author_colors
	end
	return "GitBlameAuthor" .. hash + 1
end

local function calendar_day(timestamp)
      local date = os.date("*t", timestamp)
      local year = date.year - 1
      return 365 * year
              + math.floor(year / 4)
              - math.floor(year / 100)
              + math.floor(year / 400)
              + date.yday
end

local function format_relative_date(timestamp)
      local days = math.max(0, calendar_day(os.time()) - calendar_day(timestamp))
      if days == 0 then
              return "today", "GitBlameToday"
      end
      if days == 1 then
              return "yesterday", "GitBlameRecent"
      end
      if days < 7 then
              return string.format("%dd", days), "GitBlameRecent"
      end
      if days < 90 then
              return string.format("%dw", math.floor(days / 7)), "DiagnosticWarn"
      end
      if days < 365 then
              return string.format("%dmo", math.floor(days / 30)), "DiagnosticWarn"
      end

      return string.format("%dy", math.floor(days / 365)), "DiagnosticError"
end

local function get_relative_date_highlight(date)
	if date == "today" then
		return "GitBlameToday"
	end
    if date == "yesterday" or date:match("d$") then
		return "GitBlameRecent"
	end
	if date:match("w$") or date:match("mo$") then
		return "DiagnosticWarn"
	end

	return "DiagnosticError"
end

local function format_blame_entry(hash, author, date, date_highlight, summary)
	if hash == "00000000" or author == "Not Committed Yet" then
		return string.format("%s (uncommitted)", date or "today"),
			{
				date = date or "today",
				date_highlight = date_highlight,
				uncommitted = true,
			}
	end

	local ticket, commit_name = (summary or ""):match("^%[([^%]]+)%]%s*(.*)$")
	commit_name = commit_name or summary or ""
	local short_author = (author or ""):match("^%S+") or ""
	local prefix = string.format("%s %s %s", date or "", short_author, commit_name)
	local details = {}
	if ticket then
		details[#details + 1] = ticket
	end
	details[#details + 1] = hash or ""
	details[#details + 1] = author or ""
	return string.format("%s (%s)", prefix, table.concat(details, ", ")),
		{
			date = date or "",
			date_highlight = date_highlight,
			short_author = short_author,
			hash = hash,
			details_start = #prefix + 1,
		}
end

local function get_git_blame(file, contents, fileformat)
	local command = { "git", "-C", vim.fs.dirname(file), "blame", "--line-porcelain" }
	if contents then
		table.insert(command, "--contents")
		table.insert(command, "-")
	end
	table.insert(command, "--")
	table.insert(command, file)

	local line_ending = fileformat == "dos" and "\r\n" or "\n"
	local input = contents and table.concat(contents, line_ending) .. line_ending or nil
	local output = vim.fn.systemlist(command, input)
	if vim.v.shell_error ~= 0 then
		return nil
	end

	local blame_lines = {}
	local blame_metadata = {}
	local author, date, date_highlight, hash, summary
	for _, line in ipairs(output) do
		local commit = line:match("^([0-9a-f^]+) %d+ %d+ %d+$")
		if commit then
			hash = commit:sub(1, 8)
			author, date, date_highlight, summary = nil, nil, nil, nil
		else
			author = line:match("^author (.*)$") or author
			summary = line:match("^summary (.*)$") or summary
			local timestamp = line:match("^author%-time (%d+)$")
			if timestamp then
				date, date_highlight = format_relative_date(tonumber(timestamp))
			elseif line:sub(1, 1) == "\t" then
				local blame_line, metadata = format_blame_entry(hash, author, date, date_highlight, summary)
				blame_lines[#blame_lines + 1] = blame_line
				blame_metadata[#blame_metadata + 1] = metadata
			end
		end
	end

	return blame_lines, blame_metadata
end

local function get_oil_commit(path, on_ready)
	if oil_commit_cache[path] ~= nil then
		return oil_commit_cache[path] or nil
	end
	if oil_pending_paths[path] then
		return nil
	end

	oil_pending_paths[path] = true
	vim.system(
		{ "git", "-C", vim.fs.dirname(path), "log", "-1", "--format=%H%x1f%an%x1f%at%x1f%s", "--", path },
		{ text = true },
		function(result)
			oil_pending_paths[path] = nil
			local hash, author, timestamp, summary
			if result.code == 0 then
				hash, author, timestamp, summary = result.stdout:match("^(.-)\31(.-)\31(%d+)\31(.*)%s*$")
			end
			if hash then
				local date, date_highlight = format_relative_date(tonumber(timestamp))
				local blame_line, metadata =
					format_blame_entry(hash:sub(1, 8), author, date, date_highlight, vim.trim(summary))
				oil_commit_cache[path] = { blame_line, metadata }
			else
				oil_commit_cache[path] = false
			end
			vim.schedule(on_ready)
		end
	)

	return nil
end

local function get_oil_blame(bufnr, on_ready)
	local oil = require("oil")
	local directory = oil.get_current_dir(bufnr)
	if not directory then
		return nil
	end

	local blame_lines = {}
	local blame_metadata = {}
	for line = 1, vim.api.nvim_buf_line_count(bufnr) do
		local entry = oil.get_entry_on_line(bufnr, line)
		if entry and entry.name ~= ".." then
			local commit = get_oil_commit(vim.fs.joinpath(directory, entry.name), on_ready)
			if commit then
				blame_lines[line] = commit[1]
				blame_metadata[line] = commit[2]
			else
				blame_lines[line] = ""
			end
		else
			blame_lines[line] = ""
		end
	end

	return blame_lines, blame_metadata
end

local function toggle_git_blame()
	local source_win = vim.api.nvim_get_current_win()
	local source_buf = vim.api.nvim_win_get_buf(source_win)
	if vim.bo[source_buf].filetype == "gitblamesidebar" then
		vim.api.nvim_win_close(source_win, false)
		return
	end

	for _, win in ipairs(vim.api.nvim_list_wins()) do
		if vim.w[win].git_blame_source_win == source_win then
			vim.api.nvim_win_close(win, false)
			return
		end
	end

	if vim.bo[source_buf].filetype ~= "oil" then
		local file = vim.api.nvim_buf_get_name(source_buf)
		local contents
		if vim.bo[source_buf].modified then
			contents = vim.api.nvim_buf_get_lines(source_buf, 0, -1, false)
		end
		if file == "" or not get_git_blame(file, contents, vim.bo[source_buf].fileformat) then
			return
		end
	end

	local blame_lines = { "" }
	vim.cmd("leftabove vertical new")
	local blame_win = vim.api.nvim_get_current_win()
	local blame_buf = vim.api.nvim_get_current_buf()
	vim.bo[blame_buf].buftype = "nofile"
	vim.bo[blame_buf].bufhidden = "wipe"
	vim.bo[blame_buf].swapfile = false
	vim.api.nvim_buf_set_name(blame_buf, "git://blame/sidebar/" .. blame_buf)
	vim.bo[blame_buf].filetype = "gitblamesidebar"
	vim.wo[blame_win].number = false
	vim.wo[blame_win].relativenumber = false
	vim.wo[blame_win].signcolumn = "no"
	vim.wo[blame_win].foldcolumn = "0"
	vim.wo[blame_win].wrap = false
	vim.wo[blame_win].winfixwidth = true
	vim.w[blame_win].git_blame_source_win = source_win
	vim.cmd("vertical resize 32")

	local blame_line_rows = {}
	local schedule_refresh
	local function clear_blame()
		vim.bo[blame_buf].modifiable = true
		vim.api.nvim_buf_set_lines(blame_buf, 0, -1, false, { "" })
		vim.api.nvim_buf_clear_namespace(blame_buf, blame_namespace, 0, -1)
		vim.bo[blame_buf].modifiable = false
		blame_lines = { "" }
		blame_line_rows = {}
		return true
	end

	local function render_blame()
		if
			not vim.api.nvim_win_is_valid(source_win)
			or not vim.api.nvim_buf_is_valid(source_buf)
			or not vim.api.nvim_buf_is_valid(blame_buf)
		then
			return false
		end

		local is_oil = vim.bo[source_buf].filetype == "oil"
		local lines, blame_metadata
		if is_oil then
			lines, blame_metadata = get_oil_blame(source_buf, function()
				if schedule_refresh then
					schedule_refresh()
				end
			end)
		else
			local file = vim.api.nvim_buf_get_name(source_buf)
			if file == "" then
				return clear_blame()
			end
			local contents
			if vim.bo[source_buf].modified then
				contents = vim.api.nvim_buf_get_lines(source_buf, 0, -1, false)
			end
			lines, blame_metadata = get_git_blame(file, contents, vim.bo[source_buf].fileformat)
		end
		if not lines then
			return clear_blame()
		end

		local display_lines = {}
		-- Keep highlight targets separate from display lines.  Wrapped source lines
		-- add empty rows to the sidebar; they must never shift a later blame row's
		-- metadata.
		local display_highlights = {}
		blame_line_rows = {}
		if is_oil then
			display_lines = lines
			for source_line = 1, #lines do
				blame_line_rows[source_line] = source_line
				if blame_metadata[source_line] then
					display_highlights[#display_highlights + 1] = {
						row = source_line - 1,
						metadata = blame_metadata[source_line],
					}
				end
			end
		else
			for source_line, blame_line in ipairs(lines) do
				local sidebar_row = #display_lines
				blame_line_rows[source_line] = sidebar_row + 1
				display_lines[#display_lines + 1] = blame_line
				display_highlights[#display_highlights + 1] = {
					row = sidebar_row,
					metadata = blame_metadata[source_line],
				}

				local height = vim.api.nvim_win_text_height(source_win, {
					start_row = source_line - 1,
					end_row = source_line - 1,
				}).all
				for _ = 2, height do
					display_lines[#display_lines + 1] = ""
				end
			end
		end

		vim.bo[blame_buf].modifiable = true
		vim.api.nvim_buf_set_lines(blame_buf, 0, -1, false, display_lines)
		vim.api.nvim_buf_clear_namespace(blame_buf, blame_namespace, 0, -1)
		local function highlight(line, group, start_col, end_col)
			local line_length = #(display_lines[line + 1] or "")
			start_col = math.min(math.max(start_col, 0), line_length)
			end_col = math.min(math.max(end_col, start_col), line_length)
			if start_col == end_col then
				return
			end
			vim.api.nvim_buf_set_extmark(blame_buf, blame_namespace, line, start_col, {
				end_col = end_col,
				hl_group = group,
				priority = 300,
			})
		end
		for _, target in ipairs(display_highlights) do
			local line = target.row
			local blame_line = display_lines[line + 1]
			local metadata = target.metadata
			if blame_line ~= "" and metadata then
				local date = metadata.date or blame_line:match("^(%S+)") or ""
				highlight(line, get_relative_date_highlight(date), 0, #date)
				if metadata.uncommitted then
					highlight(line, "GitBlameUncommitted", #date + 1, #blame_line)
				else
					local author_start = #date + 1
					local author_group = author_highlight(metadata.short_author)
					highlight(line, author_group, author_start, author_start + #metadata.short_author)
					local details_start = blame_line:find(" %(") or #blame_line
					highlight(line, "Comment", details_start, #blame_line)
					local hash_start = metadata.hash and blame_line:find(metadata.hash, details_start + 1, true)
					if hash_start then
						highlight(line, "GitBlameHash", hash_start - 1, hash_start - 1 + #metadata.hash)
					end
				end
			end
		end
		vim.bo[blame_buf].modifiable = false
		blame_lines = display_lines
		return true
	end

	local function sync_blame_window()
		if
			not vim.api.nvim_win_is_valid(blame_win)
			or not vim.api.nvim_win_is_valid(source_win)
			or not vim.api.nvim_buf_is_valid(blame_buf)
		then
			return
		end

		local view = vim.api.nvim_win_call(source_win, vim.fn.winsaveview)
		local cursor = vim.api.nvim_win_get_cursor(source_win)
		local blame_cursor_line = blame_line_rows[cursor[1]] or #blame_lines
		local blame_topline = blame_line_rows[view.topline] or blame_cursor_line
		vim.api.nvim_win_call(blame_win, function()
			vim.api.nvim_win_set_cursor(blame_win, { blame_cursor_line, 0 })
			vim.fn.winrestview({ topline = blame_topline, lnum = blame_cursor_line })
		end)
	end

	if not render_blame() then
		if vim.api.nvim_win_is_valid(blame_win) then
			vim.api.nvim_win_close(blame_win, false)
		end
		return
	end

	local refresh_id = 0
	schedule_refresh = function()
		refresh_id = refresh_id + 1
		local current_refresh_id = refresh_id
		vim.defer_fn(function()
			if current_refresh_id == refresh_id and vim.api.nvim_win_is_valid(blame_win) and render_blame() then
				sync_blame_window()
			end
		end, 100)
	end

	vim.api.nvim_create_autocmd({ "CursorMoved", "WinScrolled" }, {
		group = blame_group,
		callback = function()
			if vim.api.nvim_get_current_win() == source_win then
				if vim.bo[source_buf].filetype == "oil" then
					schedule_refresh()
				else
					sync_blame_window()
				end
			end
		end,
	})
	vim.api.nvim_create_autocmd("BufEnter", {
		group = blame_group,
		callback = function()
			local current_win = vim.api.nvim_get_current_win()
			local current_buf = vim.api.nvim_get_current_buf()
			if current_win == blame_win or vim.bo[current_buf].filetype == "gitblamesidebar" then
				return
			end

			source_win = current_win
			source_buf = current_buf
			if render_blame() then
				sync_blame_window()
			end
		end,
	})
	vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "BufWritePost" }, {
		group = blame_group,
		callback = function(args)
			if args.buf == source_buf then
				schedule_refresh()
			end
		end,
	})
	vim.api.nvim_create_autocmd("WinResized", {
		group = blame_group,
		callback = function()
			if vim.api.nvim_win_is_valid(source_win) then
				schedule_refresh()
			end
		end,
	})
	if vim.api.nvim_win_is_valid(source_win) then
		vim.api.nvim_set_current_win(source_win)
	end
	sync_blame_window()
end

vim.keymap.set("n", "<Space>b", toggle_git_blame, {
	silent = true,
	desc = "toggle git blame",
})
