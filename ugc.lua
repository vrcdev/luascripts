-- UGC cheat + Abyss UI | silent aim, engine mods, AC probes
-- RightShift = menu. All toggles/keys rebindable in-menu.

-- shims for synapse-era api the lib expects
if not syn then syn = {} end
syn.protect_gui = syn.protect_gui or function() end
iswindowactive = iswindowactive or function() return true end

-- ===== library =====
local SRC = game:HttpGet("https://raw.githubusercontent.com/Eazvy/UILibs/main/Librarys/Abyss/Example")
local cuti = SRC:find("-- // Docs")
pcall(function() _G.ugcLib.SelfDestruct() end)
local Library = loadstring(SRC:sub(1, cuti - 1) .. "\nreturn Library\n")()
_G.ugcLib = Library

-- ===== engine modules =====
local plr = game:GetService("Players").LocalPlayer
local cam = workspace.CurrentCamera
local RS = game:GetService("ReplicatedStorage")
local Remote = RS.Network.RemoteEvent
local Unrel = RS.Network.UnreliableRemoteEvent
local RF = game:GetService("ReplicatedFirst").Modules
local M = {}
for _, c in ipairs(RF:GetDescendants()) do if c:IsA("ModuleScript") then M[c.Name] = c end end
local function req(n) local ok, r = pcall(require, M[n]); return ok and r end
local MS = req("MenuAdminStates")
local AI = req("AimbotInterface")
local AC = req("AdminCheats")
local TI = req("TeamsInterfaceClient")
local HDI = req("HitDetectionInterface")
local RI = req("ReplicationInterface")
local CamI = req("CameraInterface")

local F = Library.Flags
local SA = { on = false, cone = 90, range = 2500, target = nil, prevAng = 0 }
_G.sa = SA

-- ===== target scan (replicated bodies, predicted point w/ engine bullet speed) =====
local function scanTarget(from, dir)
	local best, bScore
	RI.operateOnAllEntries(function(e)
		local tpo = e._thirdPersonObject
		local rp = tpo and tpo.rootPart
		if not (rp and rp.Parent) then return end
		if e._loadTest or (e._health and e._health <= 0) or e._ghost then return end
		local ok, friendly = pcall(function() return TI.isPlayerFriendly(e._player) end)
		if ok and friendly then return end
		local d = rp.Position - from
		local dist = d.Magnitude
		if dist < 1 or dist > SA.range then return end
		local ang = math.deg(math.acos(math.clamp(d.Unit:Dot(dir), -1, 1)))
		if ang > SA.cone then return end
		local t = dist / (AI.currentBulletSpeed or 3000)
		local vel = e._velocity or rp.AssemblyLinearVelocity or Vector3.zero
		local pred = rp.Position + vel * t
		local score = ang + dist / 2000
		if not bScore or score < bScore then bScore = score; best = { e = e, pred = pred, ang = ang } end
	end)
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
	if SA.on and SA.target and p18._prevPosition and p18._position and p18._origin then
		if (p18._prevPosition - p18._origin).Magnitude < 60 then
			local seg = (p18._position - p18._prevPosition).Magnitude
			p18._position = p18._prevPosition + (SA.target.pred - p18._prevPosition).Unit * seg
		end
	end
	return origPHC(u8, p18)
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

-- ===== UI =====
local fovCircle
local Window = Library.Window("ugc | devin", Vector2.new(500, 560))
Window.Watermark("ugc | devin build")
local TC = Window:Tab("combat")
local SL = TC:Section("silent aim", "Left")
SL:Toggle({ Title = "silent aim", Flag = "SA" }):Keybind({ Title = "Silent", Flag = "SAB", Key = Enum.KeyCode.C, StateType = "Toggle" })
SL:Slider({ Title = "cone", Flag = "SACone", Symbol = "d", Default = 90, Min = 5, Max = 180, Decimals = 0 })
SL:Slider({ Title = "range", Flag = "SARange", Symbol = "", Default = 2500, Min = 200, Max = 5000, Decimals = 0 })
local MD = TC:Section("mods", "Left")
MD:Toggle({ Title = "no recoil + spread", Flag = "NR" })
MD:Toggle({ Title = "engine aimbot (locks)", Flag = "AIB" })
MD:Toggle({ Title = "bigger hitboxes", Flag = "HB" })
MD:Toggle({ Title = "bullet paths", Flag = "BP" })
local VS = TC:Section("visual", "Right")
VS:Toggle({ Title = "esp wallhack", Flag = "ESP" }):Keybind({ Title = "ESP", Flag = "ESPB", Key = Enum.KeyCode.V, StateType = "Toggle" })
VS:Toggle({ Title = "players only", Flag = "ESPPO" })
VS:Toggle({ Title = "fov circle", Flag = "FOV" }):Colorpicker({ Title = "fov color", Flag = "FOVC", Color = Color3.fromRGB(255, 255, 255) })

local TP = Window:Tab("probes")
local PB = TP:Section("hit validation", "Left")
PB:Keybind({ Title = "spoof headshot", Flag = "PK1", Key = Enum.KeyCode.Z, StateType = "Toggle", Callback = function() ac.hitspoof() Window.SendNotification("Normal", "spoofed headshot sent", 2) end })
PB:Keybind({ Title = "hit spam x10", Flag = "PK2", Key = Enum.KeyCode.X, StateType = "Toggle", Callback = function() ac.hitspam(10) end })
PB:Keybind({ Title = "fake repShoot", Flag = "PK3", Key = Enum.KeyCode.B, StateType = "Toggle", Callback = function() ac.shootspoof() end })
local PA = TP:Section("admin trust", "Left")
PA:Keybind({ Title = "grant oneShotKills", Flag = "PK4", Key = Enum.KeyCode.N, StateType = "Toggle", Callback = function()
	ac.cheat("oneShotKills")
	task.delay(0.6, function() Window.SendNotification("Normal", ac.granted():find("oneShotKills=true") and "GRANTED (AC broken)" or "rejected", 3) end)
end })
PA:Keybind({ Title = "god mode", Flag = "PK5", Key = Enum.KeyCode.M, StateType = "Toggle", Callback = function(s) ac.god(s) end })
PA:Keybind({ Title = "teleport +300y", Flag = "PK6", Key = Enum.KeyCode.J, StateType = "Toggle", Callback = function()
	local ch = plr.Character or workspace.Ignore:FindFirstChild(plr.Name)
	local rp = ch and (ch:FindFirstChild("RootPart") or ch:FindFirstChild("HumanoidRootPart"))
	if rp then ac.tp(rp.Position.X, rp.Position.Y + 300, rp.Position.Z) end
end })
local syncConn
local function doUnload()
	SA.on = false
	HDI.playerHitCheck = origPHC
	if AI then AI.setActive(false) AI.locked = false AI.keyDown = false end
	if MS then MS.esp.state = false MS.esp.event:Fire() MS.hitbox.state = false MS.showBullets.state = false end
	pcall(function() if fovCircle then fovCircle:Remove() end end)
	pcall(function() if syncConn then syncConn:Disconnect() end end)
	pcall(function() game:GetService("RunService"):UnbindRenderStep("devin_cursor") end)
	pcall(function() game:GetService("UserInputService").MouseBehavior = Enum.MouseBehavior.Default end)
	pcall(function() Library.SelfDestruct() end)
end
local PU = TP:Section("panic", "Left")
PU:Keybind({ Title = "UNLOAD (del)", Flag = "PKU", Key = Enum.KeyCode.Delete, StateType = "Toggle", Callback = doUnload })
PU:Keybind({ Title = "UNLOAD (end)", Flag = "PKU2", Key = Enum.KeyCode.End, StateType = "Toggle", Callback = doUnload })

Window.ToggleAnime(false)
Window:SwitchTab(TC)
Window.SendNotification("Normal", "loaded — RightShift for menu", 4)

-- fov circle
fovCircle = Drawing.new("Circle")
fovCircle.Thickness = 1.5
fovCircle.NumSides = 64
fovCircle.Filled = false
fovCircle.Transparency = 1

-- unlock os cursor while menu open; hand lock back to camera when it closes
local menuWasOpen = false
game:GetService("RunService"):BindToRenderStep("devin_cursor", Enum.RenderPriority.Last.Value, function()
	if Library.WindowVisible then
		game:GetService("UserInputService").MouseBehavior = Enum.MouseBehavior.Default
		menuWasOpen = true
	elseif menuWasOpen then
		game:GetService("UserInputService").MouseBehavior = Enum.MouseBehavior.LockedCenter
		menuWasOpen = false
	end
end)

-- ===== flag sync + target scan =====
syncConn = game:GetService("RunService").RenderStepped:Connect(function()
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
	if F.NR and AI then AI.locked = true end
	if AI and F.AIB ~= nil then AI.keyDown = F.AIB end
	if MS then
		MS.hitbox.state = F.HB == true
		MS.showBullets.state = F.BP == true
		if MS.esp.state ~= (F.ESP and F.ESPB or false) or MS.esp.playersOnly ~= (F.ESPPO or false) then
			MS.esp.state = (F.ESP and F.ESPB) or false
			MS.esp.playersOnly = F.ESPPO or false
			MS.esp.event:Fire()
		end
	end
end)
print("[devin] ugc cheat + abyss loaded")
