--[[
    Copyright (C) 2023-2026 GurliGebis

    This program is free software; you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation; either version 3 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License along
    with this program; if not, write to the Free Software Foundation, Inc.,
    51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
]]

local addonName, _ = ...
local BattlePetCompletionist = LibStub("AceAddon-3.0"):GetAddon(addonName)
local GoalTrackerModule = BattlePetCompletionist:NewModule("GoalTrackerModule", "AceEvent-3.0")
local DataModule = BattlePetCompletionist:GetModule("DataModule")
local DBModule = BattlePetCompletionist:GetModule("DBModule")
local ZoneModule = BattlePetCompletionist:GetModule("ZoneModule")
local PetJournalProfiler = BattlePetCompletionist:GetModule("PetJournalProfiler")
local AceGUI = LibStub("AceGUI-3.0")

local L = LibStub("AceLocale-3.0"):GetLocale(addonName .. "_GoalTracker")

function GoalTrackerModule:UpdateWindow()
    if InCombatLockdown() then
        return
    end

    local petData = self:GetZonePetData()

    local collectedSpeciesCount = 0
    local totalSpeciesCount = 0
    local entries = {}
    if petData then
        for speciesId, _ in pairs(petData) do
            if issecretvalue and issecretvalue(speciesId) then
                return
            end

            local numCollected = C_PetJournal.GetNumCollectedInfo(speciesId)

            if issecretvalue and issecretvalue(numCollected) then
                return
            end

            totalSpeciesCount = totalSpeciesCount + 1

            if numCollected ~= nil then
                if numCollected > 0 then
                    collectedSpeciesCount = collectedSpeciesCount + 1
                else
                    local speciesName, speciesIconPath = C_PetJournal.GetPetInfoBySpeciesID(speciesId)

                    if issecretvalue and (issecretvalue(speciesName) or issecretvalue(speciesIconPath)) then
                        return
                    end

                    table.insert(entries, {speciesId, speciesName, speciesIconPath})
                end
            end
        end
        local function compare(a, b)
            return a[2] < b[2]
        end
        table.sort(entries, compare)
    end

    if (self.content) then
        self.content:ReleaseChildren()
        local heading = AceGUI:Create("Heading")
        heading:SetText(string.format(L["Uncollected"], totalSpeciesCount - collectedSpeciesCount, totalSpeciesCount))
        heading:SetRelativeWidth(1)
        self.content:AddChild(heading)

        for _, entry in pairs(entries) do
            local speciesId = entry[1]
            local speciesName = entry[2]
            local speciesIconPath = entry[3]
            local sourceTypeIconPath = self:TooltipToSourceTypeIcon(speciesId)

            local function openJournalToSpecies()
                if not CollectionsJournal then
                    CollectionsJournal_LoadUI()
                end
                SetCollectionsJournalShown(true, COLLECTIONS_JOURNAL_TAB_INDEX_PETS)
                PetJournal_UpdateAll()
                PetJournal_SelectSpecies(PetJournal, speciesId)
                if RematchFrame and RematchFrame.PetsPanel.Top.SearchBox then
                    RematchFrame.PetsPanel.Top.SearchBox:SetText('"' .. speciesName .. '"')
                    RematchFrame.PetsPanel.Top.SearchBox:OnTextChanged('"' .. speciesName .. '"')
                elseif PetJournalSearchBox then
                    PetJournalSearchBox:SetText('"' .. speciesName .. '"')
                end
            end

            local row = AceGUI:Create("SimpleGroup")
            row:SetLayout("Flow")
            local speciesIcon = AceGUI:Create("Icon")
            speciesIcon:SetImage(speciesIconPath)
            speciesIcon:SetImageSize(16, 16)
            speciesIcon:SetHeight(18)
            speciesIcon:SetWidth(18)
            speciesIcon:SetCallback("OnClick", openJournalToSpecies)
            local sourceTypeIcon = AceGUI:Create("Icon")
            sourceTypeIcon:SetImage(sourceTypeIconPath)
            sourceTypeIcon:SetImageSize(16, 16)
            sourceTypeIcon:SetHeight(18)
            sourceTypeIcon:SetWidth(18)
            sourceTypeIcon:SetCallback("OnClick", openJournalToSpecies)
            local label = AceGUI:Create("InteractiveLabel")
            label:SetText(speciesName)
            label:SetCallback("OnClick", openJournalToSpecies)
            label:SetFont(GameFontNormal:GetFont())
            row:AddChild(speciesIcon)
            row:AddChild(sourceTypeIcon)
            row:AddChild(label)
            self.content:AddChild(row)
        end
        local heading = AceGUI:Create("Heading")
        heading:SetText(string.format(L["Collected"], collectedSpeciesCount, totalSpeciesCount))
        heading:SetRelativeWidth(1)
        self.content:AddChild(heading)
    end
end

function GoalTrackerModule:RegisterEventHandlers()
    self:RegisterMessage(_BattlePetCompletionist.Events.ZONE_CHANGE, "UpdateWindow")
    PetJournalProfiler.RegisterCallback(self, "PetListUpdated", "UpdateWindow")
end

function GoalTrackerModule:OnInitialize()
    self:RegisterEventHandlers()
    self:InitializeWindow()
end

function GoalTrackerModule:InitializeWindow()
    if InCombatLockdown() then
        return
    end

    local profile = DBModule:GetProfile()
    if profile.goalTrackerOpen then
        self:CreateWindow()
        self:UpdateWindow()
    end
end

function GoalTrackerModule:ToggleWindow()
    if InCombatLockdown() then
        return
    end

    local profile = DBModule:GetProfile()
    local window = self.window
    if not window then
        window = self:CreateWindow()
    elseif window.frame:IsShown() then
        window:Hide()
    else
        window:Show()
    end
    local isShown = window.frame:IsShown()
    profile.goalTrackerOpen = isShown
    if isShown then
        self:UpdateWindow()
    end
end

function GoalTrackerModule:CreateWindow()
    if InCombatLockdown() then
        return
    end

    local profile = DBModule:GetProfile()
    if not self.window then
        local window = AceGUI:Create("Window")
        window:SetStatusTable(profile.goalTrackerStatus)
        window.frame:SetFrameStrata("LOW")
        window.frame:Raise()
        window.content:SetFrameStrata("LOW")
        window.content:Raise()
        self.window = window
        window:SetTitle(L["BattlePets Goal Tracker"])
        window:SetLayout("Fill")
        window.frame:SetClampedToScreen(true)
        window.closebutton:SetScript("OnClick", function()
            profile.goalTrackerOpen = false
            window:Hide()
        end)

        local content = AceGUI:Create("SimpleGroup")
        window:AddChild(content)
        self.content = content
    end
    return self.window
end

-- Get the pets in the current zone.
-- The map determination logic may skip some changes to improve CPU usage.
function GoalTrackerModule:GetZonePetData()
    if InCombatLockdown() then
        return {}
    end

    local mapID = ZoneModule:ResolveZone()
    return DataModule:GetPetsInMap(mapID) or {}
end

function GoalTrackerModule:TooltipToSourceTypeIcon(speciesId)
    if InCombatLockdown() then
        return ""
    end

    if issecretvalue and issecretvalue(speciesId) then
        return ""
    end

    local sourceType = DataModule:GetPetSource(speciesId)

    return _BattlePetCompletionist.Constants.PET_SOURCE_ICONS[sourceType] or _BattlePetCompletionist.Constants.PET_SOURCE_ICON_FALLBACK
end
