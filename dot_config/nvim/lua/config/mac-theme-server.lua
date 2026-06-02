local uv = vim.uv or vim.loop
local socket_dir = "/tmp/nvim-mac-theme-" .. uv.getuid()
local socket = socket_dir .. "/" .. uv.getpid() .. ".sock"

vim.fn.mkdir(socket_dir, "p", 448)
vim.fn.setfperm(socket_dir, "rwx------")
pcall(vim.fn.delete, socket)

local ok, servername = pcall(vim.fn.serverstart, socket)
if ok and type(servername) == "string" then
  vim.g.mac_theme_servername = servername
end

vim.api.nvim_create_autocmd("VimLeavePre", {
  callback = function()
    pcall(vim.fn.delete, socket)
  end,
})
