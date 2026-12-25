-- Gitsigns - Git information on the sign column
return {
	"lewis6991/gitsigns.nvim",
	event = "VeryLazy",
	init = function()
		vim.api.nvim_create_user_command("Blame", function()
			require("gitsigns").blame()
		end, { desc = "Show Git blame" })
	end,
	dependencies = {
		"nvim-lua/plenary.nvim",
	},
	config = function()
		require("gitsigns").setup({
			on_attach = function(bufnr)
				local gitsigns = require("gitsigns")

				local function map(mode, l, r, opts)
					opts = opts or {}
					opts.buffer = bufnr
					vim.keymap.set(mode, l, r, opts)
				end

				-- Navigation
				map("n", "]c", function()
					if vim.wo.diff then
						vim.cmd.normal({ "]c", bang = true })
					else
						gitsigns.nav_hunk("next")
					end
				end, { desc = "Go to next Git hunk or diff change" })

				map("n", "[c", function()
					if vim.wo.diff then
						vim.cmd.normal({ "[c", bang = true })
					else
						gitsigns.nav_hunk("prev")
					end
				end, { desc = "Go to previous Git hunk or diff change" })

				local gitsign_key_prefix = "<leader>g"

				-- Actions
				map("n", gitsign_key_prefix .. "s", gitsigns.stage_hunk, { desc = "Stage Git hunk" })
				map("n", gitsign_key_prefix .. "r", gitsigns.reset_hunk, { desc = "Reset Git hunk" })
				map("v", gitsign_key_prefix .. "s", function()
					gitsigns.stage_hunk({ vim.fn.line("."), vim.fn.line("v") })
				end, { desc = "Stage selected Git lines" })
				map("v", gitsign_key_prefix .. "r", function()
					gitsigns.reset_hunk({ vim.fn.line("."), vim.fn.line("v") })
				end, { desc = "Reset selected Git lines" })
				map("n", gitsign_key_prefix .. "S", gitsigns.stage_buffer, { desc = "Stage entire buffer" })
				map("n", gitsign_key_prefix .. "u", gitsigns.undo_stage_hunk, { desc = "Undo staging Git hunk" })
				map("n", gitsign_key_prefix .. "R", gitsigns.reset_buffer, { desc = "Reset entire buffer" })
				map("n", gitsign_key_prefix .. "p", gitsigns.preview_hunk, { desc = "Preview Git hunk" })
				map("n", gitsign_key_prefix .. "b", gitsigns.toggle_current_line_blame, { desc = "Toggle current line Git blame" })
				map("n", gitsign_key_prefix .. "d", gitsigns.preview_hunk_inline, { desc = "Preview Git hunk inline" })
				map("n", gitsign_key_prefix .. "D", function()
					gitsigns.diffthis("~")
				end, { desc = "Diff buffer against previous commit" })

				-- Text object
				map({ "o", "x" }, "ih", ":<C-U>Gitsigns select_hunk<CR>", { desc = "Select Git hunk" })
			end,
		})
	end,
}
