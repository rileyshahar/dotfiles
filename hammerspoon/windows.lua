require("hs.window")

-- config
hs.window.animationDuration = 0

local function focusNextVisibleWindow()
	local current = hs.window.focusedWindow()

	local wins = hs.window.orderedWindows()

	if #wins == 0 then
		return
	end

	for i, win in ipairs(wins) do
		if current and win:id() == current:id() then
			local nextIndex = i + 1

			if nextIndex > #wins then
				nextIndex = 1
			end

			wins[nextIndex]:focus()

			return
		end
	end

	wins[1]:focus()
end

local function focusScreen(getTarget)
	local current = hs.window.focusedWindow()
	local screen = current and current:screen() or hs.mouse.getCurrentScreen()
	local target = getTarget(screen)
	if not target then
		return
	end -- no monitor in that direction

	-- orderedWindows() is front-to-back, so the first match is the topmost
	for _, w in ipairs(hs.window.orderedWindows()) do
		if w:screen():id() == target:id() and w:isStandard() and w:isVisible() then
			w:focus()
			hs.mouse.absolutePosition(w:frame().center)
			return
		end
	end

	-- Empty screen: just move the pointer there
	hs.mouse.absolutePosition(target:frame().center)
end

local hyper = { "ctrl", "alt", "cmd" }

hs.hotkey.bind(hyper, "h", function()
	focusScreen(function(s)
		return s:toWest()
	end)
end)

hs.hotkey.bind(hyper, "l", function()
	focusScreen(function(s)
		return s:toEast()
	end)
end)

hs.hotkey.bind("alt", "l", focusNextVisibleWindow)
hs.hotkey.bind("alt", "h", focusNextVisibleWindow)

-- config
local function frontmostWindow()
	return hs.window.frontmostWindow() or hs.window.focusedWindow()
end

function fullscreenFrontmost()
	local w = frontmostWindow()
	if w then
		w:setFullScreen(true)
	end
end

function sendToBack()
	local w = frontmostWindow()
	if not w then
		return
	end
	w:sendToBack()
end

hs.hotkey.bind({ "alt", "ctrl" }, "j", function()
	sendToBack()
end)

function moveFrontmostToLeftHalf()
	local win = frontmostWindow()

	if win then
		win:moveToUnit({ x = 0, y = 0, w = 0.5, h = 1 }, 0)
	end
end

hs.hotkey.bind({ "alt", "ctrl" }, "h", moveFrontmostToLeftHalf)

hs.hotkey.bind({ "alt", "ctrl" }, "l", function()
	local win = frontmostWindow()

	if win then
		win:moveToUnit({ x = 0.5, y = 0, w = 0.5, h = 1 }, 0)
	end
end)

hs.hotkey.bind({ "alt", "ctrl" }, "k", function()
	local win = frontmostWindow()

	if win then
		win:moveToUnit({ x = 0, y = 0, w = 1, h = 1 }, 0)
	end
end)

return {
	fullscreenFrontmost = fullscreenFrontmost,
	moveFrontmostToLeftHalf = moveFrontmostToLeftHalf,
	sendToBack = sendToBack,
}
