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

local function format_blame_entry(hash, author, date, summary)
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
			short_author = short_author,
			hash = hash,
		}
end

local function get_oil_commit(path, on_ready)
	if oil_commit_cache[path] ~= nil then
		return oil_commit_cache[path] or nil
	end
	if oil_pending_paths[path] then
		oil_pending_paths[path][on_ready] = true
		return nil
	end

	oil_pending_paths[path] = { [on_ready] = true }
	vim.system(
		{ "git", "-C", vim.fs.dirname(path), "log", "-1", "--format=%H%x1f%an%x1f%at%x1f%s", "--", path },
		{ text = true },
		function(result)
			local callbacks = oil_pending_paths[path]
			oil_pending_paths[path] = nil
			local hash, author, timestamp, summary
			if result.code == 0 then
				hash, author, timestamp, summary = result.stdout:match("^(.-)\31(.-)\31(%d+)\31(.*)%s*$")
			end
			if hash then
				local date = format_relative_date(tonumber(timestamp))
				local blame_line, metadata =
					format_blame_entry(hash:sub(1, 8), author, date, vim.trim(summary))
				oil_commit_cache[path] = { blame_line, metadata }
			else
				oil_commit_cache[path] = false
			end
			for callback in pairs(callbacks) do
				vim.schedule(callback)
			end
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

local function open_oil_blame(source_win, source_buf)
	local blame_buf = vim.api.nvim_create_buf(false, true)
	vim.bo[blame_buf].buftype = "nofile"
	vim.bo[blame_buf].bufhidden = "wipe"
	vim.bo[blame_buf].swapfile = false
	vim.api.nvim_buf_set_name(blame_buf, "git://blame/sidebar/" .. blame_buf)
	vim.bo[blame_buf].filetype = "gitblamesidebar"
	local blame_win = vim.api.nvim_open_win(blame_buf, false, { split = "left", win = -1, width = 32 })
	local blame_group = vim.api.nvim_create_augroup("git_blame_sidebar_" .. blame_win, { clear = true })
	vim.wo[blame_win].number = false
	vim.wo[blame_win].relativenumber = false
	vim.wo[blame_win].signcolumn = "no"
	vim.wo[blame_win].foldcolumn = "0"
	vim.wo[blame_win].wrap = false
	vim.wo[blame_win].winfixwidth = true
	local oil_float_config
	local function update_layout()
		local config = vim.api.nvim_win_get_config(source_win)
		if config.relative == "editor" and config.width > 4 then
			oil_float_config = config
			local width = math.min(32, math.floor(config.width / 2))
			local border = config.border and config.border ~= "none" and 2 or 0
			vim.api.nvim_win_set_config(source_win, vim.tbl_extend("force", config, {
				col = config.col + width + border,
				width = config.width - width - border,
			}))
			vim.api.nvim_win_set_config(blame_win, {
				relative = "editor",
				row = config.row,
				col = config.col,
				width = width,
				height = config.height,
				border = config.border or "none",
				zindex = config.zindex,
			})
		end
	end

	local schedule_refresh
	local function render_blame()
		if not vim.api.nvim_win_is_valid(source_win) or not vim.api.nvim_buf_is_valid(source_buf) then
			return
		end
		local display_lines, blame_metadata = get_oil_blame(source_buf, schedule_refresh)
		display_lines, blame_metadata = display_lines or { "" }, blame_metadata or {}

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
		for source_line, metadata in pairs(blame_metadata) do
			local row = source_line - 1
			local blame_line = display_lines[source_line]
			local date = metadata.date
			highlight(row, get_relative_date_highlight(date), 0, #date)
			local author_start = #date + 1
			highlight(row, author_highlight(metadata.short_author), author_start, author_start + #metadata.short_author)
			local details_start = blame_line:find(" %(") or #blame_line
			highlight(row, "Comment", details_start, #blame_line)
			local hash_start = metadata.hash and blame_line:find(metadata.hash, details_start + 1, true)
			if hash_start then
				highlight(row, "GitBlameHash", hash_start - 1, hash_start - 1 + #metadata.hash)
			end
		end
		vim.bo[blame_buf].modifiable = false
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
		local blame_cursor_line = math.min(cursor[1], vim.api.nvim_buf_line_count(blame_buf))
		vim.api.nvim_win_call(blame_win, function()
			vim.api.nvim_win_set_cursor(blame_win, { blame_cursor_line, 0 })
			vim.fn.winrestview({ topline = view.topline, lnum = blame_cursor_line })
		end)
	end

	local refresh_id = 0
	schedule_refresh = function()
		refresh_id = refresh_id + 1
		local current_refresh_id = refresh_id
		vim.defer_fn(function()
			if current_refresh_id == refresh_id and vim.api.nvim_win_is_valid(blame_win) then
				render_blame()
				sync_blame_window()
			end
		end, 100)
	end

	vim.api.nvim_create_autocmd({ "CursorMoved", "WinScrolled" }, {
		group = blame_group,
		callback = function()
			if vim.api.nvim_get_current_win() == source_win then
				sync_blame_window()
			end
		end,
	})
	vim.api.nvim_create_autocmd("User", {
		group = blame_group,
		pattern = "OilEnter",
		callback = function(args)
			if args.data and args.data.buf == source_buf then
				schedule_refresh()
			end
		end,
	})
	vim.api.nvim_create_autocmd("WinClosed", {
		group = blame_group,
		pattern = tostring(blame_win),
		once = true,
		callback = function()
			if oil_float_config and vim.api.nvim_win_is_valid(source_win) then
				vim.api.nvim_win_set_config(source_win, oil_float_config)
			end
			vim.api.nvim_del_augroup_by_id(blame_group)
		end,
	})
	update_layout()
	render_blame()
	sync_blame_window()
	return blame_win, function(buf)
		source_buf = buf
		schedule_refresh()
	end
end

local blame_views = {}
local opening

local function configure_file_pane(pane, source_buf)
	local width = math.max(1, math.min(36, math.floor(vim.o.columns / 3)))
	vim.api.nvim_win_set_width(pane, math.min(width, vim.api.nvim_win_get_width(pane)))
	local pane_buf = vim.api.nvim_win_get_buf(pane)

	vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter", "CursorMoved" }, {
		buffer = pane_buf,
		callback = vim.schedule_wrap(function()
			if vim.api.nvim_get_current_win() ~= pane then
				return
			end
			local entry = require("gitsigns.cache").cache[source_buf]
			local row = vim.api.nvim_win_get_cursor(pane)[1]
			local info = entry and entry.blame and entry.blame.entries[row]
			if not info then
				return
			end
			local commit = info.commit
			local popup_width = math.max(1, math.min(vim.fn.strdisplaywidth(commit.sha), vim.o.columns - 2))
			local _, popup = vim.lsp.util.open_floating_preview({
				commit.summary or "",
				"",
				commit.author .. "  " .. os.date("%Y-%m-%d", commit.author_time),
				commit.sha,
			}, nil, {
				border = "rounded",
				close_events = { "CursorMoved", "BufLeave", "WinLeave" },
				focusable = false,
				max_width = popup_width,
				wrap_at = popup_width,
			})
			vim.api.nvim_win_set_width(popup, popup_width)
			local height = vim.api.nvim_win_text_height(popup, {}).all
			vim.api.nvim_win_set_height(popup, math.min(height, vim.api.nvim_win_get_height(popup)))
		end),
	})
end

local function close_pane(view)
	local pane = view.pane
	view.pane, view.update_oil = nil, nil
	if not pane or not vim.api.nvim_win_is_valid(pane) then
		return
	end
	if vim.api.nvim_get_current_win() == pane and vim.api.nvim_win_is_valid(view.source_win) then
		vim.api.nvim_set_current_win(view.source_win)
	end
	vim.api.nvim_win_close(pane, false)
end

local function update_blame_view()
	local tab = vim.api.nvim_get_current_tabpage()
	local view = blame_views[tab]
	if not view or opening then
		return
	end
	local win = vim.api.nvim_get_current_win()
	local buf = vim.api.nvim_win_get_buf(win)
	local filetype = vim.bo[buf].filetype
	local is_oil = filetype == "oil"
	if filetype == "gitsigns-blame" or filetype == "gitblamesidebar" then
		return
	end
	if not is_oil and vim.api.nvim_win_get_config(win).relative ~= "" then
		return
	end
	if view.pane and vim.api.nvim_win_is_valid(view.pane) and view.source_win == win then
		if view.source_buf == buf then
			return
		end
		if is_oil and view.update_oil then
			view.source_buf = buf
			view.update_oil(buf)
			return
		end
	end

	close_pane(view)
	view.source_win, view.source_buf = win, buf
	if is_oil then
		view.pane, view.update_oil = open_oil_blame(win, buf)
		return
	end

	local gitsigns = require("gitsigns")
	if gitsigns.get_hunks() == nil then
		return
	end

	local request = {}
	opening = request
	gitsigns.blame(nil, function(err)
		opening = nil
		local pane = request.pane
		local active_win = vim.api.nvim_get_current_win()
		local source_unchanged = blame_views[tab] == view
			and request.parent_win == win
			and request.parent_buf == buf
			and vim.api.nvim_win_is_valid(win)
			and vim.api.nvim_win_get_buf(win) == buf
			and (active_win == pane or active_win == win)
			and pane
			and vim.api.nvim_win_is_valid(pane)
			and vim.api.nvim_win_get_tabpage(pane) == tab
		if source_unchanged and not err then
			view.pane = pane
			configure_file_pane(pane, buf)
			vim.api.nvim_set_current_win(win)
			return
		end
		if pane and vim.api.nvim_win_is_valid(pane) then
			vim.api.nvim_win_close(pane, false)
		end
		if err then
			vim.notify(err, vim.log.levels.ERROR)
		elseif active_win ~= win or blame_views[tab] ~= view or vim.api.nvim_win_get_buf(win) ~= buf then
			vim.schedule(update_blame_view)
		end
	end)
end

local view_group = vim.api.nvim_create_augroup("git_blame_view", { clear = true })
vim.api.nvim_create_autocmd("WinLeave", {
	group = view_group,
	callback = function()
		if opening then
			opening.parent_win = vim.api.nvim_get_current_win()
			opening.parent_buf = vim.api.nvim_get_current_buf()
		end
	end,
})
vim.api.nvim_create_autocmd("FileType", {
	group = view_group,
	pattern = "gitsigns-blame",
	callback = function(args)
		if opening and vim.api.nvim_get_current_buf() == args.buf then
			opening.pane = vim.api.nvim_get_current_win()
		end
	end,
})
vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter", "TabEnter" }, {
	group = view_group,
	callback = vim.schedule_wrap(update_blame_view),
})
vim.api.nvim_create_autocmd("User", {
	group = view_group,
	pattern = "GitSignsUpdate",
	callback = function(args)
		if args.data and args.data.buffer == vim.api.nvim_get_current_buf() then
			vim.schedule(update_blame_view)
		end
	end,
})
vim.api.nvim_create_autocmd("TabClosed", {
	group = view_group,
	callback = function()
		for tab in pairs(blame_views) do
			if not vim.api.nvim_tabpage_is_valid(tab) then
				blame_views[tab] = nil
			end
		end
	end,
})

vim.keymap.set("n", "<leader>b", function()
	local tab = vim.api.nvim_get_current_tabpage()
	local view = blame_views[tab]
	if view then
		blame_views[tab] = nil
		close_pane(view)
	else
		blame_views[tab] = {}
		update_blame_view()
	end
end, { silent = true, desc = "Toggle Git blame sidebar" })
