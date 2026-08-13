-- Space switching (Option+1..9).
--
-- Pairs with Amethyst's throw-space-N (Option+Shift+1..9), which MOVES the
-- focused window to Space N but cannot switch the active Space -- macOS reserves
-- Space switching, so Amethyst has no command for it. hs.spaces navigates Spaces
-- directly via private APIs, which fills that gap.
--
-- This replaces qtile's MOD+1..9 "switch to group" bindings.
--
-- Caveat: spacesForScreen() lists every Space on the screen in order, including
-- fullscreen-app Spaces, so the index may drift if you have fullscreen apps
-- interleaved with your desktops.
require("hs.spaces")
require("hs.window")
require("hs.screen")

local function gotoSpaceOnFocusedScreen(index)
	-- Switch Spaces on whichever screen currently has focus.
	local screen = hs.screen.mainScreen()
	local focused = hs.window.focusedWindow()
	if focused then
		screen = focused:screen()
	end

	local spaces = hs.spaces.spacesForScreen(screen:getUUID())
	if not spaces then
		return
	end

	local target = spaces[index]
	if target then
		hs.spaces.gotoSpace(target)
	end
end

for i = 1, 9 do
	hs.hotkey.bind("alt", tostring(i), function()
		gotoSpaceOnFocusedScreen(i)
	end)
end
