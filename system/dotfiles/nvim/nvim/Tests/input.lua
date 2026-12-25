vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.o.swapfile = false

local api = vim.api
local input = require("core.input")
local checks = 0
input.setup()

local function equal(expected, actual, label)
	checks = checks + 1
	assert(vim.deep_equal(expected, actual), label .. "\nexpected: " .. vim.inspect(expected) .. "\nactual: " .. vim.inspect(actual))
end

local function typed(keys)
	vim.cmd.stopinsert()
	api.nvim_feedkeys(vim.keycode(keys), "tx", false)
end

local result
local function ask(opts)
	result = { called = 0 }
	vim.ui.input(opts, function(value)
		result.called = result.called + 1
		result.value = value
	end)
	return api.nvim_get_current_win()
end

api.nvim_buf_set_lines(0, 0, -1, false, { "foo bar" })
local origin = api.nvim_get_current_win()
api.nvim_win_set_cursor(origin, { 1, 4 })

local float = ask({ prompt = "New Name: ", default = "bar" })
equal(true, float ~= origin, "input opens its own window")
local placed = api.nvim_win_get_config(float)
equal({ origin, 1, 4 }, { placed.win, placed.row, placed.col }, "window opens just below the cursor")
equal(" New Name ", api.nvim_win_get_config(float).title[1][1], "prompt becomes the title without its colon")
equal({ "bar" }, api.nvim_buf_get_lines(0, 0, -1, false), "default text is prefilled")
equal(0, result.called, "nothing is confirmed before a key is pressed")

typed("A_baz<CR>")
equal({ called = 1, value = "bar_baz" }, result, "enter in insert mode confirms the edited text")
equal(origin, api.nvim_get_current_win(), "focus returns to the original window")
equal({ 1, 4 }, api.nvim_win_get_cursor(origin), "original cursor does not move")
equal("n", api.nvim_get_mode().mode, "editor is back in normal mode")
equal(false, api.nvim_win_is_valid(float), "input window is closed")

ask({ default = "keep" })
typed("<CR>")
equal({ called = 1, value = "keep" }, result, "enter in normal mode confirms")

ask({ default = "keep" })
typed("A changed<Esc>")
equal({ called = 1 }, result, "escape in insert mode cancels")
equal({ 1, 4 }, api.nvim_win_get_cursor(origin), "original cursor does not move on cancel")

ask({ default = "keep" })
typed("A<C-c>")
equal({ called = 1 }, result, "ctrl-c cancels")

float = ask({ default = "first\nsecond" })
equal({ "first second" }, api.nvim_buf_get_lines(0, 0, -1, false), "a multi-line default is flattened")
api.nvim_set_current_win(origin)
vim.wait(1000, function()
	return result.called == 1
end)
equal({ called = 1 }, result, "leaving the window cancels")
equal(false, api.nvim_win_is_valid(float), "leaving the window closes it")

equal("", vim.v.errmsg, "no errors")

print(string.format("PASS: %d assertions on the vim.ui.input float", checks))
vim.cmd("qa!")
