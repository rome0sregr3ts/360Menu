--[[
  AimAssistTest v2 - LocalScript for YOUR OWN Roblox Studio test place.
  Put in: StarterPlayer > StarterPlayerScripts (as a LocalScript)

  Targets: other players' characters, plus any Model tagged "AimTarget"
  (CollectionService) - tag a few dummy rigs to test solo.

  Defaults:
    Aim (hold)   : Right Mouse
    Aim toggle   : Q
    Open guide   : Home
    Free cursor  : Left Alt (hold) - frees the mouse in first person / shift lock so you can click things
  All four can be rebound from the UI.

  Menu: Xbox 360 guide (blades: Marketplace | Games | your name | Media | Settings). Media holds every
  feature. Marketplace lists the game's gamepasses / developer products (A = buy prompt). Friends (on your name page) opens the list of everyone in the server. Open with Home (rebindable) or the green orb bottom-left.
  In the guide: Up/Down select, Enter = A, Backspace = B, Left/Right = slider or switch blade,
  Games blade = current game, live server info (players / ping / FPS) and respawn / rejoin / leave.
  Guide sounds: edit MENU_SOUNDS near the top (placeholders are stock Roblox UI sounds).
  X = aim assist on/off, Y = Settings (in the Friends list Y = Change Sort).

  Own names (AimAssist360*): safe to run next to the older AimAssistTest script, but only keep ONE aim assist enabled.

  ESP: press K (rebindable in Settings) to outline + label police / SWAT / riot players, any rank (recruit, constable...), undercover (purple), HWP (orange)
  Player tracker: Media blade > "Player tracker" - type part of a username, outlines that player on ANY team (yellow).
  Settings and keybinds are saved to AimAssist360_settings.json (needs executor file access) and reload on rejoin.
  (also tagged "AimTarget" dummies that have a matching "Team" attribute). Options live on the Media blade.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local MarketplaceService = game:GetService("MarketplaceService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local playerGui = player:WaitForChild("PlayerGui")

local STEP_NAME = "AimAssist360"

-- clean up a previous copy (prevents "already bound" errors / duplicate UIs)
pcall(function() RunService:UnbindFromRenderStep(STEP_NAME) end)
local oldGui = playerGui:FindFirstChild("AimAssist360UI")
if oldGui then oldGui:Destroy() end
for _, o in ipairs(workspace:GetChildren()) do -- leftover ESP highlights from a previous run of THIS script
	if o.Name == "AimAssist360HL" or o.Name == "AimAssist360TrackHL" then o:Destroy() end
end

---------------------------------------------------------------- settings
local settings = {
	Enabled = true,         -- master on/off (toggled by the toggle key / button)
	StickyLock = true,      -- keep the same target while aim key is held
	WallCheck = true,       -- ignore targets behind walls
	TeamCheck = true,       -- ignore teammates (players on your Team)
	RoleFilter = true,      -- use ROLE_RULES below (e.g. Criminal -> police only, never prisoners)
	PoliceOnly = false,     -- force police-only targeting no matter which team you're on
	ShowFOV = true,
	FOV = 220,              -- radius in pixels (was 150)
	Smoothness = 0.30,      -- 0 = instant snap, 0.95 = very slow (was 0.6)
	TargetMode = "Head",    -- "Head" or "Body"
	Strength = 1.0,         -- 0.05..1, scales how hard the camera is pulled
	Prediction = 0.06,      -- seconds of target velocity to lead by (0 = off)
	LockAnyDistance = true, -- once locked, stay locked outside the FOV / off-screen
	GunTweaks = true,       -- zero spread/recoil values on your guns (your own copy only; applies when a gun is picked up/equipped)
	NoRecoil = true,        -- cancel upward camera kick while firing (hold LMB)
	RecoilComp = 1.0,       -- 0..1 how much of the kick is cancelled
	ShowDebug = false,      -- on-screen diagnostics strip (toggle on the Media blade when you need it)
	AlwaysAim = false,      -- hipfire mode: active without holding the aim key
	UIScale = 1.0,          -- menu size
	MenuSounds = true,      -- guide open/close/navigate sounds (see MENU_SOUNDS)
	SoundVolume = 1.0,      -- 0..1 master volume for the guide sounds
	ESP = false,            -- team ESP on/off (ESP key / toggle)
	ESPNames = true,        -- name / team / distance label above the head
	ESPFill = 0.6,          -- highlight fill transparency (1 = outline only)
	ESPRange = 300,         -- cop ESP only shows within this distance (labels call a stud "m"); 0 = unlimited
	ESPShowRank = true,     -- add the rank (Recruit, Constable...) to the label
	ESPHealth = true,       -- little health bar under the label
	TrackESP = false,       -- player tracker ESP on/off (separate from the team ESP)
	TrackName = "",         -- part of a username / display name to track, any team
	ESPGearCheck = true,    -- flag players on a non-police team who are holding police gear (handcuffs, taser, badge...) as possible undercover
	FreeCursor = true,      -- hold the Free cursor key to release the mouse in first person / shift lock (aim assist pauses while held)
}

local binds = {
	Aim = Enum.UserInputType.MouseButton2,
	Toggle = Enum.KeyCode.Q,
	Menu = Enum.KeyCode.Home, -- opens/closes the Xbox-style guide
	FreeCursor = Enum.KeyCode.LeftAlt, -- hold to get a free mouse cursor
	ESP = Enum.KeyCode.K, -- toggles the team ESP
}

local aimHeld = false
local lockedTarget = nil -- Model
local prevPitch = nil -- camera pitch last frame (for recoil cancel)
local freeActive = false -- true while the free-cursor key is held

-- Marketplace blade: IDs to always list. The script also auto-scans the game for pass / product IDs,
-- but a client can't see IDs the server keeps private, so add any you know here.
local MARKET_EXTRA_PASSES = {}   -- gamepass IDs,          e.g. { 123456789, 987654321 }
local MARKET_EXTRA_PRODUCTS = {} -- developer product IDs, e.g. { 1234567 }

-- Guide sounds. These default to Roblox's stock UI sounds as placeholders. For the real 360 feel, upload your own
-- sound clips to Roblox and swap the id for "rbxassetid://<your id>". vol = 0..1, speed = playback speed (pitch).
local MENU_SOUNDS = {
	open   = { id = "rbxasset://sounds/switch.wav",    vol = 0.5,  speed = 1.0 },
	close  = { id = "rbxasset://sounds/switch.wav",    vol = 0.5,  speed = 0.8 },
	tick   = { id = "rbxasset://sounds/clickfast.wav", vol = 0.35, speed = 1.3 }, -- moving the selection / switching blades
	select = { id = "rbxasset://sounds/button.wav",    vol = 0.5,  speed = 1.0 }, -- A / click
	back   = { id = "rbxasset://sounds/button.wav",    vol = 0.5,  speed = 0.8 }, -- B (back to the main page)
}
local toggleHooks = {} -- settings key -> function called after the toggle row flips it
local uiBusy = 0         -- >0 while dragging a slider/window (pauses aiming so the camera doesn't fight you)

---------------------------------------------------------------- saved settings (kept between servers)
-- Needs the executor file functions (writefile / readfile). A plain Studio LocalScript has no disk access,
-- so there it simply runs with the defaults. Settings + keybinds are saved a couple of seconds after any change.
do
local HttpService = game:GetService("HttpService")
local SAVE_FILE = "AimAssist360_settings.json"
local canFile = type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"

local function bindToString(b) return (b.EnumType == Enum.KeyCode and "KeyCode." or "UserInputType.") .. b.Name end
local function stringToBind(str)
	local kind, name = tostring(str):match("^(%a+)%.(%w+)$")
	local ok, val = pcall(function()
		if kind == "KeyCode" then return Enum.KeyCode[name] end
		if kind == "UserInputType" then return Enum.UserInputType[name] end
	end)
	if ok then return val end
end

local function snapshot()
	local data = { settings = {}, binds = {} }
	for k, v in pairs(settings) do
		if type(v) == "boolean" or type(v) == "number" or type(v) == "string" then data.settings[k] = v end
	end
	for k, v in pairs(binds) do data.binds[k] = bindToString(v) end
	return HttpService:JSONEncode(data)
end

if canFile then
	local ok, raw = pcall(function() if isfile(SAVE_FILE) then return readfile(SAVE_FILE) end end)
	if ok and raw then
		local ok2, data = pcall(function() return HttpService:JSONDecode(raw) end)
		if ok2 and type(data) == "table" then
			for k, v in pairs(data.settings or {}) do
				if settings[k] ~= nil and type(settings[k]) == type(v) then settings[k] = v end
			end
			for k, v in pairs(data.binds or {}) do
				local b = binds[k] ~= nil and stringToBind(v)
				if b then binds[k] = b end
			end
			print("[AimAssist360] loaded saved settings")
		end
	end
end

-- started once the GUI exists; stops by itself when the script is re-run (GUI destroyed)
toggleHooks.persistStart = function(guiRef)
	if not canFile then return end
	local last = snapshot()
	task.spawn(function()
		while guiRef.Parent do
			task.wait(2)
			local now = snapshot()
			if now ~= last then
				if pcall(writefile, SAVE_FILE, now) then last = now end
			end
		end
	end)
end

toggleHooks.persistReset = function()
	if canFile and type(delfile) == "function" then pcall(delfile, SAVE_FILE) end
	print("[AimAssist360] saved settings deleted - defaults return the next time the script runs")
end
toggleHooks.persistAvailable = canFile
end

---------------------------------------------------------------- helpers
local function bindName(b)
	local s = b.Name
	s = s:gsub("MouseButton1", "LMB")
	s = s:gsub("MouseButton2", "RMB")
	s = s:gsub("MouseButton3", "MMB")
	return s
end

local function isPress(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1
		or i.UserInputType == Enum.UserInputType.Touch
end

local function isMove(i)
	return i.UserInputType == Enum.UserInputType.MouseMovement
		or i.UserInputType == Enum.UserInputType.Touch
end

local function matches(input, bind)
	if bind.EnumType == Enum.KeyCode then
		return input.KeyCode == bind
	end
	return input.UserInputType == bind
end

-- When the mouse is locked to centre (first person / shift lock) the crosshair is the screen centre.
local function getCursor()
	if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
		return camera.ViewportSize / 2
	end
	return UserInputService:GetMouseLocation()
end

---------------------------------------------------------------- targeting
local function getTargetModels()
	local list, seen = {}, {}
	local myChar = player.Character
	local function add(m)
		if m and m ~= myChar and not seen[m] then
			seen[m] = true
			table.insert(list, m)
		end
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= player then add(p.Character) end
	end
	for _, m in ipairs(CollectionService:GetTagged("AimTarget")) do
		if m:IsA("Model") then add(m) end
	end
	return list
end

-- Players: compared by Roblox Team. Tagged dummies: set a string attribute
-- "Team" on the model equal to a Team's Name to make it a teammate.
-- If you have no team (FFA / neutral), nobody counts as a teammate.
local function isTeammate(model)
	if not settings.TeamCheck or not player.Team then return false end
	local p = Players:GetPlayerFromCharacter(model)
	if p then return p.Team == player.Team end
	local t = model:GetAttribute("Team")
	return t ~= nil and t == player.Team.Name
end

-- Role filter (fuzzy, by team NAME substring, case-insensitive).
-- Crim mode: skip anyone whose team name contains a BLOCK word (prisoners), everyone else stays targetable,
-- so a team-name mismatch can no longer wipe out all targets.
local CRIM_WORDS = { "crim" }                 -- your team name contains one of these = "I'm a criminal"
local BLOCK_WORDS = { "prison", "inmate" }    -- ...then never lock onto teams containing these
local POLICE_WORDS = { "guard", "polic", "cop" } -- Prison Life: Guards

local function hasWord(name, words)
	if not name then return false end
	name = name:lower()
	for _, w in ipairs(words) do
		if name:find(w, 1, true) then return true end
	end
	return false
end

local function targetTeamName(model)
	local p = Players:GetPlayerFromCharacter(model)
	if p then return p.Team and p.Team.Name or nil end
	local t = model:GetAttribute("Team") -- tagged dummies
	return t and tostring(t) or nil
end

local function passesRoleFilter(model)
	local name = targetTeamName(model)
	if settings.PoliceOnly then
		return hasWord(name, POLICE_WORDS)
	end
	if settings.RoleFilter and player.Team and hasWord(player.Team.Name, CRIM_WORDS) then
		-- Prison Life: Criminals -> Guards only (Inmates / Neutral skipped)
		return hasWord(name, POLICE_WORDS) and not hasWord(name, BLOCK_WORDS)
	end
	return true
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true -- non-collidable decoration/accessories don't count as walls

local function isVisible(model, part)
	if not settings.WallCheck then return true end
	local char = player.Character
	rayParams.FilterDescendantsInstances = char and { char } or {}
	local origin = camera.CFrame.Position
	local result = workspace:Raycast(origin, part.Position - origin, rayParams)
	return result == nil or result.Instance:IsDescendantOf(model)
end

-- where we actually aim (leads moving targets a little)
local function aimPoint(part)
	if settings.Prediction > 0 then
		return part.Position + part.AssemblyLinearVelocity * settings.Prediction
	end
	return part.Position
end

-- distance from cursor in pixels, or nil if off-screen
local function screenDistance(part)
	local pos, onScreen = camera:WorldToViewportPoint(aimPoint(part))
	if not onScreen then return nil end
	return (Vector2.new(pos.X, pos.Y) - getCursor()).Magnitude
end

local HEAD_ORDER = { "Head", "UpperTorso", "Torso", "HumanoidRootPart" }
local BODY_ORDER = { "UpperTorso", "Torso", "HumanoidRootPart", "Head" }

-- Returns the best aimable part of a model (preferred part first, falling back to
-- other body parts if the preferred one is blocked), plus its screen distance.
-- requireFOV: only accept parts inside the FOV circle.
local function resolve(model, requireFOV)
	if isTeammate(model) or not passesRoleFilter(model) then return nil end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return nil end

	local order = settings.TargetMode == "Body" and BODY_ORDER or HEAD_ORDER
	for _, name in ipairs(order) do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			local d = screenDistance(part)
			local inRange = (not requireFOV) or (d ~= nil and d <= settings.FOV)
			if inRange and isVisible(model, part) then
				return part, d
			end
		end
	end
	return nil
end

local function findBestTarget()
	local best, bestPart, bestDist = nil, nil, math.huge
	for _, model in ipairs(getTargetModels()) do
		local part, d = resolve(model, true)
		if part and d and d < bestDist then
			best, bestPart, bestDist = model, part, d
		end
	end
	return best, bestPart
end

---------------------------------------------------------------- UI: base
local gui = Instance.new("ScreenGui")
gui.Name = "AimAssist360UI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 100
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

-- FOV circle
local fovCircle = Instance.new("Frame")
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.BackgroundTransparency = 1
fovCircle.Parent = gui
Instance.new("UICorner", fovCircle).CornerRadius = UDim.new(1, 0)
local fovStroke = Instance.new("UIStroke")
fovStroke.Thickness = 1.5
fovStroke.Color = Color3.fromRGB(255, 255, 255)
fovStroke.Parent = fovCircle

local debugLabel = Instance.new("TextLabel")
debugLabel.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
debugLabel.BackgroundTransparency = 0.4
debugLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
debugLabel.Font = Enum.Font.Code
debugLabel.TextSize = 13
debugLabel.TextXAlignment = Enum.TextXAlignment.Left
debugLabel.AnchorPoint = Vector2.new(0.5, 1)
debugLabel.Position = UDim2.new(0.5, 0, 1, -10)
debugLabel.Size = UDim2.fromOffset(520, 52)
debugLabel.Parent = gui

---------------------------------------------------------------- team ESP
local espUpdate -- forward declaration; the ESP internals live in their own scope to stay under Luau's 200-local limit
do
-- Everything is matched with all non-letters stripped and lowercased, so "S.W.A.T.", "Riot Police",
-- "POLICE_DEPT", "Sr. Constable" all hit. Add words to any list below to cover more variations.
-- It checks the team name, plus Rank / Role / Job / Title... attributes and string values in leaderstats.
local ESP_WORDS = { "polic", "swat", "riot", "cop", "sheriff", "lawenforcement", "trooper", "guard", "patrol",
	"fbi", "agent", "k9", "tactical", "warden", "security", "marshal", "ranger", "military", "armyforce", "enforcement" }
-- ranks, most specific first (first hit gives the rank shown on the label)
local ESP_RANKS = {
	{ "seniorconstable", "Senior Constable" }, { "seniorsergeant", "Senior Sergeant" },
	{ "probationary", "Probationary" }, { "superintendent", "Superintendent" },
	{ "commissioner", "Commissioner" }, { "lieutenant", "Lieutenant" }, { "inspector", "Inspector" },
	{ "constable", "Constable" }, { "sergeant", "Sergeant" }, { "detective", "Detective" },
	{ "commander", "Commander" }, { "corporal", "Corporal" }, { "captain", "Captain" },
	{ "recruit", "Recruit" }, { "trainee", "Trainee" }, { "cadet", "Cadet" }, { "officer", "Officer" },
	{ "deputy", "Deputy" }, { "chief", "Chief" }, { "major", "Major" }, { "sgt", "Sergeant" },
	{ "sheriff", "Sheriff" }, { "marshal", "Marshal" }, { "warden", "Warden" }, { "trooper", "Trooper" },
}
-- undercover / plainclothes variations (shown in purple with an UNDERCOVER tag)
local ESP_UNDERCOVER = { "undercover", "plainclothes", "plaincloth", "covert", "informant", "spy", "mole", "secretagent",
	"deepcover", "disguised", "infiltrat", "sleeper", "plainclothe", "unmarked", "secretpolice", "undercovercop", "undercoverofficer" }
-- Highway Patrol variations (orange, tagged HWP)
local ESP_HWP = { "hwp", "highwaypatrol", "highway", "statetrooper", "statepolice", "hwypatrol", "hwy" }
-- police gear: a player on a NON-police team who is holding one of these is flagged as a possible undercover
local ESP_GEAR = { "handcuff", "taser", "badge", "nightstick", "baton", "policeradio", "riotshield", "pepperspray", "stungun" }
-- attribute names that might hold a rank or role
local ESP_INFO_KEYS = { "Rank", "Role", "Job", "Title", "Team", "Department", "Division", "Class", "Occupation", "Position", "Faction" }
local ESP_COLOR = Color3.fromRGB(0, 140, 255)
local ESP_HWP_COLOR = Color3.fromRGB(255, 150, 30)
local ESP_UC_COLOR = Color3.fromRGB(190, 80, 255)
local ESP_MAX_HIGHLIGHTS = 30 -- Roblox only renders ~31 Highlights at once, so we keep the nearest ones

-- Name tags need to live under PlayerGui (inside the guide ScreenGui); the outlines live in workspace,
-- which is the place Highlights are guaranteed to render from.
local espFolder = Instance.new("Folder")
espFolder.Name = "ESPTags"
espFolder.Parent = gui

local hlFolder = Instance.new("Folder")
hlFolder.Name = "AimAssist360HL"
local function ensureHlFolder()
	if hlFolder.Parent ~= workspace then hlFolder.Parent = workspace end
end
ensureHlFolder()

local espEntries = {} -- model -> { hl, tag, label, barBack, barFill }

local function espStrings(model)
	local out = {}
	local function add(v)
		if v == nil then return end
		local str = (tostring(v):lower():gsub("[^%a]", ""))
		if str ~= "" then table.insert(out, str) end
	end
	local p = Players:GetPlayerFromCharacter(model)
	add(targetTeamName(model))
	for _, k in ipairs(ESP_INFO_KEYS) do
		add(model:GetAttribute(k))
		if p then add(p:GetAttribute(k)) end
	end
	if p then
		local ls = p:FindFirstChild("leaderstats")
		if ls then
			for _, v in ipairs(ls:GetChildren()) do
				if v:IsA("StringValue") then add(v.Value) end
			end
		end
	end
	return out
end

-- names of the tools a player is holding / carrying where we can see them (equipped tools sit in the character)
local function espGear(model)
	local out = {}
	for _, c in ipairs(model:GetChildren()) do
		if c:IsA("Tool") then
			local str = (c.Name:lower():gsub("[^%a]", ""))
			if str ~= "" then table.insert(out, str) end
		end
	end
	return out
end

local function espHas(list, words)
	for _, str in ipairs(list) do
		for _, w in ipairs(words) do
			if str:find(w, 1, true) then return true end
		end
	end
	return false
end

-- returns kind ("undercover" / "hwp" / "police" / nil), a rank label (or nil), isHWP, flaggedByGear
local function espClassify(model)
	local strs = espStrings(model)
	local rank
	for _, r in ipairs(ESP_RANKS) do
		if espHas(strs, { r[1] }) then rank = r[2] break end
	end
	local uc = espHas(strs, ESP_UNDERCOVER)
	local hwp = espHas(strs, ESP_HWP)
	local police = rank ~= nil or hwp or espHas(strs, ESP_WORDS)
	local viaGear = false
	if not uc and not police and settings.ESPGearCheck and espHas(espGear(model), ESP_GEAR) then
		uc, viaGear = true, true
	end
	if uc then return "undercover", rank, hwp, viaGear end
	if hwp then return "hwp", rank, true, false end
	if police then return "police", rank, false, false end
	return nil
end

local function espRemove(model)
	local e = espEntries[model]
	if not e then return end
	espEntries[model] = nil
	pcall(function() e.hl:Destroy() end)
	pcall(function() e.tag:Destroy() end)
end

local function espClearAll()
	for model in pairs(espEntries) do espRemove(model) end
end

local function espCreate(model, head)
	ensureHlFolder()
	local hl = Instance.new("Highlight")
	hl.Name = "TeamESP"
	hl.FillColor = ESP_COLOR
	hl.OutlineColor = ESP_COLOR
	hl.OutlineTransparency = 0
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Adornee = model
	hl.Parent = hlFolder

	local tag = Instance.new("BillboardGui")
	tag.Name = "TeamESPTag"
	tag.Size = UDim2.fromOffset(220, 40)
	tag.StudsOffset = Vector3.new(0, 3, 0)
	tag.AlwaysOnTop = true
	tag.Adornee = head
	tag.Parent = espFolder

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 0, 24)
	label.BackgroundTransparency = 1
	label.TextColor3 = ESP_COLOR
	label.TextStrokeTransparency = 0.2
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.Parent = tag
	local cap = Instance.new("UITextSizeConstraint")
	cap.MaxTextSize = 17
	cap.MinTextSize = 8
	cap.Parent = label

	local barBack = Instance.new("Frame")
	barBack.AnchorPoint = Vector2.new(0.5, 0)
	barBack.Position = UDim2.new(0.5, 0, 0, 28)
	barBack.Size = UDim2.fromOffset(110, 6)
	barBack.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	barBack.BackgroundTransparency = 0.25
	barBack.BorderSizePixel = 0
	barBack.Parent = tag
	Instance.new("UICorner", barBack).CornerRadius = UDim.new(1, 0)
	local barStroke = Instance.new("UIStroke")
	barStroke.Color = Color3.new(0, 0, 0)
	barStroke.Thickness = 1
	barStroke.Parent = barBack
	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(1, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(110, 220, 80)
	barFill.BorderSizePixel = 0
	barFill.Parent = barBack
	Instance.new("UICorner", barFill).CornerRadius = UDim.new(1, 0)

	espEntries[model] = { hl = hl, tag = tag, label = label, barBack = barBack, barFill = barFill }
	return espEntries[model]
end

function espUpdate()
	if not settings.ESP then
		if next(espEntries) then espClearAll() end
		return
	end

	local cam = workspace.CurrentCamera
	if not cam then return end
	local camPos = cam.CFrame.Position
	ensureHlFolder()

	-- collect matching, living targets with their distance
	local found = {}
	for _, model in ipairs(getTargetModels()) do
		local hum = model:FindFirstChildOfClass("Humanoid")
		local head = model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")
		if hum and hum.Health > 0 and head and head:IsA("BasePart") then
			local kind, rank, isHwp, viaGear = espClassify(model)
			if kind then
				local dist = (head.Position - camPos).Magnitude
				if settings.ESPRange <= 0 or dist <= settings.ESPRange then
					table.insert(found, { model = model, hum = hum, head = head, dist = dist, kind = kind, rank = rank, hwp = isHwp, gear = viaGear })
				end
			end
		end
	end
	table.sort(found, function(a, b) return a.dist < b.dist end)

	local keep = {}
	for i = 1, math.min(#found, ESP_MAX_HIGHLIGHTS) do
		local f = found[i]
		keep[f.model] = true
		local e = espEntries[f.model]
		-- rebuild if the head changed (respawn) or the game destroyed / moved our instances
		if e and (e.tag.Adornee ~= f.head or e.hl.Adornee ~= f.model or e.hl.Parent ~= hlFolder or not e.tag.Parent) then
			espRemove(f.model)
			e = nil
		end
		e = e or espCreate(f.model, f.head)

		local col = (f.kind == "undercover" and ESP_UC_COLOR) or (f.kind == "hwp" and ESP_HWP_COLOR) or ESP_COLOR
		e.hl.FillColor = col
		e.hl.OutlineColor = col
		e.hl.FillTransparency = settings.ESPFill
		e.label.TextColor3 = col

		e.tag.Enabled = settings.ESPNames
		if settings.ESPNames then
			local p = Players:GetPlayerFromCharacter(f.model)
			local parts = {}
			if f.kind == "undercover" then table.insert(parts, f.gear and "UNDERCOVER?" or "UNDERCOVER") end
			if f.hwp then table.insert(parts, "HWP") end
			table.insert(parts, targetTeamName(f.model) or "?")
			if f.rank and settings.ESPShowRank then table.insert(parts, f.rank) end
			local info = table.concat(parts, " | ")
			e.label.Text = string.format("%s [%s] %dm", p and p.Name or f.model.Name, info, math.floor(f.dist))
			e.barBack.Visible = settings.ESPHealth
			if settings.ESPHealth then
				local frac = math.clamp(f.hum.Health / math.max(f.hum.MaxHealth, 1), 0, 1)
				e.barFill.Size = UDim2.fromScale(frac, 1)
				e.barFill.BackgroundColor3 = Color3.fromRGB(220, 60, 50):Lerp(Color3.fromRGB(110, 220, 80), frac)
			end
		end
	end
	for model in pairs(espEntries) do
		if not keep[model] then espRemove(model) end
	end
end

toggleHooks.ESP = function()
	espUpdate() -- show / hide immediately instead of waiting for the next tick
end

-- debug: prints what the ESP can see for every player, so a missed undercover / rank can be spotted
toggleHooks.espDebug = function()
	print("[AimAssist360] ESP scan (text the ESP reads -> result):")
	for _, model in ipairs(getTargetModels()) do
		local kind, rank, isHwp, viaGear = espClassify(model)
		local p = Players:GetPlayerFromCharacter(model)
		print("  ", p and p.Name or model.Name, "| text:", table.concat(espStrings(model), ","), "| tools:", table.concat(espGear(model), ","),
			"->", kind or "no match", rank or "", isHwp and "HWP" or "", viaGear and "(by gear)" or "")
	end
end

-- ticks 4x per second; stops by itself when the guide ScreenGui is destroyed (script re-run)
local espAccum = 0
local espErrored = false
local espConn
espConn = RunService.Heartbeat:Connect(function(dt)
	if not gui or not gui.Parent then
		espConn:Disconnect()
		espFolder:Destroy()
		hlFolder:Destroy()
		return
	end
	espAccum += dt
	if espAccum >= 0.25 then
		espAccum = 0
		local ok, err = pcall(espUpdate)
		if not ok and not espErrored then
			espErrored = true
			warn("[AimAssist360] ESP error: " .. tostring(err))
		end
	end
end)
end

---------------------------------------------------------------- player tracker ESP (find one player by part of their name, any team)
do
local TRACK_COLOR = Color3.fromRGB(255, 214, 0)
local TRACK_MAX = 6 -- at most this many matches are outlined at once

local trackTags = Instance.new("Folder")
trackTags.Name = "TrackTags"
trackTags.Parent = gui

local trackHl = Instance.new("Folder")
trackHl.Name = "AimAssist360TrackHL"
local function ensureFolder()
	if trackHl.Parent ~= workspace then trackHl.Parent = workspace end
end
ensureFolder()

local entries = {} -- Player -> { hl, tag, label, barBack, barFill }
local lastStatus

local function setStatus(t)
	if t == lastStatus then return end
	lastStatus = t
	if toggleHooks.trackStatusSet then toggleHooks.trackStatusSet(t) end
end

local function removeEntry(plr)
	local e = entries[plr]
	if not e then return end
	entries[plr] = nil
	pcall(function() e.hl:Destroy() end)
	pcall(function() e.tag:Destroy() end)
end

local function clearAll()
	for plr in pairs(entries) do removeEntry(plr) end
end

local function createEntry(plr, model, head)
	ensureFolder()
	local hl = Instance.new("Highlight")
	hl.Name = "TrackESP"
	hl.FillColor = TRACK_COLOR
	hl.OutlineColor = TRACK_COLOR
	hl.OutlineTransparency = 0
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Adornee = model
	hl.Parent = trackHl

	local tag = Instance.new("BillboardGui")
	tag.Name = "TrackESPTag"
	tag.Size = UDim2.fromOffset(260, 40)
	tag.StudsOffset = Vector3.new(0, 3, 0)
	tag.AlwaysOnTop = true
	tag.Adornee = head
	tag.Parent = trackTags

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 0, 24)
	label.BackgroundTransparency = 1
	label.TextColor3 = TRACK_COLOR
	label.TextStrokeTransparency = 0.2
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.Parent = tag
	local cap = Instance.new("UITextSizeConstraint")
	cap.MaxTextSize = 17
	cap.MinTextSize = 8
	cap.Parent = label

	local barBack = Instance.new("Frame")
	barBack.AnchorPoint = Vector2.new(0.5, 0)
	barBack.Position = UDim2.new(0.5, 0, 0, 28)
	barBack.Size = UDim2.fromOffset(110, 6)
	barBack.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	barBack.BackgroundTransparency = 0.25
	barBack.BorderSizePixel = 0
	barBack.Parent = tag
	Instance.new("UICorner", barBack).CornerRadius = UDim.new(1, 0)
	local barStroke = Instance.new("UIStroke")
	barStroke.Color = Color3.new(0, 0, 0)
	barStroke.Thickness = 1
	barStroke.Parent = barBack
	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(1, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(110, 220, 80)
	barFill.BorderSizePixel = 0
	barFill.Parent = barBack
	Instance.new("UICorner", barFill).CornerRadius = UDim.new(1, 0)

	entries[plr] = { hl = hl, tag = tag, label = label, barBack = barBack, barFill = barFill }
	return entries[plr]
end

local function trackUpdate()
	if not settings.TrackESP then
		if next(entries) then clearAll() end
		setStatus("Tracking: off")
		return
	end
	local query = tostring(settings.TrackName or ""):lower():match("^%s*(.-)%s*$")
	if query == "" then
		if next(entries) then clearAll() end
		setStatus("Tracking: type part of a name above")
		return
	end

	local cam = workspace.CurrentCamera
	if not cam then return end
	local camPos = cam.CFrame.Position
	ensureFolder()

	local matches = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= player and (p.Name:lower():find(query, 1, true) or p.DisplayName:lower():find(query, 1, true)) then
			table.insert(matches, p)
		end
	end
	if #matches == 0 then
		if next(entries) then clearAll() end
		setStatus("Tracking: nobody here matches \"" .. query .. "\"")
		return
	end

	local keep, shown, firstDist = {}, 0, nil
	for _, p in ipairs(matches) do
		local model = p.Character
		local hum = model and model:FindFirstChildOfClass("Humanoid")
		local head = model and (model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart"))
		if shown < TRACK_MAX and hum and hum.Health > 0 and head and head:IsA("BasePart") then
			shown += 1
			keep[p] = true
			local dist = (head.Position - camPos).Magnitude
			firstDist = firstDist or dist

			local e = entries[p]
			if e and (e.tag.Adornee ~= head or e.hl.Adornee ~= model or e.hl.Parent ~= trackHl or not e.tag.Parent) then
				removeEntry(p)
				e = nil
			end
			e = e or createEntry(p, model, head)

			e.hl.FillTransparency = settings.ESPFill
			local who = p.DisplayName ~= p.Name and (p.DisplayName .. " (@" .. p.Name .. ")") or p.Name
			e.label.Text = string.format("%s [%s] %dm", who, p.Team and p.Team.Name or "No team", math.floor(dist))
			e.barBack.Visible = settings.ESPHealth
			if settings.ESPHealth then
				local frac = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
				e.barFill.Size = UDim2.fromScale(frac, 1)
				e.barFill.BackgroundColor3 = Color3.fromRGB(220, 60, 50):Lerp(Color3.fromRGB(110, 220, 80), frac)
			end
		end
	end
	for plr in pairs(entries) do
		if not keep[plr] then removeEntry(plr) end
	end

	if shown == 0 then
		setStatus("Tracking: " .. matches[1].Name .. (#matches > 1 and (" +" .. (#matches - 1)) or "") .. " (not spawned)")
	elseif #matches == 1 then
		setStatus("Tracking: " .. matches[1].Name .. " - " .. math.floor(firstDist) .. "m")
	else
		setStatus("Tracking: " .. #matches .. " players match")
	end
end

toggleHooks.TrackESP = trackUpdate
toggleHooks.trackRefresh = trackUpdate

local accum, errored, conn = 0, false, nil
conn = RunService.Heartbeat:Connect(function(dt)
	if not gui or not gui.Parent then
		conn:Disconnect()
		trackTags:Destroy()
		trackHl:Destroy()
		return
	end
	accum += dt
	if accum >= 0.15 then
		accum = 0
		local ok, err = pcall(trackUpdate)
		if not ok and not errored then
			errored = true
			warn("[AimAssist360] tracker error: " .. tostring(err))
		end
	end
end)
end

---------------------------------------------------------------- guide sounds
local function playSound(kind)
	if not settings.MenuSounds then return end
	local def = MENU_SOUNDS[kind]
	if not def or def.id == "" then return end
	local snd = Instance.new("Sound")
	snd.SoundId = def.id
	snd.Volume = (def.vol or 0.5) * settings.SoundVolume
	snd.PlaybackSpeed = def.speed or 1
	snd.Parent = gui
	snd:Play()
	task.delay(3, function() snd:Destroy() end)
end

---------------------------------------------------------------- UI: Xbox 360 guide
-- Modelled on the 360 guide: slate "blades" with rotated text on both sides, the active blade
-- opens a light list with a green highlight bar. Blades: Players | <your name> | Media | Settings.
-- Media holds every feature. Mouse: hover/click. Keyboard: Up/Down, Enter (A), Backspace (B),
-- Left/Right (slider value, otherwise switch blade), X = aim assist on/off, Y = Settings.
local FONT = Enum.Font.SourceSans
local FONT_B = Enum.Font.SourceSansBold
local WHITE = Color3.new(1, 1, 1)
local DARK = Color3.fromRGB(52, 52, 52)
local ROW_BG = Color3.fromRGB(226, 229, 232)
local SEP = Color3.fromRGB(174, 178, 183)
local SLATE_TOP, SLATE_BOT = Color3.fromRGB(91, 106, 122), Color3.fromRGB(67, 80, 94)
local BLADE_TXT = Color3.fromRGB(228, 233, 238)
local STRIP_TOP, STRIP_BOT = Color3.fromRGB(211, 214, 218), Color3.fromRGB(181, 185, 190)
local STRIP_TXT = Color3.fromRGB(78, 82, 87)
local CONTENT_TOP, CONTENT_BOT = Color3.fromRGB(224, 227, 230), Color3.fromRGB(201, 205, 210)
local GREEN_TOP, GREEN_BOT = Color3.fromRGB(118, 180, 19), Color3.fromRGB(88, 151, 5)
local GREEN = Color3.fromRGB(126, 190, 33)

local PW, PH = 1093, 473        -- effective size matches reference at the current viewport scaling
local THIN, STRIP = 68, 95      -- Xbox 360 blade proportions
local HEAD_H, FOOT_H = 72, 58
local ROW_H = 63
local FOOTBAR = 48            -- height of the "Sorted by ... / x of N" bar on the Players blade
local ORDER = { "Marketplace", "Games", "Home", "Media", "Settings" } -- blades
local PAGE_NAMES = { "Marketplace", "Games", "Home", "Media", "Settings", "Players" } -- Players = the Friends list, opened from Home (no blade of its own)
local BLADE_TEXT = { Marketplace = "Marketplace", Games = "Games", Home = player.DisplayName, Media = "Media", Settings = "Settings" }

-- the real guide blurs and dims the game behind it
local Lighting = game:GetService("Lighting")
for _, o in ipairs(Lighting:GetChildren()) do
	if o.Name == "GuideBlur360" then o:Destroy() end
end
local blur = Instance.new("BlurEffect")
blur.Name = "GuideBlur360"
blur.Size = 0
blur.Parent = Lighting

-- darkened backdrop (the real guide dims the game heavily)
local dim = Instance.new("Frame")
dim.Name = "Dim"
dim.Size = UDim2.fromScale(1, 1)
dim.BackgroundColor3 = Color3.new(0, 0, 0)
dim.BackgroundTransparency = 0.2
dim.BorderSizePixel = 0
dim.Active = true
dim.Visible = false
dim.Parent = gui

local window = Instance.new("CanvasGroup") -- transparent root: header + panel + footer (a group so it fades as one)
window.Name = "Guide"
window.AnchorPoint = Vector2.new(0.5, 0.5)
window.Position = UDim2.fromScale(0.5, 0.5)
window.Size = UDim2.fromOffset(PW, HEAD_H + PH + FOOT_H)
window.BackgroundTransparency = 1
window.GroupTransparency = 1
window.Visible = false
window.Parent = gui
local windowScale = Instance.new("UIScale", window)

-- invisible modal button: frees the mouse cursor while the guide is open (first person / shift lock)
local modalBtn = Instance.new("TextButton")
modalBtn.Size = UDim2.fromOffset(0, 0)
modalBtn.BackgroundTransparency = 1
modalBtn.Text = ""
modalBtn.Modal = false
modalBtn.Parent = window

-- second modal button, parented straight to the ScreenGui (always visible), used by the free-cursor key
local freeModalBtn = Instance.new("TextButton")
freeModalBtn.Name = "FreeCursorModal"
freeModalBtn.Size = UDim2.fromOffset(0, 0)
freeModalBtn.BackgroundTransparency = 1
freeModalBtn.Text = ""
freeModalBtn.Modal = false
freeModalBtn.Parent = gui

---- header: title, gamer picture, spinner, clock
local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Size = UDim2.fromOffset(320, 74)
title.Text = "Xbox Guide"
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = WHITE
title.Font = FONT
title.TextSize = 34
title.Parent = window

local avatar = Instance.new("ImageLabel")
avatar.Position = UDim2.fromOffset(512, 0)
avatar.Size = UDim2.fromOffset(72, 72)
avatar.BackgroundColor3 = Color3.fromRGB(40, 90, 80)
avatar.BorderSizePixel = 0
avatar.Parent = window
local avatarStroke = Instance.new("UIStroke")
avatarStroke.Color = Color3.fromRGB(150, 205, 205)
avatarStroke.Thickness = 2
avatarStroke.Parent = avatar
task.spawn(function()
	local ok, img = pcall(function()
		return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
	end)
	if ok and img then avatar.Image = img end
end)

local spinner = Instance.new("Frame") -- green arc that rotates, like the guide's activity ring
spinner.AnchorPoint = Vector2.new(1, 0)
spinner.Size = UDim2.fromOffset(28, 28)
spinner.BackgroundTransparency = 1
spinner.Parent = window
Instance.new("UICorner", spinner).CornerRadius = UDim.new(1, 0)
local spinStroke = Instance.new("UIStroke")
spinStroke.Thickness = 3
spinStroke.Color = WHITE
spinStroke.Parent = spinner
local spinGrad = Instance.new("UIGradient")
spinGrad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(140, 215, 40)),
	ColorSequenceKeypoint.new(0.28, Color3.fromRGB(140, 215, 40)),
	ColorSequenceKeypoint.new(0.281, Color3.fromRGB(58, 62, 58)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(58, 62, 58)),
})
spinGrad.Parent = spinStroke

local clockLabel = Instance.new("TextLabel")
clockLabel.AnchorPoint = Vector2.new(1, 0.5)
clockLabel.BackgroundTransparency = 1
clockLabel.Size = UDim2.fromOffset(180, 34)
clockLabel.Text = ""
clockLabel.TextXAlignment = Enum.TextXAlignment.Right
clockLabel.TextColor3 = WHITE
clockLabel.Font = FONT
clockLabel.TextSize = 30
clockLabel.Parent = window

---- panel: blades + content
local panel = Instance.new("Frame")
panel.Position = UDim2.fromOffset(0, HEAD_H)
panel.Size = UDim2.fromOffset(PW, PH)
panel.BackgroundTransparency = 1
panel.Parent = window

local content = Instance.new("Frame")
content.BackgroundColor3 = WHITE
content.BorderSizePixel = 0
content.ClipsDescendants = true
content.Parent = panel
local contentGrad = Instance.new("UIGradient")
contentGrad.Rotation = 90
contentGrad.Color = ColorSequence.new(CONTENT_TOP, CONTENT_BOT)
contentGrad.Parent = content
for _, side in ipairs({ "L", "R" }) do -- soft inner shadow where the list meets the blades
	local sh = Instance.new("Frame")
	sh.AnchorPoint = Vector2.new(side == "R" and 1 or 0, 0)
	sh.Position = UDim2.new(side == "R" and 1 or 0, 0, 0, 0)
	sh.Size = UDim2.new(0, 10, 1, 0)
	sh.BackgroundColor3 = Color3.new(0, 0, 0)
	sh.BorderSizePixel = 0
	sh.ZIndex = 6
	sh.Parent = content
	local shg = Instance.new("UIGradient")
	shg.Transparency = side == "R"
		and NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.92) })
		or NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.92), NumberSequenceKeypoint.new(1, 1) })
	shg.Parent = sh
end

local pages, blades = {}, {}
local curTab = "Home"
local curPage = nil
local rebuildPlayers -- forward declaration
local cycleSort
local marketRefresh
local refreshGameStats
local isOpen = false
local footPad
local playersFooter, yHintLabel -- set further down

for _, name in ipairs(PAGE_NAMES) do
	local sc = Instance.new("ScrollingFrame")
	sc.Name = name
	sc.Size = UDim2.new(1, 0, 1, name == "Players" and -FOOTBAR or 0)
	sc.BackgroundTransparency = 1
	sc.BorderSizePixel = 0
	sc.ScrollBarThickness = 3
	sc.ScrollBarImageTransparency = 0.3
	sc.ScrollBarImageColor3 = Color3.fromRGB(110, 124, 140)
	sc.CanvasSize = UDim2.new()
	sc.AutomaticCanvasSize = Enum.AutomaticSize.Y
	sc.ScrollingDirection = Enum.ScrollingDirection.Y
	sc.Visible = false
	sc.Parent = content
	local lay = Instance.new("UIListLayout")
	lay.SortOrder = Enum.SortOrder.LayoutOrder
	lay.Parent = sc
	pages[name] = { scroll = sc, items = {}, cur = nil, viewH = (name == "Players") and (PH - FOOTBAR) or PH }
	if not table.find(ORDER, name) then continue end -- sub-pages get no blade

	local b = Instance.new("TextButton")
	b.BackgroundColor3 = WHITE
	b.BorderSizePixel = 0
	b.AutoButtonColor = false
	b.Text = ""
	b.ClipsDescendants = true
	b.Parent = panel
	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Parent = b
	local lbl = Instance.new("TextLabel") -- rotated 90 degrees, reads top to bottom
	lbl.AnchorPoint = Vector2.new(0.5, 0.5)
	lbl.Position = UDim2.fromScale(0.5, 0.5)
	lbl.Size = UDim2.new(0, PH, 1, 0)
	lbl.Rotation = 90
	lbl.BackgroundTransparency = 1
	lbl.Text = BLADE_TEXT[name]
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Font = FONT
	lbl.TextSize = 29
	lbl.Parent = b
	local lp = Instance.new("UIPadding")
	lp.PaddingLeft = UDim.new(0, 22)
	lp.Parent = lbl
	local hl = Instance.new("Frame") -- light edge
	hl.Size = UDim2.new(0, 1, 1, 0)
	hl.BorderSizePixel = 0
	hl.Parent = b
	local shd = Instance.new("Frame") -- dark edge
	shd.AnchorPoint = Vector2.new(1, 0)
	shd.Position = UDim2.new(1, 0, 0, 0)
	shd.Size = UDim2.new(0, 1, 1, 0)
	shd.BorderSizePixel = 0
	shd.Parent = b
	blades[name] = { frame = b, grad = grad, label = lbl, hl = hl, sh = shd }
end

local TWEEN = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local function layoutBlades(animate)
	local a = table.find(ORDER, curTab == "Players" and "Home" or curTab) or 2
	local n = #ORDER
	local contentR = PW - THIN * (n - a)
	local activeX = THIN * (a - 1)
	for i, name in ipairs(ORDER) do
		local b = blades[name]
		local tx, tw
		if i < a then
			tx, tw = THIN * (i - 1), THIN - 1
		elseif i == a then
			tx, tw = activeX, STRIP
		else
			tx, tw = contentR + THIN * (i - a - 1) + 1, THIN - 1
		end
		local pos, size = UDim2.fromOffset(tx, 0), UDim2.fromOffset(tw, PH)
		if animate then
			TweenService:Create(b.frame, TWEEN, { Position = pos, Size = size }):Play()
		else
			b.frame.Position, b.frame.Size = pos, size
		end
		if i == a then
			b.grad.Color = ColorSequence.new(STRIP_TOP, STRIP_BOT)
			b.label.TextColor3 = STRIP_TXT
			b.hl.BackgroundColor3, b.sh.BackgroundColor3 = Color3.fromRGB(246, 247, 249), Color3.fromRGB(150, 155, 162)
		else
			b.grad.Color = ColorSequence.new(SLATE_TOP, SLATE_BOT)
			b.label.TextColor3 = BLADE_TXT
			b.hl.BackgroundColor3, b.sh.BackgroundColor3 = Color3.fromRGB(138, 152, 168), Color3.fromRGB(46, 56, 68)
		end
	end
	local cx = activeX + STRIP
	local cpos, csize = UDim2.fromOffset(cx, 0), UDim2.fromOffset(contentR - cx, PH)
	if animate then
		TweenService:Create(content, TWEEN, { Position = cpos, Size = csize }):Play()
	else
		content.Position, content.Size = cpos, csize
	end
	title.Position = UDim2.fromOffset(activeX, 0)
	if footPad then footPad.PaddingLeft = UDim.new(0, activeX) end
	clockLabel.Position = UDim2.fromOffset(contentR, 57)
	spinner.Position = UDim2.fromOffset(contentR - 2, 2)
end

---- selection model
local function paintItem(item, sel)
	item.sel.Visible = sel
	for _, l in ipairs(item.texts) do
		l.TextColor3 = sel and WHITE or (l:GetAttribute("Col") or DARK)
	end
	if item.fill then
		item.fill.BackgroundColor3 = sel and WHITE or DARK
		item.track.BackgroundColor3 = sel and Color3.fromRGB(52, 98, 6) or Color3.fromRGB(172, 177, 183)
	end
end

local function selectItem(pg, item)
	if pg.cur == item then return end
	if pg.cur then paintItem(pg.cur, false) end
	pg.cur = item
	if item then paintItem(item, true) end
	if pg.onSelect then pg.onSelect(item) end
end

local function selectableItems(pg)
	local t = {}
	for _, it in ipairs(pg.items) do
		if it.kind ~= "section" and it.kind ~= "info" then table.insert(t, it) end
	end
	return t
end

local function ensureVisible(pg, item)
	local sc = pg.scroll
	local top = item.row.Position.Y.Offset
	local bottom = top + item.row.Size.Y.Offset
	local cp = sc.CanvasPosition.Y
	if top < cp then
		sc.CanvasPosition = Vector2.new(0, math.max(0, top - 36))
	elseif bottom > cp + (pg.viewH or PH) then
		sc.CanvasPosition = Vector2.new(0, bottom - (pg.viewH or PH))
	end
end

local function moveSel(delta)
	local pg = pages[curTab]
	local list = selectableItems(pg)
	if #list == 0 then return end
	local idx = table.find(list, pg.cur) or (delta > 0 and 0 or #list + 1)
	idx = math.clamp(idx + delta, 1, #list)
	if list[idx] ~= pg.cur then playSound("tick") end
	selectItem(pg, list[idx])
	ensureVisible(pg, list[idx])
end

local function slideIn(pg)
	pg.scroll.Position = UDim2.fromOffset(34, 0)
	TweenService:Create(pg.scroll, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Position = UDim2.fromOffset(0, 0) }):Play()
end

local function selectTab(name)
	curTab = name
	title.Text = (name == "Players") and "Community" or "Xbox Guide"
	for n, pg in pairs(pages) do pg.scroll.Visible = (n == name) end
	layoutBlades(isOpen == true)
	if playersFooter then playersFooter.Visible = (name == "Players") end
	if yHintLabel then yHintLabel.Text = (name == "Players") and "Change Sort" or "Settings" end
	local pg = pages[name]
	if isOpen then slideIn(pg) end
	if name == "Players" and rebuildPlayers then rebuildPlayers() end
	if name == "Marketplace" and marketRefresh then marketRefresh(false) end
	if name == "Games" and refreshGameStats then refreshGameStats() end
	if not pg.cur then
		local list = selectableItems(pg)
		if list[1] then selectItem(pg, list[1]) end
	end
end

local function switchTab(delta)
	playSound("tick")
	local idx = table.find(ORDER, curTab == "Players" and "Home" or curTab) or 1
	idx = ((idx - 1 + delta) % #ORDER) + 1
	selectTab(ORDER[idx])
end

for _, name in ipairs(ORDER) do
	blades[name].frame.MouseButton1Click:Connect(function()
		if curTab ~= name then
			playSound("tick")
			selectTab(name)
		end
	end)
end

---- footer: button hints (A Select, B Back, X Aim Assist, Y Settings)
local footer = Instance.new("Frame")
footer.Position = UDim2.fromOffset(0, HEAD_H + PH + 8)
footer.Size = UDim2.new(1, 0, 0, 40)
footer.BackgroundTransparency = 1
footer.Parent = window
local footLayout = Instance.new("UIListLayout")
footLayout.FillDirection = Enum.FillDirection.Horizontal
footLayout.VerticalAlignment = Enum.VerticalAlignment.Center
footLayout.SortOrder = Enum.SortOrder.LayoutOrder
footLayout.Padding = UDim.new(0, 24)
footLayout.Parent = footer
footPad = Instance.new("UIPadding")
footPad.Parent = footer

local function makeHint(order, letter, color, txt, callback)
	local g = Instance.new("TextButton")
	g.AutomaticSize = Enum.AutomaticSize.X
	g.Size = UDim2.fromOffset(0, 40)
	g.BackgroundTransparency = 1
	g.AutoButtonColor = false
	g.Text = ""
	g.LayoutOrder = order
	g.Parent = footer
	local l = Instance.new("UIListLayout")
	l.FillDirection = Enum.FillDirection.Horizontal
	l.VerticalAlignment = Enum.VerticalAlignment.Center
	l.Padding = UDim.new(0, 8)
	l.Parent = g
	local glyph = Instance.new("TextLabel")
	glyph.Size = UDim2.fromOffset(29, 29)
	glyph.BackgroundColor3 = color
	glyph.Text = letter
	glyph.TextColor3 = WHITE
	glyph.Font = FONT_B
	glyph.TextSize = 20
	glyph.LayoutOrder = 1
	glyph.Parent = g
	Instance.new("UICorner", glyph).CornerRadius = UDim.new(1, 0)
	local gs = Instance.new("UIStroke")
	gs.Color = Color3.fromRGB(255, 255, 255)
	gs.Transparency = 0.5
	gs.Thickness = 1.5
	gs.Parent = glyph
	local gg = Instance.new("UIGradient")
	gg.Rotation = 90
	gg.Color = ColorSequence.new(color:Lerp(WHITE, 0.4), color:Lerp(Color3.new(0, 0, 0), 0.25))
	gg.Parent = glyph
	local t = Instance.new("TextLabel")
	t.AutomaticSize = Enum.AutomaticSize.X
	t.Size = UDim2.fromOffset(0, 40)
	t.BackgroundTransparency = 1
	t.Text = txt
	t.TextColor3 = WHITE
	t.Font = FONT
	t.TextSize = 27
	t.LayoutOrder = 2
	t.Parent = g
	if callback then g.MouseButton1Click:Connect(callback) end
	return g, t
end

---- open / close
-- blades slide in from the sides and the list unfolds on open; they slide back out on close
local bladeTweens = {}
local function playBladeAnim(opening)
	for _, t in ipairs(bladeTweens) do t:Cancel() end
	bladeTweens = {}
	local a = table.find(ORDER, curTab == "Players" and "Home" or curTab) or 3
	local info = opening and TweenInfo.new(0.34, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		or TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local function go(inst, props)
		local t = TweenService:Create(inst, info, props)
		table.insert(bladeTweens, t)
		t:Play()
	end
	for i, name in ipairs(ORDER) do
		local f = blades[name].frame
		local dir = (i < a and -1) or (i > a and 1) or 0
		if opening then
			local finalPos = f.Position
			f.Position = finalPos + UDim2.fromOffset(dir * 150, 0)
			go(f, { Position = finalPos })
		else
			go(f, { Position = f.Position + UDim2.fromOffset(dir * 90, 0) })
		end
	end
	local finalSize = content.Size
	if opening then
		content.Size = UDim2.fromOffset(math.max(finalSize.X.Offset * 0.6, 1), finalSize.Y.Offset)
		go(content, { Size = finalSize })
	else
		go(content, { Size = UDim2.fromOffset(math.max(finalSize.X.Offset * 0.8, 1), finalSize.Y.Offset) })
	end
end

local anim = Instance.new("NumberValue") -- pop animation factor
anim.Value = 0.85

local function setOpen(open)
	if open == isOpen then return end
	playSound(open and "open" or "close")
	isOpen = open
	uiBusy = math.max(0, uiBusy + (open and 1 or -1)) -- pause aiming while the guide is open
	modalBtn.Modal = open
	local ease = open and Enum.EasingDirection.Out or Enum.EasingDirection.In
	local fast = TweenInfo.new(open and 0.2 or 0.12, Enum.EasingStyle.Quad, ease)
	if open then
		layoutBlades(false)
		dim.Visible = true
		window.Visible = true
		anim.Value = 0.9
		window.GroupTransparency = 1
		dim.BackgroundTransparency = 1
		slideIn(pages[curTab])
		playBladeAnim(true)
	else
		playBladeAnim(false)
	end
	TweenService:Create(anim, fast, { Value = open and 1 or 0.9 }):Play()
	TweenService:Create(dim, fast, { BackgroundTransparency = open and 0.25 or 1 }):Play()
	TweenService:Create(blur, fast, { Size = open and 22 or 0 }):Play()
	local tw = TweenService:Create(window, fast, { GroupTransparency = open and 0 or 1 })
	tw.Completed:Connect(function()
		if not isOpen then
			window.Visible = false
			dim.Visible = false
		end
	end)
	tw:Play()
end

-- always-visible green orb (bottom-left): opens the guide; ring turns red when aim assist is off
local chip = Instance.new("TextButton")
chip.AnchorPoint = Vector2.new(0, 1)
chip.Position = UDim2.new(0, 20, 1, -20)
chip.Size = UDim2.fromOffset(42, 42)
chip.BackgroundColor3 = GREEN
chip.AutoButtonColor = false
chip.Text = "X"
chip.TextColor3 = WHITE
chip.Font = FONT_B
chip.TextSize = 24
chip.Parent = gui
Instance.new("UICorner", chip).CornerRadius = UDim.new(1, 0)
local chipGrad = Instance.new("UIGradient")
chipGrad.Rotation = 90
chipGrad.Color = ColorSequence.new(Color3.fromRGB(190, 235, 110), Color3.fromRGB(58, 98, 12))
chipGrad.Parent = chip
local chipStroke = Instance.new("UIStroke")
chipStroke.Thickness = 2.5
chipStroke.Parent = chip
chip.MouseButton1Click:Connect(function() setOpen(not isOpen) end)

---------------------------------------------------------------- UI: widgets
local order = 0
local function nextOrder() order += 1 return order end

local function newItem(kind, height)
	local pg = curPage
	local row = Instance.new("TextButton")
	row.Size = UDim2.new(1, 0, 0, height)
	row.BackgroundColor3 = ROW_BG
	row.BorderSizePixel = 0
	row.AutoButtonColor = false
	row.Text = ""
	row.LayoutOrder = nextOrder()
	row.Parent = pg.scroll

	local selFrame = Instance.new("Frame") -- green highlight bar
	selFrame.Size = UDim2.fromScale(1, 1)
	selFrame.BackgroundColor3 = WHITE
	selFrame.BorderSizePixel = 0
	selFrame.Visible = false
	selFrame.ZIndex = 1
	selFrame.Parent = row
	local sg = Instance.new("UIGradient")
	sg.Rotation = 90
	sg.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(126, 190, 28)),
		ColorSequenceKeypoint.new(0.47, Color3.fromRGB(112, 177, 20)),
		ColorSequenceKeypoint.new(0.53, Color3.fromRGB(102, 166, 12)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(90, 151, 8)),
	})
	sg.Parent = selFrame
	local topLine = Instance.new("Frame") -- thin bright edge on top of the bar
	topLine.Size = UDim2.new(1, 0, 0, 1)
	topLine.BackgroundColor3 = Color3.fromRGB(184, 230, 104)
	topLine.BorderSizePixel = 0
	topLine.Parent = selFrame
	local botLine = Instance.new("Frame")
	botLine.AnchorPoint = Vector2.new(0, 1)
	botLine.Position = UDim2.new(0, 0, 1, 0)
	botLine.Size = UDim2.new(1, 0, 0, 1)
	botLine.BackgroundColor3 = Color3.fromRGB(58, 108, 0)
	botLine.BorderSizePixel = 0
	botLine.Parent = selFrame

	local sep = Instance.new("Frame")
	sep.AnchorPoint = Vector2.new(0, 1)
	sep.Position = UDim2.new(0, 0, 1, 0)
	sep.Size = UDim2.new(1, 0, 0, 1)
	sep.BackgroundColor3 = SEP
	sep.BorderSizePixel = 0
	sep.ZIndex = 3
	sep.Parent = row

	local item = { row = row, kind = kind, sel = selFrame, texts = {} }
	table.insert(pg.items, item)
	if kind ~= "section" and kind ~= "info" then
		row.MouseEnter:Connect(function()
			if pg.cur ~= item then playSound("tick") end
			selectItem(pg, item)
		end)
		row.MouseButton1Click:Connect(function()
			if item.activate then
				playSound("select")
				item.activate()
			end
		end)
	end
	return item
end

local function addText(item, txt, align, pos, size)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.ZIndex = 2
	l.Text = txt
	l.TextXAlignment = align
	l.TextColor3 = DARK
	l.Font = FONT
	l.TextSize = 30
	l.Position = pos
	l.Size = size
	l.Parent = item.row
	table.insert(item.texts, l)
	return l
end

local function makeSection(txt)
	local item = newItem("section", 32)
	item.row.BackgroundColor3 = Color3.fromRGB(204, 209, 215)
	local l = addText(item, string.upper(txt), Enum.TextXAlignment.Left, UDim2.fromOffset(18, 0), UDim2.new(1, -36, 1, 0))
	l.Font = FONT_B
	l.TextSize = 21
	l.TextColor3 = Color3.fromRGB(86, 96, 108)
end

-- action row; the returned handle supports btn.Text = "..."
local function makeButton(txt, callback)
	local item = newItem("button", ROW_H)
	local lbl = addText(item, txt, Enum.TextXAlignment.Left, UDim2.fromOffset(18, 0), UDim2.new(1, -36, 1, 0))
	item.activate = callback
	return setmetatable({}, {
		__newindex = function(_, k, v) if k == "Text" then lbl.Text = v end end,
		__index = function(_, k)
			if k == "Text" then return lbl.Text end
			if k == "row" then return item.row end
		end,
	})
end

local toggleRefreshers = {} -- key -> list of refresh functions (a setting can appear on several blades)
local function refreshToggles(key)
	for _, f in ipairs(toggleRefreshers[key] or {}) do f() end
end

local function makeToggle(name, key)
	local item = newItem("toggle", ROW_H)
	addText(item, name, Enum.TextXAlignment.Left, UDim2.fromOffset(18, 0), UDim2.new(0.7, -18, 1, 0))
	local val = addText(item, "", Enum.TextXAlignment.Right, UDim2.new(0.7, 0, 0, 0), UDim2.new(0.3, -18, 1, 0))
	val.Font = FONT_B
	local function refresh() val.Text = settings[key] and "On" or "Off" end
	item.activate = function()
		settings[key] = not settings[key]
		if key == "Enabled" and not settings.Enabled then lockedTarget = nil end
		refreshToggles(key)
		if toggleHooks[key] then toggleHooks[key]() end
	end
	toggleRefreshers[key] = toggleRefreshers[key] or {}
	table.insert(toggleRefreshers[key], refresh)
	refresh()
end

local function makeSlider(name, key, minV, maxV, decimals)
	local item = newItem("slider", 78)
	addText(item, name, Enum.TextXAlignment.Left, UDim2.fromOffset(18, 4), UDim2.new(0.6, -18, 0, 34))
	local val = addText(item, "", Enum.TextXAlignment.Right, UDim2.new(0.6, 0, 0, 4), UDim2.new(0.4, -18, 0, 34))
	val.Font = FONT_B

	local bar = Instance.new("Frame")
	bar.Position = UDim2.fromOffset(18, 48)
	bar.Size = UDim2.new(1, -36, 0, 9)
	bar.BackgroundColor3 = Color3.fromRGB(172, 177, 183)
	bar.BorderSizePixel = 0
	bar.Active = true
	bar.ZIndex = 2
	bar.Parent = item.row
	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = DARK
	fill.BorderSizePixel = 0
	fill.ZIndex = 2
	fill.Parent = bar
	item.track, item.fill = bar, fill

	local function refresh()
		local a = math.clamp((settings[key] - minV) / (maxV - minV), 0, 1)
		fill.Size = UDim2.new(a, 0, 1, 0)
		val.Text = string.format("%." .. decimals .. "f", settings[key])
	end
	local function setValue(v)
		local mult = 10 ^ decimals
		settings[key] = math.floor(math.clamp(v, minV, maxV) * mult + 0.5) / mult
		refresh()
	end
	item.adjust = function(dir) setValue(settings[key] + dir * (maxV - minV) / 20) end

	local dragging = false
	local function setFromX(x)
		local a = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
		setValue(minV + (maxV - minV) * a)
	end
	bar.InputBegan:Connect(function(i)
		if isPress(i) then
			dragging = true
			uiBusy += 1
			setFromX(i.Position.X)
		end
	end)
	UserInputService.InputChanged:Connect(function(i)
		if dragging and isMove(i) then setFromX(i.Position.X) end
	end)
	UserInputService.InputEnded:Connect(function(i)
		if dragging and isPress(i) then
			dragging = false
			uiBusy = math.max(0, uiBusy - 1)
		end
	end)
	refresh()
end

---------------------------------------------------------------- UI: keybinds
local rebinding = nil -- name of the bind being rebound
local bindButtons, bindLabels = {}, {}

local function makeBindRow(label, key)
	bindLabels[key] = label
	local h = makeButton(label .. ": " .. bindName(binds[key]), function()
		rebinding = key
		bindButtons[key].Text = label .. ": press a key..."
	end)
	bindButtons[key] = h
end

-- the little orange / black "person" glyph from the friends list
local function personIcon(parent, color, pos)
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = pos
	f.Size = UDim2.fromOffset(18, 22)
	f.BackgroundTransparency = 1
	f.ZIndex = 3
	f.Parent = parent
	local head = Instance.new("Frame")
	head.Position = UDim2.fromOffset(4, 0)
	head.Size = UDim2.fromOffset(10, 10)
	head.BackgroundColor3 = color
	head.BorderSizePixel = 0
	head.ZIndex = 3
	head.Parent = f
	Instance.new("UICorner", head).CornerRadius = UDim.new(1, 0)
	local body = Instance.new("Frame")
	body.Position = UDim2.fromOffset(0, 11)
	body.Size = UDim2.fromOffset(18, 11)
	body.BackgroundColor3 = color
	body.BorderSizePixel = 0
	body.ZIndex = 3
	body.Parent = f
	Instance.new("UICorner", body).CornerRadius = UDim.new(0.45, 0)
	return f
end

---------------------------------------------------------------- UI: Home blade (your name)
-- Modelled on the 360 guide's profile blade: a plain list, first row highlighted.
-- "Friends" drops out into the server player list (sub-page, B goes back).
curPage = pages.Home
local friendsBtn = makeButton("Friends", function() selectTab("Players") end)
personIcon(friendsBtn.row, Color3.fromRGB(226, 84, 40), UDim2.new(1, -34, 0.5, 0))
makeToggle("Aim assist", "Enabled")
makeToggle("No recoil", "NoRecoil")
makeToggle("Wall check", "WallCheck")
makeToggle("Team ESP", "ESP")
makeButton("Open Media (all features)", function() selectTab("Media") end)
makeButton("Quick Settings", function() selectTab("Settings") end)
makeButton("Close guide", function() setOpen(false) end)

---------------------------------------------------------------- UI: Friends list (sub-page of Home, shows the server's players)
-- Everyone in the server, laid out like the 360 Community > Friends list: tab strip on top, rows with
-- avatar / gamertag / subtitle / orange person icon / status, green highlight, and a
-- "Sorted by ...  x of N" bar at the bottom. A = friend request prompt, Y = change sort.
local ORANGE = Color3.fromRGB(226, 84, 40)
local SUB_GRAY = Color3.fromRGB(120, 126, 134)
local ROW_LIGHT = Color3.fromRGB(240, 243, 246)
local StarterGui = game:GetService("StarterGui")
local SORT_MODES = { "name", "team", "display name" }
local sortIdx = 1
local thumbCache = {}
local sortLabel, countLabel
local updateFooter

local function loadThumb(img, userId)
	if thumbCache[userId] then
		img.Image = thumbCache[userId]
		return
	end
	task.spawn(function()
		local ok, url = pcall(function()
			return Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
		end)
		if ok and url then
			thumbCache[userId] = url
			pcall(function() img.Image = url end)
		end
	end)
end

-- tab strip at the top of the list: [slate] [ Friends (N Online) ] [slate]
local function makeFriendsHeader(n)
	local item = newItem("info", 48)
	item.row.BackgroundColor3 = Color3.fromRGB(92, 104, 118)
	local tab = Instance.new("Frame")
	tab.AnchorPoint = Vector2.new(0.5, 0)
	tab.Position = UDim2.fromScale(0.5, 0)
	tab.Size = UDim2.fromScale(0.6, 1)
	tab.BackgroundColor3 = ROW_LIGHT
	tab.BorderSizePixel = 0
	tab.ZIndex = 2
	tab.Parent = item.row
	personIcon(tab, Color3.fromRGB(30, 30, 30), UDim2.new(0, 38, 0.5, 0))
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(64, 0)
	l.Size = UDim2.new(1, -64, 1, 0)
	l.Text = string.format("Friends (%d Online)", n)
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextColor3 = DARK
	l.Font = FONT
	l.TextSize = 27
	l.ZIndex = 3
	l.Parent = tab
end

local function makePlayerRow(p)
	local item = newItem("player", 69)
	item.row.BackgroundColor3 = ROW_LIGHT
	item.userId = p.UserId

	local img = Instance.new("ImageLabel")
	img.Position = UDim2.fromOffset(5, 5)
	img.Size = UDim2.fromOffset(59, 59)
	img.BackgroundColor3 = Color3.fromRGB(60, 72, 84)
	img.BorderSizePixel = 0
	img.ZIndex = 2
	img.Parent = item.row
	loadThumb(img, p.UserId)

	local nameL = addText(item, p.Name, Enum.TextXAlignment.Left, UDim2.fromOffset(75, 4), UDim2.new(0.5, -80, 0, 34))
	nameL.TextSize = 28
	nameL.TextTruncate = Enum.TextTruncate.AtEnd

	local subText = p.Team and p.Team.Name or ((p.DisplayName ~= p.Name) and p.DisplayName or "")
	local subL = addText(item, subText, Enum.TextXAlignment.Left, UDim2.fromOffset(75, 37), UDim2.new(0.5, -80, 0, 26))
	subL.TextSize = 22
	subL.TextTruncate = Enum.TextTruncate.AtEnd
	subL:SetAttribute("Col", SUB_GRAY)
	subL.TextColor3 = SUB_GRAY

	personIcon(item.row, ORANGE, UDim2.new(0.52, 0, 0.5, 0))
	local st = addText(item, p == player and "Online (you)" or "Online", Enum.TextXAlignment.Left,
		UDim2.new(0.52, 22, 0, 0), UDim2.new(0.48, -30, 1, 0))
	st.TextSize = 28

	item.activate = function()
		if p ~= player then
			pcall(function() StarterGui:SetCore("PromptSendFriendRequest", p) end)
		end
	end
	return item
end

local function sortedPlayers()
	local list = Players:GetPlayers()
	local mode = SORT_MODES[sortIdx]
	table.sort(list, function(a, b)
		if mode == "team" then
			local ta, tb = (a.Team and a.Team.Name or "~"):lower(), (b.Team and b.Team.Name or "~"):lower()
			if ta ~= tb then return ta < tb end
		elseif mode == "display name" then
			local da, db = a.DisplayName:lower(), b.DisplayName:lower()
			if da ~= db then return da < db end
		end
		return a.Name:lower() < b.Name:lower()
	end)
	return list
end

local function playersSig(list)
	local t = { SORT_MODES[sortIdx] }
	for _, p in ipairs(list) do
		table.insert(t, p.UserId .. ":" .. (p.Team and p.Team.Name or "") .. ":" .. p.DisplayName)
	end
	return table.concat(t, "|")
end

-- bottom bar: "Sorted by name        3 of 12" (click it, or press Y, to change the sort)
local fbar = Instance.new("TextButton")
fbar.AnchorPoint = Vector2.new(0, 1)
fbar.Position = UDim2.new(0, 0, 1, 0)
fbar.Size = UDim2.new(1, 0, 0, FOOTBAR)
fbar.BackgroundColor3 = Color3.fromRGB(232, 235, 238)
fbar.BorderSizePixel = 0
fbar.AutoButtonColor = false
fbar.Text = ""
fbar.ZIndex = 5
fbar.Visible = false
fbar.Parent = content
local fbarLine = Instance.new("Frame")
fbarLine.Size = UDim2.new(1, 0, 0, 1)
fbarLine.BackgroundColor3 = SEP
fbarLine.BorderSizePixel = 0
fbarLine.ZIndex = 5
fbarLine.Parent = fbar
sortLabel = Instance.new("TextLabel")
sortLabel.BackgroundTransparency = 1
sortLabel.Position = UDim2.fromOffset(18, 0)
sortLabel.Size = UDim2.new(0.6, -18, 1, 0)
sortLabel.TextXAlignment = Enum.TextXAlignment.Left
sortLabel.TextColor3 = STRIP_TXT
sortLabel.Font = FONT
sortLabel.TextSize = 26
sortLabel.ZIndex = 5
sortLabel.Parent = fbar
countLabel = Instance.new("TextLabel")
countLabel.BackgroundTransparency = 1
countLabel.Position = UDim2.new(0.6, 0, 0, 0)
countLabel.Size = UDim2.new(0.4, -18, 1, 0)
countLabel.TextXAlignment = Enum.TextXAlignment.Right
countLabel.TextColor3 = STRIP_TXT
countLabel.Font = FONT
countLabel.TextSize = 26
countLabel.ZIndex = 5
countLabel.Parent = fbar
playersFooter = fbar

updateFooter = function()
	local pg = pages.Players
	sortLabel.Text = "Sorted by " .. SORT_MODES[sortIdx]
	local list = selectableItems(pg)
	local idx = pg.cur and table.find(list, pg.cur) or 0
	countLabel.Text = idx .. " of " .. #list
end
pages.Players.onSelect = updateFooter

-- only rebuilds when the roster / teams / sort actually changed, and keeps your selection + scroll
rebuildPlayers = function()
	local pg = pages.Players
	local list = sortedPlayers()
	local sig = playersSig(list)
	if pg.sig == sig then return end
	pg.sig = sig

	local keepId = pg.cur and pg.cur.userId
	local keepScroll = pg.scroll.CanvasPosition
	for _, c in ipairs(pg.scroll:GetChildren()) do
		if c:IsA("GuiObject") then c:Destroy() end
	end
	pg.items, pg.cur = {}, nil

	local prev = curPage
	curPage = pg
	makeFriendsHeader(#list)
	local keepItem
	for _, p in ipairs(list) do
		local it = makePlayerRow(p)
		if keepId and p.UserId == keepId then keepItem = it end
	end
	curPage = prev

	if not keepItem then keepItem = selectableItems(pg)[1] end
	if keepItem then selectItem(pg, keepItem) end
	pg.scroll.CanvasPosition = keepScroll
	updateFooter()
end

cycleSort = function()
	sortIdx = sortIdx % #SORT_MODES + 1
	pages.Players.sig = nil
	rebuildPlayers()
end
fbar.MouseButton1Click:Connect(function() cycleSort() end)

---------------------------------------------------------------- UI: Marketplace blade (gamepasses / developer products)
-- A client can't ask Roblox for "all gamepasses of this game", so this uses what it can see:
--   1) MarketplaceService:GetDeveloperProductsAsync() for the game's developer products,
--   2) a scan of the game for pass / product IDs (Values, Attributes, shop-style ModuleScripts),
--   3) anything you put in MARKET_EXTRA_PASSES / MARKET_EXTRA_PRODUCTS at the top of the script.
-- Every ID is checked with GetProductInfo before it is listed. A = Roblox's normal purchase prompt.
do -- own scope: keeps the main chunk under Luau's 200-local limit
local marketItems, marketSeen = {}, {}
local marketState = "idle" -- idle | scanning | done
local renderMarket

local function looksLikeId(n)
	return type(n) == "number" and n >= 10000 and n < 1e13 and n == math.floor(n)
end

local function numFrom(v)
	if type(v) == "string" then v = tonumber(v) end
	return looksLikeId(v) and v or nil
end

local function hintFor(name)
	name = tostring(name):lower()
	if name:find("product", 1, true) then return "product" end
	if name:find("gamepass", 1, true) or name:find("game_pass", 1, true) or name:find("game pass", 1, true)
		or name:find("pass$") or name:find("pass[^a-z]") then
		return "pass"
	end
	return nil
end

local function addCand(c, id, hint)
	if c.set[id] or c.n >= 80 then return end
	c.set[id] = hint
	c.n += 1
	table.insert(c.list, id)
end

local function scanInstances(root, c)
	local count = 0
	for _, d in ipairs(root:GetDescendants()) do
		count += 1
		if count % 1500 == 0 then task.wait() end
		if d:IsA("IntValue") or d:IsA("NumberValue") or d:IsA("StringValue") then
			local id = numFrom(d.Value)
			if id then
				local h = hintFor(d.Name) or (d.Parent and hintFor(d.Parent.Name))
				if h then addCand(c, id, h) end
			end
		end
		for k, v in pairs(d:GetAttributes()) do
			local id = numFrom(v)
			if id then
				local h = hintFor(k) or hintFor(d.Name)
				if h then addCand(c, id, h) end
			end
		end
	end
end

local function walkTable(t, path, depth, seenT, c)
	if depth > 4 or seenT[t] then return end
	seenT[t] = true
	for k, v in pairs(t) do
		local ks = tostring(k)
		if type(k) == "number" and looksLikeId(k) then
			addCand(c, k, hintFor(path) or "any")
		end
		if type(v) == "number" then
			if looksLikeId(v) then
				local h = hintFor(ks) or hintFor(path)
				if not h and ks:lower():find("id$") then h = "any" end
				if h then addCand(c, v, h) end
			end
		elseif type(v) == "table" then
			walkTable(v, path .. "." .. ks, depth + 1, seenT, c)
		end
	end
end

local MODULE_HINTS = { "pass", "product", "shop", "store", "monetiz", "purchase", "market", "robux", "donat", "premium" }
local function moduleLooksRelevant(name)
	name = name:lower()
	for _, w in ipairs(MODULE_HINTS) do
		if name:find(w, 1, true) then return true end
	end
	return false
end

-- require with a timeout so a module that yields forever can't hang the scan
local function safeRequire(m)
	local result, done = nil, false
	task.spawn(function()
		local ok, r = pcall(require, m)
		if ok then result = r end
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < 2 do task.wait(0.05) end
	return result
end

local function sameCreator(info)
	local cr = info.Creator
	if not cr or not cr.CreatorTargetId or game.CreatorId == 0 then return true end
	return cr.CreatorTargetId == game.CreatorId
end

local function addMarketItem(kind, id, info)
	local key = kind .. id
	if marketSeen[key] then return end
	marketSeen[key] = true
	local it = {
		kind = kind, id = id, key = key,
		name = info.Name or ("#" .. id),
		price = info.PriceInRobux,
		icon = tonumber(info.IconImageAssetId),
		forSale = info.IsForSale,
	}
	if kind == "pass" then
		local ok, owned = pcall(function() return MarketplaceService:UserOwnsGamePassAsync(player.UserId, id) end)
		it.owned = ok and owned == true
	end
	table.insert(marketItems, it)
end

-- verify an ID against GetProductInfo (hint = which type to try first)
local function tryId(id, hint, checkCreator)
	if marketSeen["pass" .. id] or marketSeen["product" .. id] then return end
	local order = (hint == "product") and { "product", "pass" } or { "pass", "product" }
	for _, kind in ipairs(order) do
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(id, kind == "pass" and Enum.InfoType.GamePass or Enum.InfoType.Product)
		end)
		if ok and type(info) == "table" and info.Name and (not checkCreator or sameCreator(info)) then
			addMarketItem(kind, id, info)
			return
		end
	end
end

local function runMarketScan()
	-- 1) developer products from MarketplaceService itself
	local okPages, pagesObj = pcall(function() return MarketplaceService:GetDeveloperProductsAsync() end)
	if okPages and pagesObj then
		for _ = 1, 10 do
			local okCur, cur = pcall(function() return pagesObj:GetCurrentPage() end)
			if not okCur or type(cur) ~= "table" then break end
			for _, info in ipairs(cur) do
				if info.ProductId then addMarketItem("product", info.ProductId, info) end
			end
			if pagesObj.IsFinished then break end
			if not pcall(function() pagesObj:AdvanceToNextPageAsync() end) then break end
		end
	end

	-- 2) IDs listed by hand at the top of the script
	for _, id in ipairs(MARKET_EXTRA_PASSES) do tryId(id, "pass", false) end
	for _, id in ipairs(MARKET_EXTRA_PRODUCTS) do tryId(id, "product", false) end

	-- 3) discover IDs the game leaves lying around
	local c = { set = {}, list = {}, n = 0 }
	local roots = {
		game:GetService("ReplicatedStorage"), game:GetService("ReplicatedFirst"),
		game:GetService("StarterGui"), game:GetService("StarterPack"),
		game:GetService("StarterPlayer"), playerGui, workspace,
	}
	for _, root in ipairs(roots) do
		pcall(scanInstances, root, c)
	end
	local moduleRoots = { roots[1], roots[2], roots[3], roots[5], roots[6] }
	for _, root in ipairs(moduleRoots) do
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("ModuleScript") and moduleLooksRelevant(d.Name) and not d:IsDescendantOf(gui) then
				local result = safeRequire(d)
				if type(result) == "table" then
					pcall(walkTable, result, d.Name, 0, {}, c)
				end
			end
		end
	end

	-- 4) verify what was found (throttled so we don't hammer the marketplace endpoint)
	for _, id in ipairs(c.list) do
		tryId(id, c.set[id], true)
		task.wait(0.1)
	end
end

local function makeNote(txt, h)
	local item = newItem("info", h)
	local l = addText(item, txt, Enum.TextXAlignment.Left, UDim2.fromOffset(18, 6), UDim2.new(1, -36, 1, -12))
	l.TextSize = 24
	l.TextWrapped = true
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.TextColor3 = SUB_GRAY
end

local function priceText(it)
	if it.owned then return "Owned" end
	if it.forSale == false then return "Off sale" end
	if it.price == nil then return "" end
	if it.price == 0 then return "Free" end
	return "R$ " .. it.price
end

local function makeMarketRow(it)
	local item = newItem("market", 69)
	item.row.BackgroundColor3 = ROW_LIGHT
	item.key = it.key

	local img = Instance.new("ImageLabel")
	img.Position = UDim2.fromOffset(5, 5)
	img.Size = UDim2.fromOffset(59, 59)
	img.BackgroundColor3 = Color3.fromRGB(60, 72, 84)
	img.BorderSizePixel = 0
	img.ZIndex = 2
	img.Parent = item.row
	if it.icon and it.icon > 0 then
		img.Image = "rbxassetid://" .. it.icon
	else
		local ph = Instance.new("TextLabel")
		ph.Size = UDim2.fromScale(1, 1)
		ph.BackgroundTransparency = 1
		ph.Text = "R$"
		ph.TextColor3 = WHITE
		ph.Font = FONT_B
		ph.TextSize = 26
		ph.ZIndex = 3
		ph.Parent = img
	end

	local nameL = addText(item, it.name, Enum.TextXAlignment.Left, UDim2.fromOffset(75, 4), UDim2.new(0.62, -80, 0, 34))
	nameL.TextSize = 28
	nameL.TextTruncate = Enum.TextTruncate.AtEnd
	local subL = addText(item, it.kind == "pass" and "Game pass" or "Developer product", Enum.TextXAlignment.Left,
		UDim2.fromOffset(75, 37), UDim2.new(0.62, -80, 0, 26))
	subL.TextSize = 22
	subL:SetAttribute("Col", SUB_GRAY)
	subL.TextColor3 = SUB_GRAY
	local pr = addText(item, priceText(it), Enum.TextXAlignment.Right, UDim2.new(0.62, 0, 0, 0), UDim2.new(0.38, -18, 1, 0))
	pr.Font = FONT_B
	pr.TextSize = 27

	item.activate = function()
		if it.owned then return end
		pcall(function()
			if it.kind == "pass" then
				MarketplaceService:PromptGamePassPurchase(player, it.id)
			else
				MarketplaceService:PromptProductPurchase(player, it.id)
			end
		end)
	end
end

renderMarket = function()
	local pg = pages.Marketplace
	local keepKey = pg.cur and pg.cur.key
	for _, ch in ipairs(pg.scroll:GetChildren()) do
		if ch:IsA("GuiObject") then ch:Destroy() end
	end
	pg.items, pg.cur = {}, nil

	local prev = curPage
	curPage = pg
	makeSection("For sale in this game (" .. #marketItems .. ")")
	if marketState == "scanning" then
		makeNote("Scanning this game for gamepasses and developer products...", 44)
	end
	table.sort(marketItems, function(a, b)
		if a.kind ~= b.kind then return a.kind == "pass" end
		return a.name:lower() < b.name:lower()
	end)
	local keepItem
	for _, it in ipairs(marketItems) do
		makeMarketRow(it)
		if it.key == keepKey then keepItem = pg.items[#pg.items] end
	end
	if marketState == "done" and #marketItems == 0 then
		makeNote("Nothing found. A client can't list a game's gamepasses directly, so this only sees developer products and "
			.. "IDs the game leaves where the client can read them. Add IDs to MARKET_EXTRA_PASSES / MARKET_EXTRA_PRODUCTS "
			.. "at the top of the script to list them here.", 140)
	end
	makeButton("Scan again", function() marketRefresh(true) end)
	curPage = prev

	if not keepItem then keepItem = selectableItems(pg)[1] end
	if keepItem then selectItem(pg, keepItem) end
end

marketRefresh = function(force)
	if marketState == "scanning" then return end
	if marketState == "done" and not force then return end
	marketState = "scanning"
	marketItems, marketSeen = {}, {}
	renderMarket()
	task.spawn(function()
		pcall(runMarketScan)
		marketState = "done"
		renderMarket()
	end)
end

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(plr, passId, purchased)
	if plr ~= player or not purchased then return end
	for _, it in ipairs(marketItems) do
		if it.kind == "pass" and it.id == passId then it.owned = true end
	end
	if marketState == "done" then renderMarket() end
end)
end

---------------------------------------------------------------- UI: Games blade (current game, live server info, actions)
do
	curPage = pages.Games
	local TeleportService = game:GetService("TeleportService")

	makeSection("Now playing")
	local tile = newItem("info", 80)
	tile.row.BackgroundColor3 = ROW_LIGHT
	local icon = Instance.new("ImageLabel")
	icon.Position = UDim2.fromOffset(8, 8)
	icon.Size = UDim2.fromOffset(64, 64)
	icon.BackgroundColor3 = Color3.fromRGB(60, 72, 84)
	icon.BorderSizePixel = 0
	icon.ZIndex = 2
	icon.Image = "rbxthumb://type=GameIcon&id=" .. game.GameId .. "&w=150&h=150"
	icon.Parent = tile.row
	local gName = addText(tile, game.Name, Enum.TextXAlignment.Left, UDim2.fromOffset(84, 8), UDim2.new(1, -100, 0, 36))
	gName.TextSize = 30
	gName.TextTruncate = Enum.TextTruncate.AtEnd
	local gSub = addText(tile, "", Enum.TextXAlignment.Left, UDim2.fromOffset(84, 44), UDim2.new(1, -100, 0, 28))
	gSub.TextSize = 22
	gSub.TextColor3 = SUB_GRAY
	task.spawn(function()
		local ok, info = pcall(function() return MarketplaceService:GetProductInfo(game.PlaceId) end)
		if ok and type(info) == "table" then
			if info.Name then gName.Text = info.Name end
			if info.Creator and info.Creator.Name then gSub.Text = "by " .. info.Creator.Name end
		end
	end)

	makeSection("This server")
	local stats = {}
	local function makeStat(label, getter)
		local item = newItem("info", 52)
		item.row.BackgroundColor3 = ROW_LIGHT
		local l = addText(item, label, Enum.TextXAlignment.Left, UDim2.fromOffset(18, 0), UDim2.new(0.5, -18, 1, 0))
		l.TextSize = 26
		local v = addText(item, "", Enum.TextXAlignment.Right, UDim2.new(0.5, 0, 0, 0), UDim2.new(0.5, -18, 1, 0))
		v.TextSize = 26
		v.Font = FONT_B
		table.insert(stats, { label = v, get = getter })
	end

	local fpsFrames, lastT, fps = 0, os.clock(), 0
	RunService.RenderStepped:Connect(function() fpsFrames += 1 end)
	makeStat("Players", function() return #Players:GetPlayers() .. " / " .. Players.MaxPlayers end)
	makeStat("Ping", function() return math.floor(player:GetNetworkPing() * 2000 + 0.5) .. " ms" end)
	makeStat("FPS", function() return tostring(fps) end)
	makeStat("Server time", function()
		local t = math.floor(workspace.DistributedGameTime)
		return string.format("%d:%02d:%02d", t // 3600, (t % 3600) // 60, t % 60)
	end)
	makeStat("Place ID", function() return tostring(game.PlaceId) end)

	refreshGameStats = function()
		local now = os.clock()
		if now - lastT > 2 then
			fpsFrames, lastT = 0, now -- the guide was closed for a while; restart the sample
		elseif now - lastT >= 0.4 then
			fps = math.floor(fpsFrames / (now - lastT) + 0.5)
			fpsFrames, lastT = 0, now
		end
		for _, st in ipairs(stats) do st.label.Text = st.get() end
	end
	refreshGameStats()

	-- risky actions need a second press within 3 seconds
	local function makeConfirm(label, action)
		local armed = false
		local btn
		btn = makeButton(label, function()
			if armed then
				armed = false
				btn.Text = label
				action()
				return
			end
			armed = true
			btn.Text = label .. " - press again to confirm"
			task.delay(3, function()
				if armed then
					armed = false
					btn.Text = label
				end
			end)
		end)
	end

	makeSection("Actions")
	makeButton("Respawn character", function()
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if hum then hum.Health = 0 end
		setOpen(false)
	end)
	makeConfirm("Rejoin this server", function()
		pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, player) end)
	end)
	makeConfirm("Leave game", function()
		player:Kick("You left the game from the guide.")
	end)
end

---------------------------------------------------------------- UI: Media blade (all features)
curPage = pages.Media
makeSection("Aim assist")
makeToggle("Aim assist", "Enabled")
makeToggle("Hipfire (no aim key)", "AlwaysAim")
makeToggle("Sticky lock", "StickyLock")
local modeBtn
modeBtn = makeButton("Aim at: " .. settings.TargetMode, function()
	settings.TargetMode = settings.TargetMode == "Head" and "Body" or "Head"
	modeBtn.Text = "Aim at: " .. settings.TargetMode
end)
makeSlider("Strength", "Strength", 0.05, 1, 2)
makeSlider("Smoothness", "Smoothness", 0, 0.95, 2)
makeSlider("Prediction (s)", "Prediction", 0, 0.25, 2)

makeSection("Targeting")
makeToggle("Team check", "TeamCheck")
makeToggle("Crim: police only", "RoleFilter")
makeToggle("Police only (any team)", "PoliceOnly")
makeToggle("Wall check", "WallCheck")
makeToggle("Lock outside FOV", "LockAnyDistance")
makeToggle("Show FOV", "ShowFOV")
makeSlider("FOV radius", "FOV", 30, 500, 0)

makeSection("ESP (police / ranks / undercover)")
makeToggle("Team ESP", "ESP")
makeToggle("Name + distance labels", "ESPNames")
makeToggle("Rank on labels", "ESPShowRank")
makeToggle("Health bar", "ESPHealth")
makeToggle("Spot disguised cops (gear)", "ESPGearCheck")
makeSlider("Fill transparency", "ESPFill", 0, 1, 2)
makeSlider("Cop ESP range (0 = any)", "ESPRange", 0, 2000, 0)

makeSection("Player tracker (any team)")
makeToggle("Track player", "TrackESP")
do
	local item = newItem("button", ROW_H)
	addText(item, "Name contains", Enum.TextXAlignment.Left, UDim2.fromOffset(18, 0), UDim2.new(0.4, -18, 1, 0))
	local box = Instance.new("TextBox")
	box.AnchorPoint = Vector2.new(1, 0.5)
	box.Position = UDim2.new(1, -14, 0.5, 0)
	box.Size = UDim2.new(0.6, -22, 0, 42)
	box.BackgroundColor3 = Color3.fromRGB(238, 241, 244)
	box.BorderSizePixel = 0
	box.ClearTextOnFocus = false
	box.Font = FONT
	box.TextSize = 26
	box.TextColor3 = DARK
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.PlaceholderText = "part of a username"
	box.PlaceholderColor3 = Color3.fromRGB(132, 138, 146)
	box.Text = tostring(settings.TrackName or "")
	box.ZIndex = 4
	box.Parent = item.row
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.Parent = box
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(150, 156, 164)
	stroke.Thickness = 1
	stroke.Parent = box
	box:GetPropertyChangedSignal("Text"):Connect(function()
		if #box.Text > 24 then box.Text = box.Text:sub(1, 24) return end
		settings.TrackName = box.Text
		if toggleHooks.trackRefresh then toggleHooks.trackRefresh() end
	end)
	item.activate = function() box:CaptureFocus() end

	local status = makeButton("Tracking: off", function() end)
	toggleHooks.trackStatusSet = function(t) status.Text = t end
end

makeSection("Gun")
makeToggle("Gun tweaks (new guns)", "GunTweaks")
makeToggle("No recoil", "NoRecoil")
makeSlider("Recoil cancel", "RecoilComp", 0, 1, 2)

makeSection("Display")
makeToggle("Debug strip", "ShowDebug")

-- live strength meter: fills toward Strength while locked, drains when not
local meterItem = newItem("info", 78)
addText(meterItem, "Pull meter", Enum.TextXAlignment.Left, UDim2.fromOffset(18, 4), UDim2.new(1, -36, 0, 34))
local meterBar = Instance.new("Frame")
meterBar.Position = UDim2.fromOffset(18, 48)
meterBar.Size = UDim2.new(1, -36, 0, 9)
meterBar.BackgroundColor3 = Color3.fromRGB(172, 177, 183)
meterBar.BorderSizePixel = 0
meterBar.ZIndex = 2
meterBar.Parent = meterItem.row
local meterFill = Instance.new("Frame")
meterFill.Size = UDim2.new(0, 0, 1, 0)
meterFill.BackgroundColor3 = Color3.fromRGB(240, 150, 30)
meterFill.BorderSizePixel = 0
meterFill.ZIndex = 2
meterFill.Parent = meterBar
local meterValue = 0

---------------------------------------------------------------- UI: Settings blade
curPage = pages.Settings
makeSection("Keybinds")
makeBindRow("Aim key", "Aim")
makeBindRow("Toggle key", "Toggle")
makeBindRow("Guide key", "Menu")
makeBindRow("ESP key", "ESP")
makeBindRow("Free cursor key (hold)", "FreeCursor")
makeSection("Menu")
makeToggle("Free cursor (hold key)", "FreeCursor")
makeToggle("Menu sounds", "MenuSounds")
makeSlider("Sound volume", "SoundVolume", 0, 1, 2)
makeSlider("Menu size", "UIScale", 0.6, 1.5, 2)
makeSection("Tools")
makeButton("Print teams (debug)", function()
	print("[AimAssist] my team:", player.Team and player.Team.Name or "none")
	for _, p in ipairs(Players:GetPlayers()) do
		print("[AimAssist]", p.Name, "->", p.Team and p.Team.Name or "none")
	end
end)
makeButton("Print ESP scan (debug)", function() toggleHooks.espDebug() end)
makeButton(toggleHooks.persistAvailable and "Reset saved settings" or "Saving unavailable (no file access)", function()
	if toggleHooks.persistAvailable then toggleHooks.persistReset() end
end)
makeButton("Close guide", function() setOpen(false) end)

toggleHooks.persistStart(gui)

---------------------------------------------------------------- UI: footer hints + keyboard / gamepad
makeHint(1, "A", Color3.fromRGB(88, 164, 24), "Select", function()
	local pg = pages[curTab]
	if pg.cur and pg.cur.activate then
		playSound("select")
		pg.cur.activate()
	end
end)
local function goBack()
	if curTab == "Players" then
		playSound("back")
		selectTab("Home")
	else
		setOpen(false)
	end
end
makeHint(2, "B", Color3.fromRGB(205, 52, 42), "Back", goBack)
makeHint(3, "X", Color3.fromRGB(52, 112, 205), "Aim Assist", function()
	settings.Enabled = not settings.Enabled
	if not settings.Enabled then lockedTarget = nil end
	refreshToggles("Enabled")
end)
-- Y = Settings everywhere, except on the Players blade where it cycles the sort order
local function yAction()
	if curTab == "Players" then cycleSort() else selectTab("Settings") end
end
local _, yLbl = makeHint(4, "Y", Color3.fromRGB(235, 152, 22), "Settings", yAction)
yHintLabel = yLbl

local navHeld = nil -- { kc, nextAt } for held Up/Down/Left/Right

-- returns true when the key was used by the guide
local function guideKey(input)
	local kc = input.KeyCode
	if kc == Enum.KeyCode.Backspace or kc == Enum.KeyCode.ButtonB then
		goBack()
	elseif kc == Enum.KeyCode.Up or kc == Enum.KeyCode.ButtonDPadUp then
		moveSel(-1)
		navHeld = { kc = kc, nextAt = os.clock() + 0.38 }
	elseif kc == Enum.KeyCode.Down or kc == Enum.KeyCode.ButtonDPadDown then
		moveSel(1)
		navHeld = { kc = kc, nextAt = os.clock() + 0.38 }
	elseif kc == Enum.KeyCode.Return or kc == Enum.KeyCode.ButtonA then
		local pg = pages[curTab]
		if pg.cur and pg.cur.activate then
			playSound("select")
			pg.cur.activate()
		end
	elseif kc == Enum.KeyCode.Left or kc == Enum.KeyCode.Right then
		local dir = kc == Enum.KeyCode.Left and -1 or 1
		local cur = pages[curTab].cur
		if cur and cur.adjust then
			cur.adjust(dir)
			navHeld = { kc = kc, nextAt = os.clock() + 0.38, dir = dir }
		else
			switchTab(dir)
		end
	elseif kc == Enum.KeyCode.ButtonL1 then
		switchTab(-1)
	elseif kc == Enum.KeyCode.ButtonR1 then
		switchTab(1)
	elseif kc == Enum.KeyCode.X or kc == Enum.KeyCode.ButtonX then
		settings.Enabled = not settings.Enabled
		if not settings.Enabled then lockedTarget = nil end
		refreshToggles("Enabled")
	elseif kc == Enum.KeyCode.Y or kc == Enum.KeyCode.ButtonY then
		yAction()
	else
		return false
	end
	return true
end

UserInputService.InputEnded:Connect(function(input)
	if navHeld and input.KeyCode == navHeld.kc then navHeld = nil end
end)
RunService.Heartbeat:Connect(function()
	if not gui.Parent or not isOpen then
		navHeld = nil
		return
	end
	if navHeld and os.clock() >= navHeld.nextAt then
		navHeld.nextAt += 0.07
		local kc = navHeld.kc
		if kc == Enum.KeyCode.Up or kc == Enum.KeyCode.ButtonDPadUp then
			moveSel(-1)
		elseif kc == Enum.KeyCode.Down or kc == Enum.KeyCode.ButtonDPadDown then
			moveSel(1)
		else
			local cur = pages[curTab].cur
			if cur and cur.adjust then cur.adjust(navHeld.dir) end
		end
	end
end)

layoutBlades(false)
selectTab(curTab)

-- spinner animation + clock / player list refresh while the guide is open
RunService.Heartbeat:Connect(function()
	if gui.Parent and isOpen then spinGrad.Rotation = (os.clock() * 220) % 360 end
end)
task.spawn(function()
	local tick = 0
	while gui.Parent do
		task.wait(0.5)
		tick += 1
		if isOpen then
			clockLabel.Text = (os.date("%I:%M %p"):gsub("^0", ""))
			if curTab == "Players" then rebuildPlayers() end
			if curTab == "Games" and refreshGameStats then refreshGameStats() end
		end
	end
end)

---------------------------------------------------------------- gun tweaks (client side, your own copy)
-- Zeroes spread / recoil style values on Tools you hold or carry. Prints every change as [GunTweaks].
-- If a gun still sprays: check Output for the real value name and add it to GUN_PATTERNS.
-- A server script that adds its own spread when firing can't be fixed from the client.
do
	local GUN_PATTERNS = { "spread", "inaccura", "recoil", "kick", "bloom", "sway" }
	local GUN_SKIP = { "spreadtype" }
	local gunDone = {}

	local function gunMatches(name)
		name = tostring(name):lower()
		for _, sk in ipairs(GUN_SKIP) do
			if name == sk then return false end
		end
		for _, pat in ipairs(GUN_PATTERNS) do
			if name:find(pat, 1, true) then return true end
		end
		return false
	end

	local function zeroTable(t, path, depth, seenT)
		if depth > 3 or seenT[t] then return end
		seenT[t] = true
		for k, v in pairs(t) do
			if type(v) == "number" and gunMatches(k) then
				local ok = pcall(function() t[k] = 0 end)
				if ok then print("[GunTweaks]", path .. "." .. tostring(k), v, "-> 0") end
			elseif type(v) == "table" then
				zeroTable(v, path .. "." .. tostring(k), depth + 1, seenT)
			end
		end
	end

	local function processTool(tool)
		if not settings.GunTweaks or gunDone[tool] then return end
		gunDone[tool] = true

		for name, v in pairs(tool:GetAttributes()) do
			if type(v) == "number" and gunMatches(name) then
				tool:SetAttribute(name, 0)
				print("[GunTweaks]", tool.Name .. " attribute " .. name, v, "-> 0")
			end
		end

		for _, d in ipairs(tool:GetDescendants()) do
			if (d:IsA("NumberValue") or d:IsA("IntValue")) and gunMatches(d.Name) then
				print("[GunTweaks]", tool.Name .. " value " .. d.Name, d.Value, "-> 0")
				d.Value = 0
			elseif d:IsA("ModuleScript") then
				local ok, result = pcall(require, d)
				if ok and type(result) == "table" then
					zeroTable(result, tool.Name .. "/" .. d.Name, 0, {})
				end
			end
		end
	end

	local function watchContainer(container)
		for _, c in ipairs(container:GetChildren()) do
			if c:IsA("Tool") then processTool(c) end
		end
		container.ChildAdded:Connect(function(c)
			if c:IsA("Tool") then
				task.wait() -- let the tool's children finish loading
				processTool(c)
			end
		end)
	end

	local function onGunCharacter(char)
		watchContainer(char)
		watchContainer(player:WaitForChild("Backpack"))
	end

	player.CharacterAdded:Connect(onGunCharacter)
	if player.Character then task.spawn(onGunCharacter, player.Character) end
end

---------------------------------------------------------------- input
UserInputService.InputBegan:Connect(function(input, processed)
	-- rebinding takes priority
	if rebinding then
		if input.KeyCode == Enum.KeyCode.Escape then
			bindButtons[rebinding].Text = bindLabels[rebinding] .. ": " .. bindName(binds[rebinding])
			rebinding = nil
			return
		end
		local new
		if input.UserInputType == Enum.UserInputType.Keyboard then
			new = input.KeyCode
		elseif input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.MouseButton2
			or input.UserInputType == Enum.UserInputType.MouseButton3 then
			new = input.UserInputType
		end
		if new then
			binds[rebinding] = new
			bindButtons[rebinding].Text = bindLabels[rebinding] .. ": " .. bindName(new)
			rebinding = nil
		end
		return
	end

	if processed then return end

	-- guide navigation (only while it is open)
	if isOpen and not matches(input, binds.Menu) then
		if guideKey(input) then return end
	end

	if matches(input, binds.Toggle) then
		settings.Enabled = not settings.Enabled
		refreshToggles("Enabled")
		if not settings.Enabled then lockedTarget = nil end
	elseif matches(input, binds.ESP) then
		settings.ESP = not settings.ESP
		refreshToggles("ESP")
		espUpdate()
	elseif matches(input, binds.Menu) then
		setOpen(not isOpen)
	elseif matches(input, binds.Aim) then
		aimHeld = true
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if matches(input, binds.Aim) then
		aimHeld = false
		lockedTarget = nil
	end
end)

---------------------------------------------------------------- main loop
RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Last.Value, function(dt)
	camera = workspace.CurrentCamera
	if not camera then return end

	-- poll the aim bind directly: games often "sink" right-click so InputBegan reports processed=true
	if not rebinding then
		if binds.Aim.EnumType == Enum.KeyCode then
			aimHeld = UserInputService:IsKeyDown(binds.Aim)
		else
			aimHeld = UserInputService:IsMouseButtonPressed(binds.Aim)
		end
	end

	-- free cursor: while the key is held, Modal = true releases the mouse even in first person / shift lock
	do
		local want = false
		if settings.FreeCursor and not rebinding then
			if binds.FreeCursor.EnumType == Enum.KeyCode then
				want = UserInputService:IsKeyDown(binds.FreeCursor)
			else
				want = UserInputService:IsMouseButtonPressed(binds.FreeCursor)
			end
		end
		if want ~= freeActive then
			freeActive = want
			freeModalBtn.Modal = want
			if want then lockedTarget = nil end
		end
	end

	-- on-screen diagnostics: shows exactly why nothing is being locked
	do
		local total, tm, role, dead, off, wall, ok = 0, 0, 0, 0, 0, 0, 0
		for _, m in ipairs(getTargetModels()) do
			total += 1
			local hum = m:FindFirstChildOfClass("Humanoid")
			local head = m:FindFirstChild("Head") or m:FindFirstChild("HumanoidRootPart")
			if isTeammate(m) then tm += 1
			elseif not passesRoleFilter(m) then role += 1
			elseif not hum or hum.Health <= 0 or not head then dead += 1
			else
				local d = screenDistance(head)
				if not d or d > settings.FOV then off += 1
				elseif not isVisible(m, head) then wall += 1
				else ok += 1 end
			end
		end
		debugLabel.Text = string.format(
			"aimHeld=%s enabled=%s team=%s\nothers=%d  teammate=%d  roleFiltered=%d  dead/noHead=%d\noutsideFOV=%d  behindWall=%d  LOCKABLE=%d  locked=%s",
			tostring(aimHeld), tostring(settings.Enabled), player.Team and player.Team.Name or "none",
			total, tm, role, dead, off, wall, ok, lockedTarget and lockedTarget.Name or "no")
		debugLabel.Visible = settings.ShowDebug
	end

	-- recoil cancel: while firing, any upward camera kick that did NOT come from your mouse is removed
	if settings.NoRecoil and lockedTarget == nil and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
		local cf = camera.CFrame
		local x, y, z = cf:ToEulerAnglesYXZ()
		local dy = UserInputService:GetMouseDelta().Y
		if prevPitch and math.abs(dy) < 0.5 and x > prevPitch + 0.0005 then
			x = prevPitch + (x - prevPitch) * (1 - settings.RecoilComp)
			camera.CFrame = CFrame.new(cf.Position) * CFrame.fromEulerAnglesYXZ(x, y, z)
		end
		prevPitch = x
	else
		prevPitch = nil
	end

	-- FOV circle follows the cursor / crosshair
	local cursor = getCursor()
	fovCircle.Visible = settings.ShowFOV and settings.Enabled
	fovCircle.Position = UDim2.fromOffset(cursor.X, cursor.Y)
	fovCircle.Size = UDim2.fromOffset(settings.FOV * 2, settings.FOV * 2)

	-- chip + window scale
	windowScale.Scale = settings.UIScale * anim.Value * math.clamp(camera.ViewportSize.X / 1920, 0.45, 1.3)
	chipStroke.Color = settings.Enabled and Color3.fromRGB(60, 200, 100) or Color3.fromRGB(200, 70, 70)

	-- strength meter (uses last frame's lock state)
	local aiming = (aimHeld or settings.AlwaysAim) and uiBusy == 0 and not freeActive
	local pulling = settings.Enabled and aiming and lockedTarget ~= nil
	meterValue += ((pulling and settings.Strength or 0) - meterValue) * math.min(1, dt * 12)
	meterFill.Size = UDim2.new(math.clamp(meterValue, 0, 1), 0, 1, 0)

	if not (settings.Enabled and aiming) then
		lockedTarget = nil
		return
	end

	-- don't aim while dead
	local char = player.Character
	local myHum = char and char:FindFirstChildOfClass("Humanoid")
	if myHum and myHum.Health <= 0 then
		lockedTarget = nil
		return
	end

	-- target selection / lock
	local part
	if settings.StickyLock and lockedTarget then
		part = resolve(lockedTarget, not settings.LockAnyDistance)
		if not part then lockedTarget = nil end
	end
	if not lockedTarget then
		lockedTarget, part = findBestTarget()
	end
	if not lockedTarget or not part then
		lockedTarget = nil
		return
	end

	-- frame-rate independent smoothing
	local alpha = 1
	if settings.Smoothness > 0 then
		alpha = 1 - settings.Smoothness ^ (dt * 60)
	end
	alpha = math.clamp(alpha * settings.Strength, 0, 1)

	local camCF = camera.CFrame
	local goal = aimPoint(part)
	if (goal - camCF.Position).Magnitude < 0.5 then return end
	camera.CFrame = camCF:Lerp(CFrame.lookAt(camCF.Position, goal), alpha)
end)
