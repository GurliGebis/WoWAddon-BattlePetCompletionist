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
local DataModule = BattlePetCompletionist:NewModule("DataModule")
local DBModule = BattlePetCompletionist:GetModule("DBModule")
local PetJournalProfiler = BattlePetCompletionist:GetModule("PetJournalProfiler")
--local LibPetJournal = LibStub('LibPetJournal-2.0')

DataModule.PetData = {}
DataModule.HasDataLoaded = false
DataModule.ActivitiesData = {}

function DataModule:RegisterPetData(petData)
    if InCombatLockdown() then
        return
    end

    for mapId, mapPets in pairs(petData) do
        if not self.PetData[mapId] then
            self.PetData[mapId] = {}
        end

        for speciesId, coordinates in pairs(mapPets) do
            self.PetData[mapId][speciesId] = coordinates
        end
    end

    self.HasDataLoaded = true
end

function DataModule:HasAnyDataLoaded()
    if InCombatLockdown() then
        return false
    end

    return self.HasDataLoaded
end

function DataModule:GetActivitiesData()
    return self.ActivitiesData
end

local function DoesPetMatchSourceFilters(speciesId)
    if InCombatLockdown() then
        return false
    end

    if issecretvalue and issecretvalue(speciesId) then
        return false
    end

    local petSource = DataModule:GetPetSource(speciesId)

    if petSource == ZONE then
         -- Workaround for new non-combat battle pets.
         -- This changes their type to Pet Battle, from a filtering point of view.
        petSource = BATTLE_PET_SOURCE_5
    end

    local enabledSources = DBModule:GetMapPinSources()

    for _, v in ipairs(enabledSources) do
        if v == petSource then
            return true
        end
    end

    return false
end

local function GetMapZoneNames(mapId)
    if InCombatLockdown() then
        return {}
    end

    if issecretvalue and issecretvalue(mapId) then
        return {}
    end

    local info = C_Map.GetMapInfo(mapId)

    if issecretvalue and issecretvalue(info) then
        return
    end

    if not info or info.mapType == Enum.UIMapType.Dungeon then
        return nil
    end

    local names = {}
    if info.name then
        names[#names + 1] = info.name:lower()
    end

    local children = C_Map.GetMapChildrenInfo(mapId)

    if issecretvalue and issecretvalue(children) then
        return
    end

    if children then
        for _, child in ipairs(children) do
            if child.name then
                names[#names + 1] = child.name:lower()
            end
        end
    end

    return names
end

local function IsPetInMapZone(speciesId, mapZoneNames)
    if InCombatLockdown() then
        return false
    end

    if issecretvalue and (issecretvalue(speciesId) or issecretvalue(mapZoneNames)) then
        return false
    end

    local petSource = DataModule:GetPetSource(speciesId)

    -- Only filter by source if the pet source is Zone or Pet Battle.
    if petSource ~= BATTLE_PET_SOURCE_5 and petSource ~= ZONE then
        return true
    end

    -- If we couldn't get any zone names for the map, just show the pet.
    -- It is better to show potentially unrelated pets than to hide pets that are actually in the zone.
    if not mapZoneNames then
        return true
    end

    local tooltipSource = select(5, C_PetJournal.GetPetInfoBySpeciesID(speciesId))

    if issecretvalue and issecretvalue(tooltipSource) then
        return true
    end

    -- If no source is defined (which should never happen), just show the pet rather than hiding it by default.
    if not tooltipSource then
        return true
    end

    local lowerSource = tooltipSource:lower()

    for _, zoneName in ipairs(mapZoneNames) do
        if lowerSource:find(zoneName, 1, true) then
            return true
        end
    end

    return false
end

function DataModule:GetPetsInMap(mapId)
    if InCombatLockdown() then
        return
    end

    if issecretvalue and issecretvalue(mapId) then
        return
    end

    local allPets = DataModule.PetData[mapId]
    if not allPets then
        return nil
    end

    local mapZoneNames = GetMapZoneNames(mapId)

    if issecretvalue and issecretvalue(mapZoneNames) then
        return
    end

    local pets = {}

    for speciesId, locations in pairs(allPets) do
        if IsPetInMapZone(speciesId, mapZoneNames) then
            pets[speciesId] = locations
        end
    end

    return pets
end

function DataModule:ShouldPetBeShown(speciesId)
    if InCombatLockdown() then
        return false
    end

    if issecretvalue and issecretvalue(speciesId) then
        return false
    end

    -- Apply source filters first so that later settings can't forget to take them into account
    if not DoesPetMatchSourceFilters(speciesId) then
        return false
    end

    local profile = DBModule:GetProfile()

    if profile.mapPinsToInclude == _BattlePetCompletionist.Enums.MapPinFilter.ALL then
        return true
    end

    if profile.mapPinsToInclude == _BattlePetCompletionist.Enums.MapPinFilter.NONE then
        return false
    end

    if profile.mapPinsToInclude == _BattlePetCompletionist.Enums.MapPinFilter.NAME_FILTER then
        if profile.mapPinsFilter == "" then
            -- Name filter has been selected, but the filter text box is empty
            -- So we just return true for all pets.
            return true
        end

        local petName = C_PetJournal.GetPetInfoBySpeciesID(speciesId)

        if issecretvalue and issecretvalue(petName) then
            return false
        end

        -- Since string.find is case sensitive, we convert everything to lowercase first.
        local loweredTextBoxValue = string.lower(profile.mapPinsFilter)
        local loweredPetName = string.lower(petName)

        return string.find(loweredPetName, loweredTextBoxValue)
    end

    local rareQuality = _BattlePetCompletionist.Constants.PET_QUALITY_RARE
    -- Filter species based on pet journal entries
    local noMatchResult = true
    for _, petId in PetJournalProfiler:IteratePetIDs() do
        local speciesIdFromJournal = C_PetJournal.GetPetInfoByPetID(petId)

        if issecretvalue and issecretvalue(speciesIdFromJournal) then
            return false
        end

        if speciesIdFromJournal == speciesId then
            local numCollected, limit = C_PetJournal.GetNumCollectedInfo(speciesId)

            if issecretvalue and (issecretvalue(numCollected) or issecretvalue(limit)) then
                return false
            end

            local quality = select(5, C_PetJournal.GetPetStats(petId))

            if issecretvalue and issecretvalue(quality) then
                return false
            end

            if profile.mapPinsToInclude == _BattlePetCompletionist.Enums.MapPinFilter.MISSING then
                return numCollected < 1
            end

            if profile.mapPinsToInclude == _BattlePetCompletionist.Enums.MapPinFilter.NOT_RARE then
                if (quality >= rareQuality) then
                    return false
                end
            end

            if profile.mapPinsToInclude == _BattlePetCompletionist.Enums.MapPinFilter.NOT_MAX_COLLECTED then
                return numCollected < limit
            end

            if profile.mapPinsToInclude == _BattlePetCompletionist.Enums.MapPinFilter.NOT_MAX_RARE then
                if numCollected < limit then
                    return true
                end
                -- Since we're at limit, we want to show if any of the pets are less than rare.
                -- We can't determine that until we've gone through all of them.
                if quality < rareQuality then
                    return true
                end
                noMatchResult = false
            end
        end
    end

    return noMatchResult
end

function DataModule:GetOwnedPets(speciesId)
    if InCombatLockdown() then
        return
    end

    if issecretvalue and issecretvalue(speciesId) then
        return
    end

    local ownedPets = {}
    local anyPetsFound = false

    for _, petId in PetJournalProfiler:IteratePetIDs() do
        local speciesIdFromJournal, _, petLevel = C_PetJournal.GetPetInfoByPetID(petId)

        if issecretvalue and issecretvalue(petId) then
            return nil
        end

        if speciesIdFromJournal == speciesId then
            local quality = select(5, C_PetJournal.GetPetStats(petId))

            if issecretvalue and issecretvalue(speciesIdFromJournal) then
                return nil
            end

            table.insert(ownedPets, { petLevel, quality })
            anyPetsFound = true
        end
    end

    if anyPetsFound then
        return ownedPets
    else
        return nil
    end
end

function DataModule:GetEnemyPetsInBattle()
    if InCombatLockdown() then
        return {}, {}
    end

    local numberOfEnemyPets = C_PetBattles.GetNumPets(Enum.BattlePetOwner.Enemy)

    if issecretvalue and issecretvalue(numberOfEnemyPets) then
        return {}, {}
    end

    local foundNotOwnedPets = {}
    local foundOwnedPets = {}

    for i = 1, numberOfEnemyPets do
        local speciesId = C_PetBattles.GetPetSpeciesID(Enum.BattlePetOwner.Enemy, i)

        if issecretvalue and issecretvalue(speciesId) then
            return 0, 0
        end

        local breedQuality = C_PetBattles.GetBreedQuality(Enum.BattlePetOwner.Enemy, i)

        if issecretvalue and issecretvalue(breedQuality) then
            return 0, 0
        end

        local obtainable = select(11, C_PetJournal.GetPetInfoBySpeciesID(speciesId));

        if issecretvalue and issecretvalue(obtainable) then
            return 0, 0
        end

        -- In 11.0.0, Blizzard changed the C_PetBattles.GetBreedQuality to be indexed from 0.
        -- However, all other functions related to pet quality is still indexed from 1.
        -- So until everything is changed, we just add 1 to the result.
        breedQuality = breedQuality + 1

        if obtainable then
            local ownedPets = DataModule:GetOwnedPets(speciesId)

            if (ownedPets == nil) then
                table.insert(foundNotOwnedPets, { speciesId, breedQuality })
            else
                table.insert(foundOwnedPets, { speciesId, breedQuality })
            end
        end
    end

    return foundNotOwnedPets, foundOwnedPets
end

function DataModule:CanWeCapturePets()
    if InCombatLockdown() then
        return false
    end

    local isNpcControlled = C_PetBattles.IsPlayerNPC(Enum.BattlePetOwner.Enemy)

    if issecretvalue and issecretvalue(isNpcControlled) then
        return false
    end

    if isNpcControlled == false then
        -- It is a PvP pet battle, you cannot capture pets here.
        return false
    end

    local isWildBattle = C_PetBattles.IsWildBattle()

    if issecretvalue and issecretvalue(isWildBattle) then
        return false
    end

    if isWildBattle == false then
        -- It is a quest or something else like that - you cannot capture pets here.
        return false
    end

    local numberOfEnemyPets = C_PetBattles.GetNumPets(Enum.BattlePetOwner.Enemy)

    if issecretvalue and issecretvalue(numberOfEnemyPets) then
        return false
    end

    for i = 1, numberOfEnemyPets do
        local speciesId = C_PetBattles.GetPetSpeciesID(Enum.BattlePetOwner.Enemy, i)

        if issecretvalue and issecretvalue(speciesId) then
            return false
        end

        local obtainable = select(11, C_PetJournal.GetPetInfoBySpeciesID(speciesId))

        if issecretvalue and issecretvalue(obtainable) then
            return false
        end

        -- We can end here, but without any captureable pets, so if we see at least one that can be captured, we return true.
        if (obtainable == true) then
            return true
        end
    end

    return false
end

function DataModule:GetPetSource(speciesId)
    if InCombatLockdown() then
        return
    end

    if issecretvalue and issecretvalue(speciesId) then
        return
    end

    local function cleanColorTags(text)
        if not text then return nil end
        return text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    end

    local function extractMainSource(text)
        return (text:match("^%s*(.-):") or text or ""):gsub("^%s+", "")
    end

    local function normalize(str)
        return (str or ""):lower():gsub("%s+", "")
    end

    local function findPetSource(mainSource)
        local normalizedMain = normalize(mainSource)
        for i = 1, C_PetJournal.GetNumPetSources() do
            local filter = _G["BATTLE_PET_SOURCE_"..i]
            local normalizedFilter = normalize(filter)
            if normalizedMain:sub(1, 5) == normalizedFilter:sub(1, 5)
                or normalizedMain:find(normalizedFilter, 1, true)
                or normalizedFilter:find(normalizedMain, 1, true)
            then
                return filter
            end
        end
        return nil
    end

    local tooltipSource = select(5, C_PetJournal.GetPetInfoBySpeciesID(speciesId))

    if issecretvalue and issecretvalue(tooltipSource) then
        return nil
    end

    if not tooltipSource then return nil end

    local cleaned = cleanColorTags(tooltipSource)
    local mainSource = extractMainSource(cleaned)
    return findPetSource(mainSource) or mainSource
end