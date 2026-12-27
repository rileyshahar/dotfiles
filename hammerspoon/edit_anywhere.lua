-- Edit the focused text field in Neovide (Option+E).
--
-- Opens the selection, or the whole field if nothing is selected. Saving and
-- quitting pastes the text back; quitting without saving leaves the field alone.
-- If the field can't be found again, or has changed in the meantime, the edited
-- text goes on the clipboard instead of overwriting anything.
--
-- Mail messages open as Markdown and go back as rich text.
local rich = require("edit_anywhere.rich")

local cfg = {
	mods = { "alt" },
	key = "e",
	neovide = "/Applications/Neovide.app/Contents/MacOS/neovide",
	nvim = "/opt/homebrew/bin/nvim",
	shell = "/opt/homebrew/bin/fish",
	grid = "100x30",
	dir = os.getenv("HOME") .. "/.cache/edit-anywhere",
	-- For empty messages, until we've seen the font of one with text in it.
	mailFont = "font-family: Helvetica; font-size: 12px",
	copyTimeout = 0.5,
	pasteDelay = 0.5, -- how long the app gets to read the clipboard before we restore it
}

local TEXT = "public.utf8-plain-text"
local HTML = "public.html"
local WEBARCHIVE = "com.apple.webarchive"
local TRANSIENT = "org.nspasteboard.TransientType" -- asks clipboard managers not to record it

local system = hs.axuielement.systemWideElement()
local sessions = {} -- keeps running tasks and timers from being garbage collected
local capturing = false

-- Coroutine helpers -----------------------------------------------------------

local timers = {}

local function sleep(seconds)
	local co = coroutine.running()
	local timer
	timer = hs.timer.doAfter(seconds, function()
		timers[timer] = nil
		local ok, err = coroutine.resume(co)
		if not ok then
			print("edit_anywhere: " .. tostring(err))
		end
	end)
	timers[timer] = true
	coroutine.yield()
end

local function waitFor(predicate, timeout)
	local deadline = hs.timer.secondsSinceEpoch() + timeout
	while true do
		local result = predicate()
		if result then
			return result
		end
		if hs.timer.secondsSinceEpoch() >= deadline then
			return nil
		end
		sleep(0.02)
	end
end

local function run(fn)
	local ok, err = coroutine.resume(coroutine.create(fn))
	if not ok then
		print("edit_anywhere: " .. tostring(err))
	end
end

-- Clipboard ---------------------------------------------------------------------

-- Runs fn, then puts the clipboard back, even if fn fails.
local function preservingClipboard(fn)
	local saved = hs.pasteboard.readAllData()
	local results = table.pack(pcall(fn))
	if saved and next(saved) then
		hs.pasteboard.writeAllData(saved)
	else
		hs.pasteboard.clearContents()
	end
	if not results[1] then
		error(results[2], 0)
	end
	return table.unpack(results, 2, results.n)
end

-- The text the app copies and everything else on the clipboard with it, or nil if
-- it copies nothing.
local function copy(app)
	local before = hs.pasteboard.changeCount()
	hs.eventtap.keyStroke({ "cmd" }, "c", 10000, app)
	if not waitFor(function()
		return hs.pasteboard.changeCount() ~= before
	end, cfg.copyTimeout) then
		return nil
	end
	local text = waitFor(function()
		return hs.pasteboard.getContents()
	end, cfg.copyTimeout)
	return text, hs.pasteboard.readAllData()
end

-- The HTML in some clipboard data, if there is any.
local function htmlFrom(data)
	if data[HTML] or not data[WEBARCHIVE] then
		return data[HTML]
	end
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	file:write(data[WEBARCHIVE])
	file:close()
	local html, ok = hs.execute(
		string.format("/usr/bin/plutil -extract WebMainResource.WebResourceData raw -o - %s | /usr/bin/base64 -D", path)
	)
	os.remove(path)
	return ok and html ~= "" and html or nil
end

-- Text fields -------------------------------------------------------------------

local textRoles = {
	AXTextField = true,
	AXTextArea = true,
	AXSearchField = true,
	AXComboBox = true,
}

local function focusedElement()
	return system:attributeValue("AXFocusedUIElement")
end

local function isMailBody(app, el)
	return el ~= nil
		and app:bundleID() == "com.apple.mail"
		and el:attributeValue("AXDescription") == "message body"
end

local function isTextField(app, el)
	-- Some apps don't report a focused element at all; give them a chance.
	if not el then
		return true
	end
	if textRoles[el:attributeValue("AXRole")] then
		return true
	end
	-- Mail's compose body is a web area
	return isMailBody(app, el)
end

-- true or false when the app says whether text is selected, nil when it doesn't.
local function hasSelection(el)
	local selected = el and el:attributeValue("AXSelectedText")
	if type(selected) ~= "string" then
		return nil
	end
	if selected ~= "" then
		return true
	end
	if textRoles[el:attributeValue("AXRole")] then
		return false
	end
	return nil
end

-- Selects the whole field and returns its text and clipboard data.
local function copyWhole(app)
	hs.eventtap.keyStroke({ "cmd" }, "a", 10000, app)
	sleep(0.05)
	local text, data = copy(app)
	return text or "", data or {}
end

-- Leaves the text selected in "selection" mode. In "whole" mode, puts the cursor
-- back, so that typing into the field later doesn't replace everything.
local function capture(app, el)
	return preservingClipboard(function()
		if hasSelection(el) ~= false then
			local text, data = copy(app)
			if text and text ~= "" then
				return text, "selection", data
			end
		end
		local range = el and el:attributeValue("AXSelectedTextRange")
		local text, data = copyWhole(app)
		if not (range and el:setAttributeValue("AXSelectedTextRange", range)) then
			hs.eventtap.keyStroke({}, "right", 10000, app)
		end
		return text, "whole", data
	end)
end

-- Returns true, or nil and the reason it left the field alone.
local function pasteBack(s, text)
	local contents = { [TEXT] = text, [TRANSIENT] = "" }
	if s.stash then
		contents[HTML] = rich.toHtml(text, s.stash, s.font)
	end
	if not s.window or not s.window:application() then
		return nil, "The original window is gone"
	end
	s.window:focus()
	if not waitFor(function()
		local focused = hs.window.focusedWindow()
		return focused and focused:id() == s.window:id()
	end, 2) then
		return nil, "Couldn't return to the original window"
	end
	if s.element and not waitFor(function()
		return focusedElement() == s.element
	end, 0.3) then
		s.element:setAttributeValue("AXFocused", true)
		if not waitFor(function()
			return focusedElement() == s.element
		end, 0.5) then
			return nil, "Couldn't find the original text field"
		end
	end

	return preservingClipboard(function()
		local current
		if s.mode == "whole" then
			current = copyWhole(s.app)
		else
			current = copy(s.app)
		end
		if current ~= s.original then
			return nil, "The text field changed while you were editing"
		end
		if text == "" then
			hs.eventtap.keyStroke({}, "delete", 10000, s.app)
			return true
		end
		hs.pasteboard.writeAllData(contents)
		hs.eventtap.keyStroke({ "cmd" }, "v", 10000, s.app)
		sleep(cfg.pasteDelay)
		return true
	end)
end

-- Files ---------------------------------------------------------------------------

-- Neovim ends files with a newline, so add one when writing and drop it when
-- reading. The field's own trailing newlines survive.
local function writeFile(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text, "\n")
	file:close()
end

local function readFile(path)
	local file = io.open(path, "rb")
	if not file then
		return nil
	end
	local text = file:read("a")
	file:close()
	return (text:gsub("\n$", ""))
end

-- Sessions ------------------------------------------------------------------------

local function finish(s)
	sessions[s.path] = nil
	local text = readFile(s.path)
	if not text then
		hs.alert.show("Couldn't read the edited text")
		return
	end
	if text == s.source then
		os.remove(s.path)
		if s.window and s.window:application() then
			s.window:focus()
		end
		return
	end

	local ok, pasted, reason = pcall(pasteBack, s, text)
	if ok and pasted then
		os.remove(s.path)
		return
	end
	if not ok then
		print("edit_anywhere: " .. tostring(pasted))
		reason = "Something went wrong"
	end
	-- Keep the file too, in case the clipboard gets overwritten.
	hs.pasteboard.setContents(text)
	hs.alert.show(reason .. ". Your text is on the clipboard.", 4)
end

local function openEditor(s)
	local task = hs.task.new(cfg.neovide, function()
		run(function()
			finish(s)
		end)
	end, {
		"--neovim-bin",
		cfg.nvim,
		"--grid=" .. cfg.grid,
		s.path,
		"--",
		-- Keep field contents out of undo and swap files, and don't reformat on save.
		"-c",
		"setlocal noundofile noswapfile | let b:autoformat = v:false",
	})
	local env = task:environment()
	env.SHELL = cfg.shell
	env.PATH = "/opt/homebrew/bin:/usr/local/bin:" .. os.getenv("HOME") .. "/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
	task:setEnvironment(env)

	-- Neovide brings itself to the front once its window is ready.
	s.task = task
	sessions[s.path] = s
	if not task:start() then
		sessions[s.path] = nil
		os.remove(s.path)
		hs.alert.show("Couldn't start Neovide")
		return
	end
end

local function edit()
	local app = hs.application.frontmostApplication()
	if not app or app:bundleID() == "com.neovide.neovide" then
		return
	end
	local el = focusedElement()
	if el and el:attributeValue("AXSubrole") == "AXSecureTextField" then
		hs.alert.show("Not opening a password field")
		return
	end
	if not isTextField(app, el) then
		hs.alert.show("No text field focused")
		return
	end

	-- Otherwise a held Option key can leak into the shortcuts below.
	waitFor(function()
		local held = hs.eventtap.checkKeyboardModifiers()
		return not (held.alt or held.shift or held.ctrl or held.cmd)
	end, 1)

	local window = app:focusedWindow()
	local text, mode, data = capture(app, el)

	-- What goes in the file: the text itself, or Markdown for rich text.
	local source, stash, font, extension = text, nil, nil, "txt"
	if isMailBody(app, el) then
		local html = htmlFrom(data)
		if html and rich.hasEmbedded(html) then
			hs.alert.show("This has images or attachments that would be lost. Select just the text to edit.", 4)
			return
		end
		if html then
			source, stash, font = rich.toMarkdown(html)
		else
			stash = {}
		end
		if font then
			hs.settings.set("edit_anywhere.mailFont", font)
		else
			font = hs.settings.get("edit_anywhere.mailFont") or cfg.mailFont
		end
		extension = "md"
	end

	hs.fs.mkdir(os.getenv("HOME") .. "/.cache")
	hs.fs.mkdir(cfg.dir)
	hs.execute(string.format("/bin/chmod 700 %q", cfg.dir))
	local name = os.date("%Y%m%d-%H%M%S-") .. hs.host.uuid():sub(1, 8)
	local path = string.format("%s/%s.%s", cfg.dir, name, extension)
	writeFile(path, source)

	openEditor({
		app = app,
		window = window,
		element = el,
		original = text,
		source = source,
		stash = stash, -- set for rich text, as is the font
		font = font,
		mode = mode,
		path = path,
	})
end

hs.hotkey.bind(cfg.mods, cfg.key, nil, function()
	if capturing then
		return
	end
	capturing = true
	run(function()
		local ok, err = pcall(edit)
		capturing = false
		if not ok then
			print("edit_anywhere: " .. tostring(err))
			hs.alert.show("Couldn't open this field in Neovide")
		end
	end)
end)

return { edit = edit }
