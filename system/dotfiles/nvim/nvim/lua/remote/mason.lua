local ensure_installed = { "clangd", "lua-language-server", "ty", "rust-analyzer" }

local function install_missing()
	local registry = require("mason-registry")
	local missing = vim.tbl_filter(function(name)
		return not registry.is_installed(name)
	end, ensure_installed)
	if #missing == 0 or #vim.api.nvim_list_uis() == 0 then
		return
	end
	registry.refresh(vim.schedule_wrap(function()
		for _, name in ipairs(missing) do
			local ok, pkg = pcall(registry.get_package, name)
			if not ok then
				vim.notify(("mason: %s is not a known package"):format(name), vim.log.levels.WARN)
			elseif not pkg:is_installing() then
				vim.notify(("mason: installing %s"):format(name))
				pkg:install(
					{},
					vim.schedule_wrap(function(success)
						if success then
							vim.notify(("mason: %s was installed"):format(name))
						else
							vim.notify(("mason: failed to install %s, see :MasonLog"):format(name), vim.log.levels.ERROR)
						end
					end)
				)
			end
		end
	end))
end

return {
	"williamboman/mason.nvim",
	cmd = { "Mason", "MasonInstall", "MasonUninstall", "MasonUninstallAll", "MasonUpdate", "MasonLog" },
	config = function()
		require("mason").setup({
			-- Add installed binaries at the end of the PATH
			-- This is important for binaries that are otherwise available locally
			-- and which versions would be preferred
			PATH = "append",
		})
		install_missing()
	end,
}
