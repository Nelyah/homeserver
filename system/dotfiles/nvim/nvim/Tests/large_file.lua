local api = vim.api
local policy = require("core.large_file")
local plugins = require("lazy.core.config").plugins

for _, name in ipairs({ "mason.nvim", "fzf-lua", "goto-preview", "nvim-scrollview", "gitsigns.nvim", "blink.cmp", "nvim-colorizer.lua" }) do
	assert(not plugins[name]._.loaded, name .. " loaded during empty startup")
end
assert(not plugins["tabline.nvim"], "unused tabline plugin remains configured")
assert(vim.fn.exists(":FT") == 2, "FT lazy command is missing")
assert(vim.fn.exists(":Mason") == 2, "Mason lazy command is missing")
assert(vim.fn.maparg("<leader>o", "n") ~= "", "file picker lazy key is missing")
assert(vim.fn.maparg("gs", "n") ~= "", "preview lazy key is missing")

local function buffer(lines)
	local buf = api.nvim_create_buf(true, false)
	api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	api.nvim_set_current_buf(buf)
	vim.bo[buf].filetype = "lua"
	return buf
end

local function active(buf, expected)
	assert((vim.treesitter.highlighter.active[buf] ~= nil) == expected, "unexpected Tree-sitter state")
	assert(require("colorizer").is_buffer_attached(buf) == expected, "unexpected Colorizer state")
	local ts_indent = "v:lua.require'nvim-treesitter'.indentexpr()"
	assert((vim.bo[buf].indentexpr == ts_indent) == expected, "unexpected Tree-sitter indentation state")
end

local lines = {}
for i = 1, policy.max_lines + 1 do lines[i] = "" end
local large = buffer(lines)
assert(policy.is_large(large), "line limit not detected")
active(large, false)

api.nvim_buf_set_lines(large, 0, -1, false, { 'local color = "#abcdef"' })
api.nvim_exec_autocmds("TextChanged", { buffer = large })
active(large, true)

api.nvim_buf_set_lines(large, 0, -1, false, lines)
api.nvim_exec_autocmds("TextChangedI", { buffer = large })
active(large, false)
api.nvim_exec_autocmds("BufWinEnter", { buffer = large })
active(large, false)

local bytes = buffer({ string.rep("x", policy.max_bytes) })
assert(policy.is_large(bytes), "byte limit not detected")
active(bytes, false)

local small = buffer({ 'local color = "#abcdef"' })
assert(not policy.is_large(small), "small buffer classified as large")
active(small, true)

local boundary = api.nvim_create_buf(true, false)
api.nvim_buf_set_lines(boundary, 0, -1, false, { string.rep("x", policy.max_bytes - 1) })
assert(not policy.is_large(boundary), "byte boundary should be allowed")
table.remove(lines)
api.nvim_buf_set_lines(boundary, 0, -1, false, lines)
assert(not policy.is_large(boundary), "line boundary should be allowed")

api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
assert(plugins["nvim-scrollview"]._.loaded, "scrollview failed to load")
assert(plugins["lualine.nvim"]._.loaded, "lualine failed to load")
assert(not plugins["fzf-lua"]._.loaded, "deferred UI loaded fzf-lua")
assert(vim.v.errmsg == "", vim.v.errmsg)
print("PASS: startup loading, large-file boundaries, highlighting, growth and shrink recovery")
vim.cmd("qa!")
