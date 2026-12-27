-- Pandoc filter: HTML as Mail writes it -> tidy Markdown.
--
-- Mail makes every line a <div> and a blank line <div><br></div>, so runs of
-- lines become one paragraph with hard breaks, and blank lines split paragraphs.
--
-- It also nests and splits formatting tags freely, and sets some formats with CSS.
-- So we work out which formats apply to each word, then build the tags afresh.

local markdown = "commonmark+strikeout+pipe_tables+autolink_bare_uris"

-- Formats -----------------------------------------------------------------------

local formats = { "bold", "italic", "strike", "underline" }

local constructors = {
	bold = pandoc.Strong,
	italic = pandoc.Emph,
	strike = pandoc.Strikeout,
	underline = pandoc.Underline,
}

local nodeFormats = { Strong = "bold", Emph = "italic", Strikeout = "strike", Underline = "underline" }

local tagFormats = {
	b = "bold",
	strong = "bold",
	i = "italic",
	em = "italic",
	s = "strike",
	strike = "strike",
	del = "strike",
	u = "underline",
}

local function with(format, name, value)
	local out = {}
	for k, v in pairs(format) do
		out[k] = v
	end
	out[name] = value or nil
	return out
end

-- The formats inside an element: its tag's, then whatever its CSS says. rich.lua
-- turns formatting tags into <span data-tag="...">, because pandoc would otherwise
-- lose their CSS.
local function inside(el, format)
	local tag = tagFormats[el.attributes.tag or ""]
	if tag then
		format = with(format, tag, true)
	end
	local style = ";" .. (el.attributes.style or ""):lower()
	local function property(name)
		return style:match("[;%s]" .. name .. "%s*:%s*([^;]+)")
	end
	local weight = property("font%-weight")
	if weight then
		format = with(format, "bold", weight:match("^bold") ~= nil or (tonumber(weight:match("^%d+")) or 0) >= 600)
	end
	local slant = property("font%-style")
	if slant then
		format = with(format, "italic", slant:match("^italic") ~= nil or slant:match("^oblique") ~= nil)
	end
	-- Unlike the others, a decoration can't be turned off from inside.
	local decoration = (property("text%-decoration") or "") .. " " .. (property("text%-decoration%-line") or "")
	if decoration:match("underline") then
		format = with(format, "underline", true)
	end
	if decoration:match("line%-through") then
		format = with(format, "strike", true)
	end
	return format
end

-- Runs --------------------------------------------------------------------------

-- Lists each word, space, link, and so on with its formats.
local function toRuns(inlines, format, runs)
	for _, inline in ipairs(inlines) do
		local tag = inline.t == "RawInline" and inline.text:match("^</?(%a+)>$")
		if tag and tagFormats[tag] then
			format = with(format, tagFormats[tag], not inline.text:find("^</"))
		elseif inline.t == "Span" then
			toRuns(inline.content, inside(inline, format), runs)
		elseif nodeFormats[inline.t] then
			toRuns(inline.content, with(format, nodeFormats[inline.t], true), runs)
		elseif inline.t == "Link" then
			local content = toRuns(inline.content, format, {})
			-- The link takes the formats that all of its text has.
			local shared = {}
			for _, name in ipairs(formats) do
				shared[name] = #content > 0 or nil
				for _, run in ipairs(content) do
					shared[name] = shared[name] and run.format[name]
				end
			end
			for _, run in ipairs(content) do
				for name in pairs(shared) do
					run.format = with(run.format, name, false)
				end
			end
			table.insert(runs, { inline = inline, content = content, format = shared })
		else
			table.insert(runs, { inline = inline, format = format })
		end
	end
	return runs
end

local isGap = { Space = true, SoftBreak = true, LineBreak = true }

-- Gives a space only the formats of the text on both sides, since Markdown can't
-- start or end formatting with a space.
local function trimFormats(runs)
	for i, run in ipairs(runs) do
		if run.content then
			trimFormats(run.content)
		end
		if isGap[run.inline.t] then
			local before, after = i - 1, i + 1
			while runs[before] and isGap[runs[before].inline.t] do
				before = before - 1
			end
			while runs[after] and isGap[runs[after].inline.t] do
				after = after + 1
			end
			local format = {}
			for _, name in ipairs(formats) do
				format[name] = runs[before]
					and runs[after]
					and runs[before].format[name]
					and runs[after].format[name]
			end
			run.format = format
		end
	end
	return runs
end

local function describe(runs)
	local out = {}
	for _, run in ipairs(runs) do
		local names = {}
		for _, name in ipairs(formats) do
			table.insert(names, run.format[name] and name or "")
		end
		local inline = run.inline
		local text = run.content and "[" .. describe(run.content) .. "](" .. inline.target .. ")"
			or inline.t .. (inline.text or "")
		-- Pandoc splits words wherever a tag was, so compare character by character.
		if inline.t == "Str" then
			for _, code in utf8.codes(text:sub(4)) do
				table.insert(out, table.concat(names, ",") .. ":" .. utf8.char(code))
			end
		else
			table.insert(out, table.concat(names, ",") .. ":" .. text)
		end
	end
	return table.concat(out, "\n")
end

-- Nests the formats, outermost first by how far each one reaches. `html` names the
-- formats to write as HTML tags instead of Markdown.
local function build(runs, html, first, last, open)
	local out = pandoc.Inlines({})
	local i = first
	while i <= last do
		local best, reach = nil, i - 1
		for _, name in ipairs(formats) do
			if not open[name] and runs[i].format[name] then
				local stop = i
				while stop < last and runs[stop + 1].format[name] do
					stop = stop + 1
				end
				if stop > reach then
					best, reach = name, stop
				end
			end
		end
		if best then
			local content = build(runs, html, i, reach, with(open, best, true))
			if html[best] then
				out:insert(pandoc.RawInline("html", "<" .. html[best] .. ">"))
				out:extend(content)
				out:insert(pandoc.RawInline("html", "</" .. html[best] .. ">"))
			else
				out:insert(constructors[best](content))
			end
			i = reach + 1
		else
			local run = runs[i]
			if run.content then
				out:insert(pandoc.Link(build(run.content, html, 1, #run.content, {}), run.inline.target, run.inline.title))
			elseif run.inline.t == "LineBreak" then
				-- A visible backslash, rather than two trailing spaces.
				out:extend({ pandoc.RawInline("html", "\\"), pandoc.SoftBreak() })
			else
				out:insert(run.inline)
			end
			i = i + 1
		end
	end
	return out
end

-- Some combinations are ambiguous in Markdown, such as a bold italic letter in the
-- middle of a word. Use HTML tags for those.
local attempts = {
	{ underline = "u" },
	{ underline = "u", italic = "i" },
	{ underline = "u", bold = "b" },
	{ underline = "u", italic = "i", bold = "b" },
	{ underline = "u", italic = "i", bold = "b", strike = "s" },
}

local function tidy(inlines)
	local runs = toRuns(inlines, {}, {})
	-- Spaces at either end are invisible, but would confuse pandoc's escaping.
	while runs[1] and isGap[runs[1].inline.t] do
		table.remove(runs, 1)
	end
	while runs[1] and isGap[runs[#runs].inline.t] do
		table.remove(runs)
	end
	trimFormats(runs)
	local wanted = describe(runs)
	local out
	for _, html in ipairs(attempts) do
		out = build(runs, html, 1, #runs, {})
		local text = pandoc.write(pandoc.Pandoc({ pandoc.Para(out) }), markdown, { wrap_text = "preserve" })
		local block = pandoc.read(text, markdown).blocks[1]
		if block and block.t == "Para" and describe(trimFormats(toRuns(block.content, {}, {}))) == wanted then
			break
		end
	end
	return out
end

-- Blocks ------------------------------------------------------------------------

-- Splits inlines at blank lines, dropping breaks at the start and end of each part.
local function paragraphs(inlines)
	local parts, current, breaks = {}, pandoc.Inlines({}), 0
	for _, inline in ipairs(inlines) do
		if inline.t == "LineBreak" then
			breaks = breaks + 1
		elseif not (inline.t == "Space" and (breaks > 0 or #current == 0)) then
			if #current > 0 and breaks > 1 then
				table.insert(parts, pandoc.Para(tidy(current)))
				current = pandoc.Inlines({})
			elseif #current > 0 and breaks == 1 then
				current:insert(pandoc.LineBreak())
			end
			breaks = 0
			current:insert(inline)
		end
	end
	if #current > 0 then
		table.insert(parts, pandoc.Para(tidy(current)))
	end
	return parts
end

-- rich.lua marks real <p> paragraphs as <div class="paragraph">. Any other text,
-- whether or not pandoc calls it a paragraph, is just a line.
local function joinLines(blocks)
	local out, lines = pandoc.Blocks({}), pandoc.Inlines({})
	local function flush()
		out:extend(paragraphs(lines))
		lines = pandoc.Inlines({})
	end
	local function add(block, format)
		if block.t == "Div" then
			format = inside(block, format)
			local paragraph = block.classes:includes("paragraph")
			if paragraph then
				flush()
			end
			for _, child in ipairs(block.content) do
				add(child, format)
			end
			if paragraph then
				flush()
			end
		elseif block.t == "Plain" or block.t == "Para" then
			-- A break that ends a line's <div> is invisible, unless it is all there is.
			local content = block.content
			if #content > 1 and content[#content].t == "LineBreak" then
				content:remove()
			end
			if #lines > 0 then
				lines:insert(pandoc.LineBreak())
			end
			for _, name in ipairs(formats) do
				if format[name] then
					content = pandoc.Inlines({ constructors[name](content) })
				end
			end
			lines:extend(content)
		else
			flush()
			if block.t == "BlockQuote" then
				block.content = joinLines(block.content)
			elseif block.t == "BulletList" or block.t == "OrderedList" then
				local items = {}
				for i, item in ipairs(block.content) do
					item = joinLines(item)
					-- Keep the list tight.
					if item[1] and item[1].t == "Para" and not (item[2] and item[2].t == "Para") then
						item[1] = pandoc.Plain(item[1].content)
					end
					items[i] = item
				end
				block.content = items
			end
			out:insert(block)
		end
	end
	for _, block in ipairs(blocks) do
		add(block, {})
	end
	flush()
	return out
end

return {
	{
		Str = function(str)
			if str.text:find("\u{a0}") then
				local out = pandoc.Inlines({})
				for space, word in str.text:gsub("\u{a0}", " "):gmatch("( *)([^ ]*)") do
					if space ~= "" then
						out:insert(pandoc.Space())
					end
					if word ~= "" then
						out:insert(pandoc.Str(word))
					end
				end
				return out
			end
		end,
		SoftBreak = function()
			return pandoc.Space()
		end,
		Header = function(header)
			return pandoc.Header(header.level, header.content)
		end,
		Code = function(code)
			return pandoc.Code(code.text)
		end,
		CodeBlock = function(code)
			return pandoc.CodeBlock(code.text)
		end,
	},
	{
		Pandoc = function(doc)
			return pandoc.Pandoc(joinLines(doc.blocks))
		end,
	},
}
