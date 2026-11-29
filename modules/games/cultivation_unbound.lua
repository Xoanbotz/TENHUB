--[[
============================================================
  TEN HUB Game Module: Cultivation Unbound
  VERSION: v12 — Auto Reroll (GUI Bypass + Instant)
============================================================
]]

local Players = game:GetService("Players")
local RS      = game:GetService("ReplicatedStorage")
local player  = Players.LocalPlayer
local pgui    = player:WaitForChild("PlayerGui")

local MODULE_VERSION = "v12"
print("[TENHUB-CU] >>> Loading " .. MODULE_VERSION .. " <<<")

local Game = {
    name    = "Cultivation Unbound",
    gameIds = { 110725234112010 },
}

function Game.build(window, ctx)
    local Logger = ctx.Logger
    local P      = ctx.GuiUtil.Palette

    Logger.success("[TENHUB-CU] Build " .. MODULE_VERSION)

    local state = {
        running      = false,
        totalKills   = 0,
        questCleared = 0,
        combo        = 1,
        lastAccept   = 0,
        acceptFails  = 0,
        autoReroll   = false,
        rerollFired  = 0,
    }

    local CONFIG = {
        MOB_NAME         = "Core Disciple",
        ENEMIES_FOLDER   = "CultivatorCamps",
        ANCHOR_NAME      = "Anchor_CoreDisciple",
        MARKER_NAME      = "QuestTarget_CoreDisciple",
        QUEST_ID         = "CoreBounty",
        SEARCH_RADIUS    = 500,
        ATTACK_REACH     = 4,
        SHEN_REACH       = 6,
        LOOP_TICK        = 0.15,
        ATTACK_DELAY     = 0.4,
        ACCEPT_COOLDOWN  = 1.5,
        ACCEPT_WAIT      = 3.0,
        REROLL_DELAY     = 0.1, -- Dipercepat biar kyak orang
        REROLL_MAX_BURST = 150,
    }

    local refs = {
        shen = nil, anchor = nil, marker = nil,
        combatHit = nil, acceptQuest = nil, reroll = nil,
        rerollGui = nil,
    }

    local captured = {}
    local watching = setmetatable({}, { __mode = "k" })
    local counted  = setmetatable({}, { __mode = "k" })

    local function log(msg) Logger.info("[Cultivation] " .. tostring(msg)) end

    local function initRefs()
        pcall(function()
            refs.shen = workspace:FindFirstChild("Shen")
            local ev = RS:FindFirstChild("CultivationEvents")
            if ev then
                refs.combatHit   = ev:FindFirstChild("CombatHit")
                refs.acceptQuest = ev:FindFirstChild("AcceptQuest")
                refs.reroll      = ev:FindFirstChild("InstantRerollsSync")
            end
            -- Referensi GUI Reroll
            refs.rerollGui = pgui:FindFirstChild("RerollGui")
        end)
        return refs.combatHit ~= nil
    end

    local function getHRP()
        local c = player.Character
        return c and c:FindFirstChild("HumanoidRootPart")
    end

    local WATCH = { CombatHit = true, InstantRerollsSync = true, AcceptQuest = true }
    local function installHook()
        if not (hookmetamethod and getnamecallmethod and newcclosure and checkcaller) then return end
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
    -- QUEST
    -- ============================================================
    local function findActiveQuest()
        local ok, anchor, marker = pcall(function()
            local f = workspace:FindFirstChild("QuestTargetAnchors")
            if not f then return nil, nil end
            local primary = f:FindFirstChild(CONFIG.ANCHOR_NAME)
            if primary then
                local m = primary:FindFirstChild(CONFIG.MARKER_NAME)
                if m and m:IsA("BillboardGui") then
                    local enabled = true
                    pcall(function() enabled = m.Enabled end)
                    if enabled ~= false then return primary, m end
                end
            end
            for _, a in ipairs(f:GetChildren()) do
                for _, child in ipairs(a:GetChildren()) do
                    if child:IsA("BillboardGui") then
                        local enabled = true
                        pcall(function() enabled = child.Enabled end)
                        if enabled ~= false and child.Name:lower():find("questtarget", 1, true) then
                            return a, child
                        end
                    end
                end
            end
            return nil, nil
        end)
        if not ok then return nil, nil end
        return anchor, marker
    end

    local function questActive()
        local ok, active = pcall(function()
            local anchor, marker = findActiveQuest()
            if anchor then
                if refs.anchor ~= anchor then
                    log("Quest active: " .. anchor.Name .. " | marker: " .. marker.Name)
                    refs.anchor = anchor
                end
                refs.marker = marker
                return true
            end
            return false
        end)
        return ok and active == true
    end

    local function getActiveMobName()
        if not refs.anchor then return CONFIG.MOB_NAME end
        local baseName = refs.anchor.Name:gsub("^Anchor_", "")
        local folder = workspace:FindFirstChild(CONFIG.ENEMIES_FOLDER)
        if folder then
            local pattern = baseName:lower():gsub("_", "")
            for _, m in ipairs(folder:GetDescendants()) do
                if m:IsA("Model") then
                    local mPattern = m.Name:lower():gsub("%s", "")
                    if mPattern == pattern or mPattern:find(pattern, 1, true) then
                        return m.Name
                    end
                end
            end
        end
        return CONFIG.MOB_NAME
    end

    local function waitForActive(timeout)
        local t = tick()
        while tick() - t < timeout do
            if questActive() then return true end
            task.wait(0.1)
        end
        return false
    end

    local function acceptQuest()
        if tick() - state.lastAccept < CONFIG.ACCEPT_COOLDOWN then return questActive() end
        state.lastAccept = tick()
        if questActive() then state.acceptFails = 0 return true end
        if not refs.acceptQuest then log("AcceptQuest remote nggak ketemu") return false end

        local hrp = getHRP()
        if hrp and refs.shen then
            local pivot = refs.shen.GetPivot and refs.shen:GetPivot() or CFrame.new(refs.shen.Position)
            hrp.CFrame = pivot * CFrame.new(0, 0, -CONFIG.SHEN_REACH)
            task.wait(0.3)
        end

        local a = captured.AcceptQuest
        local ok = pcall(function()
            if a then refs.acceptQuest:FireServer(table.unpack(a, 1, a.n))
            else refs.acceptQuest:FireServer(CONFIG.QUEST_ID) end
        end)
        if not ok then state.acceptFails = state.acceptFails + 1 return false end
        if waitForActive(CONFIG.ACCEPT_WAIT) then state.acceptFails = 0 log("Accept via remote OK") return true end

        state.acceptFails = state.acceptFails + 1
        log("Accept gagal (fail#" .. state.acceptFails .. ")")
        if state.acceptFails >= 3 then log("3x fail, pause 5s") task.wait(5) state.acceptFails = 0 end
        return false
    end

    -- ============================================================
    -- COMBAT
    -- ============================================================
    local function nearestMob()
        local hrp    = getHRP()
        local folder = workspace:FindFirstChild(CONFIG.ENEMIES_FOLDER)
        if not (hrp and folder) then return nil end
        local pattern = getActiveMobName():lower():gsub("%s", "")
        local best, bestD = nil, CONFIG.SEARCH_RADIUS
        for _, m in ipairs(folder:GetDescendants()) do
            if m:IsA("Model") then
                local mPattern = m.Name:lower():gsub("%s", "")
                if mPattern:find(pattern, 1, true) or pattern:find(mPattern, 1, true) then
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
            if typeof(out[2]) == "number" and out[2] >= 1 and out[2] <= 4 then out[2] = combo end
        else
            for i = 1, out.n do out[i] = retarget(out[i], mob) end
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

    local function attackMob(mob)
        local hrp  = getHRP()
        local root = mob:FindFirstChild("HumanoidRootPart") or mob.PrimaryPart
        local hum  = mob:FindFirstChildOfClass("Humanoid")
        if not (hrp and root and hum and refs.combatHit) then return end
        hrp.CFrame = root.CFrame * CFrame.new(0, 0, -CONFIG.ATTACK_REACH)
        local a = captured.CombatHit
        local args = a and retargetArgs(a, mob, state.combo) or table.pack(mob, state.combo)
        local ok = pcall(function() refs.combatHit:FireServer(table.unpack(args, 1, args.n)) end)
        if ok then state.combo = state.combo % 4 + 1 end
    end

    local function farmLoop()
        local wasActive = false
        while state.running do
            local ok, err = pcall(function()
                if not refs.combatHit then initRefs() end
                local active = questActive()
                if wasActive and not active then
                    state.questCleared = state.questCleared + 1
                    Logger.success("[AUTO] ✅ Quest #" .. state.questCleared .. " COMPLETE! Kills: " .. state.totalKills)
                    state.combo = 1
                    state.acceptFails = 0
                    task.wait(0.8)
                end
                wasActive = active
                if not active then acceptQuest() task.wait(CONFIG.LOOP_TICK) return end
                local mob = nearestMob()
                if mob then
                    trackKill(mob)
                    attackMob(mob)
                    task.wait(CONFIG.ATTACK_DELAY)
                else task.wait(0.3) end
            end)
            if not ok then Logger.error("[AUTO] Loop error: " .. tostring(err)) task.wait(0.5) end
            task.wait(CONFIG.LOOP_TICK)
        end
    end

    -- ============================================================
    -- REROLL GUI LOGIC (BUKA MENU & KLIK TAB)
    -- ============================================================
    local function openRerollGui()
        if not refs.rerollGui then
            refs.rerollGui = pgui:FindFirstChild("RerollGui")
        end
        if not refs.rerollGui then return false end

        -- 1. Buka GUI-nya
        refs.rerollGui.Enabled = true

        -- 2. Klik Tab "Klan" (ClanTab)
        local clanTab = refs.rerollGui:FindFirstChild("ClanTab", true)
        if clanTab and clanTab:IsA("TextButton") then
            if firesignal then firesignal(clanTab.MouseButton1Click) else clanTab:Activate() end
        end

        -- 3. Pilih "Perak" (PaySilver)
        local paySilver = refs.rerollGui:FindFirstChild("PaySilver", true)
        if paySilver and paySilver:IsA("TextButton") then
            if firesignal then firesignal(paySilver.MouseButton1Click) else paySilver:Activate() end
        end

        -- 4. Pilih x1 (Bulk1)
        local bulk1 = refs.rerollGui:FindFirstChild("Bulk1", true)
        if bulk1 and bulk1:IsA("TextButton") then
            if firesignal then firesignal(bulk1.MouseButton1Click) else bulk1:Activate() end
        end
        
        return true
    end

    -- ============================================================
    -- AUTO REROLL LOOP
    -- ============================================================
    local function rerollLoop()
        local count = 0
        local guiOpened = false

        while state.autoReroll do
            -- Buka GUI sekali aja pas start
            if not guiOpened then
                openRerollGui()
                guiOpened = true
                task.wait(0.5) -- Tunggu GUI ready
            end

            local a = captured.InstantRerollsSync
            if not (refs.reroll and a) then
                Logger.warn("[REROLL] args belum capture. Reroll 1x manual dulu.")
                task.wait(2)
            else
                local ok = pcall(function()
                    refs.reroll:FireServer(table.unpack(a, 1, a.n))
                end)
                if ok then
                    count = count + 1
                    state.rerollFired = state.rerollFired + 1

                    -- Opsional: Klik tombol Reroll secara visual biar animasinya ke-skip
                    local rerollBtn = refs.rerollGui and refs.rerollGui:FindFirstChild("RerollButton", true)
                    if rerollBtn and rerollBtn:IsA("TextButton") then
                         if firesignal then firesignal(rerollBtn.MouseButton1Click) else rerollBtn:Activate() end
                    end

                    if count >= CONFIG.REROLL_MAX_BURST then
                        Logger.info("[REROLL] Burst cap (" .. count .. "), pause 2s")
                        task.wait(2)
                        count = 0
                    end
                end
            end
            task.wait(CONFIG.REROLL_DELAY)
        end
        Logger.info("[REROLL] Loop stopped")
    end

    local function instantReroll()
        openRerollGui() -- Buka menu
        task.wait(0.5)
        local a = captured.InstantRerollsSync
        if refs.reroll and a then
            pcall(function() refs.reroll:FireServer(table.unpack(a, 1, a.n)) end)
            state.rerollFired = state.rerollFired + 1
            return true
        end
        Logger.warn("InstantRerollsSync args belum capture. Reroll 1x manual dulu.")
        return false
    end

    local function setAutoReroll(enabled)
        if enabled and state.autoReroll then return end
        state.autoReroll = enabled
        if enabled then
            if not captured.InstantRerollsSync then
                Logger.warn("[REROLL] Capture args dulu: klik Instant Reroll 1x")
                state.autoReroll = false
                return
            end
            Logger.success("[REROLL] ▶ Auto ON (delay " .. CONFIG.REROLL_DELAY .. "s)")
            task.spawn(rerollLoop)
        else
            Logger.info("[REROLL] ⏹ Auto OFF")
        end
    end

    local function startFarm()
        if state.running then return end
        if not initRefs() then Logger.error("CombatHit missing") return end
        state.running = true
        state.combo = 1
        state.lastAccept = 0
        state.acceptFails = 0
        Logger.success("[AUTO] ▶ STARTED")
        task.spawn(farmLoop)
    end

    local function stopFarm()
        state.running = false
        Logger.info("[AUTO] ⏹ STOPPED")
    end

    installHook()
    initRefs()

    Game.api = { start = startFarm, stop = stopFarm, reroll = instantReroll, autoReroll = setAutoReroll, state = state }
    _G.TenHub = _G.TenHub or {}
    _G.TenHub.CultivationAPI = Game.api

    -- ============================================================
    -- UI: AUTO QUEST
    -- ============================================================
    window:AddSection("Auto Quest — " .. MODULE_VERSION)
    window:AddLabel("Giver: Shen | Target: auto-detect", P.TEXT)

    local statusLabel = window:AddLabel("Status: IDLE", P.GRAY)
    local phaseLabel  = window:AddLabel("Phase: -", P.GRAY)
    local targetLabel = window:AddLabel("Target: -", P.GRAY)
    local killsLabel  = window:AddLabel("Kills: 0", P.TEXT)
    local questsLabel = window:AddLabel("Quest cleared: 0", P.TEXT)
    local comboLabel  = window:AddLabel("Combo: 1", P.GRAY)

    task.spawn(function()
        while statusLabel and statusLabel.Parent do
            task.wait(0.5)
            if killsLabel and killsLabel.Parent then killsLabel.Text = "  Kills: " .. state.totalKills end
            if questsLabel and questsLabel.Parent then questsLabel.Text = "  Quest cleared: " .. state.questCleared end
            if comboLabel and comboLabel.Parent then comboLabel.Text = "  Combo: " .. state.combo end
            if targetLabel and targetLabel.Parent then targetLabel.Text = "  Target: " .. getActiveMobName() end
            if phaseLabel and phaseLabel.Parent then
                local phase = "IDLE"
                if state.running then phase = questActive() and "KILLING" or "ACCEPTING" end
                phaseLabel.Text = "  Phase: " .. phase
            end
        end
    end)

    window:AddButton("▶ START", function()
        startFarm()
        if statusLabel and state.running then statusLabel.Text = "  Status: RUNNING" statusLabel.TextColor3 = P.SUCCESS end
    end)

    window:AddButton("⏹ STOP", function()
        stopFarm()
        if statusLabel then statusLabel.Text = "  Status: STOPPED" statusLabel.TextColor3 = P.WARN end
    end)

    window:AddButton("🔍 Check Refs", function()
        initRefs()
        Logger.info(string.format("v%s | Shen:%s CombatHit:%s Accept:%s Reroll:%s",
            MODULE_VERSION, tostring(refs.shen ~= nil), tostring(refs.combatHit ~= nil), tostring(refs.acceptQuest ~= nil), tostring(refs.reroll ~= nil)))
    end)

    -- ============================================================
    -- UI: AUTO REROLL (GUI BYPASS)
    -- ============================================================
    window:AddSection("Auto Reroll — Instant (GUI Bypass)")
    window:AddLabel("Script akan buka menu & pilih Klan otomatis.", P.GRAY)

    local rrStatus = window:AddLabel("Status: OFF", P.GRAY)
    local rrCount  = window:AddLabel("Reroll fired: 0", P.TEXT)
    local rrHint   = window:AddLabel("⚠ klik Instant Reroll manual 1x", P.WARN)

    task.spawn(function()
        while rrStatus and rrStatus.Parent do
            task.wait(0.5)
            if rrCount and rrCount.Parent then rrCount.Text = "  Reroll fired: " .. state.rerollFired end
            if rrStatus and rrStatus.Parent then
                rrStatus.Text = "  Status: " .. (state.autoReroll and "RUNNING" or "OFF")
                rrStatus.TextColor3 = state.autoReroll and P.SUCCESS or P.GRAY
            end
            if rrHint and rrHint.Parent then
                if captured.InstantRerollsSync then
                    rrHint.Text = "  ✓ args captured, siap auto"
                    rrHint.TextColor3 = P.SUCCESS
                else
                    rrHint.Text = "  ⚠ klik Instant Reroll manual 1x"
                    rrHint.TextColor3 = P.WARN
                end
            end
        end
    end)

    window:AddToggle("Auto Reroll (Buka GUI + Spam)", false, function(enabled)
        setAutoReroll(enabled)
    end)

    window:AddTextBox("Reroll delay detik (default 0.1)", function(text)
        local v = tonumber(text)
        if v and v >= 0.05 then CONFIG.REROLL_DELAY = v Logger.info("[REROLL] Delay set ke " .. v .. "s")
        else Logger.warn("[REROLL] Delay harus >= 0.05") end
    end)

    window:AddButton("🎲 Buka GUI Reroll (Manual)", function()
        if openRerollGui() then Logger.success("Reroll GUI dibuka") else Logger.warn("RerollGui nggak ketemu") end
    end)

    Logger.success("Cultivation Unbound " .. MODULE_VERSION .. " loaded")
end

return Game