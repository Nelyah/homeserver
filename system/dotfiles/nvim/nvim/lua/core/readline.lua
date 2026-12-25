local M = { killed = "" }

local word_pattern = vim.regex("[[:upper:][:lower:][:digit:]]")

local function is_word(char)
	return word_pattern:match_str(char) ~= nil
end

local function is_nonblank(char)
	return char ~= " " and char ~= "\t"
end

local function before(chars, at, belongs)
	while at > 0 and not belongs(chars[at]) do
		at = at - 1
	end
	while at > 0 and belongs(chars[at]) do
		at = at - 1
	end
	return at
end

local function after(chars, at, belongs)
	while at < #chars and not belongs(chars[at + 1]) do
		at = at + 1
	end
	while at < #chars and belongs(chars[at + 1]) do
		at = at + 1
	end
	return at
end

local function splice(chars, first, last, replacement)
	local result = vim.list_slice(chars, 1, first)
	vim.list_extend(result, replacement)
	vim.list_extend(result, chars, last + 1)
	return result
end

local function kill(chars, first, last)
	if first == last then
		return chars, first
	end
	M.killed = table.concat(chars, "", first + 1, last)
	return splice(chars, first, last, {}), first
end

local function recase(initial, rest)
	return function(chars, at)
		local stop = after(chars, at, is_word)
		local result = vim.list_slice(chars)
		local convert = initial
		for index = at + 1, stop do
			if is_word(chars[index]) then
				result[index] = convert(chars[index])
				convert = rest
			end
		end
		return result, stop
	end
end

local edits = {
	backward_char = function(chars, at)
		return chars, math.max(at - 1, 0)
	end,
	forward_char = function(chars, at)
		return chars, math.min(at + 1, #chars)
	end,
	backward_word = function(chars, at)
		return chars, before(chars, at, is_word)
	end,
	forward_word = function(chars, at)
		return chars, after(chars, at, is_word)
	end,
	beginning_of_line = function(chars)
		return chars, 0
	end,
	end_of_line = function(chars)
		return chars, #chars
	end,
	delete_char = function(chars, at)
		if at == #chars then
			return chars, at
		end
		return splice(chars, at, at + 1, {}), at
	end,
	backward_kill_word = function(chars, at)
		return kill(chars, before(chars, at, is_word), at)
	end,
	unix_word_rubout = function(chars, at)
		return kill(chars, before(chars, at, is_nonblank), at)
	end,
	kill_word = function(chars, at)
		return kill(chars, at, after(chars, at, is_word))
	end,
	unix_line_discard = function(chars, at)
		return kill(chars, 0, at)
	end,
	kill_line = function(chars, at)
		return kill(chars, at, #chars)
	end,
	yank = function(chars, at)
		local inserted = vim.fn.split(M.killed, [[\zs]])
		return splice(chars, at, at, inserted), at + #inserted
	end,
	transpose_chars = function(chars, at)
		if at == 0 or #chars < 2 then
			return chars, at
		end
		local right = math.min(at + 1, #chars)
		local result = vim.list_slice(chars)
		result[right - 1], result[right] = chars[right], chars[right - 1]
		return result, right
	end,
	transpose_words = function(chars, at)
		local second_stop = after(chars, at, is_word)
		local second_start = before(chars, second_stop, is_word)
		local first_start = before(chars, second_start, is_word)
		local first_stop = after(chars, first_start, is_word)
		if second_start < first_stop then
			return chars, at
		end
		local result = vim.list_slice(chars, 1, first_start)
		vim.list_extend(result, chars, second_start + 1, second_stop)
		vim.list_extend(result, chars, first_stop + 1, second_start)
		vim.list_extend(result, chars, first_start + 1, first_stop)
		vim.list_extend(result, chars, second_stop + 1)
		return result, second_stop
	end,
	upcase_word = recase(vim.fn.toupper, vim.fn.toupper),
	downcase_word = recase(vim.fn.tolower, vim.fn.tolower),
	capitalize_word = recase(vim.fn.toupper, vim.fn.tolower),
}

local keys = {
	["<C-b>"] = "backward_char",
	["<C-f>"] = "forward_char",
	["<M-b>"] = "backward_word",
	["<M-f>"] = "forward_word",
	["<C-a>"] = "beginning_of_line",
	["<C-e>"] = "end_of_line",
	["<C-d>"] = "delete_char",
	["<M-BS>"] = "backward_kill_word",
	["<C-w>"] = "unix_word_rubout",
	["<M-d>"] = "kill_word",
	["<C-u>"] = "unix_line_discard",
	["<C-x><BS>"] = "unix_line_discard",
	["<C-k>"] = "kill_line",
	["<C-y>"] = "yank",
	["<C-t>"] = "transpose_chars",
	["<M-t>"] = "transpose_words",
	["<M-u>"] = "upcase_word",
	["<M-l>"] = "downcase_word",
	["<M-c>"] = "capitalize_word",
}

local builtins = {
	["<M-#>"] = { keys = '<C-b>"<CR>', desc = "Comment out the command line and run it" },
	["<M-?>"] = { keys = "<C-d>", desc = "List completion matches" },
	["<M-=>"] = { keys = "<C-d>", desc = "List completion matches" },
	["<M-*>"] = { keys = "<C-a>", desc = "Insert all completion matches" },
	["<C-x><C-e>"] = { keys = "<C-f>", desc = "Open the command-line window" },
}

function M.edit(name, line, at)
	local chars, cursor = edits[name](vim.fn.split(line, [[\zs]]), at)
	return table.concat(chars), cursor
end

local function apply(name)
	return function()
		local line = vim.fn.getcmdline()
		local at = vim.fn.strchars(line:sub(1, vim.fn.getcmdpos() - 1), true)
		local chars, cursor = edits[name](vim.fn.split(line, [[\zs]]), at)
		vim.fn.setcmdline(table.concat(chars), #table.concat(chars, "", 1, cursor) + 1)
	end
end

function M.setup()
	for lhs, name in pairs(keys) do
		local desc = "Readline " .. name:gsub("_", " ")
		vim.keymap.set("c", lhs, apply(name), { desc = desc })
		local shifted = lhs:gsub("^<M%-(%l)>$", function(letter)
			return "<M-" .. letter:upper() .. ">"
		end)
		if shifted ~= lhs then
			vim.keymap.set("c", shifted, apply(name), { desc = desc })
		end
	end
	for lhs, builtin in pairs(builtins) do
		vim.keymap.set("c", lhs, builtin.keys, { desc = builtin.desc })
	end
end

return M
