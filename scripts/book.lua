-- Assemble one language's GitBook (SUMMARY.md order) into a single pandoc document.
-- Usage: pandoc lua scripts/book.lua <lang-dir> <output.json>
local lang_dir, out = arg[1], arg[2]
local path = pandoc.path

local function read_file(p)
  local f = assert(io.open(p, 'rb'))
  local s = f:read('a')
  f:close()
  return (s:gsub('^\239\187\191', ''):gsub('\r\n', '\n'))
end

-- Collect files from SUMMARY.md with their nesting level.
local entries, indents = {}, {}
for line in read_file(path.join{lang_dir, 'SUMMARY.md'}):gmatch('[^\n]+') do
  local indent, file = line:match('^(%s*)%*%s*%[.-%]%((.-%.md)%)')
  if file then
    local n = #indent
    while #indents > 0 and indents[#indents] >= n do table.remove(indents) end
    table.insert(indents, n)
    table.insert(entries, { file = file, level = #indents - 1 })
  end
end

local function anchor(rel)
  return 'file-' .. path.normalize(rel):gsub('\\', '/'):gsub('%.md$', ''):gsub('[^%w]+', '-')
end

-- Turn hint markers into raw HTML so they survive the gfm reader.
local function prepare(text)
  text = text:gsub("{%%%s*hint%s+style%s*=%s*['\"](%w+)['\"]%s*%%}", '\n<div class="hint %1">\n')
  text = text:gsub('{%%%s*endhint%s*%%}', '\n</div>\n')
  return text
end

-- Wrap blocks between <div class="hint x"> and </div> raw blocks into a Div.
local function group_hints(blocks)
  local result, current = pandoc.Blocks{}, nil
  for _, b in ipairs(blocks) do
    local open = b.t == 'RawBlock' and b.text:match('^<div class="hint (%w+)">%s*$')
    if open then
      current = pandoc.Div({}, pandoc.Attr('', { 'hint', open }))
    elseif current and b.t == 'RawBlock' and b.text:match('^</div>%s*$') then
      result:insert(current)
      current = nil
    elseif current then
      if b.t == 'Header' then
        current.content:insert(pandoc.Para{ pandoc.Strong(b.content) })
      else
        current.content:insert(b)
      end
    else
      result:insert(b)
    end
  end
  if current then result:insert(current) end
  return result
end

local all = pandoc.Blocks{}
for _, e in ipairs(entries) do
  local file_dir = path.directory(e.file)
  local doc = pandoc.read(prepare(read_file(path.join{lang_dir, e.file})), 'gfm')
  doc.blocks = group_hints(doc.blocks)
  doc = doc:walk{
    Header = function(h)
      h.level = math.min(h.level + e.level, 6)
      return h
    end,
    Image = function(img)
      local src = img.src
      if not src:match('^%a+:') then
        if src:sub(1, 1) == '/' then
          src = src:sub(2)
        else
          src = path.normalize(path.join{file_dir, src})
        end
        img.src = path.join{lang_dir, src}:gsub('\\', '/')
      end
      return img
    end,
    Link = function(l)
      local target, frag = l.target:match('^([^#]-%.md)(#?.*)$')
      if target and not l.target:match('^%a+:') then
        local rel = target:sub(1, 1) == '/' and target:sub(2) or path.join{file_dir, target}
        l.target = '#' .. anchor(rel)
      end
      return l
    end,
  }
  -- Give the first heading of each file the id used by cross-file links.
  for i, b in ipairs(doc.blocks) do
    if b.t == 'Header' then
      b.identifier = anchor(e.file)
      break
    end
  end
  all:extend(doc.blocks)
end

local f = assert(io.open(out, 'wb'))
f:write(pandoc.write(pandoc.Pandoc(all), 'json'))
f:close()
print(('%s: %d files'):format(lang_dir, #entries))
