-- petal/select.lua — a picker as a quickfix list
-- <CR> picks the cursor row, q/<Esc> or leaving the window cancels
-- opts.multi: <Tab> marks rows and <CR> returns the marked items as a list (just the cursor row if none)

local M = {}

local ok_tn, table_new = pcall(require, "table.new")
local new_tab = ok_tn and table_new or function() return {} end
local ns = vim.api.nvim_create_namespace("petal.select")
local SELECT_DECOR = {}
vim.api.nvim_create_autocmd("BufWipeout", { callback = function(e) SELECT_DECOR[e.buf] = nil end })
vim.api.nvim_set_decoration_provider(ns, {
  on_win = function(_, _, buf, topline, botline)
    local hls = SELECT_DECOR[buf]
    if not hls then return false end
    local lo, hi = 1, #hls
    while lo <= hi do
      local mid = math.floor((lo + hi) / 2)
      if hls[mid][1] < topline then lo = mid + 1 else hi = mid - 1 end
    end
    local opt = { ephemeral = true }
    for i = lo, #hls do
      local h = hls[i]
      if h[1] >= botline + 1 then break end
      opt.end_col, opt.hl_group = h[3], h[4]
      vim.api.nvim_buf_set_extmark(buf, ns, h[1], h[2], opt)
    end
    return false
  end,
})

function M.select(items, opts, on_choice)
  opts = opts or {}
  local fmt = opts.format_item or tostring
  if #items == 0 then return on_choice(nil, nil) end

  -- format_item may return { {text, hl}, ... } chunks: joined for the qf text, colored with extmarks
  local qf, hls, texts = new_tab(#items, 0), new_tab(#items, 0), new_tab(#items, 0)
  local parts = {}
  for i, it in ipairs(items) do
    local v = fmt(it)
    if type(v) == "table" then
      local width, pn = 0, 0
      for _, c in ipairs(v) do
        if c[2] then hls[#hls + 1] = { i - 1, width, width + #c[1], c[2] } end
        pn = pn + 1
        parts[pn] = c[1]
        width = width + #c[1]
      end
      v = table.concat(parts, "", 1, pn)
    end
    qf[i], texts[i] = { text = v }, v
  end
  -- new list (not "r") so :colder gets the previous errors back
  vim.fn.setqflist({}, " ", {
    title = opts.prompt and vim.trim(opts.prompt):gsub(":$", "") or "Select",
    items = qf,
    quickfixtextfunc = function(info)
      if info.start_idx == 1 and info.end_idx == #texts then return texts end
      local out = {}
      for i = info.start_idx, info.end_idx do out[#out + 1] = texts[i] end
      return out
    end,
  })
  local id = vim.fn.getqflist({ id = 0 }).id
  vim.cmd("copen " .. (opts.height or 12))
  local buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  if #hls > 200 then
    SELECT_DECOR[buf] = hls
  else
    SELECT_DECOR[buf] = nil
    local opt = {}
    for _, h in ipairs(hls) do
      opt.end_col, opt.hl_group = h[3], h[4]
      vim.api.nvim_buf_set_extmark(buf, ns, h[1], h[2], opt)
    end
  end

  local marked, mns, mark_ids = {}, vim.api.nvim_create_namespace("petal.select.mark"), {}
  vim.api.nvim_buf_clear_namespace(buf, mns, 0, -1)
  local function draw_mark(i)
    local mid = mark_ids[i]
    mark_ids[i] = vim.api.nvim_buf_set_extmark(buf, mns, i - 1, 0, { id = mid, virt_text_pos = "inline",
      virt_text = { marked[i] and { "[x] ", "Special" } or { "[ ] ", "Comment" } } })
  end
  if opts.multi then for i = 1, #items do draw_mark(i) end end

  local finished = false
  local function finish(idx)
    if finished then return end
    finished = true
    SELECT_DECOR[buf] = nil
    vim.cmd("cclose")
    if not opts.multi then return on_choice(idx and items[idx] or nil, idx) end
    if not idx then return on_choice(nil) end
    local out = {}
    for i, it in ipairs(items) do if marked[i] then out[#out + 1] = it end end
    on_choice(#out > 0 and out or { items[idx] })
  end

  -- the qf buffer outlives this picker: keys only act while this list is current, otherwise as usual
  local function map(key, fn)
    vim.keymap.set("n", key, function()
      if finished or vim.fn.getqflist({ id = 0 }).id ~= id then
        return vim.api.nvim_feedkeys(vim.keycode(key), "n", false)
      end
      fn()
    end, { buffer = buf, nowait = true })
  end
  map("<CR>", function() finish(vim.fn.line(".")) end)
  if opts.multi then
    map("<Tab>", function()
      local l = vim.fn.line(".")
      marked[l] = not marked[l] or nil
      draw_mark(l)
      if l < #items then vim.cmd("normal! j") end
    end)
  end
  for _, l in ipairs({ "q", "<Esc>" }) do map(l, function() finish(nil) end) end
  -- focus lost (mouse click, :wincmd) counts as cancel so the caller is never left hanging
  vim.api.nvim_create_autocmd("WinLeave", { buffer = buf, once = true, callback = function() finish(nil) end })
end

return M
