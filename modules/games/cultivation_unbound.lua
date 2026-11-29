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
        QUEST_ID         = "CoreBounty", -- argumen AcceptQuest (hasil capture)
        SEARCH_RADIUS    = 500,
        ATTACK_REACH     = 4,
        SHEN_REACH       = 5,
        LOOP_TICK        = 0.15,
        ACCEPT_COOLDOWN  = 2.0,
        MAX_NEXT_CLICKS  = 15,
        NEXT_CLICK_DELAY = 0.8,
        ACCEPT_WAIT      = 1.5,
    }

    local refs = {
        shen = nil, prompt = nil, anchor = nil,
        combatHit = nil, acceptQuest = nil, reroll = nil,
    }

    local captured    = {}                              -- argumen remote hasil capture
    local counted     = setmetatable({}, { __mode = "k" })
    local warnedNoHit = false

    -- ============================================================
    -- HELPERS
    -- ============================================================
    local function log(msg)
        print("[Cultivation] " .. tostring(msg))
    end

    local function safeGet(o, p)
        local ok, v = pcall(function() return o[p] end)
        return ok and v or nil
    end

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
        return refs.shen and refs.acceptQuest and refs.combatHit
    end

    local function getHRP()
        local c = player.Character
        return c and c:FindFirstChild("HumanoidRootPart")
    end

    -- ============================================================
    -- CAPTURE ARGUMEN REMOTE (CombatHit & InstantRerollsSync)
    -- Lakukan 1x hit / 1x reroll manual supaya argumennya tertangkap.
    -- ============================================================
    local WATCH = { CombatHit = true, InstantRerollsSync = true }

    local function installHook()
        if not (hookmetamethod and getnamecallmethod and newcclosure and checkcaller) then
            log("Executor tidak support hookmetamethod, capture dimatikan")
            return
        end
        local old
        old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
            if not checkcaller() and getnamecallmethod() == "FireServer" then
                local n = self.Name
                if WATCH[n] then
                    if not captured[n] then log("capture " .. n) end
                    captured[n] = table.pack(...)
                end
            end
            return old(self, ...)
        end))
    end

    -- ============================================================
    -- KLIK TOMBOL (fallback kalau remote AcceptQuest tidak ada)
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
                local sg    = btn:FindFirstAncestorOfClass("ScreenGui")
                local inset = (sg and sg.IgnoreGuiInset) and Vector2.zero or GuiService:GetGuiInset()
                local pos   = btn.AbsolutePosition + btn.AbsoluteSize / 2 + inset
                VIM:SendMouseButtonEvent(pos.X, pos.Y, 0, true, game, 0)
                task.wait(0.05)
                VIM:SendMouseButtonEvent(pos.X, pos.Y, 0, false, game, 0)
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
                    local t = b.Text:lower()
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
    -- QUEST
    -- ============================================================
    local function questActive()
        return workspace:FindFirstChild(CONFIG.MARKER_NAME, true) ~= nil
    end

    local function acceptViaDialog()
        if refs.prompt then fireproximityprompt(refs.prompt) end
        for _ = 1, CONFIG.MAX_NEXT_CLICKS do
            task.wait(CONFIG.NEXT_CLICK_DELAY)
            if questActive() then return true end
            local btn, isAccept = findDialogueButton()
            if btn then clickButtonForce(btn) end
            if isAccept then
                task.wait(0.5)
                return questActive()
            end
        end
        return false
    end

    local function acceptQuest()
        if tick() - state.lastAccept < CONFIG.ACCEPT_COOLDOWN then return false end
        state.lastAccept = tick()

        -- dekati Shen dulu, jaga-jaga server cek jarak
        local hrp = getHRP()
        if hrp and refs.shen then
            hrp.CFrame = refs.shen:GetPivot() * CFrame.new(0, 0, CONFIG.SHEN_REACH)
        end

        -- jalur cepat: langsung lewat remote, skip semua dialog
        if refs.acceptQuest then
            refs.acceptQuest:FireServer(CONFIG.QUEST_ID)
            local t = tick()
            while tick() - t < CONFIG.ACCEPT_WAIT do
                if questActive() then return true end
                task.wait(0.1)
            end
            return false
        end

        -- fallback: lewat dialog Next -> Accept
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
            if m:IsA("Model") and m.Name == CONFIG.MOB_NAME then
                local hum = m:FindFirstChildOfClass("Humanoid")
                if hum and hum.Health > 0 then
                    local d = (m:GetPivot().Position - hrp.Position).Magnitude
                    if d < bestD then best, bestD = m, d end
                end
            end
        end
        return best
    end

    -- ganti instance musuh di argumen hasil capture dengan musuh yang sekarang
    local function retarget(v, mob)
        if typeof(v) ~= "Instance" then return v end
        local folder = workspace:FindFirstChild(CONFIG.ENEMIES_FOLDER)
        if folder and v:IsDescendantOf(folder) then
            if v:IsA("Model") then return mob end
            return mob:FindFirstChild(v.Name, true) or mob
        end
        return v
    end

    local function attackMob(mob)
        local hrp  = getHRP()
        local root = mob:FindFirstChild("HumanoidRootPart") or mob.PrimaryPart
        local hum  = mob:FindFirstChildOfClass("Humanoid")
        if not (hrp and root and hum and refs.combatHit) then return end

        hrp.CFrame = root.CFrame * CFrame.new(0, 0, CONFIG.ATTACK_REACH)

        local a = captured.CombatHit
        if not a then
            if not warnedNoHit then
                warnedNoHit = true
                log("Belum ada argumen CombatHit. Pukul 1x manual dulu.")
            end
            return
        end

        local args = table.pack(table.unpack(a, 1, a.n))
        for i = 1, args.n do
            args[i] = retarget(args[i], mob)
        end
        refs.combatHit:FireServer(table.unpack(args, 1, args.n))

        if hum.Health <= 0 and not counted[mob] then
            counted[mob] = true
            state.totalKills += 1
        end
    end

    -- ============================================================
    -- LOOP UTAMA
    -- ============================================================
    local function farmLoop()
        local wasActive = false
        while state.running do
            if not (refs.shen and refs.acceptQuest and refs.combatHit) then
                initRefs()
            end

            local active = questActive()
            if wasActive and not active then
                state.questCleared += 1
            end
            wasActive = active

            -- accept dulu, baru serang
            if not active then
                if not acceptQuest() then
                    task.wait(0.5)
                    continue
                end
            end

            local mob = nearestMob()
            if mob then
                attackMob(mob)
            else
                task.wait(0.3)
            end
            task.wait(CONFIG.LOOP_TICK)
        end
    end

    local function startFarm()
        if state.running then return end
        if not initRefs() then
            log("Ada referensi yang belum ketemu (Shen / AcceptQuest / CombatHit)")
        end
        state.running = true
        task.spawn(farmLoop)
        log("Farm ON")
    end

    local function stopFarm()
        state.running = false
        log("Farm OFF")
    end

    local function instantReroll()
        local a = captured.InstantRerollsSync
        if refs.reroll and a then
            refs.reroll:FireServer(table.unpack(a, 1, a.n))
            return true
        end
        log("Belum ada argumen InstantRerollsSync. Reroll 1x manual dulu.")
        return false
    end

    installHook()
    initRefs()

    Game.api = {
        start  = startFarm,
        stop   = stopFarm,
        reroll = instantReroll,
        state  = state,
    }

    -- ============================================================
    -- UI: tempel kode toggle / section dari window kamu di sini.
    -- Contoh: toggle onChange(on) -> if on then startFarm() else stopFarm() end
    --         tombol Instant Reroll -> instantReroll()
    -- ============================================================
end

return Game
