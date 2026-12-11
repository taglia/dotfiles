# Keep edited text from outliving the Neovim session.
#
# Persistent undo is off by default and opt-in per file. An undo file holds
# the full text of every edit, so a global `undofile` left plaintext copies
# of anything edited in Neovim, including secrets opened through
# `agenix -e` (their temporary paths got undo files of their own):
#
#   :UndoPersist  keep undo history for the current file across sessions
#                 (written on the next :w); remembered in
#                 stdpath("state")/undo-allow, one resolved path per line.
#   :UndoForget   stop doing so, and delete the file's existing undo file.
#
# Paths are classified when a buffer is read (after resolving symlinks):
#
#   secret     *.age files, agenix's runtime and consumer directories,
#              ~/.ssh, ~/.gnupg and ~/.config/age.
#   temporary  temporary directories, where agenix and other tools put
#              decrypted copies for editing.
#
# Both are sensitive: opt-in is refused for them, and the check is repeated
# on every read, so a listed path that later becomes sensitive (e.g. through
# a symlink) still gets no undo file. Opening a sensitive file also stops
# the session from writing ShaDa (registers, command and search history) on
# exit. Opening a secret file additionally keeps yanks out of the system
# clipboard for the rest of the session; pasting from the terminal still
# works.
{
  opts.undofile = false;

  extraConfigLua = ''
    do
      local list_path = vim.fn.stdpath("state") .. "/undo-allow"
      local home = vim.uv.os_homedir()

      local function realpath(path)
        return vim.uv.fs_realpath(path) or vim.fn.fnamemodify(path, ":p")
      end

      local secret_prefixes = {
        home .. "/.ssh/",
        home .. "/.gnupg/",
        home .. "/.config/age/",
        home .. "/.local/share/agenix/",
        home .. "/.local/share/agenix.d/",
      }
      local temporary_prefixes = {
        "/tmp/",
        "/private/tmp/",
        "/var/folders/",
        "/private/var/folders/",
        "/run/user/",
        "/dev/shm/",
      }
      if vim.env.TMPDIR and vim.env.TMPDIR ~= "" then
        local tmp = realpath(vim.env.TMPDIR):gsub("/*$", "/")
        table.insert(temporary_prefixes, tmp)
      end

      local function has_prefix(path, prefixes)
        for _, prefix in ipairs(prefixes) do
          if path:sub(1, #prefix) == prefix then
            return true
          end
        end
        return false
      end

      local function is_secret(path)
        return path:match("%.age$") ~= nil
          or path:match("/agenix/") ~= nil
          or path:match("/agenix%.d/") ~= nil
          or has_prefix(path, secret_prefixes)
      end

      local function is_sensitive(path)
        return is_secret(path) or has_prefix(path, temporary_prefixes)
      end

      local function read_list()
        local set = {}
        if vim.uv.fs_stat(list_path) then
          for _, line in ipairs(vim.fn.readfile(list_path)) do
            if line ~= "" then
              set[line] = true
            end
          end
        end
        return set
      end

      local function write_list(set)
        local paths = vim.tbl_keys(set)
        table.sort(paths)
        vim.fn.writefile(paths, list_path)
      end

      local function current_file()
        local name = vim.api.nvim_buf_get_name(0)
        if name == "" or vim.bo.buftype ~= "" then
          return nil
        end
        return realpath(name)
      end

      vim.api.nvim_create_autocmd("BufReadPre", {
        group = vim.api.nvim_create_augroup("undo_allowlist", { clear = true }),
        callback = function(args)
          local path = realpath(args.match)
          if is_secret(path) then
            vim.o.clipboard = ""
          end
          if is_sensitive(path) then
            vim.o.shada = ""
          elseif read_list()[path] then
            vim.bo[args.buf].undofile = true
          end
        end,
      })

      vim.api.nvim_create_user_command("UndoPersist", function()
        local path = current_file()
        if not path then
          return vim.notify("UndoPersist: not a file buffer", vim.log.levels.WARN)
        end
        if is_sensitive(path) then
          return vim.notify("UndoPersist: refused for sensitive path " .. path, vim.log.levels.ERROR)
        end
        local set = read_list()
        set[path] = true
        write_list(set)
        vim.bo.undofile = true
        vim.notify("Persistent undo on for " .. path .. " (saved on the next write)")
      end, { desc = "Keep undo history for this file across sessions" })

      vim.api.nvim_create_user_command("UndoForget", function()
        local path = current_file()
        if not path then
          return vim.notify("UndoForget: not a file buffer", vim.log.levels.WARN)
        end
        local set = read_list()
        set[path] = nil
        write_list(set)
        vim.bo.undofile = false
        local undo = vim.fn.undofile(path)
        if undo ~= "" and vim.uv.fs_stat(undo) then
          os.remove(undo)
        end
        vim.notify("Persistent undo off for " .. path .. "; its undo file is deleted")
      end, { desc = "Stop keeping undo history for this file and delete it" })
    end
  '';
}
