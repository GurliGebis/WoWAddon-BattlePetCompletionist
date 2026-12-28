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
local PetJournalProfiler = BattlePetCompletionist:NewModule("PetJournalProfiler")
PetJournalProfiler.callbacks = LibStub("CallbackHandler-1.0"):New(PetJournalProfiler)

local MAX_SPECIES_ID = 6000  -- Highest species ID to probe. Raise this if a future patch goes past it.
local cachedSpeciesIDs  -- used in expediting lookups

function PetJournalProfiler:OnInitialize()
    self.pjpets = {
        petIDs = {},        -- Array of owned pet GUIDs
        speciesIDs = {},    -- Array of known species IDs
        petIDSet = {},      -- Fast lookup
        speciesIDSet = {},  -- Fast lookup
        petCounts = {},     -- [petID] = number owned
        speciesCounts = {}, -- [speciesID] = number owned
        loaded = false,
    }
    self.scanScheduled = false
    self.scanPending = false

    self.EventFrame = CreateFrame("Frame")
    self.EventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    self.EventFrame:RegisterEvent("PET_JOURNAL_LIST_UPDATE")
    self.EventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")

    self.EventFrame:SetScript("OnEvent", function(selfFrame, event, ...)
        PetJournalProfiler:OnEvent(event, ...)
    end)
end

function PetJournalProfiler:OnEvent(event, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        PetJournalProfiler:ScheduleScan()
    elseif event == "PET_JOURNAL_LIST_UPDATE" then
        PetJournalProfiler:ScheduleScan()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if self.scanPending then
            self.scanPending = false
            PetJournalProfiler:ScheduleScan()
        end
    end
end

function PetJournalProfiler:ScheduleScan()
    if self.scanScheduled then
        return
    end

    self.scanScheduled = true

    C_Timer.After(0.5, function()
        self.scanScheduled = false

        -- Defer the scan until combat ends (PLAYER_REGEN_ENABLED re-schedules it).
        if InCombatLockdown() then
            self.scanPending = true
            return
        end

        PetJournalProfiler:ScanPets()
    end)
end

local function GetKnownSpeciesIDs()
    if cachedSpeciesIDs then
        return cachedSpeciesIDs
    end

    local speciesIDs = {}

    for speciesID = 1, MAX_SPECIES_ID do
        -- pcall: unused IDs may raise an error instead of returning nil.
        local ok, name, _, _, _, _, _, _, _, _, _, obtainable =
            pcall(C_PetJournal.GetPetInfoBySpeciesID, speciesID)

        if ok and name and obtainable then
            speciesIDs[#speciesIDs + 1] = speciesID
        end
    end

    -- Do not cache an empty result; the data may not be ready yet.
    if #speciesIDs > 0 then
        cachedSpeciesIDs = speciesIDs
    end

    return speciesIDs
end

function PetJournalProfiler:ScanPets()
    if InCombatLockdown() then
        return false
    end

    local pets = self.pjpets
    local ownedPetIDs = C_PetJournal.GetOwnedPetIDs()  -- GetOwnedPetIDs is independent of the visible journal filters.

    if not ownedPetIDs then
        return false
    end

    -- Build fresh results so an incomplete scan cannot destroy the previous valid snapshot.
    local newPetIDs = {}
    local newSpeciesIDs = {}
    local newSpeciesSet = {}
    local newPetCounts = {}
    local newSpeciesCounts = {}

    for _, petID in ipairs(ownedPetIDs) do
        local speciesID = C_PetJournal.GetPetInfoByPetID(petID)

        if speciesID then
            newPetIDs[#newPetIDs + 1] = petID
            newPetCounts[petID] = 1

            newSpeciesCounts[speciesID] = (newSpeciesCounts[speciesID] or 0) + 1
        end
    end

    -- Enumerate the known species, including unowned ones.
    for _, speciesID in ipairs(GetKnownSpeciesIDs()) do
        newSpeciesIDs[#newSpeciesIDs + 1] = speciesID
        newSpeciesSet[speciesID] = true
        newSpeciesCounts[speciesID] = newSpeciesCounts[speciesID] or 0
    end

    -- Owned species are always included, even if not flagged obtainable.
    for speciesID in pairs(newSpeciesCounts) do
        if not newSpeciesSet[speciesID] then
            newSpeciesIDs[#newSpeciesIDs + 1] = speciesID
            newSpeciesSet[speciesID] = true
        end
    end

    -- Commit the snapshot.
    pets.petIDs = newPetIDs
    pets.speciesIDs = newSpeciesIDs
    pets.speciesIDSet = newSpeciesSet
    pets.petCounts = newPetCounts
    pets.speciesCounts = newSpeciesCounts
    pets.loaded = true

    self.callbacks:Fire("PetListUpdated")

    return true
end

function PetJournalProfiler:IteratePetIDs()
    return ipairs(self.pjpets.petIDs)
end

function PetJournalProfiler:IterateSpeciesIDs()
    return ipairs(self.pjpets.speciesIDs)
end

PetJournalProfiler.IteratePetIds = PetJournalProfiler.IteratePetIDs
PetJournalProfiler.IterateSpeciesIds = PetJournalProfiler.IterateSpeciesIDs

function PetJournalProfiler:NumPets()
    return #self.pjpets.petIDs
end

function PetJournalProfiler:NumSpecies()
    return #self.pjpets.speciesIDs
end

function PetJournalProfiler:IsLoaded()
    return self.pjpets.loaded
end

function PetJournalProfiler:GetNumPetsForSpecies(speciesID)
    return self.pjpets.speciesCounts[speciesID] or 0
end

function PetJournalProfiler:GetPetIDs()
    return self.pjpets.petIDs
end

function PetJournalProfiler:GetSpeciesIDs()
    return self.pjpets.speciesIDs
end

local function pjps()
    PetJournalProfiler:DebugReport()
end

SLASH_PETJOURNALPROFILER1 = "/bpcom-pjp"

SlashCmdList["PETJOURNALPROFILER"] = pjps

function PetJournalProfiler:DebugReport()
    print("|cff00ff00===== PetJournalProfiler Diagnostic =====|r")
    print("Loaded:", tostring(self:IsLoaded()))
    print("Owned Pet IDs:", self:NumPets())
    print("Species IDs:", self:NumSpecies())
    print("API Owned Pet IDs:", #C_PetJournal.GetOwnedPetIDs())
    print("|cff00ff00===== End Diagnostic =====|r")
end
