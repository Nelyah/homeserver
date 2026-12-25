vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.o.swapfile = false

local api = vim.api
local readline = require("core.readline")
local checks = 0
readline.setup()

local function equal(expected, actual, label)
	checks = checks + 1
	assert(vim.deep_equal(expected, actual), label .. "\nexpected: " .. vim.inspect(expected) .. "\nactual: " .. vim.inspect(actual))
end

local function edit(name, marked)
	local head, tail = marked:match("^(.-)|(.*)$")
	local line, cursor = readline.edit(name, head .. tail, vim.fn.strchars(head))
	local chars = vim.fn.split(line, [[\zs]])
	table.insert(chars, cursor + 1, "|")
	return table.concat(chars)
end

local cases = {
	backward_char = { ["|a"] = "|a", ["ab|"] = "a|b" },
	forward_char = { ["a|"] = "a|", ["|ab"] = "a|b" },
	backward_word = { ["cd path/to/dir/|"] = "cd path/to/|dir/", ["foo_bar|"] = "foo_|bar", ["|x"] = "|x", ["héllo wörld|"] = "héllo |wörld" },
	forward_word = { ["|edit path/to"] = "edit| path/to", ["edit| path/to"] = "edit path|/to", ["x --|"] = "x --|" },
	beginning_of_line = { ["ab|c"] = "|abc" },
	end_of_line = { ["a|bc"] = "abc|" },
	delete_char = { ["a|bc"] = "a|c", ["abc|"] = "abc|", ["h|éllo"] = "h|llo" },
	backward_kill_word = { ["cd path/to/dir/|"] = "cd path/to/|", ["cd pa|th"] = "cd |th" },
	unix_word_rubout = { ["edit path/to/file|"] = "edit |", ["edit path  |"] = "edit |" },
	kill_word = { ["|edit path"] = "| path", ["edit| path/to"] = "edit|/to" },
	unix_line_discard = { ["edit pa|th"] = "|th" },
	kill_line = { ["edit pa|th"] = "edit pa|" },
	transpose_chars = { ["ab|cd"] = "acb|d", ["abcd|"] = "abdc|", ["|ab"] = "|ab", ["a|"] = "a|" },
	transpose_words = { ["foo bar|"] = "bar foo|", ["foo| bar"] = "bar foo|", ["foo|"] = "foo|", ["a/b c-d|"] = "a/b d-c|" },
	upcase_word = { ["|foo bar"] = "FOO| bar", ["foo| bar"] = "foo BAR|", ["héllo |wörld"] = "héllo WÖRLD|" },
	downcase_word = { ["|FOO BAR"] = "foo| BAR" },
	capitalize_word = { ["| hELLO wORLD"] = " Hello| wORLD" },
}
for name, examples in pairs(cases) do
	for marked, expected in pairs(examples) do
		equal(expected, edit(name, marked), name .. " on " .. marked)
	end
end

readline.killed = ""
equal("edit |", edit("unix_word_rubout", "edit path/to|"), "rubout before yank")
equal("path/to", readline.killed, "rubout fills the kill buffer")
equal("abc|", edit("kill_line", "abc|"), "empty kill")
equal("path/to", readline.killed, "empty kill keeps the kill buffer")
equal("cd path/to| x", edit("yank", "cd | x"), "yank inserts the kill buffer")

local changes = 0
api.nvim_create_autocmd("CmdlineChanged", { callback = function() changes = changes + 1 end })

local snapshot
vim.keymap.set("c", "<F12>", function()
	snapshot = { line = vim.fn.getcmdline(), pos = vim.fn.getcmdpos(), changes = changes }
end)

local function typed(keys)
	api.nvim_feedkeys(api.nvim_replace_termcodes(keys .. "<F12><C-c>", true, false, true), "mtx", false)
	return snapshot
end

equal({ "cd path/", 9 }, { typed(":cd path/to/dir/<M-BS><M-BS>").line, snapshot.pos }, "meta backspace removes path elements")
equal("cd path/to/", typed(":cd path/to/dir/<M-BS><M-BS><C-y>").line, "yank restores the last kill")
equal("edit! path/to/file", typed(":edit path/to/file<C-a><M-f>!").line, "insert after moving by word")
equal("edit ", typed(":edit path/to/file<C-w>").line, "unix word rubout")
equal({ "héllo wörld", 8 }, { typed(":héllo wörld<M-B>").line, snapshot.pos }, "shifted meta key on multibyte text")
equal("ab", typed(":abc<C-b><C-d>").line, "delete char under cursor")
equal("", typed(":abc def<C-u>").line, "discard line")
equal("abc ", typed(":abc def<C-b><C-b><C-b><C-k>").line, "kill to end of line")

local plain = typed(":abc").changes
equal(4, typed(":abc<M-BS>").changes - plain, "an edit fires CmdlineChanged once")

equal("foo-", typed("/foo-bar<M-BS>").line, "edits apply to search prompts")

vim.o.wildmenu = true
vim.o.wildmode = "full"
local menu
vim.keymap.set("c", "<F11>", function()
	menu = vim.fn.wildmenumode()
end)
equal({ "e lua/", 0 }, { typed(":e lua/<Tab><M-BS><F11>").line, menu }, "an edit closes the completion menu")

typed(':echo 1<M-#>')
equal('"echo 1', vim.fn.histget(":", -1), "commented command is stored in history")
equal("", vim.fn.maparg("<Esc>", "c"), "escape stays unmapped")
equal("", vim.v.errmsg, "no errors")

print(string.format("PASS: %d assertions on readline edits and command-line mappings", checks))
vim.cmd("qa!")
