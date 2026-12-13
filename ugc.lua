-- UGC cheat + Abyss UI | silent aim, engine mods, AC probes, configs
-- RightShift = menu. Del/End = unload. Auto-cleans stale instances on inject.

-- shims for synapse-era api the lib expects
if not syn then syn = {} end
syn.protect_gui = syn.protect_gui or function() end
iswindowactive = iswindowactive or function() return true end

-- ===== kill previous generations (gc-disarm stale tables, destruct libs, wipe drawings) =====
for _, t in ipairs(getgc(true)) do
	if type(t) == "table" then
		if rawget(t, "prevAng") ~= nil and rawget(t, "cone") and rawget(t, "on") ~= nil then
			t.on = false; t.target = nil
		end
		if rawget(t, "WindowVisible") ~= nil and rawget(t, "Drawings") and rawget(t, "SelfDestruct") then
			pcall(function() t.SelfDestruct() end)
		end
	end
end
pcall(function() _G.ugcConn:Disconnect() end)
pcall(function() game:GetService("RunService"):UnbindFromRenderStep("devin_cursor") end)
pcall(cleardrawcache)

-- ===== library =====
local SRC = game:HttpGet("https://raw.githubusercontent.com/Eazvy/UILibs/main/Librarys/Abyss/Example")
local cuti = SRC:find("-- // Docs")
local Library = loadstring(SRC:sub(1, cuti - 1) .. "\nreturn Library\n")()
_G.ugcLib = Library

-- ===== engine modules =====
local plr = game:GetService("Players").LocalPlayer
local cam = workspace.CurrentCamera
local HttpS = game:GetService("HttpService")
local RS = game:GetService("ReplicatedStorage")
local Remote = RS.Network.RemoteEvent
local Unrel = RS.Network.UnreliableRemoteEvent
-- resolve engine module tables via GC field signatures (no require -> no module-access telemetry)
local MS, AI, AC, TI, HDI, RI, CamI, WI
for _, t in ipairs(getgc(true)) do
	if type(t) == "table" then
		if not MS and type(rawget(t, "esp")) == "table" and rawget(t, "hitbox") and rawget(t, "showBullets") then MS = t end
		if not AI and rawget(t, "setActive") and rawget(t, "currentBulletSpeed") ~= nil then AI = t end
		if not AC and rawget(t, "NAMES") and rawget(t, "has") then AC = t end
		if not TI and rawget(t, "isPlayerFriendly") then TI = t end
		if not HDI and rawget(t, "playerHitCheck") then HDI = t end
		if not RI and type(rawget(t, "_content")) == "table" and type(t.operateOnAllEntries) == "function" then RI = t end
		if not CamI and rawget(t, "getCameraObject") then CamI = t end
		if not WI and rawget(t, "getFirearmObject") and rawget(t, "isSwitching") then WI = t end
	end
end
print("[devin] modules:", tostring(MS ~= nil), tostring(AI ~= nil), tostring(AC ~= nil), tostring(TI ~= nil), tostring(HDI ~= nil), tostring(RI ~= nil), tostring(CamI ~= nil), tostring(WI ~= nil))

local F = Library.Flags
local SA = { on = false, cone = 90, range = 2500, target = nil, prevAng = 0 }
_G.sa = SA

-- ===== target scan (replicated bodies, predicted point w/ engine bullet speed) =====
-- vischeck params: ignore characters + own body; any geometry hit = occluded
local vcParams = RaycastParams.new()
vcParams.FilterType = Enum.RaycastFilterType.Exclude
vcParams.FilterDescendantsInstances = { workspace.Characters, workspace.Ignore }
vcParams.IgnoreWater = true

local function scanTarget(from, dir)
	local best, bScore
	for _, e in pairs(RI._content or {}) do
		local tpo = e._thirdPersonObject
		local rp = tpo and tpo.rootPart
		if rp and rp.Parent
			and not e._loadTest and not (e._health and e._health <= 0) and not e._ghost
			and not tpo.localClient and e._player ~= plr then
			local ok, friendly = pcall(function() return TI.isPlayerFriendly(e._player) end)
			if not (ok and friendly) then
				local d = rp.Position - from
				local dist = d.Magnitude
				if dist >= 1 and dist <= SA.range then
					local ang = math.deg(math.acos(math.clamp(d.Unit:Dot(dir), -1, 1)))
					if ang <= SA.cone then
						local t = dist / (AI.currentBulletSpeed or 3000)
						local vel = e._velocity or rp.AssemblyLinearVelocity or Vector3.zero
						local pred = rp.Position + vel * t
						if not (F.VC and workspace:Raycast(from, pred - from, vcParams)) then
							local score = ang + dist / 2000
							if not bScore or score < bScore then bScore = score; best = { e = e, pred = pred, ang = ang } end
						end
					end
				end
			end
		end
	end
	return best
end

-- ===== silent aim hooks =====
local oldNC
oldNC = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
	local a = { ... }
	if not checkcaller() and getnamecallmethod() == "FireServer" and a[1] == "repShoot" and SA.on then
		local t = SA.target
		if t and a[2] then
			for _, s in ipairs(a[2]) do
				if type(s) == "table" and s.dir and s.origin then
					s.dir = (t.pred - s.origin).Unit
				end
			end
		end
		return oldNC(self, unpack(a))
	end
	return oldNC(self, ...)
end))

local origPHC = HDI.playerHitCheck
HDI.playerHitCheck = function(u8, p18)
	if F.WB and p18._penetrationDepth then
		p18._penetrationDepth = 1e9
		p18._noPenetration = false
	end
	if SA.on and SA.target and p18._position and p18._prevPosition then
		-- bullet tp: park the step segment across the target so the engine's own
		-- segment-distance + bodypart checks register a real hit this frame
		local tgt = SA.target.pred
		local vel = p18._velocity
		local dir = (vel and vel.Magnitude > 1e-6) and vel.Unit or (tgt - p18._prevPosition).Unit
		p18._prevPosition = tgt - dir * 4
		p18._position = tgt + dir * 4
		-- drop any queued wall/static hit so the sim doesn't die on geometry first
		p18._staticHit = nil
		p18._staticHitIn = nil
		p18._horizon = 1e9
	end
	return origPHC(u8, p18)
end

-- ===== no recoil (zero _data.recoil per firearm, keeps spread since locked stays false) =====
local function zeroRecoilData(rec)
	local z = {}
	for k, v in pairs(rec) do
		local tv = typeof(v)
		if tv == "Vector3" then z[k] = Vector3.zero
		elseif tv == "CFrame" then z[k] = CFrame.new()
		elseif tv == "number" then z[k] = 0
		else z[k] = v end
	end
	return z
end
local function applyNoRecoil(fo)
	local d = fo and fo._data
	if not (d and type(d.recoil) == "table") then return end
	if not rawget(d, "_devinRecoil") then
		rawset(d, "_devinRecoil", d.recoil)
		d.recoil = zeroRecoilData(d.recoil)
		pcall(function() fo:updateRecoilStats() end)
	end
end
local function clearNoRecoil(fo)
	local d = fo and fo._data
	if d and rawget(d, "_devinRecoil") then
		d.recoil = rawget(d, "_devinRecoil")
		rawset(d, "_devinRecoil", nil)
		pcall(function() fo:updateRecoilStats() end)
	end
end

-- ===== config save/load (fixed version of lib's buggy impl) =====
local function cfgPath(slot)
	return "Abyss/Configs/" .. tostring(game.PlaceId) .. "/ugc_" .. tostring(slot) .. ".json"
end
local function cfgSave(slot)
	local out = {}
	for k, v in pairs(F) do
		local tv = typeof(v)
		if tv == "boolean" or tv == "number" or tv == "string" then out[k] = v end
	end
	writefile(cfgPath(slot), HttpS:JSONEncode(out))
	return true
end
local function cfgLoad(slot)
	local p = cfgPath(slot)
	if not isfile(p) then return false end
	local ok, t = pcall(function() return HttpS:JSONDecode(readfile(p)) end)
	if not ok or type(t) ~= "table" then return false end
	for k, v in pairs(t) do
		local it = Library.Items[k]
		local done = false
		if it then
			if it.TypeOf == "Keybind" then
				if rawget(it, "State") ~= nil then it.State = v; done = true end
			elseif it.Set then
				done = pcall(function() it:Set(v) end)
			end
		end
		if not done then F[k] = v end
	end
	return true
end

-- ===== AC probes =====
local ac = {}
_G.ac = ac
function ac._friend()
	for _, p in ipairs(game:GetService("Players"):GetPlayers()) do
		if p ~= plr then return p end
	end
end
function ac.hitspoof(target, limb, bulletId, pos)
	target = target or ac._friend(); if not target then return end
	local ch = workspace.Characters:FindFirstChild(target.Name)
	limb = limb or "Head"
	pos = pos or (ch and ch:FindFirstChild(limb) and ch[limb].Position) or Vector3.zero
	local mf = 5 pcall(function() mf = CamI.getCameraObject()._mouseFlick or 5 end)
	Remote:FireServer("bulletHitPlayer", target, limb, pos, 0, bulletId or 900001, false, mf)
end
function ac.hitspam(n) for i = 1, n or 10 do ac.hitspoof(nil, "Head", 900000 + i) task.wait(0.05) end end
function ac.shootspoof(origin)
	Unrel:FireServer("repShoot", { { id = math.floor(os.clock() * 100) % 99999, dir = Vector3.new(0, 0, -1), origin = origin or Vector3.new(0, 500, 0) } })
end
function ac.cheat(name, on) Remote:FireServer("adminAction", plr, "cheat", name, on ~= false) end
function ac.god(on) Remote:FireServer("adminAction", plr, "god", on ~= false) end
function ac.tp(x, y, z)
	local ch = plr.Character or workspace.Ignore:FindFirstChild(plr.Name)
	local rp = ch and (ch:FindFirstChild("RootPart") or ch:FindFirstChild("HumanoidRootPart"))
	if rp then rp.CFrame = CFrame.new(x, y, z) end
end
function ac.nuke() Remote:FireServer("devNuke") end
function ac.granted()
	local o = {}
	for n in pairs(AC.NAMES) do local ok, h = pcall(AC.has, plr, n); o[#o + 1] = n .. "=" .. tostring(ok and h) end
	return table.concat(o, " ")
end

-- ===== custom ESP (pure Drawing, no engine state touched) =====
local espPool = {}
local function espObj(i)
	local d = espPool[i]
	if not d then
		d = {
			box = Drawing.new("Square"), name = Drawing.new("Text"),
			hp = Drawing.new("Square"), hpBg = Drawing.new("Square"),
		}
		d.box.Thickness = 1.5; d.box.Filled = false
		d.name.Size = 13; d.name.Center = true; d.name.Outline = true; d.name.Font = Drawing.Fonts.Plex
		d.hp.Filled = true; d.hpBg.Filled = true
		d.hpBg.Color = Color3.fromRGB(30, 30, 30)
		espPool[i] = d
	end
	return d
end
local function espHideFrom(i)
	for j = i, #espPool do
		local d = espPool[j]
		d.box.Visible = false; d.name.Visible = false
		d.hp.Visible = false; d.hpBg.Visible = false
	end
end
local function espClear()
	for _, d in ipairs(espPool) do
		d.box:Remove(); d.name:Remove(); d.hp:Remove(); d.hpBg:Remove()
	end
	espPool = {}
end

-- ===== UI =====
local fovCircle, targetLine
local Window = Library.Window("ugc | devin", Vector2.new(500, 560))
Window.Watermark("ugc | devin build")
local TC = Window:Tab("combat")
local SL = TC:Section("silent aim", "Left")
SL:Toggle({ Title = "silent aim", Flag = "SA" }):Keybind({ Title = "Silent", Flag = "SAB", Key = Enum.KeyCode.C, StateType = "Toggle" })
SL:Slider({ Title = "cone", Flag = "SACone", Symbol = "d", Default = 90, Min = 5, Max = 180, Decimals = 1 })
SL:Slider({ Title = "range", Flag = "SARange", Symbol = "", Default = 2500, Min = 200, Max = 5000, Decimals = 1 })
SL:Toggle({ Title = "vischeck", Flag = "VC" })
local MD = TC:Section("mods", "Left")
MD:Toggle({ Title = "no recoil", Flag = "NR" })
MD:Toggle({ Title = "engine aimbot (locks)", Flag = "AIB" })
MD:Toggle({ Title = "bullet paths", Flag = "BP" })
MD:Toggle({ Title = "wallbang", Flag = "WB" })
local VS = TC:Section("visual", "Right")
VS:Toggle({ Title = "esp wallhack", Flag = "ESP" }):Keybind({ Title = "ESP", Flag = "ESPB", Key = Enum.KeyCode.V, StateType = "Toggle" })
VS:Toggle({ Title = "players only", Flag = "ESPPO" })
VS:Toggle({ Title = "fov circle", Flag = "FOV" }):Colorpicker({ Title = "fov color", Flag = "FOVC", Color = Color3.fromRGB(255, 255, 255) })
VS:Toggle({ Title = "target line", Flag = "TL" }):Colorpicker({ Title = "line color", Flag = "TLC", Color = Color3.fromRGB(255, 60, 60) })

local TP = Window:Tab("probes")
local PB = TP:Section("hit validation", "Left")
PB:Keybind({ Title = "spoof headshot", Flag = "PK1", Key = Enum.KeyCode.Z, StateType = "Toggle", Callback = function() ac.hitspoof() Window.SendNotification("Normal", "spoofed headshot sent", 2) end })
PB:Keybind({ Title = "hit spam x10", Flag = "PK2", Key = Enum.KeyCode.X, StateType = "Toggle", Callback = function() ac.hitspam(10) end })
PB:Keybind({ Title = "fake repShoot", Flag = "PK3", Key = Enum.KeyCode.B, StateType = "Toggle", Callback = function() ac.shootspoof() end })
local PC = TP:Section("config", "Right")
PC:Dropdown({ Title = "slot", Flag = "CFG", List = { "1", "2", "3" }, Default = "1" })
PC:Keybind({ Title = "save", Flag = "CFGS", Key = Enum.KeyCode.H, StateType = "Toggle", Callback = function()
	cfgSave(F.CFG or "1")
	Window.SendNotification("Normal", "config saved slot " .. tostring(F.CFG or "1"), 2)
end })
PC:Keybind({ Title = "load", Flag = "CFGL", Key = Enum.KeyCode.G, StateType = "Toggle", Callback = function()
	Window.SendNotification("Normal", cfgLoad(F.CFG or "1") and "config loaded" or "no saved config", 2)
end })
PC:Toggle({ Title = "autosave on unload", Flag = "CFGA" })
PC:Toggle({ Title = "autoload on inject", Flag = "CFGI" })

local syncConn
local function doUnload()
	SA.on = false
	HDI.playerHitCheck = origPHC
	if AI then AI.setActive(false) AI.locked = false AI.keyDown = false end
	pcall(function() if WI then local fo = WI.getFirearmObject() if fo then clearNoRecoil(fo) end end end)
	if MS then
		if MS.esp.state then MS.esp.state = false MS.esp.event:Fire() end
		if MS.hitbox.state then MS.hitbox.state = false end
		MS.showBullets.state = false
	end
	pcall(espClear)
	pcall(function() if fovCircle then fovCircle:Remove() end if targetLine then targetLine:Remove() end end)
	pcall(function() if syncConn then syncConn:Disconnect() end end)
	pcall(function() game:GetService("RunService"):UnbindFromRenderStep("devin_cursor") end)
	pcall(function() game:GetService("UserInputService").MouseBehavior = Enum.MouseBehavior.Default end)
	if F.CFGA then pcall(function() cfgSave(F.CFG or "1") end) end
	pcall(function() Library.SelfDestruct() end)
end
local PU = TP:Section("panic", "Right")
PU:Keybind({ Title = "UNLOAD (del)", Flag = "PKU", Key = Enum.KeyCode.Delete, StateType = "Toggle", Callback = doUnload })
PU:Keybind({ Title = "UNLOAD (end)", Flag = "PKU2", Key = Enum.KeyCode.End, StateType = "Toggle", Callback = doUnload })

Window.ToggleAnime(false)
Window:SwitchTab(TC)
Window.SendNotification("Normal", "loaded — RightShift for menu", 4)

-- autoload last config (reads raw file, doesn't need the toggle flag set first)
pcall(function()
	local p = cfgPath("1")
	if isfile(p) then
		local t = HttpS:JSONDecode(readfile(p))
		if t.CFGI then cfgLoad("1") Window.SendNotification("Normal", "autoloaded config 1", 2) end
	end
end)

-- fov circle
fovCircle = Drawing.new("Circle")
fovCircle.Thickness = 1.5
fovCircle.NumSides = 64
fovCircle.Filled = false
fovCircle.Transparency = 1

targetLine = Drawing.new("Line")
targetLine.Thickness = 1.5
targetLine.Transparency = 1

-- unlock os cursor while menu open; hand lock back to camera when it closes
local menuWasOpen = false
game:GetService("RunService"):BindToRenderStep("devin_cursor", Enum.RenderPriority.Last.Value, function()
	if Library.WindowVisible then
		game:GetService("UserInputService").MouseBehavior = Enum.MouseBehavior.Default
		menuWasOpen = true
	elseif menuWasOpen then
		game:GetService("UserInputService").MouseBehavior = Enum.MouseBehavior.LockCenter
		menuWasOpen = false
	end
end)

-- ===== flag sync + target scan =====
syncConn = game:GetService("RunService").RenderStepped:Connect(function()
	_G.ugcConn = syncConn
	SA.on = F.SA and F.SAB or false
	SA.cone = F.SACone or 90
	SA.range = F.SARange or 2500
	SA.target = SA.on and scanTarget(cam.CFrame.Position, cam.CFrame.LookVector) or nil
	-- fov circle: project cone half-angle through camera vertical fov
	local vp = cam.ViewportSize
	fovCircle.Visible = F.FOV == true and F.SA == true
	if fovCircle.Visible then
		local rad = math.rad(math.clamp(SA.cone, 1, 179) / 2)
		local hfov = math.rad(cam.FieldOfView / 2)
		fovCircle.Radius = (vp.Y / 2) * (math.tan(rad) / math.tan(hfov))
		fovCircle.Position = Vector2.new(vp.X / 2, vp.Y / 2)
		fovCircle.Color = typeof(F.FOVC) == "Color3" and F.FOVC or Color3.new(1, 1, 1)
	end
	-- target line: screen center -> predicted aim point
	targetLine.Visible = false
	if F.TL and SA.on and SA.target then
		local tp, tvis = cam:WorldToViewportPoint(SA.target.pred)
		if tvis then
			targetLine.From = Vector2.new(vp.X / 2, vp.Y / 2)
			targetLine.To = Vector2.new(tp.X, tp.Y)
			targetLine.Color = typeof(F.TLC) == "Color3" and F.TLC or Color3.new(1, 0.2, 0.2)
			targetLine.Visible = true
		end
	end
	if AI then
		local kb = F.AIB == true
		if AI.keyDown ~= kb then AI.keyDown = kb end
	end
	local okfo, fo = pcall(function() return WI and WI.getFirearmObject() end)
	fo = okfo and fo or nil
	if fo then
		if F.NR then pcall(applyNoRecoil, fo) else pcall(clearNoRecoil, fo) end
	end
	-- custom esp
	-- custom esp (bots included unless players only is on)
	local espOn = F.ESP and F.ESPB or false
	local ei = 0
	if espOn and RI then
		local vp2 = cam.ViewportSize
		local pps = (vp2.Y / 2) / math.tan(math.rad(cam.FieldOfView / 2))
		for _, e in pairs(RI._content or {}) do
			local tpo = e._thirdPersonObject
			local rp = tpo and tpo.rootPart
			if rp and rp.Parent
				and not e._loadTest and not (e._health and e._health <= 0) and not e._ghost
				and not tpo.localClient and e._player ~= plr
				and not (F.ESPPO and not e._player) then
				local sp, vis = cam:WorldToViewportPoint(rp.Position)
				if vis and sp.Z >= 1 then
					ei = ei + 1
					local d = espObj(ei)
					local dist = sp.Z
					local h = math.clamp(4.8 * pps / dist, 10, vp2.Y * 0.9)
					local w = h * 0.55
					local okf, fr = pcall(function() return TI and TI.isPlayerFriendly(e._player) end)
					local friendly = okf and fr == true
					local col = friendly and Color3.fromRGB(80, 220, 80) or Color3.fromRGB(230, 60, 60)
					d.box.Size = Vector2.new(w, h)
					d.box.Position = Vector2.new(sp.X - w / 2, sp.Y - h / 2)
					d.box.Color = col; d.box.Visible = true
					local nm = (e._player and e._player.Name) or (tpo.characterModel and tpo.characterModel.Name) or "bot"
					d.name.Text = nm .. " [" .. math.floor(dist) .. "]"
					d.name.Position = Vector2.new(sp.X, sp.Y - h / 2 - 14)
					d.name.Color = col; d.name.Visible = true
					local hp = math.clamp((e._health or 100) / 100, 0, 1)
					d.hpBg.Size = Vector2.new(3, h); d.hpBg.Position = Vector2.new(sp.X - w / 2 - 5, sp.Y - h / 2)
					d.hpBg.Visible = true
					d.hp.Size = Vector2.new(3, h * hp); d.hp.Position = Vector2.new(sp.X - w / 2 - 5, sp.Y + h / 2 - h * hp)
					d.hp.Color = Color3.fromRGB(255 - 200 * hp, 60 + 160 * hp, 40); d.hp.Visible = true
				end
			end
		end
	end
	espHideFrom(ei + 1)
	if MS then
		local bp = F.BP == true
		if MS.showBullets.state ~= bp then MS.showBullets.state = bp end
	end
end)
print("[devin] ugc cheat + abyss loaded")
