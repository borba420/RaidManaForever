local secretMana = {}
local secretFraction = {}
local secretPercent = {}
local secretDisplayPercent = 100
local restrictionsEnabled = false
local restrictPlayer = false
local percentValuesReadable = false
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
local instanceGroup = false
local now = 100
local wallNow = 1700000000
local chatMessages = {}
local addonMessages = {}
local allFrames = {}
local chatDrafts = {}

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
  function fontString:SetText(value) self.text = value; self.textWrites = (self.textWrites or 0) + 1 end
  function fontString:SetTextColor(...) self.color = { ... } end
  function fontString:SetFormattedText(formatString, value)
    if value == secretPercent then
      self.text = string.format("%.1f%%", secretDisplayPercent)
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
  function frame:GetParent() return self.parent end
  function frame:SetParent(parent) self.parent = parent end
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
  function frame:HookScript(scriptName, callback)
    local previous = self.scripts[scriptName]
    self.scripts[scriptName] = function(...)
      if previous then previous(...) end
      callback(...)
    end
  end
  function frame:RegisterEvent(eventName) self.events[eventName] = true return true end
  function frame:Show()
    local wasShown = self.shown
    self.shown = true
    if not wasShown and self.scripts.OnShow then self.scripts.OnShow(self) end
  end
  function frame:Hide()
    local wasShown = self.shown
    self.shown = false
    if wasShown and self.scripts.OnHide then self.scripts.OnHide(self) end
  end
  function frame:SetShown(value) if value then self:Show() else self:Hide() end end
  function frame:IsShown() return self.shown end
  function frame:StartMoving() self.moving = true end
  function frame:StopMovingOrSizing() self.moving = false end
  function frame:SetText(value) self.text = value; self.textWrites = (self.textWrites or 0) + 1 end
  function frame:SetEnabled(value) self.enabled = value end
  function frame:SetHighlightTexture(value) self.highlightTexture = value end
  function frame:GetCenter() return 100, 100 end
  function frame:GetEffectiveScale() return 1 end
  function frame:SetAutoFocus(value) self.autoFocus = value end
  function frame:SetMultiLine(value) self.multiline = value end
  function frame:SetFontObject(value) self.fontObject = value end
  function frame:SetMaxLetters(value) self.maxLetters = value end
  function frame:SetTextInsets(...) self.insets = { ... } end
  function frame:GetText() return self.text or "" end
  function frame:SetFocus() self.focused = true end
  function frame:ClearFocus() self.focused = false end
  function frame:HighlightText() self.highlighted = true end
  function frame:SetCursorPosition(value) self.cursor = value end
  function frame:SetScrollChild(value) self.scrollChild = value end
  function frame:SetVerticalScroll(value) self.scrollOffset = value end
  function frame:GetVerticalScroll() return self.scrollOffset or 0 end
  function frame:GetHeight() return self.height end
  function frame:GetWidth() return self.width end
  function frame:IsEnabled() return self.enabled ~= false end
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
UISpecialFrames = {}
ChatFrameUtil = { OpenChat = function(text) chatDrafts[#chatDrafts + 1] = text end }
LE_PARTY_CATEGORY_INSTANCE = 2
RAID_CLASS_COLORS = {
  DRUID = { r = 1, g = 0.49, b = 0.04 },
  PRIEST = { r = 1, g = 1, b = 1 },
  WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
}
Enum = { PowerType = { Mana = 0 }, LuaCurveType = { Linear = 0, Step = 1 } }
CurveConstants = { ScaleTo100 = {} }
local colorCurveFailure = false
function CreateColor(r, g, b, a)
  return { GetRGBA = function() return r, g, b, a end }
end
C_CurveUtil = {
  CreateColorCurve = function()
    return {
      points = {}, isColorCurve = true,
      SetType = function(self, value) self.curveType = value end,
      AddPoint = function(self, x, color) self.points[#self.points + 1] = { x, color } end,
    }
  end,
}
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
function GetServerTime() return wallNow end
function IsInGroup(category)
  if category == LE_PARTY_CATEGORY_INSTANCE then return instanceGroup end
  return raidRosterCount > 0 or units.party1 ~= nil or units.party2 ~= nil
end
function IsInRaid() return raidRosterCount > 0 end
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
  if curve and curve.isColorCurve then
    if colorCurveFailure then error("color curves unavailable on this build") end
    local fraction = secretDisplayPercent / 100
    local color = curve.points[1][2]
    for _, point in ipairs(curve.points) do
      if fraction >= point[1] then color = point[2] end
    end
    return color
  end
  if restrictionsEnabled and not percentValuesReadable and (unit ~= "player" or restrictPlayer) then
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
assert(optionsFrame.width == 640 and optionsFrame.height == 700, "settings window geometry is incorrect")
for _, category in ipairs({ "Display", "Alerts", "Roles", "Minimap" }) do
  local panel = assert(_G["RaidManaForeverSettings" .. category], "missing settings category: " .. category)
  assert(panel.parent == optionsFrame and panel.width == 294, "settings categories are not consistently aligned")
  local x, y = panel.point[4], -panel.point[5]
  assert(x >= 16 and x + panel.width <= 624 and y >= 64 and y + panel.height <= 568, "settings category exceeds its content area")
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
assert(#chatMessages == 1 and chatMessages[1].message:find("CRITICAL", 1, true), "escalation did not replace the obsolete LOW alert")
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
assert(priestRoleButton.text:find("[MANUAL:HEALER]", 1, true), "role cycle did not set HEALER")
priestRoleButton.scripts.OnClick(priestRoleButton)
assert(priestRoleButton.text:find("[MANUAL:TANK]", 1, true), "role cycle did not set TANK")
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
  wallNow = wallNow + seconds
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
assert(statusText.text:find("Ready", 1, true) and statusText.text:find("synchronization", 1, true),
  "addon synchronization policy was incorrectly presented as a visible-chat ban")
local testButton = RaidManaForeverSetting_test
local testCount = #chatMessages
testButton.scripts.OnClick()
assert(#chatMessages == testCount + 1, "settings test message was not submitted")
assert(chatMessages[#chatMessages].message:find("Test message", 1, true), "settings test consumed healer data")
outgoingChatRestricted = false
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
SlashCmdList.RAIDMANAFOREVER("hide")
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
for _ = 1, 30 do
  now = now + 1.2
  onUpdate(eventFrame, 1.2)
end
SlashCmdList.RAIDMANAFOREVER("show")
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
assert(mainFrame.fontStrings[1].text == "Mana (All): roles/classes (secret)", "restricted header did not explain role/class ordering")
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

-- Regression cases from the reliability/QoL review. These use public events and
-- controls so hidden-to-shown updates exercise the same path as the game.
raidRosterCount = 0
restrictionsEnabled, restrictPlayer = false, false
aurasRestricted, auraIndexRestricted, auraApiFailure = false, false, false
chatLocked, chatSendRejected, outgoingChatRestricted = false, false, false
units.player.classFile, units.player.level, units.player.role = "DRUID", 20, "DAMAGER"
units.player.mana, units.player.maxMana, units.player.dead, units.player.connected = 80, 100, false, true
units.player.leader = true
units.party1.classFile, units.party1.role, units.party1.leader = "PRIEST", "HEALER", false
units.party1.mana, units.party1.maxMana, units.party1.dead, units.party1.connected = 160, 200, false, true
wipe(RaidManaForeverDB.roleOverrides)
RaidManaForeverDB.view, RaidManaForeverDB.showOffline = "all", false
RaidManaForeverDB.autoGroupVisibility = true
SlashCmdList.RAIDMANAFOREVER("alerts off")
SlashCmdList.RAIDMANAFOREVER("show")
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
tick(4)
local function displayValue(name)
  for i = 2, 80, 2 do
    local label = mainFrame.fontStrings[i]
    if label.shown and label.text and label.text:find(name, 1, true) then
      return mainFrame.fontStrings[i + 1].text
    end
  end
  return nil
end
local function displayedNames()
  local names = {}
  for i = 2, 80, 2 do
    local label = mainFrame.fontStrings[i]
    if label.shown and label.text then names[#names + 1] = label.text end
  end
  return table.concat(names, "\n")
end
assert(displayValue("Ada-Ash"):find("80.0%", 1, true))
-- Power events can be absent during client restrictions. Visible values must
-- still follow spending and regeneration, including a completely empty bar.
for _, mana in ipairs({ 18, 2, 0, 8, 60, 160 }) do
  units.party1.mana = mana
  tick(0.3)
  assert(displayValue("Ada-Ash"):find(string.format("%.1f%%", mana / 2), 1, true),
    "visible mana froze without a power event at " .. mana)
end
SlashCmdList.RAIDMANAFOREVER("hide")
units.party1.mana = 40
onEvent(eventFrame, "UNIT_POWER_UPDATE", "party1", "MANA")
tick(0.3)
SlashCmdList.RAIDMANAFOREVER("show")
tick(0.3)
assert(displayValue("Ada-Ash"):find("20.0%", 1, true), "reopening the window retained a stale mana percentage")
SlashCmdList.RAIDMANAFOREVER("hide")
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
assert(not mainFrame:IsShown(), "roster changes must preserve an explicit manual hide")
SlashCmdList.RAIDMANAFOREVER("show")
tick(0.3)

assert(eventFrame.events.UNIT_CONNECTION, "connection changes are not registered")
assert(eventFrame.events.UNIT_HEALTH or eventFrame.events.UNIT_FLAGS, "death/flag changes are not registered")
units.party1.dead = true
onEvent(eventFrame, "UNIT_HEALTH", "party1")
onEvent(eventFrame, "UNIT_FLAGS", "party1")
tick(0.3)
assert(displayValue("Ada-Ash"):find("DEAD", 1, true), "death did not immediately invalidate the display")
assert(mainFrame.fontStrings[1].text:find("80.0%", 1, true), "dead players must not depress the readiness average")
units.party1.dead, units.party1.connected = false, false
onEvent(eventFrame, "UNIT_CONNECTION", "party1", false)
tick(0.3)
assert(not displayValue("Ada-Ash"), "disconnected player stayed visible with show-offline disabled")
SlashCmdList.RAIDMANAFOREVER("offline on")
tick(0.3)
assert(displayValue("Ada-Ash"):find("OFFLINE", 1, true), "offline row was presented as ordinary empty mana")
assert(mainFrame.fontStrings[1].text:find("80.0%", 1, true), "offline players must not depress the readiness average")
units.party1.connected = true
onEvent(eventFrame, "UNIT_CONNECTION", "party1", true)
tick(0.3)
assert(displayValue("Ada-Ash"):find("20.0%", 1, true), "reconnection did not restore current mana")
units.party1.role = "DAMAGER"
SlashCmdList.RAIDMANAFOREVER("view healers")
tick(0.3)
assert(mainFrame.fontStrings[1].text == "No healers detected", "empty healer view showed a false zero-percent average")
units.player.classFile, units.player.maxMana = "WARRIOR", 0
units.party1.classFile, units.party1.maxMana = "WARRIOR", 0
SlashCmdList.RAIDMANAFOREVER("view all")
tick(0.3)
assert(mainFrame.fontStrings[1].text == "No mana users", "empty roster showed a false zero-percent average")
units.player.classFile, units.player.maxMana = "DRUID", 100
units.party1.classFile, units.party1.maxMana, units.party1.role = "PRIEST", 200, "HEALER"
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
tick(0.3)

-- Received role changes must update an already open read-only follower window.
units.player.leader, units.party1.leader = false, true
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
roleFrame:Show()
onEvent(eventFrame, "CHAT_MSG_ADDON", "RMFOREVER1", "OVR_SET:ada-ash:TANK", "PARTY", "Ada-Ash")
tick(0.3)
local function roleButtonFor(name)
  for _, frame in ipairs(allFrames) do
    if frame.parent == roleFrame and frame.text and frame.text:find(name, 1, true) then return frame end
  end
end
local remoteRole = assert(roleButtonFor("Ada-Ash"))
assert(remoteRole.text:find("[MANUAL:TANK]", 1, true), "remote role assignment did not refresh the open role window")
assert(remoteRole.enabled == false, "followers should see disabled role-edit controls")
onEvent(eventFrame, "CHAT_MSG_ADDON", "RMFOREVER1", "OVR_CLR", "PARTY", "Ada-Ash")
tick(0.3)
assert(remoteRole.text:find("AUTO:HEALER", 1, true), "remote clear did not refresh the open role window")
units.player.leader, units.party1.leader = true, false
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
tick(0.3)
assert(remoteRole.enabled ~= false, "leader controls stayed disabled after leadership changed")
roleFrame:Hide()

SlashCmdList.RAIDMANAFOREVER("scale 1.2")
assert(mainFrame.scale == 1.2, "scale command did not apply to the mana window")
SlashCmdList.RAIDMANAFOREVER("width 420")
assert(mainFrame.width == 420, "width command did not resize the mana window")
SlashCmdList.RAIDMANAFOREVER("scale 9")
SlashCmdList.RAIDMANAFOREVER("width 10")
assert(mainFrame.scale >= 0.7 and mainFrame.scale <= 1.5 and mainFrame.width >= 260 and mainFrame.width <= 600,
  "invalid dimensions escaped their supported ranges")
local escapeFrames = {}
for _, name in ipairs(UISpecialFrames) do escapeFrames[name] = true end
assert(escapeFrames.RaidManaForeverOptionsFrame and escapeFrames.RaidManaForeverRoleFrame,
  "settings and roles cannot be closed using Escape")

-- Pending alerts coalesce and preserve the critical recovery boundary.
resetAlertScenario()
units.party1.mana = 40
tick(0.3)
units.party1.mana = 10
tick(0.3)
tick(1.5)
tick(1.5)
assert(#chatMessages == 1 and chatMessages[1].message:find("CRITICAL", 1, true),
  "LOW-to-CRITICAL escalation sent an obsolete LOW warning")
resetAlertScenario()
units.party1.mana = 18 -- 9%
tick(0.3)
tick(1.5)
assert(#chatMessages == 1 and chatMessages[1].message:find("CRITICAL", 1, true))
units.party1.mana = 26 -- 13%, below the critical recovery boundary
tick(0.3)
units.party1.mana = 18
tick(46)
tick(1.5)
assert(#chatMessages == 1, "critical warning rearmed without reaching its recovery boundary")
units.party1.mana = 32 -- 16%, recovery permits a future critical crossing
tick(0.3)
units.party1.mana = 18
tick(0.3)
tick(1.5)
assert(#chatMessages == 2, "critical warning failed to rearm after genuine recovery")

resetAlertScenario()
instanceGroup = true
units.party1.mana = 40
tick(0.3)
tick(1.5)
assert(#chatMessages == 1 and chatMessages[1].channel == "INSTANCE_CHAT", "instance alerts used party chat")
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
addonMessages = {}
for _ = 1, 4 do tick(1.2) end
assert(#addonMessages > 0 and addonMessages[1].channel == "INSTANCE_CHAT", "instance synchronization used party chat")
instanceGroup = false

-- Manual drafts work during automatic-chat restrictions and never send directly.
SlashCmdList.RAIDMANAFOREVER("alerts off")
chatLocked, outgoingChatRestricted = true, true
local messagesBeforeDraft = #chatMessages
local draftsBefore = #chatDrafts
SlashCmdList.RAIDMANAFOREVER("message")
assert(#chatDrafts == draftsBefore + 1 and chatDrafts[#chatDrafts]:find("^/p "), "manual message was not prepared in party chat")
assert(#chatMessages == messagesBeforeDraft, "manual prepare automatically sent group chat")
assert(RaidManaForeverSetting_prepare and RaidManaForeverSetting_prepare.scripts.OnClick,
  "manual message button is missing")
instanceGroup = true
RaidManaForeverSetting_prepare.scripts.OnClick()
assert(chatDrafts[#chatDrafts]:find("^/i ") and #chatMessages == messagesBeforeDraft,
  "manual instance draft did not use /i or sent automatically")
restrictionsEnabled = true
SlashCmdList.RAIDMANAFOREVER("message")
assert(chatDrafts[#chatDrafts]:find("restricted", 1, true) and not chatDrafts[#chatDrafts]:find("%%"),
  "restricted manual drafts must use a generic check without invented percentages")
restrictionsEnabled = false
instanceGroup = false
raidRosterCount = 3
SlashCmdList.RAIDMANAFOREVER("message")
assert(chatDrafts[#chatDrafts]:find("^/raid ") and #chatMessages == messagesBeforeDraft,
  "manual raid draft used the wrong channel or sent automatically")
raidRosterCount = 0
instanceGroup, chatLocked, outgoingChatRestricted = false, false, false

-- Unknown remote cooldowns are not treated as confirmed ready, while observed
-- casts persist on wall time and expire without needing a mana/aura event.
units.party1.classFile, units.party1.level, units.party1.role = "DRUID", 40, "HEALER"
units.party1.mana = 200
RaidManaForeverDB.innervateCooldowns["ada-ash"] = nil
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
tick(0.3)
assert(not displayedNames():find("RDY", 1, true), "unknown Innervate cooldown was marked ready")
onEvent(eventFrame, "UNIT_SPELLCAST_SUCCEEDED", "party1", "cast-guid", 29166)
tick(0.3)
local observedCooldown = RaidManaForeverDB.innervateCooldowns["ada-ash"]
assert(type(observedCooldown) == "table" and observedCooldown.expiresAt > wallNow,
  "observed Innervate did not persist a wall-clock expiry")
assert(displayedNames():find("CD", 1, true), "observed Innervate cooldown marker missing")
now = 1 -- emulate a reset of the uptime clock, not wall time
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
tick(0.3)
assert(displayedNames():find("CD", 1, true), "uptime reset invalidated a wall-clock cooldown")
tick(361)
assert(displayedNames():find("RDY", 1, true), "expired cooldown remained stale without a unit event")
RaidManaForeverDB.innervateCooldowns["ada-ash"] = 99999999
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
tick(0.3)
assert(not displayedNames():find("RDY", 1, true) and not displayedNames():find("CD", 1, true),
  "legacy uptime-based cooldown was trusted after migration")

-- The player's spell API can establish readiness, but restricted fields and a
-- global cooldown must not be mistaken for a readable Innervate cooldown.
function UnitIsUnit(unit, other) return unit == other end
units.player.level = 40
RaidManaForeverDB.innervateCooldowns["ada-oak"] = nil
local ownCooldown = { startTime = 0, duration = 0, isEnabled = true, modRate = 1 }
C_Spell.GetSpellCooldown = function() return ownCooldown end
local function playerLabel()
  for i = 2, 80, 2 do
    local label = mainFrame.fontStrings[i]
    if label.shown and label.text and label.text:find("Ada-Oak", 1, true) then return label.text end
  end
  error("player row missing")
end
onEvent(eventFrame, "UNIT_POWER_UPDATE", "player", "MANA")
tick(0.3)
assert(playerLabel():find("RDY", 1, true), "readable player cooldown API did not establish readiness")
ownCooldown = { startTime = now, duration = secretMana, isEnabled = true, modRate = 1 }
onEvent(eventFrame, "UNIT_POWER_UPDATE", "player", "MANA")
tick(0.3)
assert(not playerLabel():find("RDY", 1, true) and not playerLabel():find("CD", 1, true),
  "restricted player cooldown fields were interpreted as readable")
ownCooldown = { startTime = now, duration = 1.5, isEnabled = true, modRate = 1 }
onEvent(eventFrame, "UNIT_POWER_UPDATE", "player", "MANA")
tick(0.3)
assert(not playerLabel():find("CD", 1, true), "global cooldown was displayed as Innervate cooldown")

-- A remote player can cast unobserved after leaving the group. An expired
-- historical deadline must not claim readiness when that player rejoins.
onEvent(eventFrame, "UNIT_SPELLCAST_SUCCEEDED", "party1", "cast-guid", 29166)
tick(361)
assert(displayedNames():find("RDY", 1, true), "continuously observed expiry did not establish readiness")
local absentDruid = units.party1
units.party1 = nil
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
tick(0.3)
units.party1 = absentDruid
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
tick(0.3)
local returningName
for i = 2, 80, 2 do
  local label = mainFrame.fontStrings[i]
  if label.shown and label.text and label.text:find("Ada-Ash", 1, true) then returningName = label.text; break end
end
assert(returningName and returningName:find("UNK", 1, true) and not returningName:find("RDY", 1, true),
  "returning druid was marked ready from an expired historical cooldown")

-- The compact status remains available on the main display rather than requiring
-- a settings visit to explain blocked announcements.
local function compactStatus() return mainFrame.fontStrings[#mainFrame.fontStrings].text end
SlashCmdList.RAIDMANAFOREVER("alerts off")
tick(0.3)
assert(compactStatus():find("Alerts off", 1, true), "main display does not explain disabled alerts")
SlashCmdList.RAIDMANAFOREVER("alerts on")
chatLocked = true
tick(0.3)
assert(compactStatus():find("Chat restricted", 1, true), "main display does not explain chat restrictions")
chatLocked, restrictionsEnabled = false, true
onEvent(eventFrame, "ADDON_RESTRICTION_STATE_CHANGED")
tick(0.3)
assert(compactStatus():find("Mana restricted", 1, true), "main display does not explain mana restrictions")
restrictionsEnabled = false
units.player.leader, units.party1.leader = false, true
SlashCmdList.RAIDMANAFOREVER("sender auto")
onEvent(eventFrame, "CHAT_MSG_ADDON", "RMFOREVER1", "PING", "PARTY", "Ada-Ash")
tick(0.3)
assert(compactStatus():find("Discovering", 1, true), "auto sender did not wait for peer discovery")
tick(3.1)
assert(compactStatus():find("Another announcer active", 1, true), "auto sender ownership is not shown on the main display")
units.player.leader, units.party1.leader = true, false
SlashCmdList.RAIDMANAFOREVER("sender leader")
SlashCmdList.RAIDMANAFOREVER("alerts off")

-- Automatic healer detection follows roles, never healing-capable classes.
-- Explicit leader overrides remain the way to assign a missing group role.
units.player.role, units.player.mana = "DAMAGER", 80
units.party1.connected, units.party1.dead = true, false
RaidManaForeverDB.roleOverrides["ada-ash"] = nil
for _, hybridClass in ipairs({ "PRIEST", "DRUID", "PALADIN", "SHAMAN" }) do
  units.party1.classFile = hybridClass
  for _, assignedRole in ipairs({ "NONE", "DAMAGER", "TANK" }) do
    units.party1.role = assignedRole
    resetAlertScenario()
    units.party1.mana = 10
    onEvent(eventFrame, "PLAYER_ROLES_ASSIGNED")
    tick(0.3); tick(1.5)
    assert(#chatMessages == 0, hybridClass .. " " .. assignedRole .. " was incorrectly announced as a healer")
    SlashCmdList.RAIDMANAFOREVER("view healers"); tick(0.3)
    assert(not displayValue("Ada-Ash"), "non-healer remained in the healer view")
  end
  units.party1.role = "HEALER"
  onEvent(eventFrame, "PLAYER_ROLES_ASSIGNED")
  tick(0.3); tick(1.5)
  assert(#chatMessages == 1 and chatMessages[1].message:find("Ada-Ash", 1, true),
    "a real " .. hybridClass .. " healer was missed after a role assignment")
  assert(displayValue("Ada-Ash"), "assigned healer missing from healer view")
end
units.party1.classFile, units.party1.role = "PRIEST", "NONE"
resetAlertScenario()
units.party1.mana = 10
roleFrame:Show()
assert(roleButtonFor("Ada-Ash").text:find("AUTO:UNASSIGNED", 1, true), "missing role was not explained in the role window")
assert(roleButtonFor("Ada-Ash").roleDescription:find("No readable assigned role", 1, true), "unassigned role source is unclear")
roleFrame:Hide()
SlashCmdList.RAIDMANAFOREVER("message")
assert(not chatDrafts[#chatDrafts]:find("Ada-Ash", 1, true) and not chatDrafts[#chatDrafts]:find("%%"),
  "manual healer check included an unassigned hybrid as a healer")
SlashCmdList.RAIDMANAFOREVER("set Ada-Ash healer")
tick(0.3); tick(1.5)
assert(#chatMessages == 1, "explicit healer assignment did not cover a missing group role")
roleFrame:Show()
assert(roleButtonFor("Ada-Ash").roleDescription:find("Manual assignment: HEALER", 1, true), "manual role source is unclear")
roleFrame:Hide()
SlashCmdList.RAIDMANAFOREVER("set Ada-Ash dps")
resetAlertScenario()
units.party1.role, units.party1.mana = "HEALER", 10
onEvent(eventFrame, "PLAYER_ROLES_ASSIGNED")
tick(0.3); tick(1.5)
assert(#chatMessages == 0, "explicit DPS assignment was ignored")
SlashCmdList.RAIDMANAFOREVER("remove Ada-Ash")
units.party1.role = secretMana
resetAlertScenario()
units.party1.mana = 10
onEvent(eventFrame, "PLAYER_ROLES_ASSIGNED")
tick(0.3); tick(1.5)
assert(#chatMessages == 0, "unreadable role fell back to healer class")
local assignedRoleAPI = UnitGroupRolesAssigned
UnitGroupRolesAssigned = function() error("role API temporarily unavailable") end
onEvent(eventFrame, "PLAYER_ROLES_ASSIGNED")
tick(0.3); tick(1.5)
assert(#chatMessages == 0, "role API failure did not fail closed")
UnitGroupRolesAssigned = nil
onEvent(eventFrame, "PLAYER_ROLES_ASSIGNED")
tick(0.3); tick(1.5)
assert(#chatMessages == 0, "missing role API guessed a healer from class")
UnitGroupRolesAssigned = assignedRoleAPI
units.party1.role = "HEALER"
resetAlertScenario()
units.party1.mana = 40
tick(0.3)
units.party1.role = "DAMAGER"
onEvent(eventFrame, "PLAYER_ROLES_ASSIGNED")
tick(1.5)
assert(#chatMessages == 0, "a queued warning survived losing the healer role")

-- Auto announces as one connected addon user; that user need not be a healer.
-- A freshly disconnected peer must not hold the election for the stale-ping TTL.
SlashCmdList.RAIDMANAFOREVER("alerts off")
units.player.role, units.party1.role = "DAMAGER", "DAMAGER"
tick(61)
units.player.role, units.player.mana, units.player.leader = "HEALER", 5, false
units.party1.leader, units.party1.connected = true, true
SlashCmdList.RAIDMANAFOREVER("sender auto")
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
onEvent(eventFrame, "CHAT_MSG_ADDON", "RMFOREVER1", "PING", "PARTY", "Ada-Ash")
SlashCmdList.RAIDMANAFOREVER("alerts on")
chatMessages = {}
tick(0.3); tick(3.1); tick(1.5)
assert(#chatMessages == 0, "auto sender duplicated the known leader announcer")
units.party1.connected = false
onEvent(eventFrame, "UNIT_CONNECTION", "party1", false)
tick(0.3); tick(3.1); tick(1.5)
assert(#chatMessages == 1 and chatMessages[1].message:find("Ada-Oak", 1, true),
  "auto sender failed to take over after the leader disconnected")
SlashCmdList.RAIDMANAFOREVER("alerts off")
units.player.role, units.player.mana, units.player.leader = "DAMAGER", 80, true
units.party1.role, units.party1.leader, units.party1.connected = "HEALER", false, true
units.party1.mana = 200
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
tick(61)
SlashCmdList.RAIDMANAFOREVER("alerts on")
chatMessages = {}
units.party1.mana = 40
onEvent(eventFrame, "UNIT_POWER_UPDATE", "party1", "MANA")
tick(0.3); tick(3.1); tick(1.5)
assert(#chatMessages == 1 and chatMessages[1].message:find("Ada-Ash", 1, true),
  "the Auto announcer incorrectly had to be a healer itself")
SlashCmdList.RAIDMANAFOREVER("alerts off")
units.party1.mana = 200
tick(61)
chatLocked = true
SlashCmdList.RAIDMANAFOREVER("alerts on")
units.party1.mana = 40
chatMessages = {}
tick(0.3); tick(4)
assert(#chatMessages == 0, "restricted Auto sender announced")
chatLocked = false
tick(0.3); tick(1.5)
assert(#chatMessages == 0, "Auto sender skipped peer discovery after chat restrictions ended")
tick(2); tick(1.5)
assert(#chatMessages == 1, "Auto sender did not recover after restrictions ended")
SlashCmdList.RAIDMANAFOREVER("alerts off")
SlashCmdList.RAIDMANAFOREVER("sender leader")
SlashCmdList.RAIDMANAFOREVER("view all")
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
for _ = 1, 12 do tick(1.2) end
local function snapshotsSent()
  local count = 0
  for _, message in ipairs(addonMessages) do if message.message:sub(1, 9) == "OVR_SYNC:" then count = count + 1 end end
  return count
end
local snapshotsBeforeOutsider = snapshotsSent()
onEvent(eventFrame, "CHAT_MSG_ADDON", "RMFOREVER1", "PING", "WHISPER", "Outsider-Name")
for _ = 1, 3 do tick(1.2) end
assert(snapshotsSent() == snapshotsBeforeOutsider, "a non-member triggered role synchronization")

-- Visible group chat and hidden addon synchronization have separate policies.
-- With a non-addon leader, alphabetic order applies only to discovered addon
-- users. An alphabetically earlier peer takes priority over this client.
units.player.leader, units.party1.leader, units.party2.leader = false, false, true
units.player.role, units.player.mana, units.party1.role = "HEALER", 80, "DAMAGER"
SlashCmdList.RAIDMANAFOREVER("sender auto")
resetAlertScenario()
onEvent(eventFrame, "CHAT_MSG_ADDON", "RMFOREVER1", "PING", "PARTY", "Ada-Ash")
tick(0.3); tick(3.1)
units.player.mana = 5
tick(0.3); tick(1.5)
assert(#chatMessages == 0, "Auto ignored the alphabetically first addon user when the leader had no addon")
units.party1.connected = false
onEvent(eventFrame, "UNIT_CONNECTION", "party1", false)
tick(0.3); tick(3.1); tick(1.5)
assert(#chatMessages == 1, "Auto did not elect the next connected addon user alphabetically")
SlashCmdList.RAIDMANAFOREVER("alerts off")
units.player.mana, units.player.role, units.party1.role = 80, "DAMAGER", "HEALER"
units.party1.connected, units.party2.leader = true, false

outgoingChatRestricted, chatLocked = true, false
units.player.leader, units.party1.leader = true, false
SlashCmdList.RAIDMANAFOREVER("sender leader")
resetAlertScenario()
local commsBeforeVisibleAlert = #addonMessages
units.party1.mana = 40
tick(0.3); tick(1.5)
assert(#chatMessages == 1, "addon-sync restrictions incorrectly blocked a visible healer announcement")
assert(#addonMessages == commsBeforeVisibleAlert, "restricted hidden addon messages were transmitted")
units.player.leader, units.party1.leader = false, true
outgoingChatRestricted = false
SlashCmdList.RAIDMANAFOREVER("sender auto")
resetAlertScenario()
tick(3.1)
outgoingChatRestricted = true
resetAlertScenario()
units.party1.mana = 40
tick(0.3); tick(3.1); tick(1.5)
assert(#chatMessages == 1, "Auto did not retain its addon-running follower when the leader had no discovered addon")
optionsFrame:Show(); tick(0.3)
assert(statusText.text:find("agreed announcer", 1, true), "restricted-sync Auto selection was not explained")
units.player.leader, units.party1.leader = true, false
resetAlertScenario()
units.party1.mana = 40
tick(0.3); tick(1.5)
assert(#chatMessages == 0, "Auto guessed an announcer from leadership after discovery became unavailable")
resetAlertScenario()
chatLocked = true
units.party1.mana = 40
tick(0.3); tick(1.5)
assert(#chatMessages == 0, "actual chat lockdown was ignored while separating comms restrictions")
chatLocked, outgoingChatRestricted = false, false
SlashCmdList.RAIDMANAFOREVER("alerts off")
SlashCmdList.RAIDMANAFOREVER("sender leader")

-- Mana order is checked by actual rendered row order, including a readable
-- percentage supplied separately from secret raw resource amounts.
SlashCmdList.RAIDMANAFOREVER("view all")
SlashCmdList.RAIDMANAFOREVER("show")
units.player.mana, units.player.maxMana = 80, 100
units.party1.mana, units.party1.maxMana = 40, 200
restrictionsEnabled, restrictPlayer, percentValuesReadable = false, false, false
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
SlashCmdList.RAIDMANAFOREVER("sort low"); tick(0.3)
assert(mainFrame.fontStrings[2].text:find("Ada-Ash", 1, true), "lowest-first mana ordering failed")
SlashCmdList.RAIDMANAFOREVER("sort high"); tick(0.3)
assert(mainFrame.fontStrings[2].text:find("Ada-Oak", 1, true), "highest-first mana ordering failed")
RaidManaForeverSetting_sort.scripts.OnClick(); tick(0.3)
assert(mainFrame.fontStrings[2].text:find("Ada-Ash", 1, true), "mana order settings control did not reorder rows")
restrictionsEnabled, restrictPlayer = true, true
onEvent(eventFrame, "ADDON_RESTRICTION_STATE_CHANGED"); tick(0.3)
assert(RaidManaForeverSetting_sort.enabled and RaidManaForeverSetting_sort.text == "Role / Class / A-Z",
  "secret percentages did not use role/class ordering")
for _, pct in ipairs({ 9, 1, 0, 15, 100 }) do
  secretDisplayPercent = pct
  tick(0.3)
  assert(displayValue("Ada-Ash") == string.format("%.1f%%", pct),
    "secret display sink retained a stale percentage without a power event")
end
for _, case in ipairs({ { 9, 1, 0.2 }, { 10, 1, 0.55 }, { 24, 1, 0.55 },
  { 25, 1, 1 }, { 69, 1, 1 }, { 70, 0.2, 1 } }) do
  secretDisplayPercent = case[1]
  tick(0.3)
  local color = mainFrame.fontStrings[3].color
  assert(color[1] == case[2] and color[2] == case[3], "secret urgency color did not update at " .. case[1])
end
colorCurveFailure = true
tick(0.3)
assert(mainFrame.fontStrings[3].color[1] == 0.35, "unsupported color API did not preserve neutral fallback")
colorCurveFailure, secretDisplayPercent = false, 100
SlashCmdList.RAIDMANAFOREVER("sort high"); tick(0.3)
assert(RaidManaForeverDB.sort == "high", "paused sorting lost the requested preference")
percentValuesReadable = true
onEvent(eventFrame, "UNIT_POWER_UPDATE", "party1", "MANA"); tick(0.3)
assert(RaidManaForeverSetting_sort.enabled and mainFrame.fontStrings[2].text:find("Ada-Oak", 1, true),
  "readable percentages could not resume sorting while raw mana stayed secret")
SlashCmdList.RAIDMANAFOREVER("sort low"); tick(0.3)
assert(mainFrame.fontStrings[2].text:find("Ada-Ash", 1, true)
  and displayValue("Ada-Ash"):find("20.0%", 1, true), "percent-only lowest-first ordering or display was incorrect")
units.party1.mana = 180
tick(0.3)
assert(mainFrame.fontStrings[2].text:find("Ada-Oak", 1, true)
  and displayValue("Ada-Ash"):find("90.0%", 1, true), "percent-only recovery did not update values and ordering without an event")
units.party1.mana = 40
tick(0.3)
SlashCmdList.RAIDMANAFOREVER("message")
assert(chatDrafts[#chatDrafts]:find("Ada-Ash 20.0%", 1, true), "manual message ignored a readable percentage")
resetAlertScenario()
units.party1.mana = 40
tick(0.3); tick(1.5)
assert(#chatMessages == 1, "a readable percent-only healer could not trigger an automatic alert")
SlashCmdList.RAIDMANAFOREVER("alerts off")
restrictionsEnabled, restrictPlayer, percentValuesReadable = false, false, false
onEvent(eventFrame, "ADDON_RESTRICTION_STATE_CHANGED"); tick(0.3)
assert(RaidManaForeverSetting_sort.enabled, "mana sorting stayed paused after restrictions ended")
optionsFrame:Hide()

-- The Display setting hides only the populated summary and closes its gap.
do
  local toggle = RaidManaForeverSetting_manaHeader
  local header, row, value = table.unpack(mainFrame.fontStrings)
  local alertStatus = mainFrame.fontStrings[#mainFrame.fontStrings]
  local height, rowY, statusY = mainFrame.height, row.point[5], alertStatus.point[5]
  local line, mana, status = row.text, value.text, alertStatus.text
  assert(RaidManaForeverDB.showManaHeader and header.shown and toggle.text == "On",
    "the mana header was not enabled by default")
  toggle.scripts.OnClick(); tick(0.3)
  assert(not header.shown and toggle.text == "Off" and mainFrame:IsShown(),
    "header-only setting did not hide just the mana summary")
  assert(row.shown and value.shown and row.text == line and value.text == mana and alertStatus.text == status,
    "hiding the header changed the mana rows or alert status")
  assert(row.point[5] == rowY + 16 and value.point[5] == row.point[5]
    and alertStatus.point[5] == statusY + 16 and mainFrame.height == height - 16,
    "hiding the header did not reclaim its space")
  for _, frame in ipairs(allFrames) do
    if frame.parent == mainFrame and frame.fullName and frame.shown then
      assert(frame.point[5] == row.point[5] or frame.point[5] == row.point[5] - 13,
        "row hitboxes did not follow the compact layout")
    end
  end

  RaidManaForeverSetting_readability.scripts.OnClick(); tick(0.3)
  assert(not header.shown and row.point[5] == rowY + 15 and value.point[5] == row.point[5],
    "Roomy mode did not preserve the hidden-header layout")
  RaidManaForeverSetting_readability.scripts.OnClick(); tick(0.3)

  units.party1.role = "DAMAGER"
  SlashCmdList.RAIDMANAFOREVER("view healers"); tick(0.3)
  assert(header.shown and header.text == "No healers detected" and not row.shown and toggle.text == "Off",
    "an empty healer view lost its explanation or changed the saved preference")
  units.party1.role = "HEALER"
  restrictionsEnabled, restrictPlayer = true, true
  onEvent(eventFrame, "ADDON_RESTRICTION_STATE_CHANGED"); tick(0.3)
  assert(not header.shown and row.shown and value.shown and value.formattedSecret,
    "hiding the restricted header changed the healer mana display")
  restrictionsEnabled, restrictPlayer = false, false
  onEvent(eventFrame, "ADDON_RESTRICTION_STATE_CHANGED")
  SlashCmdList.RAIDMANAFOREVER("view all"); tick(0.3)
  toggle.scripts.OnClick(); tick(0.3)
  assert(header.shown and toggle.text == "On" and row.point[5] == rowY
    and alertStatus.point[5] == statusY and mainFrame.height == height,
    "turning the header back on did not restore the layout")
end

-- Native minimap buttons honor square maps, and cede dragging/positioning when
-- a collector reparents the button into its own container.
function GetMinimapShape() return "SQUARE" end
SlashCmdList.RAIDMANAFOREVER("reset")
assert(math.abs(math.abs(minimapButton.point[4]) - 80) < 0.01
  and math.abs(math.abs(minimapButton.point[5]) - 80) < 0.01, "native button does not follow a square minimap edge")
function GetCursorPosition() return 200, 100 end
atan2 = math.atan -- Fengari uses Lua 5.3's two-argument atan.
minimapButton.scripts.OnDragStart(minimapButton)
assert(minimapButton.scripts.OnUpdate, "native minimap dragging did not start")
minimapButton.scripts.OnUpdate()
assert(RaidManaForeverDB.minimap.minimapPos == 0, "native drag angle was not saved")
minimapButton:SetParent(newFrame("MockButtonCollector"))
local collectorPoint = minimapButton.point
minimapButton.scripts.OnUpdate()
assert(not minimapButton.scripts.OnUpdate, "native drag did not stop after collector ownership changed")
SlashCmdList.RAIDMANAFOREVER("reset")
assert(minimapButton.point == collectorPoint, "native positioning fought a collector after reparenting")
minimapButton.scripts.OnDragStart(minimapButton)
assert(not minimapButton.scripts.OnUpdate, "native dragging began inside a collector")

-- Full-name hover regions must preserve the existing row-drag interaction.
SlashCmdList.RAIDMANAFOREVER("unlock")
local dragRow
for _, frame in ipairs(allFrames) do
  if frame.parent == mainFrame and frame.fullName and frame.shown then dragRow = frame; break end
end
assert(dragRow and dragRow.scripts.OnDragStart and dragRow.scripts.OnDragStop, "name tooltips intercepted window dragging")
dragRow.scripts.OnDragStart(dragRow)
assert(mainFrame.moving, "dragging a player row did not move the mana window")
mainFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 38, -74)
dragRow.scripts.OnDragStop(dragRow)
assert(not mainFrame.moving and RaidManaForeverDB.x == 38 and RaidManaForeverDB.y == -74,
  "row dragging did not save the final position")
SlashCmdList.RAIDMANAFOREVER("lock")
assert(dragRow.mouseEnabled == false, "locked rows must remain click-through")
dragRow.scripts.OnDragStart(dragRow)
assert(not mainFrame.moving, "locked row still allowed dragging")

-- Deep-cleanup behavior and cost guard: one current aura walk per druid,
-- with form/Innervate changes visible on the next refresh.
SlashCmdList.RAIDMANAFOREVER("alerts off")
SlashCmdList.RAIDMANAFOREVER("view all")
SlashCmdList.RAIDMANAFOREVER("show")
raidRosterCount = 0
restrictionsEnabled, restrictPlayer, aurasRestricted, auraIndexRestricted, auraApiFailure = false, false, false, false, false
units.player.classFile, units.player.level = "DRUID", 40
units.party1.classFile, units.party1.level = "DRUID", 40
units.player.dead, units.party1.dead = false, false
units.player.connected, units.party1.connected = true, true
auraByUnit.player, auraByUnit.party1 = nil, nil
RaidManaForeverDB.showInnervateMarkers = true
ownCooldown = { startTime = 0, duration = 0, isEnabled = true, modRate = 1 }
tick(0.3)
local auraCallsBefore = auraApiCalls
tick(0.3)
assert(auraApiCalls - auraCallsBefore == 2, "display re-scanned the same druid auras within one refresh")
auraByUnit.party1 = { name = "Cat Form", spellId = 768 }
tick(0.3)
assert(not displayValue("Ada-Ash"), "cached aura state left a cat-form druid visible")
local previousAuraPredicate = C_Secrets.ShouldUnitAuraIndexBeSecret
C_Secrets.ShouldUnitAuraIndexBeSecret = function(unit, index) return unit == "party1" and index == 2 end
tick(0.3)
assert(not displayValue("Ada-Ash"), "a later restricted aura erased an already observed hidden form")
C_Secrets.ShouldUnitAuraIndexBeSecret = previousAuraPredicate
auraByUnit.party1 = { name = "Moonkin Form", spellId = 24858 }
tick(0.3)
assert(displayValue("Ada-Ash"), "non-hidden form was incorrectly removed from the mana list")
auraByUnit.party1 = { name = "Innervate", spellId = 29166 }
tick(0.3)
assert(displayedNames():find(":14:14:", 1, true), "current Innervate aura marker missing")
auraApiFailure = true
tick(0.3)
assert(not displayedNames():find(":14:14:", 1, true), "failed aura read retained the old Innervate marker")
auraApiFailure, auraByUnit.party1 = false, nil
tick(0.3)
optionsFrame:Show()
tick(0.3)
local viewWrites = RaidManaForeverSetting_view.textWrites
tick(0.3)
assert(RaidManaForeverSetting_view.textWrites == viewWrites, "unchanged settings were rewritten on every refresh")
SlashCmdList.RAIDMANAFOREVER("view healers")
tick(0.3)
assert(RaidManaForeverSetting_view.text == "Healers", "settings cache hid a changed view")
optionsFrame:Hide()

-- Queue only identity/stage metadata: caster recommendations must use current
-- readiness at delivery, including when a ready caster changes after enqueue.
units.party1.classFile, units.party1.role = "PRIEST", "HEALER"
units.player.leader = true
SlashCmdList.RAIDMANAFOREVER("sender leader")
wipe(RaidManaForeverDB.roleOverrides)
ownCooldown = { startTime = 0, duration = 0, isEnabled = true, modRate = 1 }
RaidManaForeverDB.innervateCooldowns["ada-oak"] = nil
resetAlertScenario()
units.party1.mana = 10
tick(0.3); tick(1.5)
assert(#chatMessages == 1 and chatMessages[1].message:find("Innervate now Ada-Oak", 1, true),
  "ready Innervate caster was lost after removing the redundant preflight")
resetAlertScenario()
units.party1.mana = 10
tick(0.3)
ownCooldown = { startTime = now, duration = 360, isEnabled = true, modRate = 1 }
tick(1.5)
assert(#chatMessages == 1 and not chatMessages[1].message:find("Innervate", 1, true),
  "queued warning reused a stale caster recommendation")
SlashCmdList.RAIDMANAFOREVER("alerts off")

-- Role/class/name ordering is independent of mana and uses readable metadata
-- even when every mana value is secret. Unassigned roles stay unassigned.
SlashCmdList.RAIDMANAFOREVER("sort roles")
SlashCmdList.RAIDMANAFOREVER("view all")
raidRosterCount = 6
local roleRoster = {
  { "Zed", "PRIEST", "HEALER" }, { "Bea", "DRUID", "HEALER" },
  { "Ada", "DRUID", "HEALER" }, { "Aaron", "PRIEST", "DAMAGER" },
  { "Aaa", "DRUID", "TANK" }, { "Aardvark", "MAGE", "NONE" },
}
for i, member in ipairs(roleRoster) do
  units["raid" .. i] = { firstName = member[1], surname = "Test", classFile = member[2],
    role = member[3], level = 40, mana = i, maxMana = 100, connected = true }
end
local expectedRoles = { "Ada", "Bea", "Zed", "Aaron", "Aaa", "Aardvark" }
for _, secret in ipairs({ false, true }) do
  restrictionsEnabled, restrictPlayer = secret, secret
  onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
  tick(0.3)
  for i, name in ipairs(expectedRoles) do
    assert(mainFrame.fontStrings[i * 2].text:find(name .. "-Test", 1, true),
      "role/class/name order failed at row " .. i)
  end
end
SlashCmdList.RAIDMANAFOREVER("set Zed-Test tank")
tick(0.3)
assert(mainFrame.fontStrings[10].text:find("Zed-Test", 1, true), "role override did not reorder a secret-mana row")
SlashCmdList.RAIDMANAFOREVER("remove Zed-Test")
for i = 1, raidRosterCount do units["raid" .. i] = nil end
restrictionsEnabled, restrictPlayer = false, false

-- Worst-size display: aura work grows once per druid, not once for every
-- consumer of form/Innervate state. This measures API calls, not frame time.
SlashCmdList.RAIDMANAFOREVER("view all")
raidRosterCount = 40
for i = 1, raidRosterCount do
  units["raid" .. i] = {
    firstName = "Druid" .. i, surname = "Test", classFile = "DRUID", level = 40,
    mana = 80, maxMana = 100, role = "DAMAGER", connected = true, leader = i == 1,
  }
end
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
auraCallsBefore = auraApiCalls
tick(0.3)
assert(auraApiCalls - auraCallsBefore == 40, "40-player display repeated druid aura scans")
for i = 1, raidRosterCount do units["raid" .. i] = nil end
raidRosterCount = 0
onEvent(eventFrame, "GROUP_ROSTER_UPDATE")
tick(0.3)

-- Upgrading from a version that persisted automatic solo hiding must not leave
-- the addon permanently hidden. A new explicit hide persists on later loads.
local function reloadVisibility(saved)
  RaidManaForeverDB = saved
  assert(loadfile("RaidManaForever.lua"))("RaidManaForever")
  for i = #allFrames, 1, -1 do
    if allFrames[i].events.ADDON_LOADED then
      allFrames[i].scripts.OnEvent(allFrames[i], "ADDON_LOADED", "RaidManaForever")
      return RaidManaForeverFrame
    end
  end
  error("reload event frame missing")
end
local upgraded = reloadVisibility({ visible = false, autoGroupVisibility = true })
assert(RaidManaForeverDB.sort == "roles" and RaidManaForeverDB.sortVersion == 1,
  "existing settings did not adopt the role/class/name default")
assert(RaidManaForeverDB.visible and RaidManaForeverDB.visibilityVersion == 1 and upgraded:IsShown(),
  "legacy auto-hidden state became a permanent manual hide")
SlashCmdList.RAIDMANAFOREVER("hide")
SlashCmdList.RAIDMANAFOREVER("sort high")
local hiddenReload = reloadVisibility(RaidManaForeverDB)
assert(RaidManaForeverDB.sort == "high", "role-order migration overwrote a later explicit sorting choice")
assert(not RaidManaForeverDB.visible and not hiddenReload:IsShown(), "new manual hide was lost on reload")
local legacyManual = reloadVisibility({ visible = false, autoGroupVisibility = false })
assert(not RaidManaForeverDB.visible and not legacyManual:IsShown(), "legacy explicit hide was not preserved")

assert(RaidManaForeverDB.showManaHeader, "legacy settings did not get a visible header")
RaidManaForeverSetting_manaHeader.scripts.OnClick()
reloadVisibility(RaidManaForeverDB)
RaidManaForeverOptionsFrame:Show()
assert(RaidManaForeverDB.showManaHeader == false and RaidManaForeverSetting_manaHeader.text == "Off",
  "a hidden header was not preserved on reload")

print("RaidManaForever smoke tests passed")
