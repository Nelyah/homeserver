-- DiffView
return {
	cmd = {
		"DiffviewFileHistory",
		"DiffviewToggleFiles",
		"DiffviewFocusFiles",
		"DiffviewRefresh",
		"DiffviewClose",
		"DiffviewOpen",
		"DiffviewLog",
	},
	"sindrets/diffview.nvim",
	init = function()
		vim.keymap.set("n", "<leader>gt", function()
			if next(require("diffview.lib").views) == nil then
				print("open")
				vim.cmd.DiffviewOpen()
			else
				print("close")
				vim.cmd.DiffviewClose()
			end
		end, { desc = "Toggle Git diff view" })
	end,
	config = function()
		local commit_files = require("remote.diffview.commit_files")

		require("diffview").setup({
			enhanced_diff_hl = true,
			file_panel = {
				win_config = {
					width = 50,
				},
			},
			file_history_panel = {
				win_config = {
					height = 16,
				},
			},
			keymaps = {
				file_panel = {
					{ "n", "<leader>w", "<Cmd>vertical resize 80<CR>", { desc = "Widen the file panel" } },
					{ "n", "<leader>W", "<Cmd>vertical resize 50<CR>", { desc = "Reset the file panel width" } },
				},
				file_history_panel = {
					{ "n", "<cr>", commit_files.select_commit, { desc = "Show the commit's files in the sidebar" } },
					{ "n", "o", commit_files.select_commit, { desc = "Show the commit's files in the sidebar" } },
					{ "n", "l", commit_files.select_commit, { desc = "Show the commit's files in the sidebar" } },
					{ "n", "<2-LeftMouse>", commit_files.select_commit, { desc = "Show the commit's files in the sidebar" } },
				},
			},
			hooks = {
				view_opened = commit_files.attach,
				view_closed = commit_files.detach,
				diff_buf_win_enter = function(_, winid, ctx)
					if not ctx or not tostring(ctx.layout_name or ""):find("^diff2") then
						return
					end
					local winhl
					if ctx.symbol == "a" then
						winhl = table.concat({
							"DiffAdd:DiffviewDiffAddAsDelete",
							"DiffDelete:DiffviewDiffDeleteDim",
							"DiffChange:DiffviewDiffAddAsDelete",
							"DiffText:DiffviewDiffDeleteWord",
						}, ",")
					else
						winhl = table.concat({
							"DiffDelete:DiffviewDiffDeleteDim",
							"DiffAdd:DiffviewDiffAdd",
							"DiffChange:DiffviewDiffAdd",
							"DiffText:DiffviewDiffAddWord",
						}, ",")
					end
					vim.api.nvim_set_option_value("winhl", winhl, { win = winid })
				end,
			},
		})
	end,
}
