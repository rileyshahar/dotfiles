-- Converts rich text to Markdown and back with pandoc.
--
-- Quoted messages, tables, and web images don't survive Markdown well, so they
-- appear as markers like ⟦quote 1⟧ and come back exactly as they were.
local M = {}

local here = debug.getinfo(1, "S").source:match("^@(.*/)")
local markdown = "commonmark+strikeout+pipe_tables+autolink_bare_uris"

M.pandoc = "/opt/homebrew/bin/pandoc"

local function quote(s)
	return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function convert(input, from, to, filter, wrap)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	file:write(input)
	file:close()
	local pipe = assert(io.popen(table.concat({
		quote(M.pandoc),
		"--from=" .. from,
		"--to=" .. to,
		"--wrap=" .. wrap,
		"--lua-filter=" .. quote(here .. filter),
		quote(path),
	}, " ")))
	local output = pipe:read("a")
	local ok = pipe:close()
	os.remove(path)
	if not ok then
		error("pandoc failed", 0)
	end
	return output
end

-- Where the element opened by the tag ending at `from` ends.
local function elementEnd(lower, name, from)
	local depth, position = 1, from + 1
	while depth > 0 do
		local start, stop, slash = lower:find("<(/?)" .. name .. "%f[^%w][^>]*>", position)
		if not start then
			return #lower
		end
		depth = depth + (slash == "" and 1 or -1)
		position = stop + 1
	end
	return position - 1
end

local function stashElements(html, stash, name, label, wanted)
	local out, position = {}, 1
	local lower = html:lower()
	while true do
		local start, stop = lower:find("<" .. name .. "%f[^%w][^>]*>", position)
		if not start then
			break
		end
		if wanted and not wanted(lower:sub(start, stop)) then
			table.insert(out, html:sub(position, stop))
		else
			if name ~= "img" then
				stop = elementEnd(lower, name, stop)
			end
			table.insert(stash, html:sub(start, stop))
			local marker = string.format("⟦%s %d⟧", label, #stash)
			table.insert(out, html:sub(position, start - 1))
			table.insert(out, name == "img" and marker or "<p>" .. marker .. "</p>")
		end
		position = stop + 1
	end
	table.insert(out, html:sub(position))
	return table.concat(out)
end

-- Whether it holds images or attachments that live inside the message. Those
-- can't be pasted back from HTML.
function M.hasEmbedded(html)
	local lower = html:lower()
	if lower:find("<attachment%f[^%w]") or lower:find("<object%f[^%w]") then
		return true
	end
	for tag in lower:gmatch("<img%f[^%w][^>]*>") do
		local src = tag:match("%ssrc%s*=%s*[\"']?([^\"'%s>]*)") or ""
		if not (src:find("^https?:") or src:find("^data:")) then
			return true
		end
	end
	return false
end

-- Tags that pandoc would strip of their CSS. to_markdown.lua reads them back.
local formatting = { "b", "strong", "i", "em", "u", "s", "strike", "del", "font" }

-- The font that the text is set in, as CSS.
local function fontOf(html)
	for tag in html:gmatch("<%a[^>]*>") do
		local style = tag:match('%sstyle%s*=%s*"([^"]*)"')
		if not style then
			style = (tag:match("%sstyle%s*=%s*'([^']*)'") or ""):gsub('"', "&quot;")
		end
		-- Entities such as &quot; end in the character that separates properties.
		style = ";" .. style:gsub("&quot;", "'")
		local family = style:match(";%s*font%-family%s*:%s*([^;]+)")
		local size = style:match(";%s*font%-size%s*:%s*([^;]+)")
		if family then
			return "font-family: " .. family .. (size and "; font-size: " .. size or "")
		end
	end
end

-- Returns the Markdown, the stash that toHtml needs to undo it, and the text's font
-- if it says.
function M.toMarkdown(html)
	local stash = {}
	html = stashElements(html, stash, "blockquote", "quote", function(tag)
		return tag:find("type%s*=%s*[\"']?cite")
	end)
	html = stashElements(html, stash, "table", "table")
	html = stashElements(html, stash, "img", "image")
	local font = fontOf(html)
	-- Markdown can't hold a space at either end, but one matters when the text is part
	-- of a line.
	local visible = html:gsub("<[^>]*>", ""):gsub("&nbsp;", " "):gsub("\u{a0}", " ")
	stash.before = visible:find("^ ") and "&nbsp;" or ""
	stash.after = visible:find(" $") and "&nbsp;" or ""
	for _, tag in ipairs(formatting) do
		local pattern = tag:gsub("%a", function(c)
			return "[" .. c .. c:upper() .. "]"
		end)
		html = html:gsub("<" .. pattern .. "(%f[%s>][^>]*)>", '<span data-tag="' .. tag .. '"%1>')
			:gsub("</" .. pattern .. ">", "</span>")
	end
	html = html:gsub("<[pP]%f[^%w][^>]*>", '<div class="paragraph">'):gsub("</[pP]>", "</div>")
	local text = convert(html, "html", markdown, "to_markdown.lua", "preserve")
	return (text:gsub("\n+$", "")), stash, font
end

-- Pasted HTML that doesn't name a font gets the browser engine's, not the message's.
function M.toHtml(text, stash, font)
	local html = convert(text, markdown, "html", "from_markdown.lua", "none")
	html = html:gsub("<div>\n", "<div>"):gsub("\n</div>", "</div>"):gsub("<br />\n", "<br>")
	-- The tags Mail itself uses
	for from, to in pairs({ strong = "b", em = "i", del = "s" }) do
		html = html:gsub("<" .. from .. ">", "<" .. to .. ">"):gsub("</" .. from .. ">", "</" .. to .. ">")
	end
	html = html:gsub("\n+$", "")
	local style = font:gsub("%%", "%%%%")
	html = html:gsub('^<span class="inline">(.*)</span>$', function(content)
		return '<span style="' .. font .. '">' .. (stash.before or "") .. content .. (stash.after or "") .. "</span>"
	end)
		:gsub("<div>", '<div style="' .. style .. '">')
		:gsub("<([uo]l)([^>]*)>", '<%1%2 style="' .. style .. '">')
		:gsub("<(h%d)>", '<%1 style="' .. style:match("^[^;]*") .. '">')
	html = html:gsub("⟦%a+ (%d+)⟧", function(n)
		return stash[tonumber(n)]
	end)
	return '<meta charset="utf-8">' .. html
end

return M
