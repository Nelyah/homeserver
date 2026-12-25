return { -- Many conceal and folding features
	"plasticboy/vim-markdown",
	ft = { "markdown", "pandoc", "vimwiki.markdown" },
	config = function()
		vim.g.vim_markdown_folding_disabled = 1
	end,
}
