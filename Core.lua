local ADDON_NAME, ns = ...

local defaults = {
    autoOpenFirstQuest = false,
    confirmMultiChoice = true,
    spaceInteract = true,
    rewardHotkeys = true,
    progressServices = true,
    debug = false,
    enableCustomQuestUI = false,
    brightParchment = true,
    titleFontStyle = "FRIZQT",
    titleBanner = true,
    showQuestTags = true,
    movableQuestFrames = true,
    titleScale = 1.35,
    fontScale = 1.15,
    frameWidth = 420,
    frameHeight = 520,
    frameScale = 1.0,
}

local db
local selectedRewardIndex = nil
local serviceInteractedThisSession = false
local pendingGossipConfirm = false

local bannerFrame
local function ShowBanner(msg)
    if not bannerFrame then
        bannerFrame = CreateFrame("Frame", "ForeverQuestKeyBanner", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        bannerFrame:SetSize(420, 32)
        bannerFrame:SetPoint("TOP", UIParent, "TOP", 0, -140)
        bannerFrame:SetFrameStrata("HIGH")
        if bannerFrame.SetBackdrop then
            bannerFrame:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8x8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true,
                tileSize = 8,
                edgeSize = 12,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            bannerFrame:SetBackdropColor(1.0, 0.84, 0.12, 0.96)
            bannerFrame:SetBackdropBorderColor(0.25, 0.18, 0.02, 1.0)
        end
        local txt = bannerFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        txt:SetPoint("CENTER", bannerFrame, "CENTER", 0, 0)
        txt:SetTextColor(0.05, 0.05, 0.05, 1.0)
        bannerFrame.text = txt
        bannerFrame:Hide()
    end
    bannerFrame.text:SetText(msg)
    bannerFrame:SetWidth(math.max(240, bannerFrame.text:GetStringWidth() + 36))
    bannerFrame.hideAt = GetTime() + 2.4
    bannerFrame:Show()
    bannerFrame:SetScript("OnUpdate", function(self)
        if GetTime() >= (self.hideAt or 0) then
            self:Hide()
            self:SetScript("OnUpdate", nil)
        end
    end)
end

local function DebugLog(msg)
    if db and db.debug then
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd100[FQK Debug]|r " .. tostring(msg))
    end
end

local rewardGlow
local function HighlightRewardChoice(index)
    selectedRewardIndex = index
    if not index or index < 1 or index > 4 then
        if rewardGlow then rewardGlow:Hide() end
        return
    end
    local btn = _G["QuestInfoRewardsFrameQuestInfoItem" .. index] or _G["QuestRewardItem" .. index]
    if not btn or not btn:IsVisible() then
        if rewardGlow then rewardGlow:Hide() end
        return
    end

    if not rewardGlow then
        rewardGlow = CreateFrame("Frame", "ForeverQuestKeyRewardGlow", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        rewardGlow:SetFrameStrata("DIALOG")
        if rewardGlow.SetBackdrop then
            rewardGlow:SetBackdrop({
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                edgeSize = 16,
            })
            rewardGlow:SetBackdropBorderColor(1.0, 0.85, 0.10, 1.0)
        end
        rewardGlow:SetScript("OnUpdate", function(self)
            local alpha = 0.55 + 0.45 * math.sin(GetTime() * 6.5)
            self:SetAlpha(alpha)
        end)
    end

    rewardGlow:SetParent(btn)
    rewardGlow:ClearAllPoints()
    rewardGlow:SetPoint("TOPLEFT", btn, "TOPLEFT", -4, 4)
    rewardGlow:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 4, -4)
    rewardGlow:Show()
end

local function SelectRewardByIndex(index)
    local numChoices = _G.GetNumQuestChoices and _G.GetNumQuestChoices() or 0
    if numChoices < 1 or index < 1 or index > numChoices then
        return false
    end
    local btn = _G["QuestInfoRewardsFrameQuestInfoItem" .. index] or _G["QuestRewardItem" .. index]
    if btn and btn:IsVisible() then
        btn:Click()
        HighlightRewardChoice(index)
        DebugLog("Selected reward #" .. index .. " (press SPACE again to complete)")
        return true
    end
    return false
end

local SERVICE_ICONS = {
    vendor = true,
    taxi = true,
    banker = true,
    trainer = true,
    binder = true,
}

local SERVICE_ICON_IDS = {
    [132060] = true,
    [132057] = true,
    [132050] = true,
    [132058] = true,
    [132052] = true,
    [132054] = true,
}

local function IsServiceGossipOption(opt)
    if not opt then return false end
    if type(opt.type) == "string" and SERVICE_ICONS[opt.type:lower()] then
        return true
    end
    local icon = opt.icon
    if type(icon) == "number" then
        return SERVICE_ICON_IDS[icon] == true
    elseif type(icon) == "string" then
        local lower = icon:lower()
        if SERVICE_ICONS[lower] then
            return true
        end
        for key in pairs(SERVICE_ICONS) do
            if lower:find(key, 1, true) then
                return true
            end
        end
    end
    return false
end

-- Priority order when multiple quests are available:
--   1. Completed quest   (active quest with isComplete == true)
--   2. Unaccepted quest  (available quest ready to accept)
--   3. Unfinished quest  (active quest with isComplete == false/nil)
--   4. Service option    (vendor, taxi, banker, trainer, binder)
local function AnalyzeGossipChoices()
    local info = {
        totalChoices = 0,
        questCount = 0,
        optionCount = 0,
        bestKind = nil,      -- "active_complete", "available", "active_unfinished", "service"
        bestIndex = nil,     -- questID (C_GossipInfo) or 1-based index (Classic)
        bestTitle = nil,
        useModernAPI = false,
    }

    if _G.C_GossipInfo and _G.C_GossipInfo.GetActiveQuests and _G.C_GossipInfo.GetAvailableQuests then
        info.useModernAPI = true
        local active = _G.C_GossipInfo.GetActiveQuests() or {}
        local available = _G.C_GossipInfo.GetAvailableQuests() or {}
        local options = (_G.C_GossipInfo.GetOptions and _G.C_GossipInfo.GetOptions()) or {}

        info.questCount = #active + #available
        info.optionCount = #options
        info.totalChoices = info.questCount + info.optionCount

        -- Priority 1: Completed quest
        for _, q in ipairs(active) do
            if q.isComplete then
                info.bestKind = "active_complete"
                info.bestIndex = q.questID
                info.bestTitle = q.title or "Completed Quest"
                return info
            end
        end

        -- Priority 2: Unaccepted (available) quest
        for _, q in ipairs(available) do
            info.bestKind = "available"
            info.bestIndex = q.questID
            info.bestTitle = q.title or "Unaccepted Quest"
            return info
        end

        -- Priority 3: Unfinished (in-progress) quest
        for _, q in ipairs(active) do
            if not q.isComplete then
                info.bestKind = "active_unfinished"
                info.bestIndex = q.questID
                info.bestTitle = q.title or "Unfinished Quest"
                return info
            end
        end

        -- Priority 4: Service option
        if db.progressServices and not serviceInteractedThisSession then
            for _, opt in ipairs(options) do
                if IsServiceGossipOption(opt) then
                    info.bestKind = "service"
                    info.bestIndex = opt.gossipOptionID
                    info.bestTitle = opt.name or "Service"
                    return info
                end
            end
        end
        return info
    end

    -- Classic Gossip API fallback
    local numActive = _G.GetNumGossipActiveQuests and _G.GetNumGossipActiveQuests() or 0
    local numAvail = _G.GetNumGossipAvailableQuests and _G.GetNumGossipAvailableQuests() or 0
    local rawOpts = _G.GetGossipOptions and { _G.GetGossipOptions() } or {}
    local numOpts = math.floor(#rawOpts / 2)

    info.questCount = numActive + numAvail
    info.optionCount = numOpts
    info.totalChoices = info.questCount + info.optionCount

    local firstUnfinishedIdx, firstUnfinishedTitle
    if _G.GetGossipActiveQuests and numActive > 0 then
        local active = { _G.GetGossipActiveQuests() }
        local stride = #active / numActive
        if stride >= 4 then
            local idx = 0
            for i = 1, #active, stride do
                idx = idx + 1
                if active[i + 3] then
                    -- Priority 1: Completed quest
                    info.bestKind = "active_complete"
                    info.bestIndex = idx
                    info.bestTitle = active[i] or "Completed Quest"
                    return info
                elseif not firstUnfinishedIdx then
                    firstUnfinishedIdx = idx
                    firstUnfinishedTitle = active[i] or "Unfinished Quest"
                end
            end
        end
    end

    -- Priority 2: Unaccepted (available) quest
    if _G.GetGossipAvailableQuests and numAvail > 0 then
        local avail = { _G.GetGossipAvailableQuests() }
        info.bestKind = "available"
        info.bestIndex = 1
        info.bestTitle = avail[1] or "Unaccepted Quest"
        return info
    end

    -- Priority 3: Unfinished (in-progress) quest
    if firstUnfinishedIdx then
        info.bestKind = "active_unfinished"
        info.bestIndex = firstUnfinishedIdx
        info.bestTitle = firstUnfinishedTitle
        return info
    end

    -- Priority 4: Service option
    if db.progressServices and not serviceInteractedThisSession and numOpts > 0 then
        local idx = 0
        for i = 1, #rawOpts, 2 do
            idx = idx + 1
            local optType = rawOpts[i + 1]
            local isSvc = (type(optType) == "string" and SERVICE_ICONS[optType:lower()])
                or (type(optType) == "number" and SERVICE_ICON_IDS[optType])
            if isSvc then
                info.bestKind = "service"
                info.bestIndex = idx
                info.bestTitle = rawOpts[i] or "Service"
                return info
            end
        end
    end

    return info
end

local function ExecuteGossipChoice(info)
    if not info or not info.bestKind then return false end
    if info.useModernAPI then
        if info.bestKind == "active_complete" or info.bestKind == "active_unfinished" then
            _G.C_GossipInfo.SelectActiveQuest(info.bestIndex)
            return true
        elseif info.bestKind == "available" then
            _G.C_GossipInfo.SelectAvailableQuest(info.bestIndex)
            return true
        elseif info.bestKind == "service" then
            serviceInteractedThisSession = true
            _G.C_GossipInfo.SelectOption(info.bestIndex)
            return true
        end
    else
        if info.bestKind == "active_complete" or info.bestKind == "active_unfinished" then
            _G.SelectGossipActiveQuest(info.bestIndex)
            return true
        elseif info.bestKind == "available" then
            _G.SelectGossipAvailableQuest(info.bestIndex)
            return true
        elseif info.bestKind == "service" then
            serviceInteractedThisSession = true
            _G.SelectGossipOption(info.bestIndex)
            return true
        end
    end
    return false
end

local function SelectBestGossipOption(isAutoOpen)
    local info = AnalyzeGossipChoices()
    DebugLog(string.format("Gossip choices: total=%d (quests=%d, options=%d), best=%s",
        info.totalChoices, info.questCount, info.optionCount, tostring(info.bestKind)))

    if not info.bestKind then
        return false
    end

    if isAutoOpen and info.totalChoices > 1 then
        DebugLog("Multiple NPC choices detected — keeping gossip menu open for player selection")
        return false
    end

    if not isAutoOpen and db.confirmMultiChoice and info.totalChoices > 1 and not pendingGossipConfirm then
        pendingGossipConfirm = true
        ShowBanner(string.format("Multiple choices (%d) — press SPACE again for: %s", info.totalChoices, info.bestTitle or "Quest"))
        return true
    end

    pendingGossipConfirm = false
    return ExecuteGossipChoice(info)
end

-- QuestGreeting priority order:
--   1. Completed quest   (GetActiveTitle where isComplete == true)
--   2. Unaccepted quest  (GetAvailableTitle index 1)
--   3. Unfinished quest  (GetActiveTitle where isComplete == false/nil)
local function SelectBestQuestGreeting(isAutoOpen)
    local numActive = _G.GetNumActiveQuests and _G.GetNumActiveQuests() or 0
    local numAvail = _G.GetNumAvailableQuests and _G.GetNumAvailableQuests() or 0
    local total = numActive + numAvail
    DebugLog(string.format("QuestGreeting: active=%d, available=%d", numActive, numAvail))

    if isAutoOpen and total > 1 then
        return false
    end

    local bestKind, bestIdx, bestTitle
    local firstUnfinishedIdx, firstUnfinishedTitle

    -- Priority 1: Completed quest
    for i = 1, numActive do
        local title, isComplete = _G.GetActiveTitle(i)
        if isComplete then
            bestKind, bestIdx, bestTitle = "active_complete", i, title
            break
        elseif not firstUnfinishedIdx then
            firstUnfinishedIdx, firstUnfinishedTitle = i, title
        end
    end

    -- Priority 2: Unaccepted quest
    if not bestKind and numAvail > 0 then
        local title = _G.GetAvailableTitle and _G.GetAvailableTitle(1) or "Unaccepted Quest"
        bestKind, bestIdx, bestTitle = "available", 1, title
    end

    -- Priority 3: Unfinished quest
    if not bestKind and firstUnfinishedIdx then
        bestKind, bestIdx, bestTitle = "active_unfinished", firstUnfinishedIdx, firstUnfinishedTitle
    end

    if not bestKind then return false end

    if not isAutoOpen and db.confirmMultiChoice and total > 1 and not pendingGossipConfirm then
        pendingGossipConfirm = true
        ShowBanner(string.format("Multiple quests (%d) — press SPACE again for: %s", total, bestTitle or "Quest"))
        return true
    end

    pendingGossipConfirm = false
    if bestKind == "active_complete" or bestKind == "active_unfinished" then
        _G.SelectActiveQuest(bestIdx)
        return true
    elseif bestKind == "available" then
        _G.SelectAvailableQuest(bestIdx)
        return true
    end
    return false
end

local function HandleSpaceProgression()
    if not db or not db.spaceInteract then return false end

    if _G.QuestFrame and _G.QuestFrame:IsVisible() then
        if _G.QuestFrameDetailPanel and _G.QuestFrameDetailPanel:IsVisible() then
            if _G.AcceptQuest then
                _G.AcceptQuest()
                return true
            end
        elseif _G.QuestFrameProgressPanel and _G.QuestFrameProgressPanel:IsVisible() then
            if _G.IsQuestCompletable and _G.IsQuestCompletable() then
                _G.CompleteQuest()
                return true
            end
        elseif _G.QuestFrameCompleteQuestButton and _G.QuestFrameCompleteQuestButton:IsVisible() then
            local numChoices = _G.GetNumQuestChoices and _G.GetNumQuestChoices() or 0
            if numChoices > 1 then
                if not selectedRewardIndex then
                    SelectRewardByIndex(1)
                    ShowBanner("Reward 1 selected — press 1-4 to change or SPACE to turn in")
                    return true
                end
                _G.GetQuestReward(selectedRewardIndex)
                HighlightRewardChoice(nil)
                return true
            else
                _G.GetQuestReward(numChoices == 1 and 1 or nil)
                HighlightRewardChoice(nil)
                return true
            end
        elseif _G.QuestFrameGreetingPanel and _G.QuestFrameGreetingPanel:IsVisible() then
            return SelectBestQuestGreeting(false)
        end
    end

    if _G.GossipFrame and _G.GossipFrame:IsVisible() then
        return SelectBestGossipOption(false)
    end

    return false
end

local keyOwner = CreateFrame("Frame", "ForeverQuestKeyOverrideFrame", UIParent)

local function IsInteractionOpen()
    return (_G.QuestFrame and _G.QuestFrame:IsVisible())
        or (_G.GossipFrame and _G.GossipFrame:IsVisible())
end

local function UpdateKeyBindings()
    if InCombatLockdown() then return end
    ClearOverrideBindings(keyOwner)
    if not db or not IsInteractionOpen() then return end

    if db.spaceInteract then
        SetOverrideBindingClick(keyOwner, true, "SPACE", "ForeverQuestKeySpaceBtn")
    end
    if db.rewardHotkeys and _G.QuestFrameCompleteQuestButton and _G.QuestFrameCompleteQuestButton:IsVisible() then
        local numChoices = _G.GetNumQuestChoices and _G.GetNumQuestChoices() or 0
        if numChoices > 1 then
            for i = 1, math.min(4, numChoices) do
                SetOverrideBindingClick(keyOwner, true, tostring(i), "ForeverQuestKeyRewardBtn" .. i)
            end
        end
    end
end

local spaceBtn = CreateFrame("Button", "ForeverQuestKeySpaceBtn", UIParent)
spaceBtn:SetScript("OnClick", function()
    HandleSpaceProgression()
end)

for i = 1, 4 do
    local rBtn = CreateFrame("Button", "ForeverQuestKeyRewardBtn" .. i, UIParent)
    rBtn:SetScript("OnClick", function()
        SelectRewardByIndex(i)
    end)
end

-- Options Panel (/fqk)
local optionsFrame

local function ApplyOptionsHeight(customUiEnabled)
    if not optionsFrame then return end
    optionsFrame:SetHeight(customUiEnabled and 700 or 325)
end

local function CreateOptionsFrame()
    if optionsFrame then
        if ns.QuestUI and ns.QuestUI.SyncOptionControls then
            ns.QuestUI.SyncOptionControls()
        else
            ApplyOptionsHeight(db.enableCustomQuestUI)
        end
        return optionsFrame
    end

    local f = CreateFrame("Frame", "ForeverQuestKeyOptions", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetWidth(420)
    f:SetHeight(db.enableCustomQuestUI and 700 or 325)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    tinsert(UISpecialFrames, "ForeverQuestKeyOptions")

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
        f:SetBackdropColor(0.08, 0.08, 0.08, 0.96)
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", f, "TOP", 0, -18)
    title:SetText("ForeverQuestKey")

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOP", title, "BOTTOM", 0, -4)
    sub:SetText("Quest Progression, SPACE Key & Resizable Quest UI")

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -5, -5)

    local spaceCb = CreateFrame("CheckButton", "FQK_SpaceInteractCB", f, "UICheckButtonTemplate")
    spaceCb:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -58)
    _G[spaceCb:GetName() .. "Text"]:SetText("Use SPACE Key to Progress & Turn In Quests")
    spaceCb:SetChecked(db.spaceInteract)
    spaceCb:SetScript("OnClick", function(self)
        db.spaceInteract = self:GetChecked() and true or false
        UpdateKeyBindings()
    end)

    local confirmMultiCb = CreateFrame("CheckButton", "FQK_ConfirmMultiChoiceCB", f, "UICheckButtonTemplate")
    confirmMultiCb:SetPoint("TOPLEFT", spaceCb, "BOTTOMLEFT", 0, -4)
    _G[confirmMultiCb:GetName() .. "Text"]:SetText("Confirm First When NPC Has Multiple Choices (Quest + Vendor)")
    confirmMultiCb:SetChecked(db.confirmMultiChoice)
    confirmMultiCb:SetScript("OnClick", function(self)
        db.confirmMultiChoice = self:GetChecked() and true or false
    end)

    local autoCb = CreateFrame("CheckButton", "FQK_AutoOpenQuestCB", f, "UICheckButtonTemplate")
    autoCb:SetPoint("TOPLEFT", confirmMultiCb, "BOTTOMLEFT", 0, -4)
    _G[autoCb:GetName() .. "Text"]:SetText("Auto-Open Single Quest on NPC Greeting")
    autoCb:SetChecked(db.autoOpenFirstQuest)
    autoCb:SetScript("OnClick", function(self)
        db.autoOpenFirstQuest = self:GetChecked() and true or false
    end)

    local serviceCb = CreateFrame("CheckButton", "FQK_ServiceProgressCB", f, "UICheckButtonTemplate")
    serviceCb:SetPoint("TOPLEFT", autoCb, "BOTTOMLEFT", 0, -4)
    _G[serviceCb:GetName() .. "Text"]:SetText("Advance Vendors, Flight Masters, Bankers & Trainers")
    serviceCb:SetChecked(db.progressServices)
    serviceCb:SetScript("OnClick", function(self)
        db.progressServices = self:GetChecked() and true or false
    end)

    local rewardCb = CreateFrame("CheckButton", "FQK_RewardHotkeysCB", f, "UICheckButtonTemplate")
    rewardCb:SetPoint("TOPLEFT", serviceCb, "BOTTOMLEFT", 0, -4)
    _G[rewardCb:GetName() .. "Text"]:SetText("Use 1-4 Keys to Pick Quest Rewards + SPACE Confirm")
    rewardCb:SetChecked(db.rewardHotkeys)
    rewardCb:SetScript("OnClick", function(self)
        db.rewardHotkeys = self:GetChecked() and true or false
        UpdateKeyBindings()
    end)

    local debugCb = CreateFrame("CheckButton", "FQK_DebugCB", f, "UICheckButtonTemplate")
    debugCb:SetPoint("TOPLEFT", rewardCb, "BOTTOMLEFT", 0, -4)
    _G[debugCb:GetName() .. "Text"]:SetText("Enable Debug Chat Logging")
    debugCb:SetChecked(db.debug)
    debugCb:SetScript("OnClick", function(self)
        db.debug = self:GetChecked() and true or false
    end)

    optionsFrame = f

    if ns.QuestUI and ns.QuestUI.AttachOptionControls then
        ns.QuestUI:AttachOptionControls(f, debugCb, function(customUiEnabled)
            ApplyOptionsHeight(customUiEnabled)
        end)
    end

    local resetBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    resetBtn:SetSize(120, 24)
    resetBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 24, 18)
    resetBtn:SetText("Reset Defaults")
    resetBtn:SetScript("OnClick", function()
        for k, v in pairs(defaults) do
            db[k] = v
        end
        spaceCb:SetChecked(db.spaceInteract)
        confirmMultiCb:SetChecked(db.confirmMultiChoice)
        autoCb:SetChecked(db.autoOpenFirstQuest)
        serviceCb:SetChecked(db.progressServices)
        rewardCb:SetChecked(db.rewardHotkeys)
        debugCb:SetChecked(db.debug)
        UpdateKeyBindings()
        if ns.QuestUI then
            ns.QuestUI:Refresh()
            if ns.QuestUI.SyncOptionControls then
                ns.QuestUI.SyncOptionControls()
            end
        end
    end)

    local doneBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    doneBtn:SetSize(100, 24)
    doneBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -24, 18)
    doneBtn:SetText("Close")
    doneBtn:SetScript("OnClick", function() f:Hide() end)

    f:Hide()
    return f
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("GOSSIP_SHOW")
loader:RegisterEvent("GOSSIP_CLOSED")
loader:RegisterEvent("QUEST_GREETING")
loader:RegisterEvent("QUEST_DETAIL")
loader:RegisterEvent("QUEST_PROGRESS")
loader:RegisterEvent("QUEST_COMPLETE")
loader:RegisterEvent("QUEST_FINISHED")
loader:RegisterEvent("PLAYER_REGEN_ENABLED")

loader:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        ForeverQuestKeyDB = ForeverQuestKeyDB or {}
        db = ForeverQuestKeyDB
        for k, v in pairs(defaults) do
            if db[k] == nil then
                db[k] = v
            end
        end

        if _G.QuestFrame then
            _G.QuestFrame:HookScript("OnHide", function()
                selectedRewardIndex = nil
                pendingGossipConfirm = false
                HighlightRewardChoice(nil)
                UpdateKeyBindings()
            end)
        end
        if _G.GossipFrame then
            _G.GossipFrame:HookScript("OnHide", function()
                serviceInteractedThisSession = false
                pendingGossipConfirm = false
                UpdateKeyBindings()
            end)
        end
    elseif event == "GOSSIP_SHOW" then
        serviceInteractedThisSession = false
        pendingGossipConfirm = false
        UpdateKeyBindings()
        if db.autoOpenFirstQuest then
            SelectBestGossipOption(true)
        end
    elseif event == "QUEST_GREETING" then
        pendingGossipConfirm = false
        UpdateKeyBindings()
        if db.autoOpenFirstQuest then
            SelectBestQuestGreeting(true)
        end
    elseif event == "QUEST_COMPLETE" then
        selectedRewardIndex = nil
        pendingGossipConfirm = false
        HighlightRewardChoice(nil)
        UpdateKeyBindings()
    elseif event == "QUEST_DETAIL" or event == "QUEST_PROGRESS" then
        pendingGossipConfirm = false
        UpdateKeyBindings()
    elseif event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" or event == "PLAYER_REGEN_ENABLED" then
        selectedRewardIndex = nil
        pendingGossipConfirm = false
        HighlightRewardChoice(nil)
        UpdateKeyBindings()
    end
end)

SLASH_FOREVERQUESTKEY1 = "/fqk"
SlashCmdList["FOREVERQUESTKEY"] = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "ui" or msg == "questui" then
        db.enableCustomQuestUI = not db.enableCustomQuestUI
        if ns.QuestUI then
            ns.QuestUI:Refresh()
            if ns.QuestUI.SyncOptionControls then
                ns.QuestUI.SyncOptionControls()
            end
        end
        ShowBanner("Custom Quest UI " .. (db.enableCustomQuestUI and "Enabled" or "Disabled"))
    elseif msg == "debug" then
        db.debug = not db.debug
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd100ForeverQuestKey:|r Debug mode " .. (db.debug and "|cff33ff99ON|r" or "|cffff6666OFF|r"))
    else
        local opt = CreateOptionsFrame()
        if opt:IsShown() then opt:Hide() else opt:Show() end
    end
end
