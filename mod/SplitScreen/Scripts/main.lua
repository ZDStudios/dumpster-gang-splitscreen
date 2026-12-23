-- Dumpster Gang local split-screen. See config.lua for settings.
local VERSION = "1.1"
local function log(f, ...) print(string.format("[SplitScreen] " .. f .. "\n", ...)) end

local ROOT = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/"):match("^(.*)/Scripts/")
local CORE = ROOT .. "/SplitCore.dll"
local function core(name)
    local f, err = package.loadlib(CORE, name)
    if not f then log("SplitCore.%s failed: %s", name, tostring(err)) return false end
    f() return true
end
local function writeFile(name, lines)
    local f = assert(io.open(ROOT .. "/" .. name, "w")) f:write(table.concat(lines, "\n"), "\n") f:close()
end

---------------------------------------------------------------- config
local VK = { SPACE=0x20, TAB=0x09, ENTER=0x0D, BACKSPACE=0x08, ESCAPE=0x1B, LSHIFT=0xA0, RSHIFT=0xA1, LCTRL=0xA2, RCTRL=0xA3, LALT=0xA4, RALT=0xA5,
    LEFT=0x25, UP=0x26, RIGHT=0x27, DOWN=0x28, INSERT=0x2D, DELETE=0x2E, HOME=0x24, END=0x23, PAGEUP=0x21, PAGEDOWN=0x22, CAPSLOCK=0x14,
    SEMICOLON=0xBA, EQUALS=0xBB, COMMA=0xBC, MINUS=0xBD, PERIOD=0xBE, SLASH=0xBF, BACKTICK=0xC0, OPENBRACKET=0xDB, BACKSLASH=0xDC, CLOSEBRACKET=0xDD, QUOTE=0xDE,
    NUMMULTIPLY=0x6A, NUMPLUS=0x6B, NUMMINUS=0x6D, NUMDOT=0x6E, NUMDIVIDE=0x6F }
for i = 0, 9 do VK[tostring(i)] = 0x30 + i VK["NUM" .. i] = 0x60 + i end
for i = 0, 25 do VK[string.char(65 + i)] = 0x41 + i end
for i = 1, 12 do VK["F" .. i] = 0x6F + i end

local cfg
local function loadConfig()
    local ok, c = pcall(dofile, ROOT .. "/config.lua")
    if not ok or type(c) ~= "table" then
        log("config.lua has a mistake, %s: %s", cfg and "keeping the old settings" or "using defaults", tostring(c))
        if cfg then return end
        c = {}
    end
    c.players = c.players or { "keyboard", "pad1" }
    while #c.players > 4 do table.remove(c.players) end
    for i = 2, #c.players do
        if c.players[i] == "keyboard" then log("Only player 1 can use \"keyboard\"; player %d gets \"keys1\" instead", i) c.players[i] = "keys1" end
    end
    c.layout = c.layout or {} c.hudScale = c.hudScale or {} c.keySets = c.keySets or {}
    if c.exterminatorPicksClosest == nil then c.exterminatorPicksClosest = true end   -- configs from before 1.1
    cfg = c
end
local function applyInput()
    local out = {}
    for i = 1, 4 do
        local dev, s = cfg.players[i], i - 1
        local pad = dev and dev:match("^pad(%d)$")
        if pad then out[#out+1] = ("slot %d pad %d"):format(s, tonumber(pad) - 1)
        elseif dev and cfg.keySets[dev] then
            out[#out+1] = ("slot %d keys"):format(s)
            for target, key in pairs(cfg.keySets[dev]) do
                local vk = VK[tostring(key):upper()]
                if vk then out[#out+1] = ("key %d %s %x %s"):format(s, target, vk, target:match("^Look") and (cfg.lookSpeed or 0.7) or 1)
                else log("Unknown key \"%s\" in %s", tostring(key), dev) end
            end
        else
            out[#out+1] = ("slot %d none"):format(s)
            if dev and dev ~= "keyboard" then log("Unknown device \"%s\" for player %d", dev, i) end
        end
        out[#out+1] = ("glyph %d %d"):format(s, dev == "keyboard" and 0 or 1)
    end
    writeFile("input.txt", out) core("core_input")
end

---------------------------------------------------------------- engine helpers
local GS, Layout, Sys, Maps, Viewports
local GI
local function valid(o) return type(o) == "userdata" and o:IsValid() end
local function players()   -- PlayerControllers of the local players, in screen order
    local t = {}
    if not valid(GI) then return t end
    GI.LocalPlayers:ForEach(function(i, e) local lp = e:get() if valid(lp) then t[i] = lp.PlayerController end end)
    return t
end
local function indexOf(pc) if valid(pc) then for i, p in pairs(players()) do if valid(p) and p:GetAddress() == pc:GetAddress() then return i end end end end

local function offsetOf(class, prop)
    local r StaticFindObject(class):ForEachProperty(function(p) if p:GetFName():ToString() == prop then r = p:GetOffset_Internal() end end)
    if not r then error("no property " .. class .. "." .. prop) end return r
end
local MARKERS = {   -- world markers drawn on one player's screen: class, its widget component
    { "/Game/AssetPacks/SmartPingSystem/Blueprints/Core/BP_SPS_WidgetActor.BP_SPS_WidgetActor_C" },
    { "/Game/BP/Gameplay/WorldUI/BP_InteractionPrompt.BP_InteractionPrompt_C" },
    { "/Game/BP/Gameplay/UI/BP_WorldWidgetController.BP_WorldWidgetController_C" },
}
-- Classes load, unload and move in memory between maps, so the native part needs telling when they change.
local markersSeen = ""
local function markerSignature() local t = {} for i, m in ipairs(MARKERS) do local o = StaticFindObject(m[1]) t[i] = valid(o) and o:GetAddress() or 0 end return table.concat(t, " ") end
local function startCore()
    local out = {}
    local function put(k, v) out[#out+1] = ("%s %x"):format(k, v) end
    local function obj(k, path) local o = StaticFindObject(path) if valid(o) then put(k, o:GetAddress()) else log("missing %s", path) end end
    local E = "/Script/Engine."
    put("gGI", GI:GetAddress())
    obj("cController", E.."Controller") obj("cPC", E.."PlayerController") obj("cPawn", E.."Pawn") obj("cPS", E.."PlayerState")
    obj("cActor", E.."Actor") obj("cComp", E.."ActorComponent") obj("cWidget", "/Script/UMG.UserWidget")
    obj("fSetOwning", "/Script/UMG.UserWidget:SetOwningPlayer") obj("fCreate", "/Script/UMG.WidgetBlueprintLibrary:Create")
    obj("fGetPC", E.."GameplayStatics:GetPlayerController") obj("fGetPawn", E.."GameplayStatics:GetPlayerPawn")
    obj("fGetChar", E.."GameplayStatics:GetPlayerCharacter") obj("fGetCam", E.."GameplayStatics:GetPlayerCameraManager")
    obj("fWGetGI", "/Script/UMG.Widget:GetGameInstance") obj("fSetOwnerLP", "/Script/UMG.WidgetComponent:SetOwnerPlayer")
    obj("fBegin", E.."GameplayStatics:BeginDeferredActorSpawnFromClass") obj("fFinish", E.."GameplayStatics:FinishSpawningActor")
    for i, m in ipairs(MARKERS) do
        local c = StaticFindObject(m[1])
        if valid(c) then c:ForEachProperty(function(p)
            if p:IsA(PropertyTypes.ObjectProperty) and p:GetPropertyClass():GetFName():ToString() == "WidgetComponent" then
                put("marker" .. i - 1, c:GetAddress()) put("mcomp" .. i - 1, p:GetOffset_Internal())
            end end) end
    end
    obj("fGetGI", E.."GameplayStatics:GetGameInstance")
    put("oOwner", offsetOf(E.."Actor", "Owner")) put("oInstigator", offsetOf(E.."Actor", "Instigator"))
    put("oPawnCtl", offsetOf(E.."Pawn", "Controller")) put("oPawnPS", offsetOf(E.."Pawn", "PlayerState"))
    put("oLocalPlayers", offsetOf(E.."GameInstance", "LocalPlayers")) put("oLPPC", offsetOf(E.."Player", "PlayerController"))
    put("oPCPawn", offsetOf(E.."Controller", "Pawn")) put("oPCCam", offsetOf(E.."PlayerController", "PlayerCameraManager"))
    put("oInputType", offsetOf("/Game/BP/BP_GameInstance.BP_GameInstance_C", "Current Input Type"))
    writeFile("core.txt", out)
    return core("core_init")
end

---------------------------------------------------------------- HUD placement
local LAYOUT2 = { stacked = 0, side = 1 }
local LAYOUT3 = { top = 0, bottom = 1, columns = 2, rows = 3 }
local function region(i, n)   -- x, y, w, h as fractions, matching the engine's own split
    if n <= 1 then return 0, 0, 1, 1 end
    if n == 2 then if cfg.layout.two == "stacked" then return 0, (i-1)/2, 1, .5 end return (i-1)/2, 0, .5, 1 end
    if n == 3 then
        local l = cfg.layout.three
        if l == "columns" then return (i-1)/3, 0, 1/3, 1 elseif l == "rows" then return 0, (i-1)/3, 1, 1/3
        elseif l == "bottom" then if i == 3 then return 0, .5, 1, .5 end return (i-1)/2, 0, .5, .5
        else if i == 1 then return 0, 0, 1, .5 end return (i-2)/2, .5, .5, .5 end
    end
    return ((i-1)%2)/2, (i-1)//2/2, .5, .5
end
-- These cover the whole screen whoever they belong to.
local FULLSCREEN = { "^LoadingScreen", "^MainMenu", "BenchmarkBlackout", "^TravelLoading", "^UI_Credits" }
-- In-game HUD, enlarged by hudScale. Everything else is a menu and is shrunk so that all of it fits its owner's part.
local HUD = { "^UI_TutorialContainer", "^UI_PlayerStatsHUD", "^UI_BurrowControls", "^UI_Popup", "^DemoDialogue", "^DemoReply", "^UI_EscapesRemaining", "^UI_QuotaSuccess", "^UI_MissionSelectedBumper", "^BossHealth", "^UI_Radial", "^UMG_Radial", "Notification", "^UI_World_" }
local placed, lastKey = {}, ""

local function place(w, i, n)
    local world = GI
    local size, scale = Layout:GetViewportSize(world), Layout:GetViewportScale(world)
    if scale <= 0 or size.X <= 0 then return end
    local x, y, rw, rh = region(i, n)
    local W, H = size.X / scale, size.Y / scale
    local s = 1
    if n > 1 then
        s = math.min(1, rw * W / 1920, rh * H / 1080)   -- the game's menus are drawn for 1920x1080
        local name = w:GetClass():GetFName():ToString()
        for _, p in ipairs(HUD) do if name:find(p) then s = cfg.hudScale[n] or 0.7 break end end
    end
    local slot = Viewports:GetWidgetSlot(w)
    local z = slot.ZOrder
    if n > 1 then
        Viewports:SetWidgetSlot(w, { Anchors = { Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } },
            Offsets = { Left = x * W, Top = y * H, Right = rw * W / s, Bottom = rh * H / s }, Alignment = { X = 0, Y = 0 }, ZOrder = z, bAutoRemoveOnWorldRemoved = true })
    else
        Viewports:SetWidgetSlot(w, { Anchors = { Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } },
            Offsets = { Left = 0, Top = 0, Right = 0, Bottom = 0 }, Alignment = { X = 0, Y = 0 }, ZOrder = z, bAutoRemoveOnWorldRemoved = true })
    end
    w:SetRenderTransformPivot({ X = 0, Y = 0 })
    w:SetRenderScale({ X = s, Y = s })
end
local function onAdded(w)
    local name = w:GetClass():GetFName():ToString()
    for _, p in ipairs(FULLSCREEN) do if name:find(p) then return end end
    placed[w:GetAddress()] = w
    local n = #players()
    if n > 1 then place(w, indexOf(w:GetOwningPlayer()) or 1, n) end
end
local function replaceAll()
    local n = #players()
    for a, w in pairs(placed) do
        local owner = valid(w) and w:IsInViewport() and w:GetOwningPlayer()
        if owner and not valid(owner) then w:RemoveFromParent() placed[a] = nil
        elseif owner then place(w, indexOf(w:GetOwningPlayer()) or 1, n) else placed[a] = nil end
    end
end

---------------------------------------------------------------- things the game only tells player 1
-- GameState and GameInstance push these to "the local player's" HUD only. Repeat them for everyone here.
local MIRROR = { "RefreshTaskUI_Int", "EndOfGameCleanup_Int", "HUD_SP_UpdateEscapeCage_Int", "EscapeReady_Int", "ExterminatorAlert_Int",
    "ExterminatorWarning_Int", "MiscTaskProgressUpdateUI_Int", "UpdateNumJailed_Int", "UpdateTimerTime_Int", "ClearAllPings_Int",
    "HUD_ClearEscapeUI_int", "UpdateEscapeValuesUI_Int", "UpdateShowTimer_Int", "UpdatePlayerCountInfo_Int", "UpdateCurrentMissionLobby_Int",
    "RefreshShopGarbageCurrency_Int", "PC_SetRaccoonCanSelfEscape_Int", "MissionTaskUpdate_Int", "BossFight_RefreshBossHP_Int",
    "RefreshGarbageUI_Int" }
local PCCLASS = "/Game/BP/BP_PlayerController.BP_PlayerController_C"
local mirroring, hooked = false, false
local hookMarkers, hookInputModes
local function installHooks()
    if hooked then return end hooked = true
    hookMarkers()
    hookInputModes()
    RegisterHook("/Script/UMG.UserWidget:AddToViewport", function() end, function(self)
        local ok, err = pcall(onAdded, self:get()) if not ok then log("HUD placement: %s", tostring(err)) end
    end)
    for _, name in ipairs(MIRROR) do
        local ok, err = pcall(RegisterHook, PCCLASS .. ":" .. name, function(self, ...)
            if mirroring then return end
            local ps = players() if #ps < 2 then return end
            local pc, from = self:get(), nil
            from = indexOf(pc) if not from then return end
            local args = {} for i, a in ipairs({ ... }) do args[i] = a:get() end
            mirroring = true
            for i = 1, #ps do if i ~= from and valid(ps[i]) then
                local ok2, e2 = pcall(function() ps[i][name](ps[i], table.unpack(args)) end)
                if not ok2 then log("mirror %s: %s", name, tostring(e2)) end
            end end
            mirroring = false
        end)
        if not ok then log("cannot hook %s: %s", name, tostring(err)) end
    end
end

---------------------------------------------------------------- mouse mode
-- Whether the mouse steers the camera or points at a menu is one setting for the whole window. Only player 1 has
-- the mouse, so when somebody else opens or closes a menu, put player 1's mode back.
function hookInputModes()
    local LIB = "/Script/UMG.WidgetBlueprintLibrary:"
    local mode, busy = { "SetInputMode_GameOnly", false }, false
    local function changed(name, widgetArg)
        return function(self, pcParam, widget, lock, hide)
            if busy then return end
            local pc = pcParam:get()
            local i = valid(pc) and indexOf(pc) if not i then return end
            if i == 1 then
                mode = { name, widgetArg and widget:get() } return
            end
            local ps = players() if not valid(ps[1]) then return end
            local lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
            busy = true
            local ok, err = pcall(function()
                local w = valid(mode[2]) and mode[2] or nil
                if mode[1] == "SetInputMode_GameOnly" then lib:SetInputMode_GameOnly(ps[1], false)
                elseif mode[1] == "SetInputMode_GameAndUIEx" then lib:SetInputMode_GameAndUIEx(ps[1], w, 0, false, false)
                else lib:SetInputMode_UIOnlyEx(ps[1], w, 0, false) end
            end)
            busy = false
            if not ok then log("mouse mode: %s", tostring(err)) end
        end
    end
    local none = function() end
    RegisterHook(LIB .. "SetInputMode_GameOnly", none, changed("SetInputMode_GameOnly", false))
    RegisterHook(LIB .. "SetInputMode_GameAndUIEx", none, changed("SetInputMode_GameAndUIEx", true))
    RegisterHook(LIB .. "SetInputMode_UIOnlyEx", none, changed("SetInputMode_UIOnlyEx", true))
end

---------------------------------------------------------------- world markers
-- The game keeps one list of markers and wipes everyone's when it adds a new one. Keep them per player.
local PING = { board = 0xC, jail = 0xD }
local function dead(a) return not valid(a) or a.bActorIsBeingDestroyed end
local function markersOf(i, kind)
    local t, gs = {}, GS:GetGameState(GI)
    if not valid(gs) then return t end
    gs.PingActorsList:ForEach(function(_, e)
        local a = e:get()
        if not dead(a) and a["Ping Type"] == kind and valid(a.Widget) then
            local lp = a.Widget.OwnerPlayer
            if (valid(lp) and indexOf(lp.PlayerController) or 1) == i then t[#t+1] = a end
        end
    end)
    return t
end
local live = {}   -- live[kind][player] = { actor, args }: markers currently on screen
local function pruneMarkers() for _, byPlayer in pairs(live) do for i, m in pairs(byPlayer) do if dead(m[1]) then byPlayer[i] = nil end end end end
function hookMarkers()
    -- This runs after the game has already wiped the others, so put those back.
    local ok, err = pcall(RegisterHook, PCCLASS .. ":ExecutePingAtLocation", function(self, _, loc, kind, clearOthers, attach, actor, ignore, _, arrow)
        local ps = players() if #ps < 2 then return end
        local i = indexOf(self:get()) if not i then return end
        local k, cleared, at, target = kind:get(), clearOthers:get(), loc:get(), actor:get()
        local mine = markersOf(i, k)
        live[k] = live[k] or {}
        live[k][i] = #mine > 0 and { mine[#mine], { X = at.X, Y = at.Y, Z = at.Z }, attach:get(), target, ignore:get(), arrow:get() } or nil
        if not cleared then return end
        for j, m in pairs(live[k]) do if j ~= i and dead(m[1]) then
            live[k][j] = nil
            if valid(ps[j]) and (valid(m[4]) or not m[3]) then
                ps[j]:ServerPingAtLocation_Int(true, m[2], k, false, m[3], valid(m[4]) and m[4] or ps[j], m[5], true, m[6])
            end
        end end
    end)
    if not ok then log("cannot hook markers: %s", tostring(err)) end
end
local function syncMarkers(ps)
    pruneMarkers()
    local gs = ps[1].PlayerState and GS:GetGameState(ps[1]) if not valid(gs) then return end
    local board = gs.ShowMissionBoardTask and markersOf(1, PING.board)[1]
    local jail = gs.RaccoonsAreJailed and valid(gs.CageReference)
    for i, pc in ipairs(ps) do if valid(pc) and valid(pc.PlayerState) then
        if i > 1 and board and #markersOf(i, PING.board) == 0 then
            local target = board.AttachActorV2   -- the notice board itself; markers vanish together with what they point at
            if valid(target) then pc:ServerPingAtLocation_Int(true, target:K2_GetActorLocation(), PING.board, false, true, target, false, true, true) end
        end
        local mine = markersOf(i, PING.jail)
        if jail and not pc.PlayerState["HasBeenCaptured?"] and #mine == 0 then
            local out = {} gs.CageReference:GetJailbreakPingLocation_Int(out)
            local at = out.Location or out
            if at.X then pc:ServerPingAtLocation_Int(true, { X = at.X, Y = at.Y, Z = at.Z }, PING.jail, false, false, pc, false, true, false) end
        elseif not jail or pc.PlayerState["HasBeenCaptured?"] then
            for _, a in ipairs(mine) do a:K2_DestroyActor() end
        end
    end end
end
local function syncNames(ps)   -- everyone would otherwise carry player 1's Steam name
    local first = ps[1].PlayerState:GetPlayerName():ToString()
    local gm = GS:GetGameMode(ps[1]) if not valid(gm) then return end
    for i = 2, #ps do
        local want = cfg.names and cfg.names[i] or ("Player " .. i)
        if valid(ps[i]) and valid(ps[i].PlayerState) and ps[i].PlayerState:GetPlayerName():ToString() ~= want then gm:ChangeName(ps[i], want, true) end
    end
end

local function unstick(ps)   -- raccoons that leave the burrow together appear inside each other and cannot move
    local at = {}
    for i, pc in ipairs(ps) do
        local pawn = valid(pc) and pc.Pawn
        if valid(pawn) and pawn:GetClass():GetFName():ToString() == "BP_Raccoon_C" and valid(pc.PlayerState) and not pc.PlayerState["HasBeenCaptured?"] then
            local l = pawn:K2_GetActorLocation()
            for _, o in ipairs(at) do
                if math.abs(l.X - o.X) < 15 and math.abs(l.Y - o.Y) < 15 and math.abs(l.Z - o.Z) < 60 then
                    for step = 0, 7 do
                        local a = math.rad(90 * i + 45 * step)
                        local to = { X = l.X + 110 * math.cos(a), Y = l.Y + 110 * math.sin(a), Z = math.max(l.Z, o.Z) + 30 }
                        if pawn:K2_TeleportTo(to, pawn:K2_GetActorRotation()) then break end
                    end
                    break
                end
            end
            at[#at + 1] = pawn:K2_GetActorLocation()
        end
    end
end

---------------------------------------------------------------- controller policy
-- The game ships with "every controller belongs to player 1" and Unreal reads that rule once, at startup.
-- A one-line user config puts back Unreal's normal PC rule: keyboard and first pad are player 1, each
-- further pad is the next player.
local restartNeeded = false
local function checkPolicy()
    if Sys:GetConsoleVariableIntValue("input.DeviceMappingPolicy") == 1 then return end
    restartNeeded = true
    local path = (os.getenv("LOCALAPPDATA") or "") .. "/RaccoonGame/Saved/Config/Windows/Input.ini"
    local f = io.open(path, "r") local old = f and f:read("a") or "" if f then f:close() end
    if not old:find("DeviceMappingPolicy", 1, true) then
        f = io.open(path, "a")
        if f then f:write("\n[InputPlatformSettings_Windows InputPlatformSettings]\ninput.DeviceMappingPolicy=1\n") f:close() end
    end
    log("Controller setup installed. RESTART THE GAME ONCE so player 2-4 controllers work.")
end

---------------------------------------------------------------- main menu card
-- A fourth card next to Host, Join and Invite Code, made from the game's own card widget.
local localGame = false   -- true once a game was started from that card
local card, menu, cardSide -- our card and the play menu it sits in
local cardHooks, fadeFrom, pickedAt = {}, nil, -9
local CARD = "/Game/UI/UI_Button_MainMenu2.UI_Button_MainMenu2_C"
local PLAYMENU = "/Game/UI/UI_PlayMenu.UI_PlayMenu_C"
local function same(a, b) return valid(a) and valid(b) and a:GetAddress() == b:GetAddress() end
local function hookOnce(path, fn)   -- menu classes can unload during a mission and come back as new objects
    local f = StaticFindObject(path) if not valid(f) then return end
    if cardHooks[path] == f:GetAddress() then return end
    cardHooks[path] = f:GetAddress()
    local ok, err = pcall(RegisterHook, path, fn) if not ok then log("cannot hook %s: %s", path, tostring(err)) end
end
local function cardPicked(self)
    local w = self:get()
    if same(w, card) then
        if os.clock() - pickedAt < 1 then return end
        localGame, pickedAt = true, os.clock()
        log("Local multiplayer chosen")
        menu.PlaySoloButton:SimulateButtonClick()   -- same offline lobby as Play Solo; the others join once it is open
    elseif valid(menu) and (same(w, menu.HostOptionButton) or same(w, menu.PlayWithFriendsButton)) then localGame = false
    end
end
local function addCard()
    if valid(card) and valid(menu) then return end
    local main = FindFirstOf("MainMenu_V2_C")   -- asking for the play menu directly can return its template
    card, menu = nil, valid(main) and main.UI_PlayMenu
    if not valid(menu) or not valid(menu.HostOptionButton) or #menu.ChooseHostOrInviteButtons < 3 then menu = nil return end
    local host, box = menu.HostOptionButton, menu.ChooseHostOrJoinUI
    local c = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):Create(menu, StaticFindObject(CARD), menu:GetOwningPlayer())
    if not valid(c) then menu = nil log("cannot create the menu card") return end
    c.IsConfigButton = true
    c.ButtonText = FText("Local Multiplayer") c.StartingSubText = FText("Play together on this screen!")
    local lib = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    local grey, colour = lib:ImportFileAsTexture2D(menu, ROOT .. "/card_grey.png"), lib:ImportFileAsTexture2D(menu, ROOT .. "/card.png")
    local from, to = host.StartingStyle, c.StartingStyle
    for state, tex in pairs({ Normal = grey, Hovered = colour, Pressed = colour, Disabled = grey }) do
        local a, b = from[state], to[state]
        b.ResourceObject = valid(tex) and tex or a.ResourceObject
        b.ImageSize.X = a.ImageSize.X b.ImageSize.Y = a.ImageSize.Y
        local ac, bc = a.OutlineSettings.Color.SpecifiedColor, b.OutlineSettings.Color.SpecifiedColor
        bc.R = ac.R bc.G = ac.G bc.B = ac.B bc.A = ac.A
        b.OutlineSettings.Width = a.OutlineSettings.Width
    end
    for _, snd in ipairs({ "PressedSlateSound", "ClickedSlateSound", "HoveredSlateSound" }) do to[snd].ResourceObject = from[snd].ResourceObject end
    local slot = box:AddChildToHorizontalBox(c)
    slot:SetSize({ Value = 1, SizeRule = 1 }) slot:SetPadding({ Left = 16, Top = 16, Right = 16, Bottom = 16 })
    local list = menu.ChooseHostOrInviteButtons list[#list + 1] = c   -- controller navigation
    -- Four cards in the room of three: use the empty space at the sides, and keep the pictures' proportions.
    local W, H = Layout:GetViewportSize(GI), Layout:GetViewportScale(GI)
    local side = math.max(0, math.min(150, (W.X / H - 1420) / 2 - 40))
    local cardW = (1420 + 2 * side) / 4 - 32
    local trim = math.max(0, (760 - cardW / 0.585) / 2)
    box.Slot:SetPadding({ Left = 0, Right = 0, Top = trim, Bottom = trim })
    card, cardSide = c, side
    hookOnce(CARD .. ":SimulateButtonClick", cardPicked)
    hookOnce(CARD .. ":BndEvt__UI_Button_MainMenu_MenuButton_K2Node_ComponentBoundEvent_2_OnButtonClickedEvent__DelegateSignature", cardPicked)
    hookOnce(PLAYMENU .. ":PlayMenuStateAnim", function(_, state)
        if not valid(card) or not valid(menu) then return end
        local ours = state:get() == 1
        local side = 250 - (ours and cardSide or 0)   -- 250 is the game's own margin, kept for the other pages
        menu.MenuSelector.Slot:SetPadding({ Left = side, Top = 150, Right = side, Bottom = 150 })
        if ours then card:SetRenderOpacity(0) fadeFrom = os.clock() end
    end)
    log("Menu card added")
end
local function syncCard()   -- things the play menu does by name to its own three cards
    if not valid(card) or not valid(menu) then return end
    local pad = menu.HostOptionButton.Gamepad
    if card.Gamepad ~= pad then card:HandleSetGamepad(pad) end
end
local function fadeCard()   -- the cards fade in one after the other, 0.05 s each; ours is the fourth
    if not fadeFrom then return end
    if not valid(card) then fadeFrom = nil return end
    local t = (os.clock() - fadeFrom - 0.15) / 0.05
    card:SetRenderOpacity(math.max(0, math.min(1, t)))
    if t >= 1 then fadeFrom = nil end
end

---------------------------------------------------------------- the exterminator
-- The game only lets him change target when he newly spots someone, so with a full screen of raccoons he can run
-- straight past one to chase another further away. While he is chasing, this points him at the closest raccoon he
-- can see and reach. Everything else about him is untouched, and the game's own exceptions still count.
local switchedAt, gameState = -9, nil
local function ask(c, name, ...)   -- first out value of one of his Blueprint checks
    local out, args = {}, table.pack(...)
    args[args.n + 1] = out
    c[name](c, table.unpack(args, 1, args.n + 1))
    local _, v = next(out) return v
end
local function huntClosest()
    if not cfg.exterminatorPicksClosest or os.clock() - switchedAt < 2 then return end
    if not valid(gameState) then gameState = FindFirstOf("BP_GameState_C") end
    local gs = gameState if not valid(gs) then return end
    local him = gs.ExterminatorRef if not valid(him) then return end
    local c = him.Controller if not valid(c) then return end
    if not c.Arrived or c.Dead or c.InCutscene or c.InBossFight or c.IsExterminatorStunned or c.IsExterminatorAsleep
        or c.IsWakingUp or c.IsAttackAttached or c.JailThrowInProgress or c.DoorKickInProgress or c.CurrentlyUsingHeldItem then return end
    local target = c:GetTargetActor()
    if not valid(target) or valid(him.CarriedRaccoon) then return end
    local far = him:GetDistanceTo(target)
    local at, fwd = him:K2_GetActorLocation(), him:GetActorForwardVector()
    local near = {}
    gs.PlayerArray:ForEach(function(_, e)
        local ps = e:get() local r = valid(ps) and ps.PawnPrivate
        if not valid(r) or same(r, target) or not r:ActorHasTag(FName("RaccoonCharacter")) then return end
        local d = him:GetDistanceTo(r)
        if d > far * 0.75 or far - d < 150 then return end   -- clearly closer, or he would dither between two
        local l = r:K2_GetActorLocation()
        local x, y = l.X - at.X, l.Y - at.Y
        local ahead = (x * fwd.X + y * fwd.Y) / math.max(1, math.sqrt(x * x + y * y))
        if ahead > 0.25 or d < 250 then near[#near + 1] = { r = r, d = d, ps = ps } end
    end)
    if #near == 0 or ask(c, "IsKeepDownedTarget", target) then return end
    table.sort(near, function(a, b) return a.d < b.d end)
    local taunted = ask(c, "DoesTargetHaveTauntEffect", target)
    for _, n in ipairs(near) do
        if not ask(n.ps, "ReturnCapturedStatus") and not ask(c, "DoesTargetHaveStealthEffect", n.r)
            and not ask(c, "IsRaccoonIgnored", n.r) and (not taunted or ask(c, "DoesTargetHaveTauntEffect", n.r))
            and not ask(c, "CheckLOS_Int", n.r, true) and ask(c, "IsActorOnNavMesh?", n.r, false, { X = 0, Y = 0, Z = 0 }) then
            c:SetRaccoonTarget(true, false, n.r)
            switchedAt = os.clock()
            log("Exterminator switched to a closer raccoon (%d instead of %d away)", n.d // 1, far // 1)
            return
        end
    end
end

---------------------------------------------------------------- joining and leaving
local wanted = 1
local function canSplit()   -- only in a lobby or mission we run ourselves
    if not valid(GI) then return false end
    local pc = players()[1] if not valid(pc) or not valid(pc.PlayerState) then return false end
    local map = GS:GetCurrentLevelName(pc, true):ToString()
    return map ~= "MainMenu" and map ~= "TravelMap" and Sys:IsServer(pc), map, pc
end
local function setup()
    Maps.bUseSplitscreen = true
    Maps.TwoPlayerSplitscreenLayout = LAYOUT2[cfg.layout.two] or 1
    Maps.ThreePlayerSplitscreenLayout = LAYOUT3[cfg.layout.three] or 0
    Maps.FourPlayerSplitscreenLayout = 0
    -- Unreal only polls controllers it already knows about; ours appear when a player joins.
    local pc = players()[1]
    if valid(pc) then
        Sys:ExecuteConsoleCommand(pc, "XInput.ForceControllerStateUpdate 1", pc)
    end
end
local function removeLast()
    local ps = players() if #ps < 2 then return false end
    for a, w in pairs(placed) do   -- their HUD would stay behind, on top of player 1's
        if valid(w) and indexOf(w:GetOwningPlayer()) == #ps then w:RemoveFromParent() placed[a] = nil end
    end
    GS:RemovePlayer(ps[#ps], true) log("Player %d left", #ps) return true
end
local lastMap, settled, lastPlace = nil, 0, nil
local function tick()
    if not valid(GI) then
        GI = FindFirstOf("BP_GameInstance_C") if not valid(GI) then return end
        GS = StaticFindObject("/Script/Engine.Default__GameplayStatics") Sys = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        Layout = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary") Maps = StaticFindObject("/Script/EngineSettings.Default__GameMapsSettings")
        if not startCore() then return end
        checkPolicy() applyInput() log("v%s ready", VERSION)
    end
    if not valid(Viewports) then Viewports = FindFirstOf("GameViewportSubsystem") end
    if not valid(StaticFindObject(PCCLASS)) then return end
    installHooks()
    local ok, map, pc = canSplit()
    local seen = markerSignature() .. tostring(map)
    if seen ~= markersSeen then markersSeen = seen startCore() end
    local n = #players()
    if not ok then
        if map == "MainMenu" then
            if n > 1 then removeLast() end
            if lastPlace ~= map then localGame = false wanted = 1 end
            local ok3, err = pcall(function() addCard() syncCard() end) if not ok3 then log("menu card: %s", tostring(err)) end
        end
        if map then lastPlace = map end
        lastMap = nil settled = 0 return
    end
    lastPlace = map
    if map ~= lastMap then lastMap = map settled = 0 wanted = math.max(wanted, (localGame or cfg.alwaysJoin) and #cfg.players or n) end
    settled = settled + 1
    if n < wanted and settled > 3 and n < 4 and valid(pc.Pawn) then
        setup()
        local new = GS:CreatePlayer(pc, n, true)
        log("Player %d joined (%s): %s", n + 1, cfg.players[n + 1] or "?", valid(new) and "ok" or "FAILED")
        if not valid(new) then wanted = n end
        settled = 1
    end
    local ps = players()
    if #ps > 1 and valid(ps[1]) and valid(ps[1].PlayerState) then
        syncNames(ps)
        unstick(ps)
        local ok4, err4 = pcall(huntClosest) if not ok4 then log("exterminator: %s", tostring(err4)) end
        local ok2, err = pcall(syncMarkers, ps) if not ok2 then log("markers: %s", tostring(err)) end
    end
    local size = valid(Viewports) and Layout:GetViewportSize(GI) or { X = 0, Y = 0 }
    local key = ("%d %d %d"):format(#players(), size.X, size.Y)
    if key ~= lastKey then lastKey = key replaceAll() end
end

loadConfig()
-- Everything runs on the game thread. Key presses arrive on another one, so they only leave a note for the next tick.
local pressed
local ACTIONS = {
    add = function()
        if #players() < math.min(4, #cfg.players) then wanted = #players() + 1 else log("Add another entry to players in config.lua first") end
    end,
    remove = function() wanted = math.max(1, #players() - 1) removeLast() end,
    reload = function()
        loadConfig()
        while #players() > #cfg.players and removeLast() do end
        wanted = #players()
        setup() applyInput() lastKey = "" lastMap = nil log("Settings reloaded")
    end,
}
LoopInGameThreadWithDelay(400, function()
    local ok, err = pcall(function()
        tick()
        local a = pressed pressed = nil
        if a and valid(GI) then ACTIONS[a]() end
    end)
    if not ok then log("%s", tostring(err)) end
end)
LoopInGameThreadWithDelay(30, function() if fadeFrom then pcall(fadeCard) end end)
RegisterKeyBind(Key.F7, function() pressed = "add" end)
RegisterKeyBind(Key.F8, function() pressed = "remove" end)
RegisterKeyBind(Key.F9, function() pressed = "reload" end)
