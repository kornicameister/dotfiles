local function git(directory, ...)
  local command = { 'git', '-C', directory, ... }
  local output = vim.fn.system(command)
  return vim.v.shell_error == 0, vim.trim(output)
end

local function checked_git(directory, ...)
  local ok, output = git(directory, ...)
  assert(ok, output)
  return output
end

local function bootstrap_lazy(commit, branch)
  local plugin = vim.fn.stdpath('data') .. '/lazy/lazy.nvim'
  if not vim.uv.fs_stat(plugin) then
    vim.fn.mkdir(plugin, 'p')
    checked_git(plugin, 'init', '--quiet')
    checked_git(plugin, 'remote', 'add', 'origin', 'https://github.com/folke/lazy.nvim.git')
  end
  assert(checked_git(plugin, 'status', '--porcelain') == '', 'lazy.nvim has local changes')
  if not git(plugin, 'cat-file', '-e', commit .. '^{commit}') then
    checked_git(plugin, 'fetch', '--no-tags', 'origin', commit)
  end
  local remote_branch = "refs/remotes/origin/" .. branch
  checked_git(plugin, "check-ref-format", "refs/heads/" .. branch)
  if not git(plugin, "show-ref", "--verify", "--quiet", remote_branch) then
    checked_git(plugin, "update-ref", remote_branch, commit)
  end
  if not git(plugin, "symbolic-ref", "--quiet", "refs/remotes/origin/HEAD") then
    checked_git(plugin, "symbolic-ref", "refs/remotes/origin/HEAD", remote_branch)
  end
  checked_git(plugin, "checkout", "--quiet", "--detach", commit)
  vim.opt.runtimepath:prepend(plugin)
end

local function restore()
  local checkout = assert(vim.env.KORNIK_SOURCE_CHECKOUT)
  local lockfile = assert(vim.env.KORNIK_LAZY_LOCK)
  local pins = vim.json.decode(table.concat(vim.fn.readfile(lockfile), '\n'))
  local lazy_pin = assert(pins["lazy.nvim"], "lazy-lock.json is missing lazy.nvim")
  assert(lazy_pin.commit:match('^[0-9a-f]+$') and #lazy_pin.commit == 40, 'invalid lazy.nvim commit')

  vim.opt.runtimepath:prepend(checkout)
  bootstrap_lazy(lazy_pin.commit, lazy_pin.branch)
  local lazy = require('lazy')
  local setup = lazy.setup
  lazy.setup = function(spec, options)
    local configuration = spec.spec and spec or (options or {})
    configuration.lockfile = lockfile
    configuration.checker = { enabled = false }
    return setup(spec, configuration)
  end
  -- A pinned Lazy revision runs :helptags for empty doc directories.
  local docs = require("lazy.manage.task.plugin").docs
  local generate_tags = docs.run
  docs.run = function(task)
    local ok, failure = pcall(generate_tags, task)
    if not ok and not tostring(failure):find("Vim:E151: No match:", 1, true) then
      error(failure)
    end
  end
  dofile(checkout .. '/init.lua')
  lazy.setup = setup
  vim.cmd('Lazy! restore')

  local plugin_state = require('lazy.core.plugin')
  for _, plugin in ipairs(lazy.plugins()) do
    assert(not plugin_state.has_errors(plugin), 'Lazy failed to restore ' .. plugin.name)
    if plugin.url and not plugin._.is_local then
      local pin = assert(pins[plugin.name], 'lazy-lock.json is missing ' .. plugin.name)
      local actual = checked_git(plugin.dir, 'rev-parse', 'HEAD')
      assert(actual == pin.commit, string.format('%s resolved %s, expected %s', plugin.name, actual, pin.commit))
    end
  end
end

vim.api.nvim_create_user_command('KornikRestore', function()
  local ok, error_message = xpcall(restore, debug.traceback)
  if not ok then
    vim.api.nvim_err_writeln(error_message)
    vim.cmd('cquit 1')
  end
end, {})
