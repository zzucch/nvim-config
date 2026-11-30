local M = {}

local function mini_diff_ranges(buf)
	local mini_diff = package.loaded["mini.diff"]
	local data = mini_diff and mini_diff.get_buf_data(buf)
	local ranges = {}
	for _, hunk in ipairs(data and data.hunks or {}) do
		local first = math.max(1, hunk.buf_start)
		local last = first + math.max(0, hunk.buf_count - 1)
		local previous = ranges[#ranges]
		if previous and first <= previous.last + 1 then
			previous.last = math.max(previous.last, last)
		else
			ranges[#ranges + 1] = { first = first, last = last }
		end
	end
	return ranges, data and data.config.options.wrap_goto
end

local function git_ranges(buf, all)
	local cache = package.loaded["gitsigns.cache"]
	local entry = cache and cache.cache[buf]
	if not entry or not entry.hunks then
		return mini_diff_ranges(buf)
	end

	local line_count = vim.api.nvim_buf_line_count(buf)
	local hunks = entry.hunks
	if all and entry.hunks_staged then
		hunks = vim.list_extend(vim.list_extend({}, hunks), entry.hunks_staged)
		table.sort(hunks, function(a, b)
			return a.added.start < b.added.start
		end)
	end
	local ranges = {}
	for _, hunk in ipairs(hunks) do
		local first = math.max(1, math.min(hunk.added.start, line_count))
		local last = math.max(first, math.min(hunk.vend, line_count))
		local previous = ranges[#ranges]
		if previous and first <= previous.last then
			previous.last = math.max(previous.last, last)
		else
			ranges[#ranges + 1] = { first = first, last = last }
		end
	end
	return ranges, vim.o.wrapscan
end

local function hunk_ranges(buf, all)
	local lifecycle = package.loaded["codediff.ui.lifecycle"]
	local session = lifecycle and lifecycle.get_session(vim.api.nvim_get_current_tabpage())
	if not session then
		return git_ranges(buf, all)
	end
	if not all and (session.original_revision ~= ":0" or session.modified_revision ~= nil) then
		if buf == session.modified_bufnr and session.modified_revision == nil then
			return git_ranges(buf, false)
		end
		return {}
	end

	local ranges = {}
	local is_original = session.layout ~= "inline" and buf == session.original_bufnr
	if is_original or buf == session.modified_bufnr or buf == session.result_bufnr then
		local diff = session.stored_diff_result
		local line_count = vim.api.nvim_buf_line_count(buf)
		for _, change in ipairs(diff and diff.changes or {}) do
			local side = is_original and change.original or change.modified
			local line = math.min(math.max(1, side.start_line), line_count)
			ranges[#ranges + 1] = { first = line, last = line }
		end
	end
	return ranges, require("codediff.config").options.diff.cycle_next_hunk, true
end

local function nearest_hunk(ranges, row, forward)
	if forward then
		for _, range in ipairs(ranges) do
			if range.first > row then
				return range.first
			end
		end
	else
		for index = #ranges, 1, -1 do
			if ranges[index].last < row then
				return ranges[index].first
			end
		end
	end
end

function M.jump(direction, all)
	local forward = direction > 0
	local get_diagnostic = all and (forward and vim.diagnostic.get_next or vim.diagnostic.get_prev)
	local buf, ranges, wrap_hunks, in_codediff
	local count = vim.v.count1

	for step = 1, count do
		local current_buf = vim.api.nvim_get_current_buf()
		if current_buf ~= buf then
			buf = current_buf
			ranges, wrap_hunks, in_codediff = hunk_ranges(buf, all)
		end
		local row = vim.api.nvim_win_get_cursor(0)[1]
		local hunk = nearest_hunk(ranges, row, forward)
		local diagnostic = get_diagnostic and get_diagnostic({ wrap = false })
		if not hunk and not diagnostic then
			diagnostic = get_diagnostic and get_diagnostic({ wrap = true })
			local edge = ranges[forward and 1 or #ranges]
			hunk = (wrap_hunks or (diagnostic and not in_codediff)) and edge and edge.first
		end

		if diagnostic and (not hunk or direction * (diagnostic.lnum + 1 - hunk) <= 0) then
			vim.diagnostic.jump({ diagnostic = diagnostic })
			if step == count and vim.api.nvim_get_mode().mode == "n" then
				vim.diagnostic.open_float({ scope = "cursor", focus = false })
			end
		elseif in_codediff then
			local codediff = require("codediff")
			local move = forward and codediff.next_hunk or codediff.prev_hunk
			if not move() then
				return
			end
		elseif hunk then
			vim.cmd("normal! m'")
			local _, col = vim.fn.getline(hunk):find("^%s*")
			vim.api.nvim_win_set_cursor(0, { hunk, col })
			vim.cmd("normal! zv")
		else
			return
		end
	end
end

return M
