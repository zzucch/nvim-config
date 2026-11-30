vim.g.mapleader = " "
vim.g.maplocalleader = " "

vim.keymap.set({ "i", "n" }, "<Up>", "<Nop>")
vim.keymap.set({ "i", "n" }, "<Down>", "<Nop>")
vim.keymap.set({ "i", "n" }, "<Left>", "<Nop>")
vim.keymap.set({ "i", "n" }, "<Right>", "<Nop>")

vim.keymap.set("n", "к", "r")
vim.keymap.set("n", "ы", "s")
vim.keymap.set("n", "ф", "a")

vim.keymap.set("n", "<C-d>", "<C-d>zz")
vim.keymap.set("n", "<C-u>", "<C-u>zz")
vim.keymap.set("n", "n", "nzz")
vim.keymap.set("n", "N", "Nzz")
vim.keymap.set("n", "J", "JmiJ`i")
vim.keymap.set("n", "<C-t>", "<cmd>silent !tmux neww ~/tmux-sessionizer<CR>")

vim.keymap.set("v", "J", ":m '>+1<CR>gv=gv")
vim.keymap.set("v", "K", ":m '<-2<CR>gv=gv")

vim.keymap.set("v", "<leader>p", [["_dP]])
vim.keymap.set("v", "<leader>d", [["_d]])

vim.keymap.set("n", "<leader>x", "<cmd>!chmod +x %<CR>", { silent = true })
vim.keymap.set("n", "<leader>cw", [[:%s/\<<C-r><C-w>\>/<C-r><C-w>/gI<Left><Left><Left>]], { desc = "Replace word under cursor" })
vim.keymap.set("n", "<leader>ee", "oif err != nil {<CR>}<Esc>Oreturn err<Esc>")

vim.keymap.set({ "n", "v" }, "<leader>f", vim.lsp.buf.format)
vim.keymap.set("n", "K", vim.lsp.buf.hover, {})
vim.keymap.set("n", "gd", vim.lsp.buf.definition, {})
vim.keymap.set("n", "gD", vim.lsp.buf.declaration, {})
vim.keymap.set("n", "gt", vim.lsp.buf.type_definition, {})
vim.keymap.set("n", "gi", vim.lsp.buf.implementation, {})
vim.keymap.set("n", "gs", vim.lsp.buf.signature_help, {})
vim.keymap.set("n", "<leader>ca", vim.lsp.buf.code_action, {})
vim.keymap.set("n", "<leader>rf", vim.lsp.buf.references, {})
vim.keymap.set("n", "<leader>rn", vim.lsp.buf.rename, {})

vim.keymap.set("n", "<leader>vd", vim.diagnostic.open_float, {})
local navigation = require("config.change-navigation")
for _, binding in ipairs({
	{ "j", 1, false, "Next unstaged hunk" },
	{ "k", -1, false, "Previous unstaged hunk" },
	{ "J", 1, true, "Next hunk or diagnostic" },
	{ "K", -1, true, "Previous hunk or diagnostic" },
}) do
	local key, direction, all, desc = unpack(binding)
	vim.keymap.set({ "n", "x" }, "<leader>" .. key, function()
		navigation.jump(direction, all)
	end, { desc = desc })
	local motion = ("V<Cmd>lua require('config.change-navigation').jump(%d, %s)<CR>"):format(direction, tostring(all))
	vim.keymap.set("o", "<leader>" .. key, motion, { desc = desc })
end

vim.api.nvim_create_user_command("Fmt", function(opts)
	if opts.range == 0 then
		vim.cmd(".!fmt -w 80")
	else
		vim.cmd("'<,'>!fmt -w 80")
	end
end, { range = true })

vim.keymap.set("n", "<leader>fp", function()
  local path = vim.fn.expand('%')
  vim.fn.setreg('+', path)
  vim.notify("" .. path, vim.log.levels.INFO, { title = "copy path" })
end, { silent = true, desc = "copy relative file path" })

vim.keymap.set({ "n", "x" }, "<leader>fl", function()
  local path = vim.fn.expand("%")
  local cursor_line = vim.fn.line(".")
  local anchor_line = vim.fn.mode() == "n" and cursor_line or vim.fn.line("v")
  local first = math.min(cursor_line, anchor_line)
  local last = math.max(cursor_line, anchor_line)

  local location = ("%s:%d"):format(path, first)
  if first ~= last then
    location = ("%s-%d"):format(location, last)
  end

  vim.fn.setreg("+", location)
  vim.notify(location, vim.log.levels.INFO, { title = "copy path with lines" })
end, { silent = true, desc = "copy relative file path with lines" })
