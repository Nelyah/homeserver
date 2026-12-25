return {
	{ "core.large_file", virtual = true, main = "core.large_file", lazy = false, priority = 100, config = true },
	{ "core.soundhound", virtual = true, main = "core.soundhound", lazy = false, config = true },
	{ "core.readline", virtual = true, main = "core.readline", event = "CmdlineEnter", config = true },
	{ "core.lsp", virtual = true, main = "core.lsp", event = { "BufReadPre", "BufNewFile" }, dependencies = { "williamboman/mason.nvim" }, config = true },
	{ "core.input", virtual = true, main = "core.input", event = "VeryLazy", config = true },
	{ "core.conflict_markers", virtual = true, main = "core.conflict_markers", event = "VeryLazy", config = true },
	{ "core.quickfix_preview", virtual = true, main = "core.quickfix_preview", ft = "qf", config = true },
	{ "core.mail", virtual = true, main = "core.mail", ft = "mail", config = true },
}
