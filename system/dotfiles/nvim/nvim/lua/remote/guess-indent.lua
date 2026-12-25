-- Not loading as Lazy because it doesn't work
return {
	"nmac427/guess-indent.nvim",
	config = function()
		require("guess-indent").setup({})
	end,
}
