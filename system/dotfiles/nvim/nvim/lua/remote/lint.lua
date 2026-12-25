return { -- Linting
	"mfussenegger/nvim-lint",
	event = { "BufReadPre", "BufNewFile" },
	config = function()
		local lint = require("lint")

		lint.base_linters_by_ft = {
			markdown = { "markdownlint" },
			python = { "mypy", "ruff" },
			json = { "jsonlint" },
			sh = { "shellcheck" },
		}

		-- Only load available linters and provide a utility command
		-- to install them
		local base_linters_by_ft = lint.base_linters_by_ft
		local missing_linters = {}
		lint.linters_by_ft = {}
		for filetype, linters in pairs(base_linters_by_ft) do
			local new_linters = {}
			for _, linter in ipairs(linters) do
				if vim.fn.executable(linter) == 1 then
					table.insert(new_linters, linter)
				else
					table.insert(missing_linters, linter)
				end
			end
			lint.linters_by_ft[filetype] = new_linters
		end
		vim.api.nvim_create_user_command("InstallLinters", function()
			vim.cmd.MasonInstall({ args = missing_linters })
			lint.linters_by_ft = base_linters_by_ft
		end, {})

		vim.list_extend(lint.linters.ruff.args, { "-v" })
		if os.getenv("VIRTUAL_ENV") then
			vim.list_extend(
				lint.linters.mypy.args,
				{ "--python-executable", os.getenv("VIRTUAL_ENV") .. "/bin/python3" }
			)
		end

		local lint_augroup = vim.api.nvim_create_augroup("lint", { clear = true })
		vim.api.nvim_create_autocmd({ "BufEnter", "BufWritePost", "InsertLeave" }, {
			group = lint_augroup,
			callback = function()
				require("lint").try_lint()
			end,
		})
	end,
}
