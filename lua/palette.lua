local theme_file = io.open(vim.fn.expand("~/dotfiles/.theme"))
local theme = theme_file and vim.trim(theme_file:read("l")) or "default"
if theme_file then theme_file:close() end

local palette = {}
for line in io.lines(vim.fn.expand("~/dotfiles/palettes/" .. theme .. ".sh")) do
    local key, value = line:match('^PAL_([%w_]+)="(#%x+)"')
    if key then
        palette[key:lower()] = value
    end
end
return palette
