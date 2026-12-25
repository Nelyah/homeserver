local actions = {
	p = "pick",
	r = "reword",
	e = "edit",
	s = "squash",
	f = "fixup",
	x = "exec",
	b = "break",
	d = "drop",
	l = "label",
	t = "reset",
	m = "merge",
}
for key, action in pairs(actions) do
	vim.keymap.set("n", "<Leader>" .. key, "ciw" .. action .. "<esc>0", { buffer = true, desc = "Set rebase action to " .. action })
end

for index, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
	local dropped, count = line:gsub("^pick ([a-z0-9]+) (#? ?)drop! ", "drop %1 %2")
	if count > 0 then
		vim.api.nvim_buf_set_lines(0, index - 1, index, false, { dropped })
	end
end
