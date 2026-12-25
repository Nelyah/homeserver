-- NvimTree -- Show files on side window
return {
	"kyazdani42/nvim-tree.lua",
	cmd = "NvimTreeToggle",
	config = function()
		require("nvim-tree").setup({
			on_attach = function(bufnr)
				require("nvim-tree.api").map.on_attach.default(bufnr)
				vim.keymap.del("n", "J", { buffer = bufnr })
				vim.keymap.del("n", "K", { buffer = bufnr })
				vim.keymap.del("n", "<C-e>", { buffer = bufnr })
			end,
			view = {
				width = 40,
			},
		})
	end,
	init = function()
		vim.keymap.set("n", "<leader>n", "<cmd>NvimTreeToggle<CR>", { desc = "Toggle file explorer" })
	end,
	dependencies = { "nvim-tree/nvim-web-devicons" },
}
