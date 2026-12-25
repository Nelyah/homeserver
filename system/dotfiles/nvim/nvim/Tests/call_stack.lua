local api = vim.api
local call_stack = require("core.call_stack")

local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local path = dir .. "/calls.txt"
vim.fn.writefile({
	"local function leaf() end",
	"local function mid() leaf() end",
	"local function top() mid() mid() end",
	"local function rec() rec() leaf() end",
}, path)
local uri = vim.uri_from_fname(path)

local rust_path = dir .. "/lib.rs"
vim.fn.writefile({
	"pub fn helper() { leaf(); }",
	"#[cfg(test)]",
	"mod tests {",
	"    #[test]",
	"    fn it_works() { leaf(); }",
	"    fn fixture() { leaf(); }",
	"}",
	"#[tokio::test]",
	"async fn async_case() { leaf(); }",
}, rust_path)
local rust_uri = vim.uri_from_fname(rust_path)

vim.fn.mkdir(dir .. "/tests", "p")
local spec_path = dir .. "/tests/leaf_spec.txt"
vim.fn.writefile({ "test_leaf() { leaf() }" }, spec_path)
local spec_uri = vim.uri_from_fname(spec_path)

local function range(line, from, to)
	return { start = { line = line, character = from }, ["end"] = { line = line, character = to } }
end

local function item(name, line, at, col)
	col = col or 15
	local r = range(line, col, col + #name)
	return { name = name, kind = 12, uri = at or uri, range = r, selectionRange = r }
end

local items = {
	leaf = item("leaf", 0),
	mid = item("mid", 1),
	top = item("top", 2),
	rec = item("rec", 3),
	helper = item("helper", 0, rust_uri, 7),
	it_works = item("it_works", 4, rust_uri, 7),
	fixture = item("fixture", 5, rust_uri, 7),
	async_case = item("async_case", 8, rust_uri, 9),
	test_leaf = item("test_leaf", 0, spec_uri, 0),
}
local function at(name, line, col)
	return { from = items[name], fromRanges = { range(line, col, col + 4) } }
end
local callers = {
	leaf = {
		at("test_leaf", 0, 14),
		at("async_case", 8, 24),
		at("rec", 3, 27),
		at("fixture", 5, 19),
		at("helper", 0, 18),
		at("it_works", 4, 20),
		at("mid", 1, 20),
	},
	mid = { { from = items.top, fromRanges = { range(2, 21, 24), range(2, 27, 30) } } },
	rec = { { from = items.rec, fromRanges = { range(3, 21, 24) } } },
	top = {},
}

local requests = 0
local function server()
	return {
		request = function(method, params, callback)
			requests = requests + 1
			local result
			if method == "initialize" then
				result = { capabilities = { callHierarchyProvider = true } }
			elseif method == "textDocument/prepareCallHierarchy" then
				result = { items.leaf }
			elseif method == "callHierarchy/incomingCalls" then
				result = callers[params.item.name]
			end
			vim.schedule(function()
				callback(nil, result)
			end)
			return true, requests
		end,
		notify = function()
			return true
		end,
		is_closing = function()
			return false
		end,
		terminate = function() end,
	}
end

vim.cmd.edit(path)
local origin_win = api.nvim_get_current_win()
local client_id = vim.lsp.start({ name = "fake", cmd = server, root_dir = dir })
assert(vim.wait(2000, function()
	return vim.lsp.get_client_by_id(client_id).initialized
end), "fake server did not initialize")

local function float_wins()
	return vim.tbl_filter(function(win)
		return api.nvim_win_get_config(win).relative ~= ""
	end, api.nvim_list_wins())
end

api.nvim_win_set_cursor(0, { 1, 16 })
call_stack.open()
assert(vim.wait(2000, function()
	return vim.bo.filetype == "callstack"
end), "call stack popover did not open")

local list_win = api.nvim_get_current_win()
local function names()
	return vim.tbl_map(function(line)
		return (line:gsub("%s+%S+:%d+$", ""))
	end, api.nvim_buf_get_lines(0, 0, -1, false))
end
local function title()
	return api.nvim_win_get_config(list_win).title[1][1]
end
local hidden_view = { "▾ leaf", "  ▸ mid", "  ▸ rec", "    helper" }
assert(vim.deep_equal(names(), hidden_view), vim.inspect(names()))
assert(title():find("4 test calls hidden", 1, true), title())

api.nvim_feedkeys("a", "x", false)
local shown_view = { "▾ leaf", "  ▸ mid", "  ▸ rec", "    helper", "    it_works", "    fixture", "    async_case", "    test_leaf" }
assert(vim.wait(2000, function()
	return vim.deep_equal(names(), shown_view)
end), vim.inspect(names()))
assert(title():find("tests shown", 1, true), title())

api.nvim_feedkeys("a", "x", false)
assert(vim.wait(2000, function()
	return vim.deep_equal(names(), hidden_view)
end), vim.inspect(names()))
assert(#float_wins() == 2, "expected list and preview windows")

local preview_win = vim.tbl_filter(function(win)
	return win ~= list_win
end, float_wins())[1]

local function preview_cursor()
	return api.nvim_win_get_cursor(preview_win)
end
local function list_line()
	return api.nvim_win_get_cursor(list_win)[1]
end
assert(vim.deep_equal(preview_cursor(), { 1, 15 }), vim.inspect(preview_cursor()))

local function move(keys)
	api.nvim_feedkeys(keys, "x", false)
	api.nvim_exec_autocmds("CursorMoved", { buffer = api.nvim_get_current_buf() })
end

move("j")
assert(vim.deep_equal(preview_cursor(), { 2, 20 }), vim.inspect(preview_cursor()))
move("l")
local mid_open_view = { "▾ leaf", "  ▾ mid", "      top", "  ▸ rec", "    helper" }
assert(vim.deep_equal(names(), mid_open_view), vim.inspect(names()))
assert(list_line() == 2, "expand moved the cursor")
move("l")
assert(list_line() == 3, "l on expanded node did not go to first caller")
assert(vim.deep_equal(preview_cursor(), { 3, 21 }), vim.inspect(preview_cursor()))
local preview_buf = api.nvim_win_get_buf(preview_win)
local ns = api.nvim_get_namespaces().CallStack
assert(#api.nvim_buf_get_extmarks(preview_buf, ns, 0, -1, {}) == 1, "call site not highlighted")

api.nvim_feedkeys("a", "x", false)
assert(vim.wait(2000, function()
	return names()[#names()] == "    test_leaf"
end), vim.inspect(names()))
assert(names()[3] == "      top" and list_line() == 3, "expansion or cursor lost when showing tests")
api.nvim_feedkeys("a", "x", false)
assert(vim.wait(2000, function()
	return vim.deep_equal(names(), mid_open_view)
end), vim.inspect(names()))
assert(list_line() == 3, "cursor lost when hiding tests")

move("h")
assert(list_line() == 2, "h on leaf did not go to callee")
move("h")
assert(vim.deep_equal(names(), hidden_view), vim.inspect(names()))
assert(list_line() == 2, "collapse moved the cursor")

move("j")
assert(vim.deep_equal(preview_cursor(), { 4, 27 }), vim.inspect(preview_cursor()))

move("K")
assert(vim.deep_equal(preview_cursor(), { 1, 15 }), "K did not move up five lines")
move("lll")
assert(list_line() == 3, vim.inspect(names()))
api.nvim_feedkeys("gf", "x", false)
assert(api.nvim_get_current_win() == origin_win, "jump did not return to origin window")
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 3, 21 }), vim.inspect(api.nvim_win_get_cursor(0)))
assert(#float_wins() == 0, "popover not closed after jump")
assert(#api.nvim_buf_get_extmarks(preview_buf, ns, 0, -1, {}) == 0, "highlight leaked after close")

call_stack.open()
assert(vim.wait(2000, function()
	return vim.bo.filetype == "callstack"
end), "call stack popover did not reopen")
vim.cmd.wincmd("p")
assert(vim.wait(500, function()
	return #float_wins() == 0
end), "popover not closed when leaving it")

assert(vim.v.errmsg == "", vim.v.errmsg)
print("PASS: call stack tree, collapsed by default, h/l fold and navigation, test hiding by path and Rust attributes, toggle, recursion marker, preview tracking, gf jump, close on leave")
vim.cmd("qa!")
