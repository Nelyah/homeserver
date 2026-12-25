local M = { min_width = 40 }

---@param prompt string?
---@return string
local function title(prompt)
	local text = vim.trim(prompt or "Input"):gsub(":$", "")
	return " " .. text .. " "
end

---@param opts table?
---@param on_confirm fun(input: string?)
function M.input(opts, on_confirm)
	opts = opts or {}
	local default = (opts.default or ""):gsub("\n", " ")
	local heading = title(opts.prompt)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	vim.b[buf].completion = false
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, { default })

	local width = math.max(M.min_width, vim.fn.strdisplaywidth(default) + 8, vim.fn.strdisplaywidth(heading) + 2)
	local win = vim.api.nvim_open_win(buf, true, {
		relative = "cursor",
		row = 1,
		col = 0,
		width = math.min(width, vim.o.columns - 4),
		height = 1,
		style = "minimal",
		border = "rounded",
		title = heading,
	})
	vim.wo[win].wrap = false

	local done = false
	local function finish(value)
		if done then
			return
		end
		done = true
		if vim.api.nvim_win_is_valid(win) then
			vim.api.nvim_win_close(win, true)
		end
		on_confirm(value)
	end

	local function map(mode, lhs, rhs)
		vim.keymap.set(mode, lhs, rhs, { buffer = buf, nowait = true, remap = type(rhs) == "string" })
	end
	map("n", "<CR>", function()
		finish(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1])
	end)
	map("n", "<Esc>", function()
		finish(nil)
	end)
	map("i", "<CR>", "<C-\\><C-n><CR>")
	map("i", "<Esc>", "<C-\\><C-n><Esc>")
	map("i", "<C-c>", "<C-\\><C-n><Esc>")

	vim.api.nvim_create_autocmd("BufLeave", {
		buffer = buf,
		once = true,
		callback = function()
			if done then
				return
			end
			vim.cmd.stopinsert()
			vim.schedule(function()
				finish(nil)
			end)
		end,
	})
	vim.cmd.startinsert({ bang = true })
end

function M.setup()
	vim.ui.input = M.input
end

return M
