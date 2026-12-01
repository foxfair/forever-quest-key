local ADDON_NAME, ns = ...

local QuestUI = {}
ns.QuestUI = QuestUI

local DEFAULTS = {
    enableCustomQuestUI = false,
    brightParchment = true,
    titleBanner = true,
    showQuestTags = true,
    movableQuestFrames = true,
    titleFontStyle = "FRIZQT",
    titleScale = 1.35,
    fontScale = 1.15,
    frameWidth = 420,
    frameHeight = 520,
    frameScale = 1.0,
}

local FONTS = {
    FRIZQT   = "Fonts\\FRIZQT__.TTF",
    ARIALN   = "Fonts\\ARIALN.TTF",
    MORPHEUS = "Fonts\\MORPHEUS.TTF",
}

local FONT_LABELS = {
    FRIZQT   = "Blizzard UI Display (Friz Quadrata)",
    ARIALN   = "Blizzard Clean Sans (Arial Narrow)",
    MORPHEUS = "Classic Gothic (Morpheus)",
}

local PALETTE = {
    parchmentBg       = { 0.99, 0.95, 0.82, 0.97 },
    innerViewportBg   = { 0.97, 0.92, 0.76, 0.96 },
    titleBannerBg     = { 0.93, 0.83, 0.54, 0.96 },
    titleBannerLine   = { 0.66, 0.46, 0.14, 0.95 },
    npcHeaderInk      = { 0.28, 0.14, 0.03 },
    titleInk          = { 0.24, 0.10, 0.02 },
    subHeaderInk      = { 0.34, 0.16, 0.04 },
    bodyInk           = { 0.12, 0.08, 0.04 },
    objectiveInk      = { 0.18, 0.13, 0.07 },
    rewardNameInk     = { 0.15, 0.10, 0.04 },
    badgeGray         = "4a453d",
    badgeGreen        = "145c1e",
    badgeYellow       = "7a5200",
    badgeOrange       = "9c3d00",
    badgeRed          = "991111",
}

local COMPACT_TAG_MAP = {
    ["Dungeon"] = "D",
    ["Raid"]    = "R",
    ["Elite"]   = "+",
    ["Heroic"]  = "H",
    ["PvP"]     = "P",
}

local isRefreshing = false
local dirty = false

local function GetDB()
    ForeverQuestKeyDB = ForeverQuestKeyDB or {}
    if ForeverQuestKeyDB.darkParchment ~= nil then
        ForeverQuestKeyDB.darkParchment = nil
    end
    if ForeverQuestKeyDB.brightParchment == nil then
        ForeverQuestKeyDB.brightParchment = true
    end
    for k, v in pairs(DEFAULTS) do
        if ForeverQuestKeyDB[k] == nil then
            ForeverQuestKeyDB[k] = v
        end
    end
    return ForeverQuestKeyDB
end

local function GetHeaderFontPath(db)
    return FONTS[db.titleFontStyle or "FRIZQT"] or FONTS.FRIZQT
end

local function GetBodyFontPath(db)
    if db.titleFontStyle == "ARIALN" then
        return FONTS.ARIALN
    end
    return FONTS.FRIZQT
end

local function GetCompactTagSuffix(questTag)
    if not questTag or questTag == "" or questTag == "Group" then
        return ""
    end
    if COMPACT_TAG_MAP[questTag] then
        return COMPACT_TAG_MAP[questTag]
    end
    local lower = questTag:lower()
    if lower:find("group") then
        return ""
    elseif lower:find("dungeon") then
        return "D"
    elseif lower:find("raid") then
        return "R"
    elseif lower:find("elite") then
        return "+"
    elseif lower:find("heroic") then
        return "H"
    elseif lower:find("pvp") then
        return "P"
    end
    return ""
end

local function GetQuestMetadata(rawTitle)
    if not rawTitle or rawTitle == "" then
        return nil, nil
    end

    local cleanTitle = rawTitle:gsub("^%[[^%]]+%]%s*", "")

    if _G.GetQuestLogSelection and _G.GetQuestLogTitle then
        local sel = _G.GetQuestLogSelection()
        if sel and sel > 0 then
            local title, level, questTag, isHeader = _G.GetQuestLogTitle(sel)
            if title and not isHeader and (title == cleanTitle or title == rawTitle) then
                return level, questTag
            end
        end
    end

    if _G.GetNumQuestLogEntries and _G.GetQuestLogTitle then
        local numEntries = _G.GetNumQuestLogEntries()
        for i = 1, numEntries do
            local title, level, questTag, isHeader = _G.GetQuestLogTitle(i)
            if title and not isHeader and (title == cleanTitle or title == rawTitle) then
                return level, questTag
            end
        end
    end

    if _G.GetTitleText and _G.GetQuestLevel then
        local activeTitle = _G.GetTitleText()
        if activeTitle and (activeTitle == cleanTitle or activeTitle == rawTitle) then
            local level = _G.GetQuestLevel()
            if level and level > 0 then
                return level, nil
            end
        end
    end

    return nil, nil
end

local function GetParchmentDifficultyHex(level)
    if not level or level <= 0 or not _G.GetQuestDifficultyColor then
        return PALETTE.badgeYellow
    end
    local c = _G.GetQuestDifficultyColor(level)
    if not c or not c.r then
        return PALETTE.badgeYellow
    end
    if c.r > 0.8 and c.g < 0.3 then
        return PALETTE.badgeRed
    elseif c.r > 0.8 and c.g < 0.6 then
        return PALETTE.badgeOrange
    elseif c.r > 0.7 and c.g > 0.7 then
        return PALETTE.badgeYellow
    elseif c.g > 0.6 then
        return PALETTE.badgeGreen
    else
        return PALETTE.badgeGray
    end
end

local function FormatQuestBadge(db, level, questTag)
    if not db.enableCustomQuestUI or not db.showQuestTags then
        return ""
    end
    local suffix = GetCompactTagSuffix(questTag)
    local badgeText = ""
    if level and level > 0 then
        badgeText = tostring(level) .. suffix
    elseif suffix ~= "" then
        badgeText = suffix
    end
    if badgeText == "" then
        return ""
    end

    local colorHex = GetParchmentDifficultyHex(level)
    return string.format(" |cff%s[%s]|r", colorHex, badgeText)
end

local function ApplyTitleBadge(db, titleFS)
    if not titleFS or not titleFS.GetText or not titleFS.SetText then return end
    local current = titleFS:GetText()
    if not current or current == "" then return end

    local stripped = current:gsub("%s*|cff%x%x%x%x%x%x%[[^%]]+%]|r$", "")
    titleFS.fqkBaseTitle = stripped

    if not db.enableCustomQuestUI or not db.showQuestTags then
        if current ~= stripped then
            titleFS:SetText(stripped)
        end
        return
    end

    local level, questTag = GetQuestMetadata(stripped)
    local badge = FormatQuestBadge(db, level, questTag)
    local desired = stripped .. badge
    if current ~= desired then
        titleFS:SetText(desired)
    end
end

local function IsSimpleHTML(widget)
    return widget and widget.IsObjectType and widget:IsObjectType("SimpleHTML")
end

local function CaptureOriginalFont(widget)
    if not widget or widget.fqkOrigFont then return end
    if IsSimpleHTML(widget) then
        local saved = {}
        for _, tag in ipairs({ "P", "H1", "H2", "H3" }) do
            local path, size, flags = widget:GetFont(tag)
            local r, g, b, a = widget:GetTextColor(tag)
            saved[tag] = { path = path, size = size, flags = flags, r = r, g = g, b = b, a = a }
        end
        widget.fqkOrigFont = { isHTML = true, tags = saved }
    else
        local path, size, flags = widget:GetFont()
        local r, g, b, a = widget:GetTextColor()
        widget.fqkOrigFont = { isHTML = false, path = path, size = size, flags = flags, r = r, g = g, b = b, a = a }
    end
end

local function RestoreOriginalFont(widget)
    if not widget or not widget.fqkOrigFont then return end
    local orig = widget.fqkOrigFont
    if orig.isHTML and orig.tags then
        for tag, info in pairs(orig.tags) do
            if info.path and info.size then
                widget:SetFont(tag, info.path, info.size, info.flags or "")
            end
            if info.r then
                widget:SetTextColor(tag, info.r, info.g, info.b, info.a or 1)
            end
        end
    else
        if orig.path and orig.size then
            widget:SetFont(orig.path, orig.size, orig.flags or "")
        end
        if orig.r then
            widget:SetTextColor(orig.r, orig.g, orig.b, orig.a or 1)
        end
    end
    if widget.fqkBannerBg then
        widget.fqkBannerBg:Hide()
        widget.fqkBannerLine:Hide()
    end
end

local function ScheduleRefresh()
    dirty = true
end

local function HookWidgetTextMutations(widget)
    if not widget or widget.fqkTextHooked then return end
    widget.fqkTextHooked = true
    if widget.SetText then
        hooksecurefunc(widget, "SetText", function()
            if not isRefreshing then
                ScheduleRefresh()
            end
        end)
    end
    if widget.SetFormattedText then
        hooksecurefunc(widget, "SetFormattedText", function()
            if not isRefreshing then
                ScheduleRefresh()
            end
        end)
    end
    if widget.SetTextColor then
        hooksecurefunc(widget, "SetTextColor", function()
            if not isRefreshing then
                ScheduleRefresh()
            end
        end)
    end
end

local function ApplyFontStyle(db, widget, baseSize, styleType, color)
    if not widget or not widget.SetFont then return end
    CaptureOriginalFont(widget)
    HookWidgetTextMutations(widget)

    if not db.enableCustomQuestUI then
        RestoreOriginalFont(widget)
        return
    end

    local isTitle = (styleType == "TITLE")
    local isHeader = (styleType == "HEADER" or isTitle)
    local headerFont = GetHeaderFontPath(db)
    local bodyFont = GetBodyFontPath(db)
    local fontPath = isHeader and headerFont or bodyFont
    local mult = isTitle and (db.titleScale or 1.35) or (db.fontScale or 1.15)
    local size = math.floor((baseSize * mult) + 0.5)
    local flags = ""

    if IsSimpleHTML(widget) then
        widget:SetFont("P", fontPath, size, flags)
        widget:SetFont("H1", headerFont, math.floor((size * 1.25) + 0.5), flags)
        widget:SetFont("H2", headerFont, math.floor((size * 1.15) + 0.5), flags)
        widget:SetFont("H3", headerFont, math.floor((size * 1.05) + 0.5), flags)
        if color then
            widget:SetTextColor("P", color[1], color[2], color[3], color[4] or 1)
            widget:SetTextColor("H1", PALETTE.titleInk[1], PALETTE.titleInk[2], PALETTE.titleInk[3], 1)
            widget:SetTextColor("H2", PALETTE.titleInk[1], PALETTE.titleInk[2], PALETTE.titleInk[3], 1)
            widget:SetTextColor("H3", PALETTE.titleInk[1], PALETTE.titleInk[2], PALETTE.titleInk[3], 1)
        end
        if widget.SetShadowOffset then
            widget:SetShadowColor("P", 1.0, 0.97, 0.86, 0.65)
            widget:SetShadowOffset("P", 1, -1)
        end
        return
    end

    widget:SetFont(fontPath, size, flags)
    if color then
        widget:SetTextColor(color[1], color[2], color[3], color[4] or 1)
    end
    if widget.SetShadowOffset then
        widget:SetShadowColor(1.0, 0.97, 0.86, 0.65)
        widget:SetShadowOffset(1, -1)
    end
end

local function SetNativePanelArtVisible(frame, visible)
    if not frame or not frame.GetRegions then return end
    for _, region in ipairs({ frame:GetRegions() }) do
        if region and region:GetObjectType() == "Texture" then
            local name = region:GetName() or ""
            local layer = region:GetDrawLayer()
            local tex = region:GetTexture()
            local isPortrait = name:find("Portrait") or (type(tex) == "string" and tex:lower():find("portrait"))
            if not isPortrait then
                if layer == "BACKGROUND" or layer == "BORDER" or layer == "ARTWORK" then
                    if name:find("Material") or name:find("Parchment") or name:find("TopLeft") or name:find("TopRight")
                        or name:find("BottomLeft") or name:find("BottomRight") or name:find("Border") or name:find("Bg") then
                        region:SetAlpha(visible and 1 or 0)
                    elseif type(tex) == "string" then
                        local lower = tex:lower()
                        if lower:find("parchment") or lower:find("material") or lower:find("stationery") or lower:find("questframe") or lower:find("gossipframe") then
                            region:SetAlpha(visible and 1 or 0)
                        end
                    end
                end
            end
        end
    end
end

-- Borderless bright warm cream-yellow Dialogue-style parchment surface (no outer or inner border frames)
local function UpdateCustomWindowChrome(hostFrame, scrollFrame, titleRegion, enabled, useBright)
    if not hostFrame then return end

    if not hostFrame.fqkChrome then
        local chrome = CreateFrame("Frame", nil, hostFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
        chrome:SetFrameLevel(math.max(1, hostFrame:GetFrameLevel()))
        if chrome.SetBackdrop then
            chrome:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8x8",
                tile = false,
                insets = { left = 0, right = 0, top = 0, bottom = 0 },
            })
            chrome:SetBackdropColor(unpack(PALETTE.parchmentBg))
        end

        local inner = chrome:CreateTexture(nil, "ARTWORK", nil, -6)
        inner:SetPoint("TOPLEFT", chrome, "TOPLEFT", 12, -56)
        inner:SetPoint("BOTTOMRIGHT", chrome, "BOTTOMRIGHT", -28, 44)
        inner:SetColorTexture(unpack(PALETTE.innerViewportBg))
        chrome.inner = inner

        hostFrame.fqkChrome = chrome
    end

    local chrome = hostFrame.fqkChrome
    if enabled then
        chrome:ClearAllPoints()
        chrome:SetPoint("TOPLEFT", hostFrame, "TOPLEFT", 10, -12)
        chrome:SetPoint("BOTTOMRIGHT", hostFrame, "BOTTOMRIGHT", -24, 18)
        if chrome.SetBackdropColor then
            if useBright then
                chrome:SetBackdropColor(unpack(PALETTE.parchmentBg))
            else
                chrome:SetBackdropColor(0.92, 0.85, 0.68, 0.96)
            end
        end
        if useBright then
            chrome.inner:SetColorTexture(unpack(PALETTE.innerViewportBg))
            chrome.inner:Show()
        else
            chrome.inner:Hide()
        end
        chrome:Show()
    else
        chrome:Hide()
    end

    if titleRegion and enabled then
        titleRegion:ClearAllPoints()
        titleRegion:SetPoint("TOP", chrome, "TOP", 14, -14)
    end

    if scrollFrame and enabled then
        scrollFrame:ClearAllPoints()
        scrollFrame:SetPoint("TOPLEFT", chrome, "TOPLEFT", 18, -62)
        scrollFrame:SetPoint("BOTTOMRIGHT", chrome, "BOTTOMRIGHT", -34, 48)
    end
end

local function ApplyCustomFrameDimensions(db)
    local enabled = db.enableCustomQuestUI and true or false
    local useBright = enabled and (db.brightParchment ~= false)
    local targetW = db.frameWidth or 420
    local targetH = db.frameHeight or 520
    local contentW = math.max(260, targetW - 110)

    local qf = _G.QuestFrame
    if qf then
        if not qf.fqkOrigSize then
            local w, h = qf:GetSize()
            qf.fqkOrigSize = { w = (w and w > 100) and w or 384, h = (h and h > 100) and h or 512 }
        end
        qf:SetScale(enabled and (db.frameScale or 1.0) or 1.0)
        if enabled then
            qf:SetSize(targetW, targetH)
        else
            qf:SetSize(qf.fqkOrigSize.w, qf.fqkOrigSize.h)
        end

        local subPanels = {
            { _G.QuestFrameDetailPanel,   _G.QuestDetailScrollFrame,   _G.QuestDetailScrollChildFrame },
            { _G.QuestFrameProgressPanel, _G.QuestProgressScrollFrame, _G.QuestProgressScrollChildFrame },
            { _G.QuestFrameRewardPanel,   _G.QuestRewardScrollFrame,   _G.QuestRewardScrollChildFrame },
            { _G.QuestFrameGreetingPanel, _G.QuestGreetingScrollFrame, _G.QuestGreetingScrollChildFrame },
        }

        for _, entry in ipairs(subPanels) do
            local panel, scroll, child = entry[1], entry[2], entry[3]
            if panel then
                SetNativePanelArtVisible(panel, not enabled)
                if enabled then
                    panel:ClearAllPoints()
                    panel:SetAllPoints(qf)
                end
            end
            if scroll then
                SetNativePanelArtVisible(scroll, not enabled)
                if enabled then
                    scroll:ClearAllPoints()
                    scroll:SetPoint("TOPLEFT", qf, "TOPLEFT", 28, -74)
                    scroll:SetPoint("BOTTOMRIGHT", qf, "BOTTOMRIGHT", -58, 66)
                end
            end
            if child and enabled then
                child:SetWidth(contentW)
            end
        end

        SetNativePanelArtVisible(qf, not enabled)
        UpdateCustomWindowChrome(qf, nil, _G.QuestFrameNpcNameText, enabled, useBright)

        if enabled then
            if _G.QuestFrameCloseButton then
                _G.QuestFrameCloseButton:ClearAllPoints()
                _G.QuestFrameCloseButton:SetPoint("TOPRIGHT", qf, "TOPRIGHT", -24, -12)
            end
            if _G.QuestFrameAcceptButton then
                _G.QuestFrameAcceptButton:ClearAllPoints()
                _G.QuestFrameAcceptButton:SetPoint("BOTTOMLEFT", qf, "BOTTOMLEFT", 22, 26)
            end
            if _G.QuestFrameDeclineButton then
                _G.QuestFrameDeclineButton:ClearAllPoints()
                _G.QuestFrameDeclineButton:SetPoint("BOTTOMRIGHT", qf, "BOTTOMRIGHT", -32, 26)
            end
            if _G.QuestFrameCompleteButton then
                _G.QuestFrameCompleteButton:ClearAllPoints()
                _G.QuestFrameCompleteButton:SetPoint("BOTTOMLEFT", qf, "BOTTOMLEFT", 22, 26)
            end
            if _G.QuestFrameGoodbyeButton then
                _G.QuestFrameGoodbyeButton:ClearAllPoints()
                _G.QuestFrameGoodbyeButton:SetPoint("BOTTOMRIGHT", qf, "BOTTOMRIGHT", -32, 26)
            end
            if _G.QuestFrameCompleteQuestButton then
                _G.QuestFrameCompleteQuestButton:ClearAllPoints()
                _G.QuestFrameCompleteQuestButton:SetPoint("BOTTOMLEFT", qf, "BOTTOMLEFT", 22, 26)
            end
            if _G.QuestFrameCancelButton then
                _G.QuestFrameCancelButton:ClearAllPoints()
                _G.QuestFrameCancelButton:SetPoint("BOTTOMRIGHT", qf, "BOTTOMRIGHT", -32, 26)
            end
            if _G.QuestFrameGreetingGoodbyeButton then
                _G.QuestFrameGreetingGoodbyeButton:ClearAllPoints()
                _G.QuestFrameGreetingGoodbyeButton:SetPoint("BOTTOMRIGHT", qf, "BOTTOMRIGHT", -32, 26)
            end
        end
    end

    local gf = _G.GossipFrame
    if gf then
        if not gf.fqkOrigSize then
            local w, h = gf:GetSize()
            gf.fqkOrigSize = { w = (w and w > 100) and w or 384, h = (h and h > 100) and h or 512 }
        end
        gf:SetScale(enabled and (db.frameScale or 1.0) or 1.0)
        if enabled then
            gf:SetSize(targetW, targetH)
        else
            gf:SetSize(gf.fqkOrigSize.w, gf.fqkOrigSize.h)
        end

        local gPanel = _G.GossipFrameGreetingPanel
        local gScroll = _G.GossipGreetingScrollFrame
        local gChild = _G.GossipGreetingScrollChildFrame
        if gPanel then
            SetNativePanelArtVisible(gPanel, not enabled)
            if enabled then
                gPanel:ClearAllPoints()
                gPanel:SetAllPoints(gf)
            end
        end
        if gScroll then
            SetNativePanelArtVisible(gScroll, not enabled)
            if enabled then
                gScroll:ClearAllPoints()
                gScroll:SetPoint("TOPLEFT", gf, "TOPLEFT", 28, -74)
                gScroll:SetPoint("BOTTOMRIGHT", gf, "BOTTOMRIGHT", -58, 66)
            end
        end
        if gChild and enabled then
            gChild:SetWidth(contentW)
        end

        SetNativePanelArtVisible(gf, not enabled)
        UpdateCustomWindowChrome(gf, nil, _G.GossipFrameNpcNameText, enabled, useBright)

        if enabled then
            if _G.GossipFrameCloseButton then
                _G.GossipFrameCloseButton:ClearAllPoints()
                _G.GossipFrameCloseButton:SetPoint("TOPRIGHT", gf, "TOPRIGHT", -24, -12)
            end
            if _G.GossipFrameGreetingGoodbyeButton then
                _G.GossipFrameGreetingGoodbyeButton:ClearAllPoints()
                _G.GossipFrameGreetingGoodbyeButton:SetPoint("BOTTOMRIGHT", gf, "BOTTOMRIGHT", -32, 26)
            end
        end
    end

    local itf = _G.ItemTextFrame
    if itf then
        if not itf.fqkOrigSize then
            local w, h = itf:GetSize()
            itf.fqkOrigSize = { w = (w and w > 100) and w or 384, h = (h and h > 100) and h or 512 }
        end
        itf:SetScale(enabled and (db.frameScale or 1.0) or 1.0)
        if enabled then
            itf:SetSize(targetW, targetH)
        else
            itf:SetSize(itf.fqkOrigSize.w, itf.fqkOrigSize.h)
        end
        SetNativePanelArtVisible(itf, not enabled)
        UpdateCustomWindowChrome(itf, _G.ItemTextScrollFrame, _G.ItemTextTitleText, enabled, useBright)
        if enabled and _G.ItemTextPageText then
            _G.ItemTextPageText:SetWidth(contentW)
        end
    end

    local qlf = _G.QuestLogFrame
    if qlf then
        qlf:SetScale(enabled and (db.frameScale or 1.0) or 1.0)
    end
    local qlScroll = _G.QuestLogDetailScrollFrame
    if qlScroll then
        SetNativePanelArtVisible(qlScroll, not useBright)
        if not qlScroll.fqkBgTex then
            local bg = qlScroll:CreateTexture(nil, "BACKGROUND", nil, -7)
            bg:SetPoint("TOPLEFT", qlScroll, "TOPLEFT", -4, 4)
            bg:SetPoint("BOTTOMRIGHT", qlScroll, "BOTTOMRIGHT", 4, -4)
            qlScroll.fqkBgTex = bg
        end
        if useBright then
            qlScroll.fqkBgTex:SetColorTexture(unpack(PALETTE.innerViewportBg))
            qlScroll.fqkBgTex:Show()
        else
            qlScroll.fqkBgTex:Hide()
        end
    end

    if enabled then
        local wrapTargets = {
            _G.QuestTitleText,
            _G.QuestDescription,
            _G.QuestObjectiveTitleText,
            _G.QuestObjectiveText,
            _G.QuestRewardTitleText,
            _G.QuestRewardText,
            _G.QuestProgressTitleText,
            _G.QuestProgressText,
            _G.QuestProgressRequiredItemsText,
            _G.QuestRewardItemChooseText,
            _G.QuestRewardItemReceiveText,
            _G.GossipGreetingText,
        }
        for _, fs in ipairs(wrapTargets) do
            if fs and fs.SetWidth then
                fs:SetWidth(contentW)
            end
        end

        for i = 1, 32 do
            local gBtn = _G["GossipTitleButton" .. i]
            if gBtn then
                gBtn:SetWidth(contentW)
                if gBtn:GetFontString() then
                    gBtn:GetFontString():SetWidth(contentW - 22)
                end
            end
            local qBtn = _G["QuestTitleButton" .. i]
            if qBtn then
                qBtn:SetWidth(contentW)
                if qBtn:GetFontString() then
                    qBtn:GetFontString():SetWidth(contentW - 22)
                end
            end
        end
    end
end

local function UpdateTitleBanner(db, titleFS)
    if not titleFS then return end
    local parent = titleFS:GetParent()
    if not parent then return end

    if not titleFS.fqkBannerBg then
        local bg = parent:CreateTexture(nil, "BACKGROUND", nil, -5)
        local line = parent:CreateTexture(nil, "BORDER", nil, -4)
        line:SetHeight(2)
        titleFS.fqkBannerBg = bg
        titleFS.fqkBannerLine = line
    end

    local bg = titleFS.fqkBannerBg
    local line = titleFS.fqkBannerLine
    local text = titleFS:GetText()

    if db.enableCustomQuestUI and db.titleBanner and titleFS:IsVisible() and text and text ~= "" then
        bg:ClearAllPoints()
        bg:SetPoint("TOPLEFT", titleFS, "TOPLEFT", -6, 4)
        bg:SetPoint("BOTTOMRIGHT", titleFS, "BOTTOMRIGHT", 6, -5)
        bg:SetColorTexture(unpack(PALETTE.titleBannerBg))

        line:ClearAllPoints()
        line:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, 0)
        line:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", 0, 0)
        line:SetColorTexture(unpack(PALETTE.titleBannerLine))

        bg:Show()
        line:Show()
    else
        bg:Hide()
        line:Hide()
    end
end

local function MakeFrameMovable(db, frame)
    if not frame or frame.fqkMovable then return end
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetClampedToScreen(true)
    frame:SetScript("OnDragStart", function(self)
        if db.enableCustomQuestUI and db.movableQuestFrames then
            self:StartMoving()
        end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    frame.fqkMovable = true
end

local function HookPanelOnShow(panel)
    if not panel or panel.fqkShowHooked then return end
    panel.fqkShowHooked = true
    panel:HookScript("OnShow", function()
        ScheduleRefresh()
    end)
end

local function StyleRewardOutcomeElements(db)
    local prefixes = {
        "QuestRewardItem",
        "QuestProgressItem",
        "QuestLogItem",
        "QuestInfoRewardsFrameQuestInfoItem",
    }

    for _, prefix in ipairs(prefixes) do
        for i = 1, 10 do
            local nameFS = _G[prefix .. i .. "Name"]
            if nameFS then
                ApplyFontStyle(db, nameFS, 12, "BODY", PALETTE.rewardNameInk)
            end
            local countFS = _G[prefix .. i .. "Count"]
            if countFS and db.enableCustomQuestUI then
                countFS:SetFont(FONTS.FRIZQT, 12, "OUTLINE")
            end
        end
    end
end

function QuestUI:Refresh()
    if isRefreshing then return end
    isRefreshing = true
    dirty = false

    local ok, err = pcall(function()
        local db = GetDB()

        local panels = {
            _G.QuestFrame,
            _G.QuestFrameDetailPanel,
            _G.QuestFrameProgressPanel,
            _G.QuestFrameRewardPanel,
            _G.QuestFrameGreetingPanel,
            _G.GossipFrame,
            _G.GossipFrameGreetingPanel,
            _G.QuestLogFrame,
            _G.ItemTextFrame,
        }
        for _, p in ipairs(panels) do
            if p then
                HookPanelOnShow(p)
                MakeFrameMovable(db, p)
            end
        end

        ApplyCustomFrameDimensions(db)

        local entries = {
            { _G.QuestFrameNpcNameText, 14, "HEADER" },
            { _G.GossipFrameNpcNameText, 14, "HEADER" },

            { _G.QuestTitleText, 17, "TITLE", true },
            { _G.QuestProgressTitleText, 17, "TITLE", true },
            { _G.QuestLogQuestTitle, 17, "TITLE", true },
            { _G.ItemTextTitleText, 17, "TITLE", false },
            { _G.QuestInfoTitleHeader, 17, "TITLE", true },

            { _G.QuestObjectiveTitleText, 15, "HEADER" },
            { _G.QuestRewardTitleText, 15, "HEADER" },
            { _G.QuestProgressRequiredItemsText, 15, "HEADER" },
            { _G.QuestLogDescriptionTitle, 15, "HEADER" },
            { _G.QuestLogRewardTitleText, 15, "HEADER" },
            { _G.QuestInfoDescriptionHeader, 15, "HEADER" },
            { _G.QuestInfoObjectivesHeader, 15, "HEADER" },
            { _G.QuestInfoRewardsFrame and _G.QuestInfoRewardsFrame.Header, 15, "HEADER" },

            { _G.QuestDescription, 13, "BODY" },
            { _G.QuestObjectiveText, 13, "BODY" },
            { _G.QuestRewardText, 13, "BODY" },
            { _G.QuestProgressText, 13, "BODY" },
            { _G.QuestProgressRequiredMoneyText, 13, "BODY" },
            { _G.QuestRewardItemChooseText, 13, "BODY" },
            { _G.QuestRewardItemReceiveText, 13, "BODY" },
            { _G.QuestRewardSpellLearnText, 13, "BODY" },
            { _G.QuestRewardExperienceText, 13, "BODY" },
            { _G.QuestRewardMoneyText, 13, "BODY" },
            { _G.QuestLogItemChooseText, 13, "BODY" },
            { _G.QuestLogItemReceiveText, 13, "BODY" },
            { _G.QuestLogSpellLearnText, 13, "BODY" },
            { _G.QuestInfoDescriptionText, 13, "BODY" },
            { _G.QuestInfoObjectivesText, 13, "BODY" },
            { _G.QuestInfoRewardText, 13, "BODY" },
            { _G.QuestInfoRewardsFrame and _G.QuestInfoRewardsFrame.ItemChooseText, 13, "BODY" },
            { _G.QuestInfoRewardsFrame and _G.QuestInfoRewardsFrame.ItemReceiveText, 13, "BODY" },
            { _G.GossipGreetingText, 13, "BODY" },
            { _G.QuestLogObjectivesText, 13, "BODY" },
            { _G.QuestLogQuestDescription, 13, "BODY" },
            { _G.ItemTextPageText, 13, "BODY" },
        }

        for _, entry in ipairs(entries) do
            local fs, size, styleType, allowBadge = entry[1], entry[2], entry[3], entry[4]
            if fs then
                local color = PALETTE.bodyInk
                if styleType == "TITLE" then
                    color = PALETTE.titleInk
                elseif styleType == "HEADER" then
                    color = (fs == _G.QuestFrameNpcNameText or fs == _G.GossipFrameNpcNameText) and PALETTE.npcHeaderInk or PALETTE.subHeaderInk
                end
                if styleType == "TITLE" and allowBadge then
                    ApplyTitleBadge(db, fs)
                end
                ApplyFontStyle(db, fs, size, styleType, color)
                if styleType == "TITLE" then
                    UpdateTitleBanner(db, fs)
                end
            end
        end

        StyleRewardOutcomeElements(db)

        for i = 1, 10 do
            local obj = _G["QuestLogObjective" .. i]
            if obj then
                ApplyFontStyle(db, obj, 13, "BODY", PALETTE.objectiveInk)
            end
        end

        for i = 1, 32 do
            local btn = _G["GossipTitleButton" .. i]
            if btn and btn:GetFontString() then
                ApplyFontStyle(db, btn:GetFontString(), 13, "BODY", PALETTE.bodyInk)
            end
        end

        for i = 1, 32 do
            local btn = _G["QuestTitleButton" .. i]
            if btn and btn:GetFontString() then
                ApplyFontStyle(db, btn:GetFontString(), 13, "BODY", PALETTE.bodyInk)
            end
        end
    end)

    isRefreshing = false
    if not ok and err then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff5555ForeverQuestKey QuestUI Error:|r " .. tostring(err))
    end
end

local function CreateArrowSlider(name, parent, width, minVal, maxVal, step, getVal, setVal, formatLabel, lowText, highText)
    local slider = CreateFrame("Slider", name, parent, "OptionsSliderTemplate")
    slider:SetWidth(width - 48)
    slider:SetMinMaxValues(minVal, maxVal)
    slider:SetValueStep(step)
    if slider.SetObeyStepOnDrag then
        slider:SetObeyStepOnDrag(true)
    end
    slider:SetValue(getVal())

    _G[name .. "Low"]:SetText(lowText)
    _G[name .. "High"]:SetText(highText)
    _G[name .. "Text"]:SetText(formatLabel(getVal()))

    local leftBtn = CreateFrame("Button", name .. "LeftBtn", parent)
    leftBtn:SetSize(20, 20)
    leftBtn:SetPoint("RIGHT", slider, "LEFT", -3, 0)
    leftBtn:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
    leftBtn:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down")
    leftBtn:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Disabled")
    leftBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")

    local rightBtn = CreateFrame("Button", name .. "RightBtn", parent)
    rightBtn:SetSize(20, 20)
    rightBtn:SetPoint("LEFT", slider, "RIGHT", 3, 0)
    rightBtn:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    rightBtn:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
    rightBtn:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Disabled")
    rightBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")

    local function ClampAndSnap(v)
        local snapped = math.floor(((v - minVal) / step) + 0.5) * step + minVal
        snapped = math.floor(snapped * 1000 + 0.5) / 1000
        if snapped < minVal then snapped = minVal end
        if snapped > maxVal then snapped = maxVal end
        return snapped
    end

    local function UpdateArrowStates(cur)
        if cur <= minVal + (step * 0.1) then
            leftBtn:Disable()
        else
            leftBtn:Enable()
        end
        if cur >= maxVal - (step * 0.1) then
            rightBtn:Disable()
        else
            rightBtn:Enable()
        end
    end

    slider:SetScript("OnValueChanged", function(self, value)
        local v = ClampAndSnap(value)
        setVal(v)
        _G[name .. "Text"]:SetText(formatLabel(v))
        UpdateArrowStates(v)
        QuestUI:Refresh()
    end)

    leftBtn:SetScript("OnClick", function()
        local cur = ClampAndSnap(getVal() - step)
        slider:SetValue(cur)
    end)

    rightBtn:SetScript("OnClick", function()
        local cur = ClampAndSnap(getVal() + step)
        slider:SetValue(cur)
    end)

    UpdateArrowStates(getVal())

    slider.fqkLeftBtn = leftBtn
    slider.fqkRightBtn = rightBtn
    slider.fqkSync = function()
        local cur = ClampAndSnap(getVal())
        slider:SetValue(cur)
        _G[name .. "Text"]:SetText(formatLabel(cur))
        UpdateArrowStates(cur)
    end
    slider.fqkSetShown = function(shown)
        if shown then
            slider:Show()
            leftBtn:Show()
            rightBtn:Show()
        else
            slider:Hide()
            leftBtn:Hide()
            rightBtn:Hide()
        end
    end

    return slider
end

function QuestUI:AttachOptionControls(parentFrame, anchorBelow, onToggleLayout)
    local db = GetDB()

    local divider = parentFrame:CreateTexture(nil, "ARTWORK")
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", anchorBelow, "BOTTOMLEFT", 0, -8)
    divider:SetPoint("RIGHT", parentFrame, "RIGHT", -24, 0)
    divider:SetColorTexture(0.68, 0.54, 0.24, 0.45)

    local enableCb = CreateFrame("CheckButton", "FQK_EnableCustomQuestUICB", parentFrame, "UICheckButtonTemplate")
    enableCb:SetPoint("TOPLEFT", divider, "BOTTOMLEFT", 0, -6)
    _G[enableCb:GetName() .. "Text"]:SetText("Enable Custom Readable Quest & Gossip UI")
    enableCb:SetChecked(db.enableCustomQuestUI)

    local brightCb = CreateFrame("CheckButton", "FQK_BrightParchmentCB", parentFrame, "UICheckButtonTemplate")
    brightCb:SetPoint("TOPLEFT", enableCb, "BOTTOMLEFT", 16, -2)
    _G[brightCb:GetName() .. "Text"]:SetText("Bright Cream-Yellow Parchment (Dialogue Style)")
    brightCb:SetChecked(db.brightParchment)

    local bannerCb = CreateFrame("CheckButton", "FQK_TitleBannerCB", parentFrame, "UICheckButtonTemplate")
    bannerCb:SetPoint("TOPLEFT", brightCb, "BOTTOMLEFT", 0, -2)
    _G[bannerCb:GetName() .. "Text"]:SetText("Framed Gold Quest Title Plaque")
    bannerCb:SetChecked(db.titleBanner)

    local tagCb = CreateFrame("CheckButton", "FQK_QuestTagsCB", parentFrame, "UICheckButtonTemplate")
    tagCb:SetPoint("TOPLEFT", bannerCb, "BOTTOMLEFT", 0, -2)
    _G[tagCb:GetName() .. "Text"]:SetText("Compact Quest Badges ([24D], [24R], [24+])")
    tagCb:SetChecked(db.showQuestTags)

    local fontStyleBtn = CreateFrame("Button", "FQK_FontStyleCycleBtn", parentFrame, "UIPanelButtonTemplate")
    fontStyleBtn:SetSize(330, 22)
    fontStyleBtn:SetPoint("TOPLEFT", tagCb, "BOTTOMLEFT", 4, -6)

    local function UpdateFontButtonLabel()
        local label = FONT_LABELS[db.titleFontStyle or "FRIZQT"] or FONT_LABELS.FRIZQT
        fontStyleBtn:SetText("Title/Header Font: " .. label)
    end
    UpdateFontButtonLabel()

    fontStyleBtn:SetScript("OnClick", function()
        local order = { "FRIZQT", "ARIALN", "MORPHEUS" }
        local cur = db.titleFontStyle or "FRIZQT"
        local nextIdx = 1
        for i, key in ipairs(order) do
            if key == cur then
                nextIdx = (i % #order) + 1
                break
            end
        end
        db.titleFontStyle = order[nextIdx]
        UpdateFontButtonLabel()
        QuestUI:Refresh()
    end)

    local titleSlider = CreateArrowSlider(
        "FQK_TitleScaleSlider", parentFrame, 330, 1.10, 1.80, 0.05,
        function() return db.titleScale or 1.35 end,
        function(v) db.titleScale = v end,
        function(v) return string.format("Quest Title Scale: %d%%", math.floor(v * 100 + 0.5)) end,
        "110%", "180%"
    )
    titleSlider:SetPoint("TOPLEFT", fontStyleBtn, "BOTTOMLEFT", 24, -22)

    local fontSlider = CreateArrowSlider(
        "FQK_FontScaleSlider", parentFrame, 330, 0.90, 1.50, 0.05,
        function() return db.fontScale or 1.15 end,
        function(v) db.fontScale = v end,
        function(v) return string.format("Quest Body Scale: %d%%", math.floor(v * 100 + 0.5)) end,
        "90%", "150%"
    )
    fontSlider:SetPoint("TOPLEFT", titleSlider, "BOTTOMLEFT", 0, -28)

    local widthSlider = CreateArrowSlider(
        "FQK_FrameWidthSlider", parentFrame, 330, 340, 640, 10,
        function() return db.frameWidth or 420 end,
        function(v) db.frameWidth = v end,
        function(v) return string.format("Quest Window Width: %d px", math.floor(v + 0.5)) end,
        "340", "640"
    )
    widthSlider:SetPoint("TOPLEFT", fontSlider, "BOTTOMLEFT", 0, -28)

    local heightSlider = CreateArrowSlider(
        "FQK_FrameHeightSlider", parentFrame, 330, 440, 720, 10,
        function() return db.frameHeight or 520 end,
        function(v) db.frameHeight = v end,
        function(v) return string.format("Quest Window Height: %d px", math.floor(v + 0.5)) end,
        "440", "720"
    )
    heightSlider:SetPoint("TOPLEFT", widthSlider, "BOTTOMLEFT", 0, -28)

    local scaleSlider = CreateArrowSlider(
        "FQK_FrameScaleSlider", parentFrame, 330, 0.85, 1.35, 0.05,
        function() return db.frameScale or 1.0 end,
        function(v) db.frameScale = v end,
        function(v) return string.format("Quest Window Scale: %d%%", math.floor(v * 100 + 0.5)) end,
        "85%", "135%"
    )
    scaleSlider:SetPoint("TOPLEFT", heightSlider, "BOTTOMLEFT", 0, -28)

    local sliders = { titleSlider, fontSlider, widthSlider, heightSlider, scaleSlider }

    local function SyncSubControls()
        local on = db.enableCustomQuestUI and true or false
        enableCb:SetChecked(on)
        brightCb:SetEnabled(on)
        bannerCb:SetEnabled(on)
        tagCb:SetEnabled(on)
        UpdateFontButtonLabel()
        if on then
            brightCb:Show()
            bannerCb:Show()
            tagCb:Show()
            fontStyleBtn:Show()
            for _, s in ipairs(sliders) do
                s.fqkSync()
                s.fqkSetShown(true)
            end
        else
            brightCb:Hide()
            bannerCb:Hide()
            tagCb:Hide()
            fontStyleBtn:Hide()
            for _, s in ipairs(sliders) do
                s.fqkSetShown(false)
            end
        end
        if onToggleLayout then
            onToggleLayout(on)
        end
    end

    enableCb:SetScript("OnClick", function(self)
        db.enableCustomQuestUI = self:GetChecked() and true or false
        SyncSubControls()
        QuestUI:Refresh()
    end)
    brightCb:SetScript("OnClick", function(self)
        db.brightParchment = self:GetChecked() and true or false
        QuestUI:Refresh()
    end)
    bannerCb:SetScript("OnClick", function(self)
        db.titleBanner = self:GetChecked() and true or false
        QuestUI:Refresh()
    end)
    tagCb:SetScript("OnClick", function(self)
        db.showQuestTags = self:GetChecked() and true or false
        QuestUI:Refresh()
    end)

    QuestUI.SyncOptionControls = SyncSubControls
    SyncSubControls()
    return scaleSlider
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:RegisterEvent("QUEST_DETAIL")
watcher:RegisterEvent("QUEST_PROGRESS")
watcher:RegisterEvent("QUEST_COMPLETE")
watcher:RegisterEvent("QUEST_GREETING")
watcher:RegisterEvent("GOSSIP_SHOW")
watcher:RegisterEvent("QUEST_LOG_UPDATE")
watcher:RegisterEvent("ITEM_TEXT_BEGIN")
watcher:RegisterEvent("ITEM_TEXT_READY")

watcher:SetScript("OnUpdate", function()
    if dirty then
        QuestUI:Refresh()
    end
end)

watcher:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        local hookFuncs = {
            "QuestLog_Update",
            "GossipFrameUpdate",
            "QuestFrameItems_Update",
            "QuestFrameDetailPanel_OnShow",
            "QuestFrameProgressPanel_OnShow",
            "QuestFrameRewardPanel_OnShow",
            "QuestFrameGreetingPanel_OnShow",
            "QuestInfo_Display",
            "ItemTextFrame_OnEvent",
        }
        for _, fnName in ipairs(hookFuncs) do
            if type(_G[fnName]) == "function" then
                hooksecurefunc(fnName, ScheduleRefresh)
            end
        end
    end
    QuestUI:Refresh()
    ScheduleRefresh()
end)
