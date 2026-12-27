-- Pandoc filter: Markdown -> HTML laid out the way Mail lays it out, with a <div>
-- for each paragraph and <div><br></div> for each blank line.

local function html(text)
	return pandoc.RawBlock("html", text)
end

local isList = { BulletList = true, OrderedList = true }

local function spaced(blocks)
	local out = pandoc.Blocks({})
	for i, block in ipairs(blocks) do
		-- Lists sit directly under the line that introduces them.
		if i > 1 and not (isList[block.t] and blocks[i - 1].t == "Para") then
			out:insert(html("<div><br></div>"))
		end
		if block.t == "Para" then
			out:insert(pandoc.Div(pandoc.Plain(block.content)))
		elseif block.t == "BlockQuote" then
			out:insert(html('<blockquote type="cite">'))
			out:extend(spaced(block.content))
			out:insert(html("</blockquote>"))
		else
			out:insert(block)
		end
	end
	return out
end

function Pandoc(doc)
	-- A lone paragraph goes in without a <div>, so that it stays on the same line
	-- when it replaces part of one. rich.lua looks for the class.
	if #doc.blocks == 1 and doc.blocks[1].t == "Para" then
		return pandoc.Pandoc({ pandoc.Plain({ pandoc.Span(doc.blocks[1].content, { class = "inline" }) }) })
	end
	return pandoc.Pandoc(spaced(doc.blocks))
end
