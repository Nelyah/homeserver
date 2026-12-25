local fn = vim.fn

local M = {}

-- Go to the pattern if exists, else adds it on the first line
local mailJumpToField = function(field)
    local line_pattern = fn.search("^" .. field .. ":", "cnw")

    if line_pattern == 0 then
        fn.append(0, field .. ":")
        vim.api.nvim_win_set_cursor(0, { 1, #field })
    else
        vim.api.nvim_win_set_cursor(0, { line_pattern, 0 })
    end
end

function M.setup()
    vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("mail_autocmd", { clear = true }),
        pattern = "mail",
        callback = function(args)
            vim.keymap.set("n", "<Leader>gt", function()
                mailJumpToField("To")
            end, { buffer = args.buf, desc = "Jump to or add To header" })
            vim.keymap.set("n", "<Leader>gb", function()
                mailJumpToField("Bcc")
            end, { buffer = args.buf, desc = "Jump to or add Bcc header" })
            vim.keymap.set("n", "<Leader>gc", function()
                mailJumpToField("Cc")
            end, { buffer = args.buf, desc = "Jump to or add Cc header" })
            vim.keymap.set("n", "<Leader>gs", function()
                mailJumpToField("Subject")
            end, { buffer = args.buf, desc = "Jump to or add Subject header" })
        end,
    })
end

return M
