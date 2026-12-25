vim.opt.runtimepath:prepend(vim.fn.getcwd())

local api = vim.api
local idle = require("core.lsp_idle")
idle.timeout_ms = 600
idle.force_stop_after_ms = 300

local started = { fake_ok = 0, fake_hung = 0 }
local forced = { fake_ok = 0, fake_hung = 0 }

local function fake_server(name, hangs)
	return function(dispatchers)
		started[name] = started[name] + 1
		local closing = false
		local function exit(signal)
			if closing then return end
			closing = true
			vim.schedule(function() dispatchers.on_exit(0, signal) end)
		end
		return {
			request = function(method, _, callback)
				if method == "initialize" then
					vim.schedule(function() callback(nil, { capabilities = {} }) end)
				elseif method == "shutdown" and not hangs then
					vim.schedule(function() callback(nil, nil) end)
				end
				return true, 1
			end,
			notify = function(method)
				if method == "exit" then exit(0) end
				return true
			end,
			is_closing = function() return closing end,
			terminate = function()
				forced[name] = forced[name] + 1
				exit(15)
			end,
		}
	end
end

vim.lsp.config("fake_ok", { cmd = fake_server("fake_ok", false), filetypes = { "idletest" } })
vim.lsp.config("fake_hung", { cmd = fake_server("fake_hung", true), filetypes = { "idletest" } })
vim.lsp.config("fake_other", { cmd = fake_server("fake_ok", false), filetypes = { "unused" } })
vim.lsp.enable({ "fake_ok", "fake_hung", "fake_other" })

local function run()
	local buf = api.nvim_create_buf(true, false)
	api.nvim_set_current_buf(buf)
	vim.bo[buf].filetype = "idletest"

	local function live_clients()
		return vim.tbl_filter(function(client) return not client:is_stopped() end, vim.lsp.get_clients({ bufnr = buf }))
	end

	local function wait(label, predicate, timeout)
		assert(vim.wait(timeout or 5000, predicate, 10), label)
	end

	local function attached() return #live_clients() == 2 end
	local function gone() return #vim.lsp.get_clients({ _uninitialized = true }) == 0 end

	idle.setup()
	wait("clients did not attach", attached)

	for _ = 1, 8 do
		vim.wait(100)
		api.nvim_exec_autocmds("FocusGained", {})
		assert(not idle.is_suspended(), "suspended despite activity")
	end
	assert(attached(), "clients lost despite activity")

	wait("did not suspend when idle", idle.is_suspended)
	assert(not vim.lsp.is_enabled("fake_ok") and not vim.lsp.is_enabled("fake_hung"), "configs still enabled")
	assert(vim.lsp.is_enabled("fake_other"), "config without clients was disabled")
	wait("servers still running after suspend", gone)
	assert(forced.fake_ok == 0, "graceful server was force-stopped")
	assert(forced.fake_hung == 1, "hung server was not force-stopped")

	vim.wait(idle.timeout_ms * 2)
	assert(idle.is_suspended() and gone(), "restarted without activity")

	api.nvim_exec_autocmds("FocusGained", {})
	wait("did not resume on focus", attached)
	assert(not idle.is_suspended() and vim.lsp.is_enabled("fake_ok") and vim.lsp.is_enabled("fake_hung"), "configs not re-enabled")
	assert(started.fake_ok == 2 and started.fake_hung == 2, "unexpected server start count " .. vim.inspect(started))

	wait("did not suspend a second time", idle.is_suspended)
	api.nvim_feedkeys("l", "nx", false)
	wait("did not resume on key press while a server was still stopping", attached)
	assert(started.fake_ok == 3 and started.fake_hung == 3, "unexpected server start count " .. vim.inspect(started))
	wait("stale clients remain", function() return #vim.lsp.get_clients({ _uninitialized = true }) == 2 end)
	assert(attached(), "fresh clients were stopped with the stale ones")
	assert(forced.fake_hung == 2, "second hung server was not force-stopped")

	print("PASS: idle suspend, force-stop of hung server, resume on focus and key press")
end

vim.schedule(function()
	local ok, err = xpcall(run, debug.traceback)
	if not ok then
		io.stderr:write(err .. "\n")
		vim.cmd("cq")
	end
	vim.cmd("qa!")
end)
