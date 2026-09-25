local secretMana = {}
local secretPercent = {}
local secretAura = {}
local restrictionsEnabled = false
local restrictPlayer = false
local aurasRestricted = false
local addonSendFailures = 0
local raidRosterCount = 0
local now = 100
local chatMessages = {}
local addonMessages = {}
local allFrames = {}

local units = {
  player = {
    firstName = "Ada",
    surname = "Oak",
    classFile = "DRUID",
    level = 20,
    mana = 80,
    maxMana = 100,
    role = "DAMAGER",
    leader = true,
  },
  party1 = {
    firstName = "Ada",
    surname = "Ash",
    classFile = "PRIEST",
    level = 20,
    mana = 20,
    maxMana = 200,
    role = "HEALER",
  },
  party2 = {
    firstName = "Bran",
    surname = "Stone",
    classFile = "WARRIOR",
    level = 20,
    mana = 0,
    maxMana = 0,
    role = "TANK",
  },
}

local function noop() end

local function newFontString()
  local fontString = { shown = false }
  function fontString:SetJustifyH(value) self.justify = value end
  function fontString:SetWidth(value) self.width = value end
  function fontString:SetWordWrap(value) self.wordWrap = value end
  function fontString:SetPoint(...) self.point = { ... } end
  function fontString:ClearAllPoints() self.point = nil end
  function fontString:SetFontObject(value) self.fontObject = value end
  function fontString:SetText(value) self.text = value end
  function fontString:SetTextColor(...) self.color = { ... } end
  function fontString:SetFormattedText(formatString, value)
    if value == secretPercent then
      self.text = "<secret-percent>"
      self.formattedSecret = true
    else
      self.text = string.format(formatString, value)
      self.formattedSecret = false
    end
  end
  function fontString:Show() self.shown = true end
  function fontString:Hide() self.shown = false end
  return fontString
end

local function newFrame(name)
  local frame = {
    name = name,
    shown = true,
    scripts = {},
    events = {},
    fontStrings = {},
    point = { "CENTER", nil, "CENTER", 0, 0 },
  }

  function frame:SetSize(width, height) self.width, self.height = width, height end
  function frame:SetWidth(width) self.width = width end
  function frame:SetHeight(height) self.height = height end
  function frame:SetPoint(...) self.point = { ... } end
  function frame:GetPoint() return table.unpack(self.point) end
  function frame:ClearAllPoints() self.point = {} end
  function frame:SetScale(value) self.scale = value end
  function frame:SetFrameStrata(value) self.strata = value end
  function frame:SetMovable(value) self.movable = value end
  function frame:EnableMouse(value) self.mouseEnabled = value end
  function frame:RegisterForDrag(...) self.dragButtons = { ... } end
  function frame:SetClampedToScreen(value) self.clamped = value end
  function frame:SetBackdrop(value) self.backdrop = value end
  function frame:SetBackdropColor(...) self.backdropColor = { ... } end
  function frame:SetBackdropBorderColor(...) self.backdropBorderColor = { ... } end
  function frame:SetScript(scriptName, callback) self.scripts[scriptName] = callback end
  function frame:HookScript(scriptName, callback) self.scripts[scriptName] = callback end
  function frame:RegisterEvent(eventName) self.events[eventName] = true return true end
  function frame:Show() self.shown = true end
  function frame:Hide() self.shown = false end
  function frame:IsShown() return self.shown end
  function frame:StartMoving() self.moving = true end
  function frame:StopMovingOrSizing() self.moving = false end
  function frame:SetText(value) self.text = value end
  function frame:SetEnabled(value) self.enabled = value end
  function frame:CreateFontString()
    local fontString = newFontString()
    self.fontStrings[#self.fontStrings + 1] = fontString
    return fontString
  end

  if name then
    _G[name] = frame
  end
  allFrames[#allFrames + 1] = frame
  return frame
end

function CreateFrame(_, name) return newFrame(name) end
UIParent = newFrame("UIParent")
BackdropTemplateMixin = {}
DEFAULT_CHAT_FRAME = { AddMessage = noop }
SlashCmdList = {}
RAID_CLASS_COLORS = {
  DRUID = { r = 1, g = 0.49, b = 0.04 },
  PRIEST = { r = 1, g = 1, b = 1 },
  WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
}
Enum = { PowerType = { Mana = 0 } }
Constants = {
  CharacterNameSeparatorConsts = {
    CHARACTERNAME_SURNAME_SEPARATOR = "-",
  },
}

function wipe(tbl)
  for key in pairs(tbl) do tbl[key] = nil end
end

function canaccessvalue(value)
  return value ~= secretMana and value ~= secretPercent and value ~= secretAura
end

function canaccesstable(value)
  return value ~= secretMana and value ~= secretPercent and value ~= secretAura
end

function GetTime() return now end
function UnitExists(unit)
  local raidIndex = unit:match("^raid(%d+)$")
  if raidIndex then
    return tonumber(raidIndex) <= raidRosterCount and units[unit] ~= nil
  end
  return units[unit] ~= nil
end
function UnitName(unit)
  local data = units[unit]
  return data and data.firstName, data and data.surname
end
function UnitClass(unit)
  local data = units[unit]
  return data and data.classFile, data and data.classFile
end
function UnitLevel(unit) return units[unit].level end
function UnitIsConnected(unit) return units[unit].connected ~= false end
function UnitIsDeadOrGhost(unit) return units[unit].dead == true end
function UnitIsGroupLeader(unit) return units[unit].leader == true end
function UnitGroupRolesAssigned(unit) return units[unit].role or "NONE" end
function UnitInRaid() return raidRosterCount > 0 and 1 or nil end
function UnitHasPowerType(unit) return units[unit].maxMana > 0 end
function UnitPowerMax(unit)
  if restrictionsEnabled and (unit ~= "player" or restrictPlayer) then return secretMana end
  return units[unit].maxMana
end
function UnitPower(unit)
  if restrictionsEnabled and (unit ~= "player" or restrictPlayer) then return secretMana end
  return units[unit].mana
end
function UnitPowerPercent(unit)
  if restrictionsEnabled and (unit ~= "player" or restrictPlayer) then return secretPercent end
  local data = units[unit]
  return data.maxMana > 0 and (data.mana / data.maxMana) * 100 or 0
end

C_Spell = {
  GetSpellInfo = function(spellId)
    return { name = spellId == 29166 and "Innervate" or ("Spell" .. spellId), iconID = 136048 }
  end,
  GetSpellLevelLearned = function(spellId)
    return spellId == 29166 and 40 or 1
  end,
}

C_UnitAuras = {
  GetBuffDataByIndex = function()
    if aurasRestricted then return secretAura end
    return nil
  end,
}

C_ChatInfo = {
  InChatMessagingLockdown = function() return false end,
  AreOutgoingAddonChatMessagesRestricted = function() return false end,
  RegisterAddonMessagePrefix = function() return 0 end,
  SendAddonMessage = function(prefix, message, channel)
    if addonSendFailures > 0 then
      addonSendFailures = addonSendFailures - 1
      return 3
    end
    addonMessages[#addonMessages + 1] = { prefix = prefix, message = message, channel = channel }
    return 0
  end,
  SendChatMessage = function(message, channel)
    chatMessages[#chatMessages + 1] = { message = message, channel = channel }
  end,
}

local chunk = assert(loadfile("RaidManaForever.lua"))
chunk("RaidManaForever")

local eventFrame
for _, frame in ipairs(allFrames) do
  if frame.events.ADDON_LOADED then
    eventFrame = frame
    break
  end
end
assert(eventFrame, "event frame was not created")

local onEvent = assert(eventFrame.scripts.OnEvent, "event handler was not registered")
local onUpdate = assert(eventFrame.scripts.OnUpdate, "background update driver was not registered")
onEvent(eventFrame, "ADDON_LOADED", "RaidManaForever")
assert(type(RaidManaForeverDB) == "table", "SavedVariables table was not initialized")
assert(type(SlashCmdList.RAIDMANAFOREVER) == "function", "slash command was not registered")

local mainFrame = assert(RaidManaForeverFrame, "main frame was not created")
onEvent(eventFrame, "PLAYER_ENTERING_WORLD")
onUpdate(eventFrame, 0.3)

assert(mainFrame.fontStrings[1].text == "Average Mana (All): 33.3%", "weighted average is incorrect")
local renderedText = {}
for _, fontString in ipairs(mainFrame.fontStrings) do
  if fontString.shown and fontString.text then renderedText[#renderedText + 1] = fontString.text end
end
local combined = table.concat(renderedText, "\n")
assert(combined:find("Ada%-Ash"), "surname-aware priest identity was not rendered")
assert(combined:find("Ada%-Oak"), "surname-aware druid identity was not rendered")
assert(not combined:find("RDY", 1, true), "a level-20 druid was incorrectly marked Innervate-ready")

units.party1.mana = 5
onEvent(eventFrame, "UNIT_POWER_UPDATE", "party1", "MANA")
onUpdate(eventFrame, 0.3)
assert(#chatMessages >= 2, "healer threshold alerts did not fire in readable state")
assert(not chatMessages[#chatMessages].message:find("Innervate", 1, true), "low-level druid was suggested for Innervate")

raidRosterCount = 40
for index = 1, 40 do
  units["raid" .. index] = {
    firstName = string.format("Raider%02d", index),
    surname = "Forever",
    classFile = "MAGE",
    level = 20,
    mana = 100,
    maxMana = 100,
    role = "DAMAGER",
    leader = index == 1,
  }
  RaidManaForeverDB.roleOverrides[string.format("raider%02d-forever", index)] = "HEALER"
end
for index = 1, 100 do
  RaidManaForeverDB.roleOverrides[string.format("stale%03d-not-in-current-group", index)] = "HEALER"
end
addonMessages = {}
addonSendFailures = 1
mainFrame:Hide()
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
for _ = 1, 30 do
  now = now + 1.2
  onUpdate(eventFrame, 1.2)
end
mainFrame:Show()
local syncChunks = 0
local syncMessages = {}
for _, sent in ipairs(addonMessages) do
  assert(#sent.message <= 255, "addon message exceeded the 255-byte limit")
  if sent.message:sub(1, 9) == "OVR_SYNC:" then
    syncChunks = syncChunks + 1
    syncMessages[#syncMessages + 1] = sent.message
  end
end
assert(syncChunks > 1, "large override snapshot was not chunked")
assert(syncChunks <= 20, "current-roster snapshot exceeded the receiver chunk limit")
assert(addonSendFailures == 0, "throttled addon message was not retried")
assert(#addonMessages > 0, "hidden main frame stopped the background message driver")

wipe(RaidManaForeverDB.roleOverrides)
for index = #syncMessages, 1, -1 do
  onEvent(eventFrame, "CHAT_MSG_ADDON", "RMFOREVER1", syncMessages[index], "RAID", "Raider01-Forever")
end
assert(RaidManaForeverDB.roleOverrides["raider01-forever"] == "HEALER", "out-of-order sync did not restore first override")
assert(RaidManaForeverDB.roleOverrides["raider40-forever"] == "HEALER", "out-of-order sync did not restore last override")
assert(RaidManaForeverDB.roleOverrides["stale001-not-in-current-group"] == nil, "stale override leaked into current-roster snapshot")

raidRosterCount = 0
units.player.level = 40
aurasRestricted = true
now = now + 60
units.party1.mana = 100
onEvent(eventFrame, "UNIT_AURA", "player")
onUpdate(eventFrame, 0.3)
units.party1.mana = 5
onEvent(eventFrame, "UNIT_POWER_UPDATE", "party1", "MANA")
onUpdate(eventFrame, 0.3)
renderedText = {}
for _, fontString in ipairs(mainFrame.fontStrings) do
  if fontString.shown and fontString.text then renderedText[#renderedText + 1] = fontString.text end
end
combined = table.concat(renderedText, "\n")
assert(not combined:find("RDY", 1, true), "aura-restricted druid was marked Innervate-ready")
assert(not chatMessages[#chatMessages].message:find("Innervate", 1, true), "aura-restricted druid was suggested for Innervate")

restrictionsEnabled = true
restrictPlayer = true
onEvent(eventFrame, "ADDON_RESTRICTION_STATE_CHANGED")
onUpdate(eventFrame, 0.3)
assert(mainFrame.fontStrings[1].text == "Mana (All): analysis restricted", "restricted header was not shown")
local formattedSecret = false
for _, fontString in ipairs(mainFrame.fontStrings) do
  if fontString.formattedSecret then formattedSecret = true break end
end
assert(formattedSecret, "secret mana percent was not passed to the protected UI sink")

raidRosterCount = 12
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
local roleFrame = assert(RaidManaForeverRoleFrame, "role override frame was not created")
roleFrame:Show()
roleFrame.scripts.OnShow()
local pageText
for _, fontString in ipairs(roleFrame.fontStrings) do
  if fontString.text and fontString.text:find("Page", 1, true) then pageText = fontString end
end
assert(pageText and pageText.text == "Page 1 / 2", "role override pagination did not detect the second page: " .. tostring(pageText and pageText.text))
local nextButton
for _, frame in ipairs(allFrames) do
  if frame.text == "Next" then nextButton = frame break end
end
assert(nextButton and nextButton.scripts.OnClick, "role override next button was not created")
nextButton.scripts.OnClick()
assert(pageText.text == "Page 2 / 2", "role override next page did not render")

print("RaidManaForever smoke tests passed")
