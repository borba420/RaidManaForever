local secretMana = {}
local secretFraction = {}
local secretPercent = {}
local restrictionsEnabled = false
local restrictPlayer = false
local aurasRestricted = false
local auraIndexRestricted = false
local auraApiFailure = false
local auraApiCalls = 0
local addonSendFailures = 0
local chatLocked = false
local chatSendRejected = false
local outgoingChatRestricted = false
local auraByUnit = {}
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

local function newTexture()
  local texture = {}
  function texture:SetTexture(value) self.texture = value end
  function texture:SetSize(width, height) self.width, self.height = width, height end
  function texture:SetPoint(...) self.point = { ... } end
  function texture:SetTexCoord(...) self.texCoord = { ... } end
  return texture
end

local function newFontString()
  local fontString = { shown = false }
  function fontString:SetJustifyH(value) self.justify = value end
  function fontString:SetWidth(value) self.width = value end
  function fontString:SetHeight(value) self.height = value end
  function fontString:SetJustifyV(value) self.justifyV = value end
  function fontString:SetWordWrap(value) self.wordWrap = value end
  function fontString:SetPoint(...) self.point = { ... } end
  function fontString:ClearAllPoints() self.point = nil end
  function fontString:SetFontObject(value) self.fontObject = value end
  function fontString:SetText(value) self.text = value end
  function fontString:SetTextColor(...) self.color = { ... } end
  function fontString:SetFormattedText(formatString, value)
    if value == secretPercent then
      self.text = "100.0%"
      self.formattedSecret = true
      self.formattedScaled = true
    elseif value == secretFraction then
      self.text = "1.0%"
      self.formattedSecret = true
      self.formattedScaled = false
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
  function frame:SetFrameLevel(value) self.frameLevel = value end
  function frame:GetFrameLevel() return self.frameLevel or 1 end
  function frame:SetMovable(value) self.movable = value end
  function frame:EnableMouse(value) self.mouseEnabled = value end
  function frame:RegisterForDrag(...) self.dragButtons = { ... } end
  function frame:RegisterForClicks(...) self.clickButtons = { ... } end
  function frame:SetClampedToScreen(value) self.clamped = value end
  function frame:SetBackdrop(value) self.backdrop = value end
  function frame:SetBackdropColor(...) self.backdropColor = { ... } end
  function frame:SetBackdropBorderColor(...) self.backdropBorderColor = { ... } end
  function frame:SetScript(scriptName, callback) self.scripts[scriptName] = callback end
  function frame:HookScript(scriptName, callback) self.scripts[scriptName] = callback end
  function frame:RegisterEvent(eventName) self.events[eventName] = true return true end
  function frame:Show() self.shown = true end
  function frame:Hide() self.shown = false end
  function frame:SetShown(value) self.shown = value end
  function frame:IsShown() return self.shown end
  function frame:StartMoving() self.moving = true end
  function frame:StopMovingOrSizing() self.moving = false end
  function frame:SetText(value) self.text = value end
  function frame:SetEnabled(value) self.enabled = value end
  function frame:SetHighlightTexture(value) self.highlightTexture = value end
  function frame:GetCenter() return 100, 100 end
  function frame:GetEffectiveScale() return 1 end
  function frame:CreateFontString()
    local fontString = newFontString()
    self.fontStrings[#self.fontStrings + 1] = fontString
    return fontString
  end
  function frame:CreateTexture()
    local texture = newTexture()
    self.textures = self.textures or {}
    self.textures[#self.textures + 1] = texture
    return texture
  end

  if name then
    _G[name] = frame
  end
  allFrames[#allFrames + 1] = frame
  return frame
end

function CreateFrame(_, name, parent)
  local frame = newFrame(name)
  frame.parent = parent
  return frame
end
UIParent = newFrame("UIParent")
Minimap = newFrame("Minimap")
BackdropTemplateMixin = {}
DEFAULT_CHAT_FRAME = { AddMessage = noop }
SlashCmdList = {}
RAID_CLASS_COLORS = {
  DRUID = { r = 1, g = 0.49, b = 0.04 },
  PRIEST = { r = 1, g = 1, b = 1 },
  WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
}
Enum = { PowerType = { Mana = 0 }, LuaCurveType = { Linear = 0 } }
CurveConstants = { ScaleTo100 = {} }
Constants = {
  CharacterNameSeparatorConsts = {
    CHARACTERNAME_SURNAME_SEPARATOR = "-",
  },
}

function wipe(tbl)
  for key in pairs(tbl) do tbl[key] = nil end
end

function canaccessvalue(value)
  return value ~= secretMana and value ~= secretFraction and value ~= secretPercent
end

function canaccesstable(value)
  return value ~= secretMana and value ~= secretFraction and value ~= secretPercent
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
function UnitPowerPercent(unit, _, _, curve)
  if restrictionsEnabled and (unit ~= "player" or restrictPlayer) then
    return curve == CurveConstants.ScaleTo100 and secretPercent or secretFraction
  end
  local data = units[unit]
  local fraction = data.maxMana > 0 and data.mana / data.maxMana or 0
  return curve == CurveConstants.ScaleTo100 and fraction * 100 or fraction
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
  GetBuffDataByIndex = function(unit, index)
    auraApiCalls = auraApiCalls + 1
    if aurasRestricted or auraIndexRestricted or auraApiFailure then
      error("GetBuffDataByIndex(): Auras cannot be accessed when secret while tainted by 'RaidManaForever'")
    end
    return index == 1 and auraByUnit[unit] or nil
  end,
}

C_Secrets = {
  ShouldAurasBeSecret = function() return aurasRestricted end,
  ShouldUnitAuraIndexBeSecret = function() return auraIndexRestricted end,
}

C_ChatInfo = {
  InChatMessagingLockdown = function() return chatLocked end,
  AreOutgoingAddonChatMessagesRestricted = function() return outgoingChatRestricted end,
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
    if chatSendRejected then error("Chat send rejected") end
    chatMessages[#chatMessages + 1] = { message = message, channel = channel, sentAt = now }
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
assert(mainFrame.width == 300, "main frame width was not expanded for Forever names")
assert(mainFrame.fontStrings[2].width == 216 and mainFrame.fontStrings[3].width == 64, "name and value columns are not isolated")
assert(mainFrame.fontStrings[2].wordWrap == false and mainFrame.fontStrings[3].wordWrap == false, "row columns can wrap and overlap")
local minimapButton = assert(RaidManaForeverMinimapButton, "dependency-free minimap button was not created")
local optionsFrame = assert(RaidManaForeverOptionsFrame, "options frame was not created")
assert(optionsFrame.width == 640 and optionsFrame.height == 636, "settings window geometry is incorrect")
for _, category in ipairs({ "Display", "Alerts", "Roles", "Minimap" }) do
  local panel = assert(_G["RaidManaForeverSettings" .. category], "missing settings category: " .. category)
  assert(panel.parent == optionsFrame and panel.width == 294, "settings categories are not consistently aligned")
  local x, y = panel.point[4], -panel.point[5]
  assert(x >= 16 and x + panel.width <= 624 and y >= 64 and y + panel.height <= 504, "settings category exceeds its content area")
end
for _, frame in ipairs(allFrames) do
  if frame.name and frame.name:find("RaidManaForeverSetting_", 1, true) then
    assert(frame.width == 124 and frame.height == 24, "settings controls use inconsistent sizes")
    local y = -frame.point[5]
    assert(y >= 44 and y + frame.height <= frame.parent.height - 12, "settings button overlaps its section boundary")
  end
end
minimapButton.scripts.OnClick(minimapButton, "RightButton")
assert(optionsFrame:IsShown(), "right-clicking the minimap button did not open options")
minimapButton.scripts.OnClick(minimapButton, "RightButton")
assert(not optionsFrame:IsShown(), "right-clicking the minimap button did not close options")
RaidManaForever_OnAddonCompartmentClick("RaidManaForever", "LeftButton")
assert(optionsFrame:IsShown(), "AddOn Compartment callback did not open options")
RaidManaForever_OnAddonCompartmentClick("RaidManaForever", "LeftButton")
assert(not optionsFrame:IsShown(), "AddOn Compartment callback did not close options")
local wasMainShown = mainFrame:IsShown()
minimapButton.scripts.OnClick(minimapButton, "LeftButton")
assert(mainFrame:IsShown() ~= wasMainShown, "left-clicking the minimap button did not toggle the main frame")
minimapButton.scripts.OnClick(minimapButton, "LeftButton")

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
assert(#chatMessages == 0, "healer alerts overlapped instead of waiting for the message queue")
now = now + 0.9
onUpdate(eventFrame, 0.9)
assert(#chatMessages == 1, "first queued healer alert was not sent in order")
now = now + 0.2
onUpdate(eventFrame, 0.2)
assert(#chatMessages == 1, "healer alerts were sent without spacing")
now = now + 1.3
onUpdate(eventFrame, 1.3)
assert(#chatMessages == 2, "second queued healer alert was not sent in order")
assert(not chatMessages[#chatMessages].message:find("Innervate", 1, true), "low-level druid was suggested for Innervate")

local sentAlertCount = #chatMessages
units.party1.mana = 200
onEvent(eventFrame, "UNIT_POWER_UPDATE", "party1", "MANA")
onUpdate(eventFrame, 0.3)
units.party1.mana = 5
onEvent(eventFrame, "UNIT_POWER_UPDATE", "party1", "MANA")
onUpdate(eventFrame, 0.3)
SlashCmdList.RAIDMANAFOREVER("alerts off")
now = now + 1.5
onUpdate(eventFrame, 1.5)
assert(#chatMessages == sentAlertCount, "queued healer alert was sent after alerts were disabled")
SlashCmdList.RAIDMANAFOREVER("alerts on")

local roleFrame = assert(RaidManaForeverRoleFrame, "role override frame was not created")
assert(roleFrame.width == 340, "role window is too narrow for full Forever names")
roleFrame:Show()
roleFrame.scripts.OnShow()
local priestRoleButton
for _, frame in ipairs(allFrames) do
  if frame.text and frame.text:find("Ada%-Ash") then priestRoleButton = frame break end
end
assert(priestRoleButton and priestRoleButton.text:find("AUTO:HEALER", 1, true), "automatic healer role was not shown")
priestRoleButton.scripts.OnClick(priestRoleButton)
assert(priestRoleButton.text:find("[HEALER]", 1, true), "role cycle did not set HEALER")
priestRoleButton.scripts.OnClick(priestRoleButton)
assert(priestRoleButton.text:find("[TANK]", 1, true), "role cycle did not set TANK")
SlashCmdList.RAIDMANAFOREVER("set Ada-Ash dps")
SlashCmdList.RAIDMANAFOREVER("view healers")
onUpdate(eventFrame, 0.3)
renderedText = {}
for _, fontString in ipairs(mainFrame.fontStrings) do
  if fontString.shown and fontString.text then renderedText[#renderedText + 1] = fontString.text end
end
combined = table.concat(renderedText, "\n")
assert(not combined:find("Ada%-Ash"), "DAMAGER override remained in the healers view")
SlashCmdList.RAIDMANAFOREVER("set Ada-Ash healer")
onUpdate(eventFrame, 0.3)
renderedText = {}
for _, fontString in ipairs(mainFrame.fontStrings) do
  if fontString.shown and fontString.text then renderedText[#renderedText + 1] = fontString.text end
end
combined = table.concat(renderedText, "\n")
assert(combined:find("Ada%-Ash"), "HEALER override did not enter the healers view")
SlashCmdList.RAIDMANAFOREVER("set Ada-Oak tank")
SlashCmdList.RAIDMANAFOREVER("view all")
onUpdate(eventFrame, 0.3)
renderedText = {}
for _, fontString in ipairs(mainFrame.fontStrings) do
  if fontString.shown and fontString.text then renderedText[#renderedText + 1] = fontString.text end
end
combined = table.concat(renderedText, "\n")
assert(combined:find("0:19:22:41", 1, true), "TANK override did not render the tank role icon")
SlashCmdList.RAIDMANAFOREVER("clear")
onUpdate(eventFrame, 0.3)

local function tick(seconds)
  now = now + seconds
  onUpdate(eventFrame, seconds)
end
local function resetAlertScenario()
  SlashCmdList.RAIDMANAFOREVER("alerts off")
  units.party1.mana = 200
  tick(60)
  SlashCmdList.RAIDMANAFOREVER("alerts on")
  chatMessages = {}
end

-- A leader change at an unchanged low mana value must not lose the alert.
resetAlertScenario()
units.player.leader = false
units.party1.mana = 40
tick(0.3)
tick(1.5)
assert(#chatMessages == 0, "non-leader sent a leader-only alert")
units.player.leader = true
tick(0.3)
tick(1.5)
assert(#chatMessages == 1, "alert was lost after sender eligibility changed at steady low mana")

-- Alerts scan all healers even when a druid is hidden by the display's form filter.
resetAlertScenario()
local originalClass = units.party1.classFile
units.party1.classFile = "DRUID"
auraByUnit.party1 = { name = "Cat Form", spellId = 768 }
units.party1.mana = 40
tick(0.3)
tick(1.5)
assert(#chatMessages == 1, "display filtering suppressed the independent healer alert scan")
auraByUnit.party1 = nil
units.party1.classFile = originalClass

resetAlertScenario()
chatLocked = true
units.party1.mana = 40
tick(0.3)
tick(12)
assert(#chatMessages == 0, "chat lockdown was ignored")
chatLocked = false
tick(0.3)
tick(1.5)
tick(1.5)
assert(#chatMessages == 1, "alert did not recover from chat lockdown without a new threshold crossing")

resetAlertScenario()
chatSendRejected = true
units.party1.mana = 40
tick(0.3)
tick(1.5)
assert(#chatMessages == 0, "rejected chat send incorrectly counted as success")
chatSendRejected = false
tick(1.5)
assert(#chatMessages == 1, "rejected alert was not retried")

resetAlertScenario()
units.player.level = 40
units.party1.mana = 5
tick(0.3)
aurasRestricted = true
tick(1.5)
assert(#chatMessages == 1 and not chatMessages[1].message:find("Innervate", 1, true), "queued alert retained an Innervate recommendation after aura restrictions activated")
aurasRestricted = false
units.player.level = 20

-- Settings can explain disabled, restricted, and ready states without reading secrets.
optionsFrame:Show()
optionsFrame.scripts.OnShow()
local statusText = optionsFrame.fontStrings[4]
assert(statusText and statusText.text:find("Ready", 1, true), "ready alert status was not displayed")
SlashCmdList.RAIDMANAFOREVER("alerts off")
assert(statusText.text:find("OFF", 1, true), "disabled alerts were not explained")
SlashCmdList.RAIDMANAFOREVER("alerts on")
outgoingChatRestricted = true
tick(0.3)
assert(statusText.text:find("realm restricts", 1, true), "realm chat restrictions were not explained")
outgoingChatRestricted = false
local testButton = RaidManaForeverSetting_test
local testCount = #chatMessages
testButton.scripts.OnClick()
assert(#chatMessages == testCount + 1, "settings test message was not submitted")
assert(chatMessages[#chatMessages].message:find("Test message", 1, true), "settings test consumed healer data")
optionsFrame:Hide()
resetAlertScenario()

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
auraApiCalls = 0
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
tick(1.5)
assert(#chatMessages > 0 and not chatMessages[#chatMessages].message:find("Innervate", 1, true), "aura-restricted druid was suggested for Innervate")
assert(auraApiCalls == 0, "restricted aura API was called before checking C_Secrets")

aurasRestricted = false
auraIndexRestricted = true
onEvent(eventFrame, "UNIT_AURA", "party1")
tick(0.3)
assert(auraApiCalls == 0, "unit-index secrecy was ignored when global aura secrecy was off")
auraIndexRestricted = false
auraApiFailure = true
onEvent(eventFrame, "UNIT_AURA", "party1")
tick(0.3)
assert(auraApiCalls > 0, "aura call restriction race was not exercised")
auraApiFailure = false
aurasRestricted = true

restrictionsEnabled = true
restrictPlayer = true
onEvent(eventFrame, "ADDON_RESTRICTION_STATE_CHANGED")
onUpdate(eventFrame, 0.3)
assert(mainFrame.fontStrings[1].text == "Mana (All): analysis restricted", "restricted header was not shown")
local formattedSecret = false
local formattedScaled = false
local formattedUnscaled = false
for _, fontString in ipairs(mainFrame.fontStrings) do
  if fontString.formattedSecret then
    formattedSecret = true
    if fontString.formattedScaled then
      formattedScaled = true
    else
      formattedUnscaled = true
    end
  end
end
assert(formattedSecret, "secret mana percent was not passed to the protected UI sink")
assert(formattedScaled and not formattedUnscaled, "secret mana fraction was not scaled from 0-1 to 0-100")

raidRosterCount = 12
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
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
