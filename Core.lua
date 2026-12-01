local ADDON_NAME, ns = ...

local defaults = {
    autoOpenFirstQuest = false,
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
    bannerFrame.hideAt = GetTime() + 2.2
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

local function SelectBestGossipOption()
    if _G.C_GossipInfo and _G.C_GossipInfo.GetActiveQuests and _G.C_GossipInfo.GetAvailableQuests then
        local active = _G.C_GossipInfo.GetActiveQuests() or {}
        local available = _G.C_GossipInfo.GetAvailableQuests() or {}
        local options = (_G.C_GossipInfo.GetOptions and _G.C_GossipInfo.GetOptions()) or {}
        DebugLog(string.format("C_GossipInfo: active=%d, available=%d, options=%d", #active, #available, #options))

        for _, q in ipairs(active) do
            if q.isComplete then
                _G.C_GossipInfo.SelectActiveQuest(q.questID)
                return true
            end
        end
        for _, q in ipairs(available) do
            _G.C_GossipInfo.SelectAvailableQuest(q.questID)
            return true
        end
        if db.progressServices and not serviceInteractedThisSession then
            for _, opt in ipairs(options) do
                if IsServiceGossipOption(opt) then
                    serviceInteractedThisSession = true
                    _G.C_GossipInfo.SelectOption(opt.gossipOptionID)
                    return true
                end
            end
        end
    end

    if _G.GetGossipActiveQuests then
        local active = { _G.GetGossipActiveQuests() }
        local stride = (_G.GetNumGossipActiveQuests and _G.GetNumGossipActiveQuests() > 0) and (#active / _G.GetNumGossipActiveQuests()) or 4
        if stride >= 4 then
            local idx = 0
            for i = 1, #active, stride do
                idx = idx + 1
                local isComplete = active[i + 3]
                if isComplete then
                    _G.SelectGossipActiveQuest(idx)
                    return true
                end
            end
        end
    end

    if _G.GetGossipAvailableQuests then
        local avail = { _G.GetGossipAvailableQuests() }
        if #avail > 0 then
            _G.SelectGossipAvailableQuest(1)
            return true
        end
    end

    if db.progressServices and not serviceInteractedThisSession and _G.GetGossipOptions then
        local opts = { _G.GetGossipOptions() }
        local idx = 0
        for i = 1, #opts, 2 do
            idx = idx + 1
            local optType = opts[i + 1]
            if type(optType) == "string" and SERVICE_ICONS[optType:lower()] then
                serviceInteractedThisSession = true
                _G.SelectGossipOption(idx)
                return true
            elseif type(optType) == "number" and SERVICE_ICON_IDS[optType] then
                serviceInteractedThisSession = true
                _G.SelectGossipOption(idx)
                return true
            end
        end
    end

    return false
end

local function SelectBestQuestGreeting()
    local numActive = _G.GetNumActiveQuests and _G.GetNumActiveQuests() or 0
    local numAvail = _G.GetNumAvailableQuests and _G.GetNumAvailableQuests() or 0
    DebugLog(string.format("QuestGreeting: active=%d, available=%d", numActive, numAvail))

    for i = 1, numActive do
        local _, isComplete = _G.GetActiveTitle(i)
        if isComplete then
            _G.SelectActiveQuest(i)
            return true
        end
    end
    if numAvail > 0 then
        _G.SelectAvailableQuest(1)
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
            return SelectBestQuestGreeting()
        end
    end

    if _G.GossipFrame and _G.GossipFrame:IsVisible() then
        return SelectBestGossipOption()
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
    optionsFrame:SetHeight(customUiEnabled and 670 or 295)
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
    f:SetHeight(db.enableCustomQuestUI and 670 or 295)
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

    local autoCb = CreateFrame("CheckButton", "FQK_AutoOpenQuestCB", f, "UICheckButtonTemplate")
    autoCb:SetPoint("TOPLEFT", spaceCb, "BOTTOMLEFT", 0, -4)
    _G[autoCb:GetName() .. "Text"]:SetText("Auto-Select Priority Quest on NPC Greeting")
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
                HighlightRewardChoice(nil)
                UpdateKeyBindings()
            end)
        end
        if _G.GossipFrame then
            _G.GossipFrame:HookScript("OnHide", function()
                serviceInteractedThisSession = false
                UpdateKeyBindings()
            end)
        end
    elseif event == "GOSSIP_SHOW" then
        serviceInteractedThisSession = false
        UpdateKeyBindings()
        if db.autoOpenFirstQuest then
            SelectBestGossipOption()
        end
    elseif event == "QUEST_GREETING" then
        UpdateKeyBindings()
        if db.autoOpenFirstQuest then
            SelectBestQuestGreeting()
        end
    elseif event == "QUEST_COMPLETE" then
        selectedRewardIndex = nil
        HighlightRewardChoice(nil)
        UpdateKeyBindings()
    elseif event == "QUEST_DETAIL" or event == "QUEST_PROGRESS" then
        UpdateKeyBindings()
    elseif event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" or event == "PLAYER_REGEN_ENABLED" then
        selectedRewardIndex = nil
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
