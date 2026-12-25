vim.opt.runtimepath:prepend(vim.fn.getcwd())

local api = vim.api
local pending, failures, checks = 0, {}, 0
local stats = { reads = 0, bytes = 0, max_read = 0, writes = 0, batches = 0, milliseconds = 0, max_batch = 0 }
local schedule = vim.schedule
local get_text = api.nvim_buf_get_text
local set_extmark = api.nvim_buf_set_extmark
vim.schedule = function(callback)
	pending = pending + 1
	schedule(function()
		local start = vim.uv.hrtime()
		local ok, err = xpcall(callback, debug.traceback)
		local elapsed = (vim.uv.hrtime() - start) / 1e6
		stats.milliseconds = stats.milliseconds + elapsed
		stats.max_batch = math.max(stats.max_batch, elapsed)
		stats.batches = stats.batches + 1
		pending = pending - 1
		if not ok then failures[#failures + 1] = err end
	end)
end
api.nvim_buf_get_text = function(...)
	local result = get_text(...)
	stats.reads = stats.reads + 1
	for _, line in ipairs(result) do
		stats.bytes = stats.bytes + #line
		stats.max_read = math.max(stats.max_read, #line)
	end
	return result
end
api.nvim_buf_set_extmark = function(...)
	stats.writes = stats.writes + 1
	return set_extmark(...)
end

local function equal(expected, actual, label)
	checks = checks + 1
	assert(vim.deep_equal(expected, actual), label .. '\nexpected: ' .. vim.inspect(expected) .. '\nactual: ' .. vim.inspect(actual))
end

local function drain()
	assert(vim.wait(10000, function() return pending == 0 end, 1), 'scan did not finish')
	assert(#failures == 0, table.concat(failures, '\n'))
end

local function clear_stats()
	for key in pairs(stats) do stats[key] = 0 end
end

local markers = require('core.conflict_markers.parser')
local Kind = markers.Kind
local function token(kind, row, width)
	return { kind = kind, row = row, width = width or 7 }
end
local function parse(tokens)
	tokens[#tokens + 1] = token(Kind.Eof, 100, 0)
	return markers.parse(tokens)
end

equal(token(Kind.Current, 3), markers.lex('<<<<<<< HEAD', 3), 'opening marker')
equal(token(Kind.Base, 4), markers.lex('||||||| base', 4), 'base marker')
equal(token(Kind.Separator, 5), markers.lex('=======', 5), 'separator')
equal(token(Kind.Incoming, 6), markers.lex('>>>>>>> branch', 6), 'closing marker')
equal(token(Kind.Current, 0, 12), markers.lex('<<<<<<<<<<<< ours', 0), 'custom marker width')
for _, line in ipairs({ '  <<<<<<< HEAD', '<<<<<<<operator', '=======not-a-marker', 'ordinary', '', '> quote', '< tag', '=' }) do
	equal(nil, markers.lex(line, 0), 'ignore ordinary content')
end
equal(1, #parse({ token(Kind.Current, 0), token(Kind.Separator, 3), token(Kind.Incoming, 8) }), 'merge grammar')
equal(1, #parse({ token(Kind.Current, 0), token(Kind.Base, 2), token(Kind.Separator, 4), token(Kind.Incoming, 8) }), 'diff3 grammar')
for _, tokens in ipairs({
	{ token(Kind.Current, 0), token(Kind.Incoming, 8) },
	{ token(Kind.Current, 0), token(Kind.Separator, 2), token(Kind.Base, 4), token(Kind.Incoming, 8) },
	{ token(Kind.Current, 0), token(Kind.Base, 2), token(Kind.Base, 3), token(Kind.Separator, 4), token(Kind.Incoming, 8) },
	{ token(Kind.Current, 0), token(Kind.Separator, 3, 8), token(Kind.Incoming, 8) },
	{ token(Kind.Current, 0), token(Kind.Separator, 3) },
}) do
	local valid, rejected = parse(tokens)
	equal(0, #valid, 'reject malformed conflict')
	equal(1, #rejected, 'report rejected conflict')
end
equal(1, #parse({ token(Kind.Current, 0), token(Kind.Current, 1), token(Kind.Separator, 3), token(Kind.Incoming, 8) }), 'recover at next opening')
equal(1, #parse({ token(Kind.Current, 0, 12), token(Kind.Current, 1), token(Kind.Separator, 3, 12), token(Kind.Incoming, 8, 12) }), 'shorter markers are content')

require('core.conflict_markers').setup()
local ns = api.nvim_get_namespaces().nelyah_conflict_markers
local basic = { '<<<<<<< HEAD', 'ours', '=======', 'theirs', '>>>>>>> branch' }
local function new_buffer(lines)
	local buf = api.nvim_create_buf(true, false)
	api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	api.nvim_set_current_buf(buf)
	return buf
end
local function marks(buf)
	return api.nvim_buf_get_extmarks(buf or 0, ns, 0, -1, { details = true })
end
local function ranges(buf)
	local result = {}
	for _, mark in ipairs(marks(buf)) do
		result[#result + 1] = { mark[2], mark[4].end_row, mark[4].hl_group }
	end
	table.sort(result, function(a, b) return a[1] < b[1] end)
	return result
end
local function expected_ranges(lines)
	local tokens, result = {}, {}
	for row, line in ipairs(lines) do
		local t = #line <= 4096 and markers.lex(line, row - 1) or nil
		if t then tokens[#tokens + 1] = t end
	end
	tokens[#tokens + 1] = token(Kind.Eof, #lines, 0)
	local function add(first, last, group)
		if first < last then result[#result + 1] = { first, last, 'ConflictMarker' .. group } end
	end
	for _, c in ipairs(markers.parse(tokens)) do
		add(c.first.row, c.first.row + 1, 'CurrentHi')
		add(c.first.row + 1, c.base and c.base.row or c.separator.row, 'Current')
		if c.base then
			add(c.base.row, c.base.row + 1, 'ParentHi')
			add(c.base.row + 1, c.separator.row, 'Parent')
		end
		add(c.separator.row, c.separator.row + 1, 'IncomingHi')
		add(c.separator.row + 1, c.last.row, 'Incoming')
		add(c.last.row, c.last.row + 1, 'IncomingHi')
	end
	return result
end
local function consistent(buf, label)
	drain()
	local lines = api.nvim_buf_get_lines(buf or 0, 0, -1, false)
	equal(expected_ranges(lines), ranges(buf), label)
end

local first = new_buffer(basic)
drain()
equal(5, #marks(), 'initial highlights')
equal({
	{ 0, 1, 'ConflictMarkerCurrentHi' },
	{ 1, 2, 'ConflictMarkerCurrent' },
	{ 2, 3, 'ConflictMarkerIncomingHi' },
	{ 3, 4, 'ConflictMarkerIncoming' },
	{ 4, 5, 'ConflictMarkerIncomingHi' },
}, ranges(), 'exact merge ranges')
local original = marks()
clear_stats()
for _ = 1, 50 do api.nvim_exec_autocmds('CursorMoved', { buffer = first }) end
drain()
equal(0, stats.reads, 'cursor movement reads no text')
equal(0, stats.writes, 'cursor movement creates no marks')
equal(original, marks(), 'cursor movement preserves marks')

api.nvim_buf_set_lines(first, 1, 2, false, { 'ours edited' })
consistent(first, 'stationary edit')
api.nvim_buf_set_lines(first, 0, -1, false, { 'resolved', 'plain' })
drain()
equal(0, #marks(), 'resolved highlights removed')
api.nvim_buf_set_lines(first, 0, -1, false, basic)
consistent(first, 'new conflict after resolution')
api.nvim_buf_set_lines(first, 2, 3, false, {})
drain()
equal(0, #marks(), 'missing separator removes highlights')
api.nvim_buf_set_lines(first, 2, 2, false, { '=======' })
consistent(first, 'separator restored')

local diff3 = { '<<<<<<< HEAD', '', '||||||| base', 'ancestor', '=======', '', '>>>>>>> branch' }
local second = new_buffer(diff3)
consistent(second, 'diff3 blank sections')
equal(7, #marks(), 'diff3 range count')
equal(5, #marks(first), 'other buffer preserved')
api.nvim_buf_set_lines(first, 1, 2, false, { 'background edit', 'extra line' })
consistent(first, 'hidden buffer edit')
consistent(second, 'visible buffer unaffected')
api.nvim_set_hl(0, 'ConflictMarkerCurrent', {})
api.nvim_exec_autocmds('ColorScheme', {})
drain()
equal(tonumber('522d2d', 16), api.nvim_get_hl(0, { name = 'ConflictMarkerCurrent' }).bg, 'colorscheme reapplies background')
equal(7, #marks(), 'colorscheme preserves marks')

local long = { '<<<<<<< HEAD' }
for i = 2, 4000 do long[i] = 'content' end
long[2000], long[4000] = '=======', '>>>>>>> branch'
local large_conflict = new_buffer(long)
consistent(large_conflict, 'conflict crosses scan batches and viewport')
equal(5, #marks(), 'large conflict uses five marks')
clear_stats()
api.nvim_buf_set_lines(large_conflict, 1000, 1001, false, { 'edited' })
consistent(large_conflict, 'large conflict edit')
equal(1, stats.reads, 'ordinary edit reads only changed line prefix')
equal(1, stats.bytes, 'ordinary edit copies one byte')

local oversized = '<<<<<<< ' .. string.rep('x', 100000)
new_buffer({ '<<<<<<<<<<<< ours', '<<<<<<< literal', '> quote', '============', '=', '>>>>>>>>>>>> theirs' })
consistent(0, 'custom marker width and marker-like content')
equal(5, #marks(), 'custom width section highlights')
clear_stats()
new_buffer({ oversized, '<<<<<<< HEAD', oversized, '=======', 'theirs', '>>>>>>> branch' })
consistent(0, 'oversized lines are opaque content')
equal(5, #marks(), 'oversized line does not hide surrounding conflict')
assert(stats.max_read < 4096, 'oversized line copied into Lua')
local at_limit = '<<<<<<< ' .. string.rep('x', 4096 - 8)
new_buffer({ at_limit, '=======', '>>>>>>> branch' })
drain()
equal(3, #marks(), '4096 byte marker accepted')
new_buffer({ at_limit .. 'x', '=======', '>>>>>>> branch' })
drain()
equal(0, #marks(), '4097 byte marker skipped')

local two = vim.list_extend(vim.deepcopy(basic), { 'gap', 'gap', 'gap' })
vim.list_extend(two, basic)
local separate = new_buffer(two)
drain()
local before_second = marks()[6][1]
api.nvim_buf_set_lines(separate, 1, 2, false, { 'changed' })
consistent(separate, 'only first conflict updated')
equal(before_second, marks()[6][1], 'unaffected conflict keeps extmark IDs')
api.nvim_buf_set_lines(separate, 0, 0, false, { 'before' })
consistent(separate, 'insert before conflict')
api.nvim_buf_set_lines(separate, 6, 6, false, { 'after' })
consistent(separate, 'insert after closing marker')
api.nvim_buf_set_lines(separate, 0, 1, false, {})
consistent(separate, 'delete before conflict')

local during = new_buffer(long)
vim.schedule(function()
	api.nvim_buf_set_lines(during, 0, 1, false, { 'prefix', '<<<<<<< HEAD' })
	api.nvim_buf_set_lines(during, 2500, 2502, false, { 'replacement' })
end)
consistent(during, 'edit during initial scan')
local gone = new_buffer(long)
api.nvim_buf_delete(gone, { force = true })
drain()

local undo_buf = new_buffer(basic)
drain()
vim.cmd('let &undolevels = &undolevels')
api.nvim_win_set_cursor(0, { 3, 0 })
vim.cmd('normal! dd')
drain()
equal(0, #marks(), 'interactive delete separator')
vim.cmd('undo')
consistent(undo_buf, 'undo restores conflict')
equal(5, #marks(), 'undo restores highlights')
vim.cmd('redo')
drain()
equal(0, #marks(), 'redo removes highlights')

local path = vim.fn.tempname()
vim.fn.writefile(basic, path)
vim.cmd.edit(vim.fn.fnameescape(path))
drain()
equal(5, #marks(), 'read from disk')
vim.fn.writefile(diff3, path)
vim.cmd('edit!')
consistent(0, 'reload from disk')
equal(7, #marks(), 'reload highlights changed structure')
vim.fn.delete(path)

math.randomseed(42)
local fuzz = new_buffer(vim.list_extend(vim.deepcopy(two), long))
drain()
local choices = { 'plain', '<<<<<<< HEAD', '||||||| base', '=======', '>>>>>>> branch', '', '=======bad' }
for i = 1, 150 do
	local count = api.nvim_buf_line_count(fuzz)
	local start = math.random(0, count)
	local stop = math.min(count, start + math.random(0, 3))
	local replacement = {}
	for j = 1, math.random(0, 4) do replacement[j] = choices[math.random(#choices)] end
	api.nvim_buf_set_lines(fuzz, start, stop, false, replacement)
	if i % 5 == 0 then consistent(fuzz, 'batched random edit ' .. i) end
end
consistent(fuzz, 'final random edit state')

local big = {}
for i = 1, 20000 do big[i] = 'ordinary source line' end
for i, line in ipairs(basic) do big[10000 + i] = line end
clear_stats()
local benchmark = new_buffer(big)
drain()
equal(5, #marks(), '20000 line initial scan')
print(string.format('20000 lines: %.2f ms scan callbacks, %.2f ms largest batch, %d batches, %d bytes copied', stats.milliseconds, stats.max_batch, stats.batches, stats.bytes))
clear_stats()
api.nvim_buf_set_lines(benchmark, 123, 124, false, { 'modified' })
drain()
equal(1, stats.reads, '20000 line file single edit reads one prefix')
equal(0, stats.writes, 'edit outside conflict does not redraw it')
print(string.format('single-line edit: %.3f ms scheduled work, %d byte copied, %d extmark writes', stats.milliseconds, stats.bytes, stats.writes))
clear_stats()
api.nvim_buf_set_lines(benchmark, 100, 101, false, { 'first edit' })
api.nvim_buf_set_lines(benchmark, 18000, 18001, false, { 'distant edit' })
drain()
equal(2, stats.reads, 'distant pending edits do not rescan the gap')
equal(0, stats.writes, 'distant edits preserve conflict marks')

local over_limit = {}
for i = 1, require('core.large_file').max_lines + 1 do over_limit[i] = '' end
clear_stats()
local capped = new_buffer(over_limit)
drain()
equal(0, stats.reads, 'line-count limit avoids scanning')
api.nvim_buf_set_lines(capped, 0, -1, false, basic)
drain()
equal(5, #marks(), 'shrinking below file limit re-enables scanning')
api.nvim_buf_set_lines(capped, 0, -1, false, over_limit)
drain()
equal(0, #marks(), 'growing above limit clears highlights')

clear_stats()
new_buffer({ string.rep('x', require('core.large_file').max_bytes) })
drain()
equal(0, stats.reads, 'byte limit avoids scanning')

print(string.format('PASS: %d assertions, including 150 randomized edits', checks))
vim.cmd('qa!')
