--[[
============================================================
  TEN HUB Game Module: Cultivation Unbound
  Auto Quest + Instant Reroll
  
  Flow: START → accept via remote (NO Shen TP) → kill mobs
  Combat: CombatHit:FireServer(mob, combo 1-4) — fallback format
============================================================
]]

local Players    = game:GetService("Players")
local RS         = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local VIM        = game:GetService("VirtualInputManager")
local player     = Players.LocalPlayer
local pgui       = player:WaitForChild("PlayerGui")

local Game = {
    name    = "Cultivation Unbound",
    gameIds = { 110725234112010 },
}

function Game.build(window, ctx)
    local Logger = ctx.Logger
    local P      = ctx.GuiUtil.Palette

    local state = {
        running      = false,
        totalKills   = 0,
        questCleared = 0,
        combo        = 1,
        lastAccept   = 0,
    }

    local CONFIG = {
        MOB_NAME         = "Core Disciple",
        ENEMIES_FOLDER   = "CultivatorCamps",
        ANCHOR_NAME      = "Anchor_CoreDisciple",
        MARKER_NAME      = "QuestTarget_CoreDisciple",
        QUEST_ID         = "CoreBounty",
        SEARCH_RADIUS    = 500,
        ATTACK_REACH     = 4,
        SHEN_REACH       = 5,
        LOOP_TICK        = 0.15,
        ATTACK_DELAY     = 0.4,
        ACCEPT_COOLDOWN  = 2.0,
        ACCEPT_WAIT      = 2.5,
        MAX_NEXT_CLICKS  = 15,
        NEXT_CLICK_DELAY = 0.8,
    }

    local refs = {
        shen = nil, prompt = nil, anchor = nil,
        combatHit = nil, acceptQuest = nil, reroll = nil,
    }

    local captured    = {}
    local watching    = setmetatable({}, { __mode = "k" })
    local counted     = setmetatable({}, { __mode = "k" })

    -- ============================================================
    -- HELPERS
    -- ============================================================
    local function log(msg)
        Logger.info("[Cultivation] " .. tostring(msg))
    end

    local function safeGet(o, p)
        local ok, v = pcall(function() return o[p] end)
        return ok and v or nil
    end

    -- 🔥 RELAXED: hanya require CombatHit. Shen opsional (dialog fallback)
    local function initRefs()
        pcall(function()
            refs.shen = workspace:FindFirstChild("Shen")
            if refs.shen then
                refs.prompt = refs.shen:FindFirstChild("QuestPrompt", true)
            end
            local f = workspace:FindFirstChild("QuestTargetAnchors")
            if f then
                refs.anchor = f:FindFirstChild(CONFIG.ANCHOR_NAME)
            end
            local ev = RS:FindFirstChild("CultivationEvents")
            if ev then
                refs.combatHit   = ev:FindFirstChild("CombatHit")
                refs.acceptQuest = ev:FindFirstChild("AcceptQuest")
                refs.reroll      = ev:FindFirstChild("InstantRerollsSync")
            end
        end)
        return refs.combatHit ~= nil
    end

    local function getHRP()
        local c = player.Character
        return c and c:FindFirstChild("HumanoidRootPart")
    end

    -- ============================================================
    -- HOOK CAPTURE REMOTE
    -- ============================================================
    local WATCH = { CombatHit = true, InstantRerollsSync = true, AcceptQuest = true }

    local function installHook()
        if not (hookmetamethod and getnamecallmethod and newcclosure and checkcaller) then
            log("Executor nggak support hookmetamethod, capture mati")
            return
        end
        local old
        old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
            if not checkcaller() and getnamecallmethod() == "FireServer" then
                local n = self.Name
                if WATCH[n] then
                    if not captured[n] then log("✓ capture " .. n) end
                    captured[n] = table.pack(...)
                end
            end
            return old(self, ...)
        end))
    end

    -- ============================================================
    -- CLICK HELPER
    -- ============================================================
    local function clickButtonForce(btn)
        if not btn then return false end
        local fired = false
        if firesignal then
            fired = pcall(firesignal, btn.MouseButton1Click)
            pcall(firesignal, btn.Activated)
        end
        if not fired then
            pcall(function()
                local sg = btn:FindFirstAncestorOfClass("ScreenGui")
                local inset = (sg and sg.IgnoreGuiInset) and Vector2.zero
                    or (GuiService and GuiService:GetGuiInset()) or Vector2.zero
                local pos = btn.AbsolutePosition + btn.AbsoluteSize / 2 + inset
                VIM:SendMouseButtonEvent(pos.X, pos.Y, 0, true, nil, 0)
                task.wait(0.05)
                VIM:SendMouseButtonEvent(pos.X, pos.Y, 0, false, nil, 0)
            end)
        end
        return true
    end

    local function findDialogueButton()
        local accept, nxt
        for _, b in ipairs(pgui:GetDescendants()) do
            if b:IsA("TextButton") and b.Visible then
                local sg = b:FindFirstAncestorOfClass("ScreenGui")
                if sg and sg.Enabled then
                    local t = safeGet(b, "Text") and b.Text:lower() or ""
                    if t:find("accept") or t:find("terima") then
                        accept = b
                    elseif t:find("next") or t:find("lanjut") then
                        nxt = b
                    end
                end
            end
        end
        return accept or nxt, accept ~= nil
    end

    -- ============================================================
    -- QUEST STATE
    -- ============================================================
    local function questActive()
        if not refs.anchor then
            local f = workspace:FindFirstChild("QuestTargetAnchors")
            if f then
                refs.anchor = f:FindFirstChild(CONFIG.ANCHOR_NAME)
            end
        end
        if not refs.anchor then return false end
        local marker = refs.anchor:FindFirstChild(CONFIG.MARKER_NAME)
        return marker and marker:IsA("BillboardGui") and marker.Enabled == true
    end

    local function waitForActive(timeout)
        local t = tick()
        while tick() - t < timeout do
            if questActive() then return true end
            task.wait(0.1)
        end
        return false
    end

    -- ============================================================
    -- ACCEPT QUEST (remote-first, NO Shen TP)
    -- ============================================================
    local function acceptViaDialog()
        if not (refs.shen and refs.prompt) then
            log("Shen/prompt missing, dialog fallback skip")
            return false
        end
        -- Baru teleport ke Shen kalau memang perlu dialog
        local hrp = getHRP()
        if hrp then
            hrp.CFrame = refs.shen:GetPivot() * CFrame.new(0, 0, CONFIG.SHEN_REACH)
            task.wait(0.3)
        end
        fireproximityprompt(refs.prompt)
        task.wait(0.5)
        for _ = 1, CONFIG.MAX_NEXT_CLICKS do
            task.wait(CONFIG.NEXT_CLICK_DELAY)
            if questActive() then return true end
            local btn, isAccept = findDialogueButton()
            if btn then clickButtonForce(btn) end
            if isAccept then
                task.wait(0.5)
                return waitForActive(2)
            end
        end
        return waitForActive(2)
    end

    local function acceptQuest()
        if tick() - state.lastAccept < CONFIG.ACCEPT_COOLDOWN then
            return questActive()
        end
        state.lastAccept = tick()

        -- 🔥 JALUR 1: Remote langsung, TANPA teleport Shen
        if refs.acceptQuest then
            local a = captured.AcceptQuest
            local ok = pcall(function()
                if a then
                    refs.acceptQuest:FireServer(table.unpack(a, 1, a.n))
                else
                    refs.acceptQuest:FireServer(CONFIG.QUEST_ID)
                end
            end)
            if ok and waitForActive(CONFIG.ACCEPT_WAIT) then
                log("Accept via remote OK (no TP)")
                return true
            end
            log("Accept via remote gagal, fallback dialog")
        end

        -- 🔥 JALUR 2: Dialog (need teleport to Shen)
        return acceptViaDialog()
    end

    -- ============================================================
    -- COMBAT
    -- ============================================================
    local function nearestMob()
        local hrp    = getHRP()
        local folder = workspace:FindFirstChild(CONFIG.ENEMIES_FOLDER)
        if not (hrp and folder) then return nil end

        local best, bestD = nil, CONFIG.SEARCH_RADIUS
        for _, m in ipairs(folder:GetDescendants()) do
            if m:IsA("Model") and m.Name:lower():find(CONFIG.MOB_NAME:lower(), 1, true) then
                local hum = m:FindFirstChildOfClass("Humanoid")
                if hum and hum.Health > 0 then
                    local root = m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart
                    if root then
                        local d = (root.Position - hrp.Position).Magnitude
                        if d < bestD then best, bestD = m, d end
                    end
                end
            end
        end
        return best
    end

    local function retarget(v, mob)
        if typeof(v) ~= "Instance" then return v end
        local folder = workspace:FindFirstChild(CONFIG.ENEMIES_FOLDER)
        if folder and v:IsDescendantOf(folder) then
            if v:IsA("Model") then return mob end
            return mob:FindFirstChild(v.Name, true) or mob
        end
        return v
    end

    local function retargetArgs(args, mob, combo)
        local out = table.pack(table.unpack(args, 1, args.n))
        if out.n == 2 then
            out[1] = retarget(out[1], mob)
            if typeof(out[2]) == "number" and out[2] >= 1 and out[2] <= 4 then
                out[2] = combo
            end
        else
            for i = 1, out.n do
                out[i] = retarget(out[i], mob)
            end
        end
        return out
    end

    local function trackKill(mob)
        if watching[mob] then return end
        local hum = mob:FindFirstChildOfClass("Humanoid")
        if not hum then return end
        watching[mob] = true
        hum.Died:Connect(function()
            if counted[mob] then return end
            counted[mob] = true
            state.totalKills = state.totalKills + 1
            Logger.success("[KILL] ✔ Total: " .. state.totalKills)
        end)
    end

    -- 🔥 FIX: fallback [mob, combo] kalau capture kosong
    local function attackMob(mob)
        local hrp  = getHRP()
        local root = mob:FindFirstChild("HumanoidRootPart") or mob.PrimaryPart
        local hum  = mob:FindFirstChildOfClass("Humanoid")
        if not (hrp and root and hum and refs.combatHit) then return end

        hrp.CFrame = root.CFrame * CFrame.new(0, 0, CONFIG.ATTACK_REACH)

        local a = captured.CombatHit
        local args
        if a then
            args = retargetArgs(a, mob, state.combo)
        else
            -- Fallback format dari debug: [mob, combo]
            args = table.pack(mob, state.combo)
        end

        local ok = pcall(function()
            refs.combatHit:FireServer(table.unpack(args, 1, args.n))
        end)

        if ok then
            state.combo = state.combo % 4 + 1
        end
    end

    -- ============================================================
    -- LOOP
    -- ============================================================
    local function farmLoop()
        local wasActive = false

        while state.running do
            if not (refs.combatHit) then
                initRefs()
            end

            local active = questActive()

            if wasActive and not active then
                state.questCleared = state.questCleared + 1
                Logger.success("[AUTO] ✅ Quest #" .. state.questCleared
                    .. " COMPLETE! Total kills: " .. state.totalKills)
                state.combo = 1
                task.wait(1)
            end
            wasActive = active

            if not active then
                if not acceptQuest() then
                    task.wait(1)
                end
                task.wait(CONFIG.LOOP_TICK)
                continue
            end

            local mob = nearestMob()
            if mob then
                trackKill(mob)
                attackMob(mob)
                task.wait(CONFIG.ATTACK_DELAY)
            else
                task.wait(0.3)
            end

            task.wait(CONFIG.LOOP_TICK)
        end
    end

    -- ============================================================
    -- REROLL
    -- ============================================================
    local function instantReroll()
        local a = captured.InstantRerollsSync
        if refs.reroll and a then
            refs.reroll:FireServer(table.unpack(a, 1, a.n))
            return true
        end
        Logger.warn("InstantRerollsSync args belum ke-capture. Reroll 1x manual dulu.")
        return false
    end

    local function startFarm()
        if state.running then return end
        if not initRefs() then
            Logger.error("CombatHit missing, nggak bisa start")
            return
        end
        state.running = true
        state.combo = 1
        state.lastAccept = 0
        Logger.success("[AUTO] ▶ STARTED")
        task.spawn(farmLoop)
    end

    local function stopFarm()
        state.running = false
        Logger.info("[AUTO] ⏹ STOPPED")
    end

    installHook()
    initRefs()

    Game.api = {
        start  = startFarm,
        stop   = stopFarm,
        reroll = instantReroll,
        state  = state,
    }
    _G.TenHub = _G.TenHub or {}
    _G.TenHub.CultivationAPI = Game.api

    -- ============================================================
    -- UI
    -- ============================================================
    window:AddSection("Auto Quest — Cultivation Unbound")
    window:AddLabel("Giver: Shen | Target: Core Disciple", P.TEXT)

    local statusLabel = window:AddLabel("Status: IDLE", P.GRAY)
    local phaseLabel  = window:AddLabel("Phase: -", P.GRAY)
    local killsLabel  = window:AddLabel("Kills: 0", P.TEXT)
    local questsLabel = window:AddLabel("Quest cleared: 0", P.TEXT)
    local comboLabel  = window:AddLabel("Combo: 1", P.GRAY)

    task.spawn(function()
        while statusLabel and statusLabel.Parent do
            task.wait(0.5)
            if killsLabel and killsLabel.Parent then
                killsLabel.Text = "  Kills: " .. state.totalKills
            end
            if questsLabel and questsLabel.Parent then
                questsLabel.Text = "  Quest cleared: " .. state.questCleared
            end
            if comboLabel and comboLabel.Parent then
                comboLabel.Text = "  Combo: " .. state.combo
            end
            if phaseLabel and phaseLabel.Parent then
                local phase = "IDLE"
                if state.running then
                    phase = questActive() and "KILLING" or "ACCEPTING"
                end
                phaseLabel.Text = "  Phase: " .. phase
            end
        end
    end)

    window:AddButton("▶ START", function()
        startFarm()
        if statusLabel and state.running then
            statusLabel.Text = "  Status: RUNNING"
            statusLabel.TextColor3 = P.SUCCESS
        end
    end)

    window:AddButton("⏹ STOP", function()
        stopFarm()
        if statusLabel then
            statusLabel.Text = "  Status: STOPPED"
            statusLabel.TextColor3 = P.WARN
        end
    end)

    window:AddButton("🔍 Check Refs", function()
        initRefs()
        Logger.info(string.format(
            "Shen:%s prompt:%s anchor:%s CombatHit:%s AcceptQuest:%s Reroll:%s",
            tostring(refs.shen ~= nil),
            tostring(refs.prompt ~= nil),
            tostring(refs.anchor ~= nil),
            tostring(refs.combatHit ~= nil),
            tostring(refs.acceptQuest ~= nil),
            tostring(refs.reroll ~= nil)
        ))
        Logger.info(string.format(
            "questActive:%s captured:%s",
            tostring(questActive()),
            (function()
                local t = {}
                for k in pairs(captured) do table.insert(t, k) end
                return #t > 0 and table.concat(t, ",") or "none"
            end)()
        ))
    end)

    window:AddButton("🎯 Force Accept", function()
        if not initRefs() then
            Logger.error("Refs missing"); return
        end
        acceptQuest()
    end)

    window:AddButton("🎲 Instant Reroll", function()
        instantReroll()
    end)

    Logger.success("Cultivation Unbound module loaded")
end

return Game