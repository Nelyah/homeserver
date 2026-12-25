return { -- Autoformat
	"stevearc/conform.nvim",
	event = "VeryLazy",
	keys = {
		{
			"gF",
			function()
				require("conform").format({ async = true, lsp_format = "fallback" })
			end,
			mode = "",
			desc = "[F]ormat buffer",
		},
	},
	opts = {
		notify_on_error = false,
		formatters_by_ft = {
			lua = { "stylua" },
			-- Conform can also run multiple formatters sequentially
			python = function(bufnr)
				if require("conform").get_formatter_info("ruff_format", bufnr).available then
					return { "ruff_format" }
				else
					return { "isort", "black" }
				end
			end,

			sh = { "shfmt" },

			javascript = { "prettierd", "prettier", stop_after_first = true },
			cpp = { "clang-format" },
			go = { "golines" },
			json = { "jq" },
			cmake = { "gersemi" },
		},
	},
}
