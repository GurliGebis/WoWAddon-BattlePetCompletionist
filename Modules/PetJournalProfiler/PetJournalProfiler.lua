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

local LibPetJournal = LibStub("LibPetJournal-2.0")

local MAX_SPECIES_ID = 6000  -- Highest species ID to probe. Raise this if a future patch goes past it.
local cachedSpeciesIDs  -- used in expediting lookups

function PetJournalProfiler:OnInitialize()
    self.pjpets = {
        petIDs = {},        -- Array of owned pet GUIDs
        speciesIDs = {},    -- Array of known species IDs
        petIDSet = {},      -- Fast lookup
        speciesIDSet = {},  -- Fast lookup
        petCounts = {},     -- [creatureID] = number owned
        speciesCounts = {}, -- [speciesID] = number owned
        loaded = false,
    }
    self.scanScheduled = false

    self.EventFrame = CreateFrame("Frame")
    self.EventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    self.EventFrame:RegisterEvent("PET_JOURNAL_LIST_UPDATE")

    self.EventFrame:SetScript("OnEvent", function(selfFrame, event, ...)
        PetJournalProfiler:OnEvent(event, ...)
    end)
end

function PetJournalProfiler:OnEvent(event, arg1, ...)
    if event == "PLAYER_ENTERING_WORLD" and arg1 then
        PetJournalProfiler:ScheduleScan()
    elseif event == "PET_JOURNAL_LIST_UPDATE" then
        PetJournalProfiler:ScheduleScan()
    end
end

function PetJournalProfiler:ScheduleScan()
    if InCombatLockdown() then
        return
    end

    if self.scanScheduled then
        return
    end

    self.scanScheduled = true

    C_Timer.After(0.5, function()
        self.scanScheduled = false
        PetJournalProfiler:ScanPets()
    end)
end

local function GetKnownSpeciesIDs()
    -- local cachedSpeciesIDs = self.cachedSpeciesIDs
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

            newSpeciesCounts[speciesID] =
                (newSpeciesCounts[speciesID] or 0) + 1
        end
    end

    -- Enumerate the known species, including unowned ones.
    for _, speciesID in ipairs(GetKnownSpeciesIDs()) do
        local _, _, _, creatureID =
            C_PetJournal.GetPetInfoBySpeciesID(speciesID)

        if creatureID then
            local _, numPets =
                C_PetJournal.GetNumPetsInJournal(creatureID)

            newSpeciesIDs[#newSpeciesIDs + 1] = speciesID
            newSpeciesSet[speciesID] = true
            newSpeciesCounts[speciesID] = numPets or 0
        end
    end

    -- Commit the snapshot.
    pets.petIDs = newPetIDs
    pets.speciesIDs = newSpeciesIDs
    pets.speciesIDSet = newSpeciesSet
    pets.petCounts = newPetCounts
    pets.speciesCounts = newSpeciesCounts
    pets.loaded = true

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

local function pjps(myarg)
    if myarg == "dr2" then
        PetJournalProfiler:DebugReport2()
    elseif myarg == "dr3" then
        PetJournalProfiler:DebugSpeciesCounts()
    else
        PetJournalProfiler:DebugReport()
    end
end

SLASH_PETJOURNALPROFILER1 = "/pjp"

SlashCmdList["PETJOURNALPROFILER"] = pjps

function PetJournalProfiler:DebugReport()
    print("|cff00ff00===== PetJournalProfiler Diagnostic =====|r")

    print("Loaded:", tostring(self:IsLoaded()))
    print("Owned Pet IDs:", self:NumPets())
    print("Species IDs:", self:NumSpecies())

    print("API Owned Pet IDs:", #C_PetJournal.GetOwnedPetIDs())

    print("|cff00ff00===== End Diagnostic =====|r")
end

function PetJournalProfiler:DebugReport2()
    local oldPets = {}
    local oldSpecies = {}

    for _, petID in LibPetJournal:IteratePetIDs() do
        oldPets[petID] = true
    end

    for _, speciesID in LibPetJournal:IterateSpeciesIDs() do
        oldSpecies[speciesID] = true
    end

    local newPets = {}
    local newSpecies = {}

    for _, petID in self:IteratePetIDs() do
        newPets[petID] = true
    end

    for _, speciesID in self:IterateSpeciesIDs() do
        newSpecies[speciesID] = true
    end

    local function CountEntries(tbl)
        local count = 0
        for _ in pairs(tbl) do
            count = count + 1
        end
        return count
    end

    print("|cff00ff00===== PetJournalProfiler Comparison =====|r")

    print("PJP Loaded:", tostring(self:IsLoaded()))

    print("PJP Pet IDs:", CountEntries(newPets))
    print("Lib Pet IDs:", CountEntries(oldPets))

    print("PJP Species IDs:", CountEntries(newSpecies))
    print("Lib Species IDs:", CountEntries(oldSpecies))

    local missingPets = 0
    local extraPets = 0

    for petID in pairs(oldPets) do
        if not newPets[petID] then
            missingPets = missingPets + 1
            print("|cffff0000Missing Pet ID:|r", petID)
        end
    end

    for petID in pairs(newPets) do
        if not oldPets[petID] then
            extraPets = extraPets + 1
            print("|cff00ff00Extra Pet ID:|r", petID)
        end
    end

    print("Missing Pet IDs:", missingPets)
    print("Extra Pet IDs:", extraPets)

    local missingSpecies = 0
    local extraSpecies = 0

    for speciesID in pairs(oldSpecies) do
        if not newSpecies[speciesID] then
            missingSpecies = missingSpecies + 1
            print("|cffff0000Missing Species:|r", speciesID)
        end
    end

    for speciesID in pairs(newSpecies) do
        if not oldSpecies[speciesID] then
            extraSpecies = extraSpecies + 1
            print("|cff00ff00Extra Species:|r", speciesID)
        end
    end

    print("Missing Species:", missingSpecies)
    print("Extra Species:", extraSpecies)

    print("|cff00ff00===== End Comparison =====|r")
end

function PetJournalProfiler:DebugSpeciesCounts()

    -- 1. LibPetJournal
    local libSpecies = {}

    for _, speciesID in LibPetJournal:IterateSpeciesIDs() do
        libSpecies[speciesID] = true
    end

    -- 2. PetJournalProfiler
    local pjpSpecies = {}

    for _, speciesID in self:IterateSpeciesIDs() do
        pjpSpecies[speciesID] = true
    end

    -- Count unique entries
    local function CountEntries(tbl)
        local count = 0

        for _ in pairs(tbl) do
            count = count + 1
        end

        return count
    end

    print("|cff00ff00===== Species Count Comparison =====|r")

    print("LibPetJournal:", CountEntries(libSpecies))
    print("PetJournalProfiler:", CountEntries(pjpSpecies))

    print("|cff00ff00===== End Comparison =====|r")
end