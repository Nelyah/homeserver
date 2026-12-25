local large_file = require("core.large_file")

local M = {}
M.__index = M

M.path_patterns = {
	"/[Tt]ests?/",
	"/__tests__/",
	"/specs?/",
	"_test%.%w+$",
	"_unittest%.%w+$",
	"_spec%.%w+$",
	"/test_[^/]*%.py$",
	"/conftest%.py$",
	"%.test%.[cm]?[jt]sx?$",
	"%.spec%.[cm]?[jt]sx?$",
	"[^/]Tests?%.%w+$",
}

local RUST_TEST_FN = "^#%[[%w_:]*test[%s%(%]]"
local RUST_TEST_MOD = "^#%[%s*cfg%s*%(%s*test%s*%)%s*%]"

local function attributes(node)
	local attrs = {}
	local sibling = node:prev_named_sibling()
	while sibling do
		local kind = sibling:type()
		if kind == "attribute_item" then
			table.insert(attrs, sibling)
		elseif kind ~= "line_comment" and kind ~= "block_comment" then
			break
		end
		sibling = sibling:prev_named_sibling()
	end
	return attrs
end

local function rust_inline(node, source)
	while node do
		local pattern = ({ function_item = RUST_TEST_FN, mod_item = RUST_TEST_MOD })[node:type()]
		if pattern then
			for _, attr in ipairs(attributes(node)) do
				if vim.treesitter.get_node_text(attr, source):match(pattern) then
					return true
				end
			end
		end
		node = node:parent()
	end
	return false
end

M.inline = { rust = rust_inline }

function M.new(root_dir, encoding)
	return setmetatable({ root_dir = root_dir, encoding = encoding, files = {} }, M)
end

function M:source(path)
	local bufnr = vim.fn.bufnr(path)
	if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) then
		return vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
	end
	local stat = vim.uv.fs_stat(path)
	if not stat or stat.type ~= "file" or stat.size > large_file.max_bytes then
		return nil
	end
	local ok, lines = pcall(vim.fn.readfile, path)
	return ok and lines or nil
end

function M:file(uri)
	if self.files[uri] then
		return self.files[uri]
	end
	local path = vim.uri_to_fname(uri)
	local relative = "/" .. (self.root_dir and vim.fs.relpath(self.root_dir, path) or path)
	local by_path = false
	for _, pattern in ipairs(M.path_patterns) do
		if relative:match(pattern) then
			by_path = true
			break
		end
	end
	local ft = vim.filetype.match({ filename = path }) or ""
	local file = { path = path, by_path = by_path, ft = ft, inline = M.inline[ft] }
	self.files[uri] = file
	return file
end

function M:parse(file)
	file.lines = self:source(file.path)
	if not file.lines then
		return nil
	end
	file.source = table.concat(file.lines, "\n")
	local lang = vim.treesitter.language.get_lang(file.ft) or file.ft
	local ok, parser = pcall(vim.treesitter.get_string_parser, file.source, lang)
	return ok and parser:parse()[1]:root() or nil
end

function M:is_test(uri, range)
	local file = self:file(uri)
	if file.by_path then
		return true
	end
	if not file.inline then
		return false
	end
	if file.tree == nil then
		file.tree = self:parse(file) or false
	end
	if not file.tree then
		return false
	end
	local row = range.start.line
	local col = vim.str_byteindex(file.lines[row + 1] or "", self.encoding, range.start.character, false)
	return file.inline(file.tree:named_descendant_for_range(row, col, row, col), file.source)
end

return M
