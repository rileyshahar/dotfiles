local firefox = "org.mozilla.firefox"
local flow = "com.electron.wispr-flow"
local system = hs.axuielement.systemWideElement()

-- Keep Firefox frontmost so Flow pastes directly into the new tab.
local function sendFlow(action)
	local url = "wispr-flow://" .. action .. "-hands-free"
	hs.task.new("/usr/bin/open", function(status)
		if status ~= 0 then hs.alert.show("Couldn’t " .. action .. " Wispr Flow") end
	end, { "-g", "-b", flow, url }):start()
end

local session
local function finish()
	if not session then return end
	session.timer:stop()
	session.escape:stop()
	session = nil
end

local function focusedBar()
	local app = hs.application.frontmostApplication()
	if not app or app:bundleID() ~= firefox then return end
	local field = system.AXFocusedUIElement
	if field and field.AXDOMIdentifier == "urlbar-input" then return field end
end

local function poll(current)
	if session ~= current then return end
	local now = hs.timer.secondsSinceEpoch()
	if now > current.deadline then
		finish()
		if not current.field then hs.alert.show("Couldn’t focus Firefox’s address bar") end
		return
	end

	if not current.app then
		local app = hs.application.frontmostApplication()
		if app and app:bundleID() == firefox and app:mainWindow() then
			current.app = app
			hs.eventtap.keyStroke({ "cmd" }, "t", 10000, app)
		end
		return
	end

	local field = focusedBar()
	if not current.field then
		if field and field.AXValue == "" then
			current.field = field
			current.window = current.app:focusedWindow()
			current.deadline = now + 300
			sendFlow("start")
		end
		return
	end
	-- Flow may briefly take focus. Keep the session until the second press.
	if not current.stopping then return end
	if field ~= current.field then return end
	if not current.sentStop then
		current.sentStop = true
		sendFlow("stop")
		return
	end

	-- Wait until all edits from the paste have arrived.
	local value = field.AXValue or ""
	if value ~= current.value then
		current.value = value
		current.changed = now
	elseif value:find("%S") and now - current.changed >= 0.35 then
		finish()
		hs.eventtap.keyStroke({}, "return", 10000, current.app)
	end
end

local function toggle()
	if session then
		if session.field and not session.stopping then
			session.stopping = true
			session.deadline = hs.timer.secondsSinceEpoch() + 20
			if focusedBar() ~= session.field then
				session.window:focus()
				hs.eventtap.keyStroke({ "cmd" }, "l", 10000, session.app)
			end
		end
		return
	end
	local current = { deadline = hs.timer.secondsSinceEpoch() + 8 }
	session = current
	hs.application.launchOrFocusByBundleID(firefox)
	current.escape = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(event)
		if event:getKeyCode() == hs.keycodes.map.escape then finish() end
		return false
	end):start()
	current.timer = hs.timer.doEvery(0.1, function() poll(current) end)
end

hs.hotkey.bind({ "alt" }, "b", nil, toggle)
