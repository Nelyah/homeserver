local M = {
	timeout_ms = 60 * 60 * 1000,
	force_stop_after_ms = 10 * 1000,
}

local uv = vim.uv
local timer
local last_activity = 0
local suspended_names

local check

local function arm(delay)
	timer:stop()
	timer:start(delay, 0, vim.schedule_wrap(check))
end

check = function()
	local remaining = M.timeout_ms - (uv.now() - last_activity)
	if remaining > 0 then
		arm(remaining)
		return
	end
	M.suspend()
end

local function on_activity()
	last_activity = uv.now()
	if suspended_names then
		vim.schedule(M.resume)
	end
	if not timer:is_active() then
		arm(M.timeout_ms)
	end
end

function M.is_suspended()
	return suspended_names ~= nil
end

function M.suspend()
	if suspended_names then
		return
	end
	local names = {}
	local clients = {}
	for _, client in ipairs(vim.lsp.get_clients()) do
		if vim.lsp.is_enabled(client.name) then
			names[client.name] = true
			clients[#clients + 1] = client
		end
	end
	if #clients == 0 then
		return
	end
	suspended_names = vim.tbl_keys(names)
	vim.lsp.enable(suspended_names, false)
	vim.defer_fn(function()
		for _, client in ipairs(clients) do
			if vim.lsp.get_client_by_id(client.id) then
				client:stop(true)
			end
		end
	end, M.force_stop_after_ms)
end

function M.resume()
	if not suspended_names then
		return
	end
	local names = suspended_names
	suspended_names = nil
	vim.lsp.enable(names)
end

function M.setup()
	if timer then
		return
	end
	timer = assert(uv.new_timer())
	last_activity = uv.now()
	vim.on_key(on_activity, vim.api.nvim_create_namespace("lsp-idle"))
	vim.api.nvim_create_autocmd("FocusGained", {
		group = vim.api.nvim_create_augroup("lsp-idle", { clear = true }),
		callback = on_activity,
	})
	arm(M.timeout_ms)
end

return M
