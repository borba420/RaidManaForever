local ADDON_NAME = ...
local DB_NAME = "RaidManaForeverDB"

local MAX_LINES = 40
local ROLE_ROWS_PER_PAGE = 10
local UPDATE_INTERVAL = 0.2
local ENABLE_BACKGROUND = true -- Set to false if you want no background panel.
local COMM_PREFIX = "RMFOREVER1"
local COMM_INTERVAL = 15
local COMM_STALE = 60
local ADDON_MESSAGE_INTERVAL = 1.1
local MAX_ADDON_MESSAGE_QUEUE = 100
local MAX_NAME_KEY_LENGTH = 64
local ALERT_COOLDOWN = 45
local ALERT_MESSAGE_INTERVAL = 1.5
local ALERT_MESSAGE_MAX_AGE = 10
local DROP_MARKER_THRESHOLD = 8
local DROP_MARKER_DURATION = 3
local INNERVATE_SPELL_ID = 29166
local INNERVATE_COOLDOWN_SECONDS = 360
local DRUID_NONCAST_FORM_SPELL_IDS = {
  1066, -- Aquatic Form
  768, -- Cat Form
  5487, -- Bear Form
  9634, -- Dire Bear Form
  24858, -- Moonkin Form
  783, -- Travel Form
}
local DRUID_MANA_HIDDEN_FORM_SPELL_IDS = {
  768, -- Cat Form
  5487, -- Bear Form
  9634, -- Dire Bear Form
}

local HEALER_CLASSES = {
  PRIEST = true,
  DRUID = true,
  PALADIN = true,
  SHAMAN = true,
}

local MANA_CLASSES = {
  DRUID = true,
  HUNTER = true,
  MAGE = true,
  PALADIN = true,
  PRIEST = true,
  SHAMAN = true,
  WARLOCK = true,
}

local DEFAULTS = {
  visible = true,
  locked = false,
  scale = 1.0,
  point = "CENTER",
  x = 0,
  y = 0,
  view = "all",
  mode = "weighted",
  sort = "low",
  showOffline = false,
  minimapAngle = 225,
  minimap = {
    hide = false,
    minimapPos = 225,
  },
  roleOverrides = {},
  autoGroupVisibility = true,
  readability = "normal", -- normal | readable
  healerAlerts = true,
  alertSenderMode = "leader", -- leader | auto
  innervateCooldowns = {},
  showInnervateMarkers = true,
}

local LATEST_CHANGELOG = {
  "v0.1.0-beta.3",
  "- Grouped settings with live alert status and a group-chat test button.",
  "- Fixed missed healer alerts after sender/chat changes and display filtering.",
  "- Prevented restricted party/raid aura queries from triggering Lua taint errors.",
  "- Aura-dependent Innervate and shapeshift logic now fails closed during restrictions.",
  "- Verified compatibility with Forever beta build 1.60.1.70205.",
}

local db
local dirty = true
local elapsedSinceUpdate = 0

local mainFrame
local headerText
local linePool = {}
local valuePool = {}

local entries = {}
local units = {}

local optionsFrame
local optionsButtons = {}
local optionsStatusText
local optionsTestText
local lastChatError
local healerAlertSentStageByName = {}
local healerAlertReadableCount = 0
local healerAlertRestrictedCount = 0
local roleFrame
local roleRows = {}
local rolePage = 1
local rolePageText
local rolePreviousButton
local roleNextButton
local ldbObject
local libDBIcon
local nativeMinimapButton
local previousPctByName = {}
local recentDropUntilByName = {}
local healerAlertStageByName = {}
local healerAlertLastSentByKey = {}
local innervateStateByDruid = {}
local addonPeersByName = {}
local overrideSyncBySender = {}
local overrideSyncSequence = 0
local lastOverrideFullSyncAt = 0
local addonMessageQueue = {}
local addonMessageElapsed = 0
local healerAlertQueue = {}
local healerAlertElapsed = 0
local commElapsed = 0

local function IsAccessibleValue(value)
  if not canaccessvalue then
    return true
  end

  local ok, accessible = pcall(canaccessvalue, value)
  return ok and accessible == true
end

local function IsAccessibleTable(value)
  if not IsAccessibleValue(value) then
    return false
  end
  if value == nil or not canaccesstable then
    return true
  end

  local ok, accessible = pcall(canaccesstable, value)
  return ok and accessible == true
end

local function GetSpellInfoCompat(spellId)
  if C_Spell and C_Spell.GetSpellInfo then
    local info = C_Spell.GetSpellInfo(spellId)
    if not IsAccessibleTable(info) or not info then
      return nil, nil
    end

    local name = info.name
    local icon = info.iconID
    if not IsAccessibleValue(name) or not IsAccessibleValue(icon) then
      return nil, nil
    end
    return name, icon
  end

  if GetSpellInfo then
    local name, _, icon = GetSpellInfo(spellId)
    return name, icon
  end

  return nil, nil
end

local function GetSpellLevelLearnedCompat(spellId, fallback)
  if C_Spell and C_Spell.GetSpellLevelLearned then
    local level = C_Spell.GetSpellLevelLearned(spellId)
    if IsAccessibleValue(level) and type(level) == "number" and level > 0 then
      return level
    end
  end
  return fallback
end

local function BuildSpellSet(spellIds)
  local set = {}
  for _, spellId in ipairs(spellIds) do
    set[spellId] = true
  end
  return set
end

local function IsUnitAuraAccessRestricted(unit, index, filter)
  if not C_Secrets then
    return false
  end
  if C_Secrets.ShouldAurasBeSecret then
    local ok, isSecret = pcall(C_Secrets.ShouldAurasBeSecret)
    if not ok or isSecret then
      return true
    end
  end
  if C_Secrets.ShouldUnitAuraIndexBeSecret then
    local ok, isSecret = pcall(C_Secrets.ShouldUnitAuraIndexBeSecret, unit, index, filter)
    if not ok or isSecret then
      return true
    end
  end
  return false
end

local function CreateManaPercentCurve()
  if CurveConstants and CurveConstants.ScaleTo100 then
    return CurveConstants.ScaleTo100
  end
  if C_CurveUtil and C_CurveUtil.CreateCurve then
    local curve = C_CurveUtil.CreateCurve()
    if curve then
      if curve.SetType and Enum and Enum.LuaCurveType then
        curve:SetType(Enum.LuaCurveType.Linear)
      end
      curve:AddPoint(0.0, 0)
      curve:AddPoint(1.0, 100)
      return curve
    end
  end
  return nil
end

local MANA_PERCENT_CURVE = CreateManaPercentCurve()

local INNERVATE_NAME, INNERVATE_ICON = GetSpellInfoCompat(INNERVATE_SPELL_ID)
INNERVATE_NAME = INNERVATE_NAME or "Innervate"
INNERVATE_ICON = INNERVATE_ICON or "Interface\\Icons\\Spell_Nature_Lightning"
local INNERVATE_LEVEL = GetSpellLevelLearnedCompat(INNERVATE_SPELL_ID, 40)
local DRUID_NONCAST_FORM_SPELL_SET = BuildSpellSet(DRUID_NONCAST_FORM_SPELL_IDS)
local DRUID_MANA_HIDDEN_FORM_SPELL_SET = BuildSpellSet(DRUID_MANA_HIDDEN_FORM_SPELL_IDS)
local DRUID_NONCAST_FORM_NAMES = {}
local DRUID_MANA_HIDDEN_FORM_NAMES = {}
for _, spellId in ipairs(DRUID_NONCAST_FORM_SPELL_IDS) do
  local name = GetSpellInfoCompat(spellId)
  if name then
    DRUID_NONCAST_FORM_NAMES[name] = true
  end
end
for _, spellId in ipairs(DRUID_MANA_HIDDEN_FORM_SPELL_IDS) do
  local name = GetSpellInfoCompat(spellId)
  if name then
    DRUID_MANA_HIDDEN_FORM_NAMES[name] = true
  end
end

local function Msg(text)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Raid Mana Forever|r: " .. text)
end

local function CopyDefaults(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then
        dst[k] = {}
      end
      CopyDefaults(dst[k], v)
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

local function ColorizeName(name, classFile)
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
  if c then
    return string.format(
      "|cff%02x%02x%02x%s|r",
      math.floor((c.r * 255) + 0.5),
      math.floor((c.g * 255) + 0.5),
      math.floor((c.b * 255) + 0.5),
      name
    )
  end
  return name
end

local function ColorizePercent(pct)
  local color
  if pct >= 70 then
    color = "ff33ff33"
  elseif pct >= 40 then
    color = "ffffff33"
  else
    color = "ffff3333"
  end
  return string.format("|c%s%.1f%%|r", color, pct)
end

local function GetHelpfulAura(unit, index)
  if IsUnitAuraAccessRestricted(unit, index, "HELPFUL") then
    return nil, nil, true
  end

  if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
    local ok, aura = pcall(C_UnitAuras.GetBuffDataByIndex, unit, index, "HELPFUL")
    if not ok then
      return nil, nil, true
    end
    if not IsAccessibleTable(aura) then
      return nil, nil, true
    end
    if not aura then
      return nil, nil, false
    end

    local name = aura.name
    local spellId = aura.spellId
    if not IsAccessibleValue(name) or not IsAccessibleValue(spellId) then
      return nil, nil, true
    end
    return name, spellId, false
  end

  if UnitBuff then
    local name = UnitBuff(unit, index)
    if IsAccessibleValue(name) then
      return name, nil, false
    end
    return nil, nil, true
  end

  return nil, nil, false
end

local function HasInnervate(unit)
  for i = 1, 40 do
    local name, spellId, restricted = GetHelpfulAura(unit, i)
    if restricted then
      return false, false
    end
    if not name and not spellId then
      break
    end
    if spellId == INNERVATE_SPELL_ID or name == INNERVATE_NAME then
      return true, true
    end
  end
  return false, true
end

local function IsDruidInShapeshiftForm(unit, formSpellSet, formNames)
  if not UnitClass then
    return false, false
  end

  local _, classFile = UnitClass(unit)
  if not IsAccessibleValue(classFile) then
    return false, false
  end
  if classFile ~= "DRUID" then
    return false, true
  end

  local spellCheck = formSpellSet or DRUID_NONCAST_FORM_SPELL_SET
  local nameCheck = formNames or DRUID_NONCAST_FORM_NAMES

  for i = 1, 40 do
    local buffName, spellId, restricted = GetHelpfulAura(unit, i)
    if restricted then
      return false, false
    end
    if not buffName and not spellId then
      break
    end
    if (spellId and spellCheck[spellId]) or (buffName and nameCheck[buffName]) then
      return true, true
    end
  end

  return false, true
end

local function SyncMinimapSettings()
  if type(db.minimap) ~= "table" then
    db.minimap = {}
  end

  if type(db.minimap.minimapPos) ~= "number" then
    db.minimap.minimapPos = tonumber(db.minimapAngle) or 225
  end

  if db.minimap.minimapPos < 0 then
    db.minimap.minimapPos = db.minimap.minimapPos + 360
  end

  if db.minimap.minimapPos >= 360 then
    db.minimap.minimapPos = db.minimap.minimapPos % 360
  end

  db.minimapAngle = db.minimap.minimapPos

  if db.minimap.hide == nil then
    db.minimap.hide = false
  end
end

local function SaveFramePosition()
  local point, _, _, x, y = mainFrame:GetPoint(1)
  db.point = point or "CENTER"
  db.x = math.floor((x or 0) + 0.5)
  db.y = math.floor((y or 0) + 0.5)
end

local function ApplyFramePosition()
  mainFrame:ClearAllPoints()
  mainFrame:SetPoint(db.point or "CENTER", UIParent, db.point or "CENTER", db.x or 0, db.y or 0)
end

local function ApplyFrameSettings()
  mainFrame:SetScale(1.0)
  ApplyFramePosition()

  if db.locked then
    mainFrame:EnableMouse(false)
  else
    mainFrame:EnableMouse(true)
  end

  if db.visible then
    mainFrame:Show()
  else
    mainFrame:Hide()
  end
end

local function ApplyNativeMinimapPosition()
  if not nativeMinimapButton or not Minimap then
    return
  end

  SyncMinimapSettings()
  local angle = math.rad(db.minimap.minimapPos or 225)
  nativeMinimapButton:ClearAllPoints()
  nativeMinimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * 80, math.sin(angle) * 80)
  nativeMinimapButton:SetShown(not db.minimap.hide)
end

local function RefreshMinimapButton()
  SyncMinimapSettings()
  if libDBIcon then
    libDBIcon:Refresh(ADDON_NAME, db.minimap)

    local button = libDBIcon:GetMinimapButton(ADDON_NAME)
    if button and not button.__RaidManaForeverHooked then
      button:HookScript("OnDragStop", function()
        db.minimapAngle = tonumber(db.minimap and db.minimap.minimapPos) or db.minimapAngle
      end)
      button.__RaidManaForeverHooked = true
    end
  elseif nativeMinimapButton then
    ApplyNativeMinimapPosition()
  end
end

local function IsHealerClass(classFile)
  return HEALER_CLASSES[classFile] == true
end

local function IsManaClass(classFile)
  return MANA_CLASSES[classFile] == true
end

local function NormalizeName(name)
  if not IsAccessibleValue(name) or type(name) ~= "string" then
    return nil
  end
  local trimmed = name:match("^%s*(.-)%s*$")
  if not trimmed or trimmed == "" or #trimmed > MAX_NAME_KEY_LENGTH then
    return nil
  end
  return string.lower(trimmed)
end

local function GetUnitDisplayName(unit)
  if not UnitName then
    return nil
  end

  local firstName, surname = UnitName(unit)
  if not IsAccessibleValue(firstName) or not IsAccessibleValue(surname) then
    return nil
  end
  if type(firstName) ~= "string" or firstName == "" then
    return nil
  end

  if type(surname) == "string" and surname ~= "" then
    local separator = "-"
    if Constants and Constants.CharacterNameSeparatorConsts then
      local configured = Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
      if IsAccessibleValue(configured) and type(configured) == "string" and configured ~= "" then
        separator = configured
      end
    end
    return firstName .. separator .. surname
  end

  return firstName
end

local function UnitExistsSafe(unit)
  if not UnitExists then
    return false
  end
  local exists = UnitExists(unit)
  return IsAccessibleValue(exists) and exists == true
end

local function GetUnitFlag(api, unit, fallback)
  if not api then
    return fallback
  end
  local value = api(unit)
  if not IsAccessibleValue(value) then
    return fallback
  end
  return value
end

local function GetOverrideRoleByName(name)
  if type(db.roleOverrides) ~= "table" then
    db.roleOverrides = {}
  end
  local key = NormalizeName(name)
  if not key then
    return nil
  end
  return db.roleOverrides[key]
end

local GetAutomaticRole

local function IsHealerUnit(unit, classFile, name)
  local overridden = GetOverrideRoleByName(name)
  if overridden == "HEALER" then
    return true
  end
  if overridden == "TANK" or overridden == "DAMAGER" then
    return false
  end

  if GetAutomaticRole then
    return GetAutomaticRole(unit, classFile) == "HEALER"
  end
  return IsHealerClass(classFile)
end

local function GetRoleIcon(role)
  if role == "TANK" then
    return "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:12:12:0:0:64:64:0:19:22:41|t"
  end
  if role == "HEALER" then
    return "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:12:12:0:0:64:64:20:39:1:20|t"
  end
  if role == "DAMAGER" then
    return "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:12:12:0:0:64:64:20:39:22:41|t"
  end
  return ""
end

local function IsValidRole(role)
  return role == "TANK" or role == "HEALER" or role == "DAMAGER"
end

local function GetFallbackRoleForClass(classFile)
  if HEALER_CLASSES[classFile] then
    return "HEALER"
  end
  return "DAMAGER"
end

GetAutomaticRole = function(unit, classFile)
  if UnitGroupRolesAssigned then
    local assignedRole = UnitGroupRolesAssigned(unit)
    if IsAccessibleValue(assignedRole) and IsValidRole(assignedRole) then
      return assignedRole
    end
  end
  return GetFallbackRoleForClass(classFile)
end

local function GetReadabilitySettings()
  if db.readability == "readable" then
    return "GameFontHighlightSmall", 14
  end
  return "GameFontHighlightSmall", 13
end

local function IsInGroupNow()
  if UnitExistsSafe("raid1") then
    return true
  end
  for i = 1, 4 do
    if UnitExistsSafe("party" .. i) then
      return true
    end
  end
  return false
end

local function GetPlayerKey()
  return NormalizeName(GetUnitDisplayName("player"))
end

local function GetGroupChannel()
  if UnitInRaid then
    local raidIndex = UnitInRaid("player")
    if IsAccessibleValue(raidIndex) and raidIndex then
      return "RAID"
    end
  end
  if IsInGroupNow() then
    return "PARTY"
  end
  return nil
end

local function IsChatMessagingLocked(checkAddonPolicy)
  if not C_ChatInfo then
    return false
  end
  if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
    return true
  end
  if checkAddonPolicy
    and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted
    and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted()
  then
    return true
  end
  return false
end

local QueueAddonMessage

local function SendAddonPing()
  if IsInGroupNow() and QueueAddonMessage then
    QueueAddonMessage("PING", "ping")
  end
end

local function RegisterAddonPrefix()
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(COMM_PREFIX)
  elseif RegisterAddonMessagePrefix then
    RegisterAddonMessagePrefix(COMM_PREFIX)
  end
end

local AddGroupUnits

local function BuildGroupMemberKeySet()
  local set = {}
  AddGroupUnits()
  for i = 1, #units do
    local unit = units[i]
    if UnitExistsSafe(unit) then
      local name = GetUnitDisplayName(unit)
      local key = NormalizeName(name)
      if key then
        set[key] = true
      end
    end
  end
  return set
end

local function GetGroupLeaderKey()
  AddGroupUnits()
  for i = 1, #units do
    local unit = units[i]
    if UnitExistsSafe(unit) and GetUnitFlag(UnitIsGroupLeader, unit, false) then
      return NormalizeName(GetUnitDisplayName(unit))
    end
  end
  return nil
end

local function CanManageOverrides()
  if not IsInGroupNow() then
    return true
  end
  if UnitIsGroupLeader then
    return GetUnitFlag(UnitIsGroupLeader, "player", false)
  end
  if IsRaidLeader and IsRaidLeader() then
    return true
  end
  if IsPartyLeader and IsPartyLeader() then
    return true
  end
  return false
end

local function PruneAddonPeers(groupSet, now)
  for nameKey, lastSeen in pairs(addonPeersByName) do
    if (not groupSet[nameKey]) or (now - lastSeen > COMM_STALE) then
      addonPeersByName[nameKey] = nil
    end
  end
end

local function SendAddonMessageSafe(msg)
  local channel = GetGroupChannel()
  if not channel or type(msg) ~= "string" or #msg > 255 or IsChatMessagingLocked(true) then
    return false
  end
  if C_ChatInfo and C_ChatInfo.SendAddonMessage then
    local result = C_ChatInfo.SendAddonMessage(COMM_PREFIX, msg, channel)
    return result == nil or result == 0
  elseif SendAddonMessage then
    SendAddonMessage(COMM_PREFIX, msg, channel)
    return true
  end
  return false
end

local function RemoveQueuedAddonMessages(kind)
  for index = #addonMessageQueue, 1, -1 do
    if addonMessageQueue[index].kind == kind then
      table.remove(addonMessageQueue, index)
    end
  end
end

QueueAddonMessage = function(msg, kind)
  if type(msg) ~= "string" or #msg > 255 then
    return false
  end

  if kind == "ping" then
    for _, queued in ipairs(addonMessageQueue) do
      if queued.kind == "ping" then
        return true
      end
    end
  end

  if #addonMessageQueue >= MAX_ADDON_MESSAGE_QUEUE then
    return false
  end
  addonMessageQueue[#addonMessageQueue + 1] = { message = msg, kind = kind or "data" }
  return true
end

local function ProcessAddonMessageQueue(elapsed)
  addonMessageElapsed = addonMessageElapsed + elapsed
  if addonMessageElapsed < ADDON_MESSAGE_INTERVAL then
    return
  end
  addonMessageElapsed = 0

  if not IsInGroupNow() then
    wipe(addonMessageQueue)
    return
  end
  local queued = addonMessageQueue[1]
  if not queued or IsChatMessagingLocked(true) then
    return
  end
  if SendAddonMessageSafe(queued.message) then
    table.remove(addonMessageQueue, 1)
  end
end

local function SerializeOverrides()
  if type(db.roleOverrides) ~= "table" then
    db.roleOverrides = {}
  end
  local groupSet = BuildGroupMemberKeySet()
  local keys = {}
  for key in pairs(db.roleOverrides) do
    if groupSet[key] then
      keys[#keys + 1] = key
    end
  end
  table.sort(keys)

  local parts = {}
  for i = 1, #keys do
    local k = keys[i]
    local v = db.roleOverrides[k]
    if type(k) == "string" and #k <= MAX_NAME_KEY_LENGTH and IsValidRole(v) then
      parts[#parts + 1] = k .. "=" .. v
    end
  end
  return table.concat(parts, ";")
end

local function ApplySerializedOverrides(payload)
  if type(db.roleOverrides) ~= "table" then
    db.roleOverrides = {}
  end
  wipe(db.roleOverrides)

  if payload and payload ~= "" then
    for pair in string.gmatch(payload, "([^;]+)") do
      local key, role = pair:match("^([^=]+)=([^=]+)$")
      if key and #key <= MAX_NAME_KEY_LENGTH and IsValidRole(role) then
        db.roleOverrides[key] = role
      end
    end
  end

  dirty = true
end

local function ApplyOverrideSyncChunk(senderKey, msg)
  local syncId, chunkIndexText, chunkCountText, payload = string.match(msg, "^OVR_SYNC:([^:]+):(%d+):(%d+):(.*)$")
  local chunkIndex = tonumber(chunkIndexText)
  local chunkCount = tonumber(chunkCountText)
  if not syncId or not chunkIndex or not chunkCount
    or chunkIndex < 1 or chunkIndex > chunkCount or chunkCount > 20
  then
    return false
  end

  local state = overrideSyncBySender[senderKey]
  if not state or state.syncId ~= syncId or state.chunkCount ~= chunkCount then
    state = { syncId = syncId, chunkCount = chunkCount, parts = {}, received = 0 }
    overrideSyncBySender[senderKey] = state
  end

  if not state.parts[chunkIndex] then
    state.parts[chunkIndex] = payload
    state.received = state.received + 1
  end

  if state.received == state.chunkCount then
    ApplySerializedOverrides(table.concat(state.parts, ""))
    overrideSyncBySender[senderKey] = nil
  end
  return true
end

local function BroadcastOverrideFullSync()
  if not IsInGroupNow() or not CanManageOverrides() then
    return
  end

  local payload = SerializeOverrides()
  local chunkSize = 200
  local chunkCount = math.max(1, math.ceil(#payload / chunkSize))
  if chunkCount > 20 then
    return false
  end

  RemoveQueuedAddonMessages("snapshot")
  RemoveQueuedAddonMessages("delta")
  lastOverrideFullSyncAt = GetTime and GetTime() or 0
  overrideSyncSequence = overrideSyncSequence + 1
  local syncId = tostring(overrideSyncSequence)
  for chunkIndex = 1, chunkCount do
    local startIndex = ((chunkIndex - 1) * chunkSize) + 1
    local chunk = string.sub(payload, startIndex, startIndex + chunkSize - 1)
    QueueAddonMessage(string.format("OVR_SYNC:%s:%d:%d:%s", syncId, chunkIndex, chunkCount, chunk), "snapshot")
  end
  return true
end

local function BroadcastOverrideSet(key, role)
  if not IsInGroupNow() or not CanManageOverrides() then
    return
  end
  if key and IsValidRole(role) then
    QueueAddonMessage("OVR_SET:" .. key .. ":" .. role, "delta")
  end
end

local function BroadcastOverrideDelete(key)
  if not IsInGroupNow() or not CanManageOverrides() then
    return
  end
  if key then
    QueueAddonMessage("OVR_DEL:" .. key, "delta")
  end
end

local function BroadcastOverrideClear()
  if not IsInGroupNow() or not CanManageOverrides() then
    return
  end
  QueueAddonMessage("OVR_CLR", "delta")
end

local function ApplyAutoGroupVisibility()
  if not db.autoGroupVisibility then
    return
  end
  db.visible = IsInGroupNow()
end

local function GetTriagePrefix(entry)
  if entry.isDead then
    return ""
  end

  local now = GetTime and GetTime() or 0
  local parts = {}

  if entry.pct < 20 then
    parts[#parts + 1] = "|cffff5555!!|r"
  end
  local untilTime = recentDropUntilByName[NormalizeName(entry.name) or ""] or 0
  if untilTime > now then
    parts[#parts + 1] = "|cffffaa33v|r"
  end

  if #parts > 0 then
    return table.concat(parts, "") .. " "
  end
  return ""
end

local function IsPlayerGroupLeader()
  if UnitIsGroupLeader then
    return GetUnitFlag(UnitIsGroupLeader, "player", false)
  end
  if IsRaidLeader and IsRaidLeader() then
    return true
  end
  if IsPartyLeader and IsPartyLeader() then
    return true
  end
  return false
end

local function GetInnervateStatusText(unit, name, now)
  if not unit or not name then
    return ""
  end

  local key = NormalizeName(name)
  local state = key and innervateStateByDruid[key]
  if not state or not state.knowsInnervate or not state.auraReadable then
    return ""
  end

  local hasInnervate, auraReadable = HasInnervate(unit)
  if not auraReadable then
    return ""
  end
  if hasInnervate then
    return string.format("|T%s:14:14:0:0:64:64|t", INNERVATE_ICON)
  end

  if state.readyAt > 0 and state.readyAt > now then
    return string.format("|T%s:10:10:0:0:64:64|t|cffffaa00CD|r", INNERVATE_ICON)
  end
  return string.format("|T%s:10:10:0:0:64:64|t|cff66ff66RDY|r", INNERVATE_ICON)
end

local function RefreshGroupDruids()
  wipe(innervateStateByDruid)
  if type(db.innervateCooldowns) ~= "table" then
    db.innervateCooldowns = {}
  end

  AddGroupUnits()
  local now = GetTime and GetTime() or 0
  for i = 1, #units do
    local unit = units[i]
    if UnitExistsSafe(unit) then
      local _, classFile = UnitClass(unit)
      if IsAccessibleValue(classFile) and classFile == "DRUID" then
        local name = GetUnitDisplayName(unit)
        local key = NormalizeName(name)
        if key then
          local level = UnitLevel and UnitLevel(unit)
          local knowsInnervate = IsAccessibleValue(level)
            and type(level) == "number"
            and level >= INNERVATE_LEVEL
          local readyAt = tonumber(db.innervateCooldowns[key]) or 0
          if readyAt < now then
            readyAt = 0
          end
          local inShapeshift, auraReadable = IsDruidInShapeshiftForm(unit)
          innervateStateByDruid[key] = {
            name = name,
            readyAt = readyAt,
            key = key,
            isDead = GetUnitFlag(UnitIsDeadOrGhost, unit, true),
            connected = GetUnitFlag(UnitIsConnected, unit, false),
            inShapeshift = inShapeshift,
            auraReadable = auraReadable,
            knowsInnervate = knowsInnervate,
          }
        end
      end
    end
  end
end

local function IsUsableInnervateCaster(data, excludedKey, now)
  return data ~= nil
    and data.key ~= excludedKey
    and data.knowsInnervate
    and data.auraReadable
    and (not data.inShapeshift)
    and (not data.isDead)
    and data.connected ~= false
    and data.readyAt <= now
end

local function GetReadyInnervateCaster(excludedKey)
  -- Always rebuild from the current group before selecting a caster
  -- so stale names from a previous group are never reused.
  RefreshGroupDruids()

  local now = GetTime and GetTime() or 0
  local casterExcludedKey = excludedKey or GetPlayerKey()

  local ready = {}
  for _, data in pairs(innervateStateByDruid) do
    if IsUsableInnervateCaster(data, casterExcludedKey, now) then
      ready[#ready + 1] = data.name
    end
  end

  if #ready == 0 then
    return nil
  end

  table.sort(ready)
  return ready[1]
end

local function GroupHasUsableDruid(excludedKey)
  -- Keep this in sync with current group state.
  RefreshGroupDruids()
  local casterExcludedKey = excludedKey or GetPlayerKey()
  for _, data in pairs(innervateStateByDruid) do
    if IsUsableInnervateCaster(data, casterExcludedKey, GetTime and GetTime() or 0) then
      return true
    end
  end
  return false
end

local function RecordInnervateCast(sourceName)
  if not sourceName then
    return
  end

  local sourceKey = NormalizeName(sourceName)
  if not sourceKey then
    return
  end

  if type(db.innervateCooldowns) ~= "table" then
    db.innervateCooldowns = {}
  end
  db.innervateCooldowns[sourceKey] = (GetTime and GetTime() or 0) + INNERVATE_COOLDOWN_SECONDS

  if not innervateStateByDruid[sourceKey] then
    RefreshGroupDruids()
  end
  if innervateStateByDruid[sourceKey] then
    innervateStateByDruid[sourceKey].readyAt = db.innervateCooldowns[sourceKey]
    innervateStateByDruid[sourceKey].knowsInnervate = true
  else
    innervateStateByDruid[sourceKey] = {
      key = sourceKey,
      name = sourceName,
      readyAt = db.innervateCooldowns[sourceKey],
      knowsInnervate = true,
    }
  end
end

local function GetAlertChatChannel()
  return GetGroupChannel()
end

local function SendChatMessageSafe(msg, channel)
  if not msg or not channel or IsChatMessagingLocked(true) then
    return false
  end
  local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
  if send then
    local ok = pcall(send, msg, channel)
    if not ok then
      lastChatError = "The client rejected the chat message."
      return false
    end
    lastChatError = nil
    return true
  end
  return false
end

local IsAlertSender
local BuildHealerAlertMessage

local function QueueHealerAlert(msg, cooldownKey, nameKey, stage)
  for _, queued in ipairs(healerAlertQueue) do
    if queued.cooldownKey == cooldownKey then
      return
    end
  end
  if #healerAlertQueue >= 20 then
    table.remove(healerAlertQueue, 1)
  end
  healerAlertQueue[#healerAlertQueue + 1] = {
    message = msg,
    cooldownKey = cooldownKey,
    nameKey = nameKey,
    stage = stage,
    queuedAt = GetTime and GetTime() or 0,
  }
end

local function ProcessHealerAlertQueue(elapsed)
  healerAlertElapsed = healerAlertElapsed + elapsed
  if healerAlertElapsed < ALERT_MESSAGE_INTERVAL then
    return
  end
  healerAlertElapsed = 0

  if not db.healerAlerts or not IsInGroupNow() then
    wipe(healerAlertQueue)
    return
  end
  local queued = healerAlertQueue[1]
  if not queued or IsChatMessagingLocked(true) then
    return
  end

  local now = GetTime and GetTime() or 0
  if queued.queuedAt > 0 and (now - queued.queuedAt) > ALERT_MESSAGE_MAX_AGE then
    table.remove(healerAlertQueue, 1)
    return
  end

  local targetUnit
  local targetClass
  AddGroupUnits()
  for _, unit in ipairs(units) do
    if UnitExistsSafe(unit) and NormalizeName(GetUnitDisplayName(unit)) == queued.nameKey then
      local _, classFile = UnitClass(unit)
      if IsAccessibleValue(classFile) then
        targetUnit = unit
        targetClass = classFile
      end
      break
    end
  end

  if not targetUnit
    or not GetUnitFlag(UnitIsConnected, targetUnit, false)
    or GetUnitFlag(UnitIsDeadOrGhost, targetUnit, true)
    or not IsHealerUnit(targetUnit, targetClass, GetUnitDisplayName(targetUnit))
    or not IsAlertSender()
  then
    table.remove(healerAlertQueue, 1)
    return
  end

  local manaType = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
  local maxMana = UnitPowerMax(targetUnit, manaType)
  local currentMana = UnitPower(targetUnit, manaType)
  if not IsAccessibleValue(maxMana)
    or not IsAccessibleValue(currentMana)
    or type(maxMana) ~= "number"
    or type(currentMana) ~= "number"
    or maxMana <= 0
  then
    table.remove(healerAlertQueue, 1)
    return
  end
  local currentPct = (currentMana / maxMana) * 100
  local threshold = queued.stage == 3 and 10 or 25
  if currentPct >= threshold then
    table.remove(healerAlertQueue, 1)
    return
  end
  local currentChannel = GetAlertChatChannel()
  local message = BuildHealerAlertMessage(GetUnitDisplayName(targetUnit), queued.nameKey, currentPct, queued.stage)
  if currentChannel and message and SendChatMessageSafe(message, currentChannel) then
    healerAlertLastSentByKey[queued.cooldownKey] = now
    healerAlertSentStageByName[queued.nameKey] = queued.stage
    table.remove(healerAlertQueue, 1)
  end
end

IsAlertSender = function()
  if db.alertSenderMode ~= "auto" then
    return IsPlayerGroupLeader()
  end

  local playerKey = GetPlayerKey()
  if not playerKey then
    return false
  end

  local now = GetTime and GetTime() or 0
  local groupSet = BuildGroupMemberKeySet()
  PruneAddonPeers(groupSet, now)
  addonPeersByName[playerKey] = now

  local leaderKey = GetGroupLeaderKey()
  if leaderKey and addonPeersByName[leaderKey] then
    return playerKey == leaderKey
  end

  local chosen
  for nameKey, _ in pairs(addonPeersByName) do
    if groupSet[nameKey] then
      if not chosen or nameKey < chosen then
        chosen = nameKey
      end
    end
  end

  return chosen == playerKey
end

local function GetHealerAlertStage(pct, previousStage)
  if pct < 10 then
    return 3
  end
  if pct < 25 then
    return 2
  end

  -- Hysteresis reset: don't clear stage until healer is clearly above threshold.
  if previousStage == 3 and pct < 15 then
    return 3
  end
  if previousStage and previousStage >= 2 and pct < 30 then
    return 2
  end
  if previousStage and previousStage >= 1 and pct < 55 then
    return 1
  end
  return 0
end

BuildHealerAlertMessage = function(name, nameKey, pct, stage)
  local msg
  if stage == 3 then
    local hasDruid = GroupHasUsableDruid(nameKey)
    if hasDruid then
      local caster = GetReadyInnervateCaster(nameKey)
      if caster then
        msg = string.format("%s mana CRITICAL (%.1f%%) - Innervate now %s", name, pct, caster)
      else
        msg = string.format("%s mana CRITICAL (%.1f%%).", name, pct)
      end
    else
      msg = string.format("%s mana CRITICAL (%.1f%%).", name, pct)
    end
  elseif stage == 2 then
    msg = string.format("%s mana LOW (%.1f%%).", name, pct)
  else
    return nil
  end
  return msg
end

local function SendHealerManaAlert(name, nameKey, pct, stage)
  if not db.healerAlerts then
    return
  end

  local now = GetTime and GetTime() or 0
  local cooldownKey = (nameKey or name) .. ":" .. tostring(stage)
  local lastSent = healerAlertLastSentByKey[cooldownKey]
  if lastSent and (now - lastSent) < ALERT_COOLDOWN then
    return
  end

  if not IsAlertSender() or not GetAlertChatChannel() then
    return
  end

  local msg = BuildHealerAlertMessage(name, nameKey, pct, stage)
  if not msg then return end

  local alertNameKey = nameKey or NormalizeName(name)
  if alertNameKey then
    QueueHealerAlert(msg, cooldownKey, alertNameKey, stage)
  end
end

AddGroupUnits = function()
  wipe(units)

  if UnitExistsSafe("raid1") then
    for i = 1, 40 do
      local unit = "raid" .. i
      if UnitExistsSafe(unit) then
        units[#units + 1] = unit
      end
    end
  elseif UnitExistsSafe("party1") or UnitExistsSafe("party2") or UnitExistsSafe("party3") or UnitExistsSafe("party4") then
    units[#units + 1] = "player"
    for i = 1, 4 do
      local unit = "party" .. i
      if UnitExistsSafe(unit) then
        units[#units + 1] = unit
      end
    end
  else
    units[#units + 1] = "player"
  end
end

local function UnitUsesMana(unit, classFile)
  if UnitHasPowerType then
    local manaType = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
    local hasMana = UnitHasPowerType(unit, manaType)
    if IsAccessibleValue(hasMana) and type(hasMana) == "boolean" then
      return hasMana
    end
  end
  return IsManaClass(classFile)
end

local function GetDisplayRole(unit, classFile, name)
  local overriddenRole = GetOverrideRoleByName(name)
  if overriddenRole then
    return overriddenRole
  end
  return GetAutomaticRole(unit, classFile)
end

local function EvaluateHealerAlerts()
  healerAlertReadableCount = 0
  healerAlertRestrictedCount = 0
  AddGroupUnits()
  local seen = {}
  local manaType = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
  for _, unit in ipairs(units) do
    if UnitExistsSafe(unit) then
      local name = GetUnitDisplayName(unit)
      local key = NormalizeName(name)
      local _, classFile = UnitClass(unit)
      if key and IsAccessibleValue(classFile) then
        seen[key] = true
        local eligible = GetUnitFlag(UnitIsConnected, unit, false)
          and not GetUnitFlag(UnitIsDeadOrGhost, unit, true)
          and UnitUsesMana(unit, classFile)
          and IsHealerUnit(unit, classFile, name)
        if eligible then
          local currentMana = UnitPower(unit, manaType)
          local maxMana = UnitPowerMax(unit, manaType)
          if not IsAccessibleValue(currentMana) or not IsAccessibleValue(maxMana) then
            healerAlertRestrictedCount = healerAlertRestrictedCount + 1
            healerAlertStageByName[key] = nil
            healerAlertSentStageByName[key] = nil
          elseif type(currentMana) == "number" and type(maxMana) == "number" and maxMana > 0 then
            healerAlertReadableCount = healerAlertReadableCount + 1
            local pct = (currentMana / maxMana) * 100
            local previousStage = healerAlertStageByName[key] or 0
            local stage = GetHealerAlertStage(pct, previousStage)
            local sentStage = healerAlertSentStageByName[key] or 0
            if stage < previousStage then
              sentStage = math.min(sentStage, stage)
              healerAlertSentStageByName[key] = sentStage
            end
            healerAlertStageByName[key] = stage
            if db.healerAlerts and stage >= 2 and stage > sentStage and IsInGroupNow() then
              SendHealerManaAlert(name, key, pct, stage)
            end
          end
        else
          healerAlertStageByName[key] = nil
          healerAlertSentStageByName[key] = nil
        end
      end
    end
  end
  for key in pairs(healerAlertStageByName) do
    if not seen[key] then
      healerAlertStageByName[key] = nil
      healerAlertSentStageByName[key] = nil
    end
  end
end

local function BuildEntries()
  wipe(entries)

  local totalCurrent = 0
  local totalMax = 0
  local totalPct = 0
  local count = 0
  local restrictedCount = 0
  local now = GetTime and GetTime() or 0
  local manaType = Enum and Enum.PowerType and Enum.PowerType.Mana or 0

  RefreshGroupDruids()

  for i = 1, #units do
    local unit = units[i]
    if UnitExistsSafe(unit) then
      local connected = GetUnitFlag(UnitIsConnected, unit, nil)
      local name = GetUnitDisplayName(unit)
      local _, classFile = UnitClass(unit)
      local identityReadable = name ~= nil
        and IsAccessibleValue(classFile)
        and type(classFile) == "string"

      if not identityReadable then
        restrictedCount = restrictedCount + 1
        entries[#entries + 1] = {
          name = "Restricted " .. unit,
          classFile = nil,
          role = "DAMAGER",
          restricted = true,
          hasSecretPct = false,
          innervateStatus = "",
          isDead = false,
          index = #entries + 1,
        }
      elseif connected ~= false or db.showOffline then
        local hiddenDruidForm = classFile == "DRUID"
          and IsDruidInShapeshiftForm(unit, DRUID_MANA_HIDDEN_FORM_SPELL_SET, DRUID_MANA_HIDDEN_FORM_NAMES)
        local matchesView = db.view ~= "healers" or IsHealerUnit(unit, classFile, name)

        if not hiddenDruidForm and matchesView and UnitUsesMana(unit, classFile) then
          local role = GetDisplayRole(unit, classFile, name)
          local nameKey = NormalizeName(name) or name
          local isDead = GetUnitFlag(UnitIsDeadOrGhost, unit, false)
          local maxMana = UnitPowerMax(unit, manaType)
          local currentMana = connected == false and 0 or UnitPower(unit, manaType)
          local maxReadable = IsAccessibleValue(maxMana)
          local currentReadable = IsAccessibleValue(currentMana)

          if not maxReadable or not currentReadable then
            local powerPct
            if UnitPowerPercent then
              powerPct = UnitPowerPercent(unit, manaType, false, MANA_PERCENT_CURVE)
            end
            local pctReadable = IsAccessibleValue(powerPct)
            local hasSecretPct = not pctReadable or type(powerPct) == "number"
            restrictedCount = restrictedCount + 1
            entries[#entries + 1] = {
              name = name,
              classFile = classFile,
              role = role,
              restricted = true,
              secretPct = powerPct,
              hasSecretPct = hasSecretPct,
              innervateStatus = "",
              isDead = false,
              index = #entries + 1,
            }
          elseif type(maxMana) == "number" and maxMana > 0 and type(currentMana) == "number" then
            local pct = (currentMana / maxMana) * 100

            local prev = previousPctByName[nameKey]
            if prev and (prev - pct) >= DROP_MARKER_THRESHOLD then
              recentDropUntilByName[nameKey] = now + DROP_MARKER_DURATION
            end
            previousPctByName[nameKey] = pct

            count = count + 1
            totalCurrent = totalCurrent + currentMana
            totalMax = totalMax + maxMana
            totalPct = totalPct + pct

            entries[#entries + 1] = {
              name = name,
              classFile = classFile,
              pct = pct,
              role = role,
              innervateStatus = classFile == "DRUID" and GetInnervateStatusText(unit, name, now) or "",
              isDead = isDead,
              restricted = false,
              index = #entries + 1,
            }
          end
        end
      end
    end
  end

  if restrictedCount == 0 then
    table.sort(entries, function(a, b)
      if a.isDead ~= b.isDead then
        return not a.isDead
      end
      if a.pct == b.pct then
        if a.name == b.name then
          return a.index < b.index
        end
        return a.name < b.name
      end
      if db.sort == "high" then
        return a.pct > b.pct
      end
      return a.pct < b.pct
    end)
  end

  local avg = 0
  if db.mode == "mean" then
    if count > 0 then
      avg = totalPct / count
    end
  else
    if totalMax > 0 then
      avg = (totalCurrent / totalMax) * 100
    end
  end

  return avg, count, restrictedCount
end

local function Render()
  local avg, _, restrictedCount = BuildEntries()
  local viewLabel = (db.view == "healers") and "Healers" or "All"
  if restrictedCount > 0 then
    headerText:SetText(string.format("Mana (%s): analysis restricted", viewLabel))
  else
    headerText:SetText(string.format("Average Mana (%s): %.1f%%", viewLabel, avg))
  end

  local fontObject, lineSpacing = GetReadabilitySettings()
  local shown = math.min(#entries, MAX_LINES)
  for i = 1, shown do
    local e = entries[i]
    local nameColored = ColorizeName(e.name, e.classFile)
    if e.isDead then
      nameColored = "|cff999999" .. e.name .. "|r"
    end
    local prefix = e.restricted and "" or GetTriagePrefix(e)
    local markerSuffix = ""
    if db.view == "all" then
      local roleIcon = GetRoleIcon(e.role)
      if roleIcon ~= "" then
        prefix = prefix .. roleIcon .. " "
      end
    end

    if db.showInnervateMarkers then
      if e.classFile == "DRUID" and e.innervateStatus and e.innervateStatus ~= "" then
        markerSuffix = markerSuffix .. e.innervateStatus .. " "
      end
    end

    if markerSuffix ~= "" then
      markerSuffix = " " .. markerSuffix
    end

    local pctColored = e.restricted and "" or ColorizePercent(e.pct)
    if e.isDead then
      pctColored = "|cff777777DEAD|r"
      markerSuffix = ""
    end
    linePool[i]:SetFontObject(fontObject)
    linePool[i]:ClearAllPoints()
    linePool[i]:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 6, -6 - (i * lineSpacing))
    linePool[i]:SetText(string.format("%s%s%s:", prefix, nameColored, markerSuffix))
    linePool[i]:Show()

    valuePool[i]:SetFontObject(fontObject)
    valuePool[i]:ClearAllPoints()
    valuePool[i]:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -6, -6 - (i * lineSpacing))
    if e.restricted then
      valuePool[i]:SetTextColor(0.35, 0.75, 1.0, 1.0)
      if e.hasSecretPct then
        valuePool[i]:SetFormattedText("%.1f%%", e.secretPct)
      else
        valuePool[i]:SetText("RESTRICTED")
      end
    else
      valuePool[i]:SetTextColor(1, 1, 1, 1)
      valuePool[i]:SetText(pctColored)
    end
    valuePool[i]:Show()
  end

  for i = shown + 1, MAX_LINES do
    linePool[i]:Hide()
    valuePool[i]:Hide()
  end

  local height = 10 + 14 + (shown * lineSpacing) + 8
  if height < 32 then height = 32 end
  mainFrame:SetHeight(height)
end

local function MarkDirty()
  dirty = true
end

local function SafeRegister(frame, eventName)
  pcall(frame.RegisterEvent, frame, eventName)
end

local function PrintHelp()
  Msg("Commands:")
  Msg("/raidmana show | hide")
  Msg("/raidmana lock | unlock")
  Msg("/raidmana reset")
  Msg("/raidmana view all | healers")
  Msg("/raidmana mode weighted | mean")
  Msg("/raidmana sort low | high")
  Msg("/raidmana offline on | off")
  Msg("/raidmana alerts on | off")
  Msg("/raidmana innervate on | off")
  Msg("/raidmana sender leader | auto")
  Msg("/raidmana autogroup on | off")
  Msg("/raidmana readability normal | readable")
  Msg("/raidmana set <name> healer|tank|dps")
  Msg("/raidmana remove <name>")
  Msg("/raidmana list | clear")
  Msg("/raidmana options")
  Msg("/raidmana changelog")
end

local function PrintChangelog()
  Msg("Latest changes:")
  for i = 1, #LATEST_CHANGELOG do
    Msg(LATEST_CHANGELOG[i])
  end
end

local function ResetPosition()
  db.point = "CENTER"
  db.x = 0
  db.y = 0
  db.minimapAngle = 225
  if type(db.minimap) ~= "table" then
    db.minimap = {}
  end
  db.minimap.minimapPos = 225
  ApplyFramePosition()
  RefreshMinimapButton()
  MarkDirty()
  Msg("Position reset.")
end

local function GetHealerAlertStatus()
  if not db.healerAlerts then
    return "Alerts are OFF. Enable them in the Alerts section."
  end
  if not IsInGroupNow() then
    return "Waiting for a party or raid."
  end
  if IsChatMessagingLocked(false) then
    return "Paused: Forever has locked group chat."
  end
  if C_ChatInfo and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted
    and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted()
  then
    return "Paused: this realm restricts outgoing addon chat."
  end
  if not IsAlertSender() then
    return db.alertSenderMode == "leader"
      and "Waiting: only the group leader may announce in Leader mode."
      or "Another addon user is the selected announcer."
  end
  if healerAlertRestrictedCount > 0 then
    return string.format("Paused for %d healer(s): Forever makes their mana secret.", healerAlertRestrictedCount)
  end
  if healerAlertReadableCount == 0 then
    return "No living, connected healers detected. Check Roles."
  end
  if lastChatError then
    return lastChatError
  end
  return string.format("Ready: watching %d healer(s). %d message(s) queued.", healerAlertReadableCount, #healerAlertQueue)
end

local function RefreshOptionsUI()
  if not optionsFrame then
    return
  end

  if optionsButtons.view then
    optionsButtons.view:SetText(db.view == "healers" and "Healers" or "All mana users")
  end
  if optionsButtons.mode then
    optionsButtons.mode:SetText(db.mode == "mean" and "Mean" or "Weighted")
  end
  if optionsButtons.sort then
    optionsButtons.sort:SetText(db.sort == "high" and "Highest first" or "Lowest first")
  end
  if optionsButtons.offline then
    optionsButtons.offline:SetText(db.showOffline and "On" or "Off")
  end
  if optionsButtons.alerts then
    optionsButtons.alerts:SetText(db.healerAlerts and "On" or "Off")
  end
  if optionsButtons.innervateMarkers then
    optionsButtons.innervateMarkers:SetText(db.showInnervateMarkers and "On" or "Off")
  end
  if optionsButtons.sender then
    optionsButtons.sender:SetText(db.alertSenderMode == "auto" and "Auto single sender" or "Leader only")
  end
  if optionsButtons.autogroup then
    optionsButtons.autogroup:SetText(db.autoGroupVisibility and "On" or "Off")
  end
  if optionsButtons.readability then
    optionsButtons.readability:SetText(db.readability == "readable" and "Roomy" or "Compact")
  end
  if optionsButtons.lock then
    optionsButtons.lock:SetText(db.locked and "Locked" or "Unlocked")
  end
  if optionsButtons.visible then
    optionsButtons.visible:SetText(db.visible and "Shown" or "Hidden")
  end
  if optionsButtons.minimap then
    optionsButtons.minimap:SetText(db.minimap.hide and "Hidden" or "Visible")
  end
  if optionsStatusText then
    optionsStatusText:SetText(GetHealerAlertStatus())
  end
end

local function ToggleOptionsUI()
  if not optionsFrame then
    return
  end

  if optionsFrame:IsShown() then
    optionsFrame:Hide()
  else
    RefreshOptionsUI()
    optionsFrame:Show()
  end
end

local function NextRoleToken(role)
  if role == "HEALER" then return "TANK" end
  if role == "TANK" then return "DAMAGER" end
  if role == "DAMAGER" then return nil end
  return "HEALER"
end

local function RefreshRoleOverrideUI()
  if not roleFrame or not roleFrame:IsShown() then
    return
  end

  AddGroupUnits()
  local seen = {}
  local list = {}
  for i = 1, #units do
    local unit = units[i]
    if UnitExistsSafe(unit) then
      local _, classFile = UnitClass(unit)
      if IsAccessibleValue(classFile) and UnitUsesMana(unit, classFile) then
        local name = GetUnitDisplayName(unit)
        local key = NormalizeName(name)
        if key and not seen[key] then
          seen[key] = true
          list[#list + 1] = {
            name = name,
            key = key,
            automaticRole = GetAutomaticRole(unit, classFile),
          }
        end
      end
    end
  end

  table.sort(list, function(a, b) return a.name < b.name end)

  local pageCount = math.max(1, math.ceil(#list / ROLE_ROWS_PER_PAGE))
  rolePage = math.max(1, math.min(rolePage, pageCount))
  local pageStart = ((rolePage - 1) * ROLE_ROWS_PER_PAGE) + 1

  for i = 1, #roleRows do
    local row = roleRows[i]
    local item = list[pageStart + i - 1]
    if item then
      local role = db.roleOverrides[item.key]
      local roleText = role or ("AUTO:" .. item.automaticRole)
      row.name = item.name
      row.key = item.key
      row:SetText(string.format("%s [%s]", item.name, roleText))
      row:Show()
    else
      row.name = nil
      row.key = nil
      row:Hide()
    end
  end

  if rolePageText then
    rolePageText:SetText(string.format("Page %d / %d", rolePage, pageCount))
  end
  if rolePreviousButton then
    rolePreviousButton:SetEnabled(rolePage > 1)
  end
  if roleNextButton then
    roleNextButton:SetEnabled(rolePage < pageCount)
  end
end

local function CreateRoleOverrideUI()
  roleFrame = CreateFrame("Frame", "RaidManaForeverRoleFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  roleFrame:SetSize(340, 300)
  roleFrame:SetPoint("CENTER", UIParent, "CENTER", 250, 0)
  roleFrame:SetFrameStrata("DIALOG")
  roleFrame:SetMovable(true)
  roleFrame:EnableMouse(true)
  roleFrame:RegisterForDrag("LeftButton")
  roleFrame:SetClampedToScreen(true)
  roleFrame:Hide()

  roleFrame:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true,
    tileSize = 8,
    edgeSize = 8,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  roleFrame:SetBackdropColor(0, 0, 0, 0.9)
  roleFrame:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)

  roleFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  roleFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  roleFrame:SetScript("OnShow", RefreshRoleOverrideUI)

  local title = roleFrame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  title:SetPoint("TOP", roleFrame, "TOP", 0, -10)
  title:SetText("Role Overrides (Click to Cycle)")

  local note = roleFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  note:SetPoint("TOP", roleFrame, "TOP", 0, -28)
  note:SetText("AUTO -> HEALER -> TANK -> DAMAGER -> AUTO")

  local closeButton = CreateFrame("Button", nil, roleFrame, "UIPanelCloseButton")
  closeButton:SetPoint("TOPRIGHT", roleFrame, "TOPRIGHT", -2, -2)

  for i = 1, ROLE_ROWS_PER_PAGE do
    local b = CreateFrame("Button", nil, roleFrame, "UIPanelButtonTemplate")
    b:SetSize(300, 20)
    b:SetPoint("TOP", roleFrame, "TOP", 0, -44 - ((i - 1) * 21))
    b:SetScript("OnClick", function(self)
      if not self.key then return end
      if not CanManageOverrides() then
        Msg("Only group leader can edit overrides.")
        return
      end
      local nextRole = NextRoleToken(db.roleOverrides[self.key])
      db.roleOverrides[self.key] = nextRole
      if nextRole then
        BroadcastOverrideSet(self.key, nextRole)
      else
        BroadcastOverrideDelete(self.key)
      end
      MarkDirty()
      RefreshRoleOverrideUI()
    end)
    b:Hide()
    roleRows[i] = b
  end

  rolePreviousButton = CreateFrame("Button", nil, roleFrame, "UIPanelButtonTemplate")
  rolePreviousButton:SetSize(70, 20)
  rolePreviousButton:SetPoint("BOTTOMLEFT", roleFrame, "BOTTOMLEFT", 12, 10)
  rolePreviousButton:SetText("Previous")
  rolePreviousButton:SetScript("OnClick", function()
    rolePage = math.max(1, rolePage - 1)
    RefreshRoleOverrideUI()
  end)

  rolePageText = roleFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  rolePageText:SetPoint("BOTTOM", roleFrame, "BOTTOM", 0, 15)
  rolePageText:SetText("Page 1 / 1")

  roleNextButton = CreateFrame("Button", nil, roleFrame, "UIPanelButtonTemplate")
  roleNextButton:SetSize(70, 20)
  roleNextButton:SetPoint("BOTTOMRIGHT", roleFrame, "BOTTOMRIGHT", -12, 10)
  roleNextButton:SetText("Next")
  roleNextButton:SetScript("OnClick", function()
    rolePage = rolePage + 1
    RefreshRoleOverrideUI()
  end)
end

local function HandleSlash(msg)
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  local restRaw = rest or ""
  cmd = (cmd or ""):lower()
  rest = restRaw:lower()

  if cmd == "" then
    PrintHelp()
    return
  end

  if cmd == "show" then
    db.visible = true
    mainFrame:Show()
    Msg("Shown.")
    return
  end

  if cmd == "hide" then
    db.visible = false
    mainFrame:Hide()
    Msg("Hidden.")
    return
  end

  if cmd == "lock" then
    db.locked = true
    ApplyFrameSettings()
    Msg("Frame locked.")
    return
  end

  if cmd == "unlock" then
    db.locked = false
    ApplyFrameSettings()
    Msg("Frame unlocked.")
    return
  end

  if cmd == "reset" then
    ResetPosition()
    return
  end

  if cmd == "view" then
    if rest == "all" or rest == "healers" then
      db.view = rest
      MarkDirty()
      Msg("View set to " .. rest .. ".")
    else
      Msg("Usage: /raidmana view all | healers")
    end
    return
  end

  if cmd == "mode" then
    if rest == "weighted" or rest == "mean" then
      db.mode = rest
      MarkDirty()
      Msg("Mode set to " .. rest .. ".")
    else
      Msg("Usage: /raidmana mode weighted | mean")
    end
    return
  end

  if cmd == "sort" then
    if rest == "low" or rest == "high" then
      db.sort = rest
      MarkDirty()
      Msg("Sort set to " .. rest .. ".")
    else
      Msg("Usage: /raidmana sort low | high")
    end
    return
  end

  if cmd == "offline" then
    if rest == "on" then
      db.showOffline = true
      MarkDirty()
      Msg("Offline units enabled.")
    elseif rest == "off" then
      db.showOffline = false
      MarkDirty()
      Msg("Offline units disabled.")
    else
      Msg("Usage: /raidmana offline on | off")
    end
    return
  end

  if cmd == "alerts" then
    if rest == "on" then
      db.healerAlerts = true
      Msg("Healer alerts enabled.")
    elseif rest == "off" then
      db.healerAlerts = false
      wipe(healerAlertQueue)
      Msg("Healer alerts disabled.")
    else
      Msg("Usage: /raidmana alerts on | off")
    end
    RefreshOptionsUI()
    return
  end

  if cmd == "innervate" then
    if rest == "on" then
      db.showInnervateMarkers = true
      MarkDirty()
      Msg("Innervate markers enabled.")
    elseif rest == "off" then
      db.showInnervateMarkers = false
      MarkDirty()
      Msg("Innervate markers disabled.")
    else
      Msg("Usage: /raidmana innervate on | off")
    end
    RefreshOptionsUI()
    return
  end

  if cmd == "sender" then
    if rest == "leader" or rest == "auto" then
      db.alertSenderMode = rest
      Msg("Alert sender mode set to " .. rest .. ".")
    else
      Msg("Usage: /raidmana sender leader | auto")
    end
    RefreshOptionsUI()
    return
  end

  if cmd == "autogroup" then
    if rest == "on" then
      db.autoGroupVisibility = true
      ApplyAutoGroupVisibility()
      ApplyFrameSettings()
      Msg("Auto group visibility enabled.")
    elseif rest == "off" then
      db.autoGroupVisibility = false
      Msg("Auto group visibility disabled.")
    else
      Msg("Usage: /raidmana autogroup on | off")
    end
    return
  end

  if cmd == "readability" then
    if rest == "normal" or rest == "readable" then
      db.readability = rest
      MarkDirty()
      Msg("Readability set to " .. rest .. ".")
    else
      Msg("Usage: /raidmana readability normal | readable")
    end
    return
  end

  do
    local action = nil
    local arg1 = ""
    local arg2 = ""

    if cmd == "override" then
      action, arg1, arg2 = restRaw:match("^(%S+)%s*(%S*)%s*(.-)$")
      action = (action or ""):lower()
      arg1 = arg1 or ""
      arg2 = (arg2 or ""):lower()
    elseif cmd == "set" or cmd == "remove" or cmd == "list" or cmd == "clear" then
      action = cmd
      local a1, a2 = restRaw:match("^(%S*)%s*(.-)$")
      arg1 = a1 or ""
      arg2 = (a2 or ""):lower()
    end

    if action then
      if type(db.roleOverrides) ~= "table" then
        db.roleOverrides = {}
      end

      if action == "set" then
        if not CanManageOverrides() then
          Msg("Only group leader can edit overrides.")
          return
        end
        if arg1 == "" or arg2 == "" then
          Msg("Usage: /raidmana set <name> healer|tank|dps")
          return
        end

        local roleToken = string.upper(arg2)
        if roleToken == "DPS" then
          roleToken = "DAMAGER"
        end

        if roleToken ~= "HEALER" and roleToken ~= "TANK" and roleToken ~= "DAMAGER" then
          Msg("Role must be healer, tank, or dps.")
          return
        end

        local key = NormalizeName(arg1)
        if not key then
          Msg("Invalid name.")
          return
        end

        db.roleOverrides[key] = roleToken
        BroadcastOverrideSet(key, roleToken)
        MarkDirty()
        Msg(string.format("Override set: %s -> %s", key, roleToken))
        return
      end

      if action == "remove" then
        if not CanManageOverrides() then
          Msg("Only group leader can edit overrides.")
          return
        end
        if arg1 == "" then
          Msg("Usage: /raidmana remove <name>")
          return
        end

        local key = NormalizeName(arg1)
        if not key then
          Msg("Invalid name.")
          return
        end

        db.roleOverrides[key] = nil
        BroadcastOverrideDelete(key)
        MarkDirty()
        Msg("Override removed: " .. key)
        return
      end

      if action == "list" then
        local keys = {}
        for name in pairs(db.roleOverrides) do
          keys[#keys + 1] = name
        end
        table.sort(keys)

        if #keys == 0 then
          Msg("No overrides set.")
        else
          Msg("Role overrides:")
          for i = 1, #keys do
            Msg(string.format("- %s: %s", keys[i], db.roleOverrides[keys[i]]))
          end
        end
        return
      end

      if action == "clear" then
        if not CanManageOverrides() then
          Msg("Only group leader can edit overrides.")
          return
        end
        wipe(db.roleOverrides)
        BroadcastOverrideClear()
        MarkDirty()
        Msg("All role overrides cleared.")
        return
      end

      Msg("Usage: /raidmana set|remove|list|clear ...")
      return
    end
  end

  if cmd == "options" then
    ToggleOptionsUI()
    return
  end

  if cmd == "changelog" then
    PrintChangelog()
    return
  end

  PrintHelp()
end

local function CreateOptionsUI()
  optionsFrame = CreateFrame("Frame", "RaidManaForeverOptionsFrame", UIParent, "BackdropTemplate")
  optionsFrame:SetSize(640, 636)
  optionsFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  optionsFrame:SetFrameStrata("DIALOG")
  optionsFrame:SetMovable(true)
  optionsFrame:EnableMouse(true)
  optionsFrame:RegisterForDrag("LeftButton")
  optionsFrame:SetClampedToScreen(true)
  optionsFrame:Hide()
  optionsFrame:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 8, edgeSize = 8,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  optionsFrame:SetBackdropColor(0.035, 0.055, 0.085, 0.98)
  optionsFrame:SetBackdropBorderColor(0.2, 0.55, 0.8, 1)
  optionsFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  optionsFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

  local function textRegion(parent, text, x, y, width, height, font)
    local label = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    label:SetWidth(width)
    label:SetHeight(height)
    label:SetJustifyH("LEFT")
    label:SetJustifyV("TOP")
    label:SetWordWrap(true)
    label:SetText(text)
    return label
  end

  textRegion(optionsFrame, "Raid Mana Forever", 18, 14, 560, 24, "GameFontNormalLarge")
  textRegion(optionsFrame, "Settings", 18, 38, 560, 16)
  local close = CreateFrame("Button", nil, optionsFrame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", optionsFrame, "TOPRIGHT", -4, -4)

  local function section(key, title, x, y, height)
    local panel = CreateFrame("Frame", "RaidManaForeverSettings" .. key, optionsFrame, "BackdropTemplate")
    panel:SetSize(294, height)
    panel:SetPoint("TOPLEFT", optionsFrame, "TOPLEFT", x, -y)
    panel:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 8, insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    panel:SetBackdropColor(0.07, 0.10, 0.14, 1)
    panel:SetBackdropBorderColor(0.18, 0.26, 0.34, 1)
    textRegion(panel, title, 14, 12, 266, 20, "GameFontNormal")
    return panel
  end

  local function control(panel, key, label, y, action)
    textRegion(panel, label, 14, y + 5, 132, 18)
    local button = CreateFrame("Button", "RaidManaForeverSetting_" .. key, panel, "UIPanelButtonTemplate")
    button:SetSize(124, 24)
    button:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -y)
    button:SetScript("OnClick", function()
      action()
      MarkDirty()
      RefreshOptionsUI()
    end)
    optionsButtons[key] = button
    return button
  end

  local display = section("Display", "Display", 16, 64, 280)
  control(display, "view", "Players shown", 44, function()
    db.view = db.view == "all" and "healers" or "all"
  end)
  control(display, "mode", "Average calculation", 76, function()
    db.mode = db.mode == "weighted" and "mean" or "weighted"
  end)
  control(display, "sort", "Mana order", 108, function()
    db.sort = db.sort == "low" and "high" or "low"
  end)
  control(display, "offline", "Show offline players", 140, function() db.showOffline = not db.showOffline end)
  control(display, "readability", "Row spacing", 172, function()
    db.readability = db.readability == "normal" and "readable" or "normal"
  end)
  control(display, "lock", "Frame movement", 204, function()
    db.locked = not db.locked
    ApplyFrameSettings()
  end)
  control(display, "visible", "Mana window", 236, function()
    db.visible = not db.visible
    ApplyFrameSettings()
  end)

  local alerts = section("Alerts", "Healer alerts", 330, 64, 280)
  control(alerts, "alerts", "Group announcements", 44, function()
    db.healerAlerts = not db.healerAlerts
    if not db.healerAlerts then wipe(healerAlertQueue) end
  end)
  control(alerts, "sender", "Who announces", 76, function()
    db.alertSenderMode = db.alertSenderMode == "leader" and "auto" or "leader"
  end)
  control(alerts, "innervateMarkers", "Innervate markers", 108, function()
    db.showInnervateMarkers = not db.showInnervateMarkers
  end)
  control(alerts, "test", "Check group chat", 140, function()
    local channel = GetAlertChatChannel()
    local result
    if not channel then
      result = "Join a party or raid to send a test."
    elseif IsChatMessagingLocked(true) then
      result = "Test blocked: the client restricts outgoing chat."
    elseif SendChatMessageSafe("[Raid Mana Forever] Test message - group chat is available.", channel) then
      result = "Test submitted to " .. channel .. "."
    else
      result = lastChatError or "No chat API is available."
    end
    optionsTestText:SetText(result)
  end):SetText("Send test")
  textRegion(alerts, "LOW below 25%; CRITICAL below 10%.\nMessages are spaced 1.5 seconds apart.\nForever can block automatic alerts when mana is secret or chat is locked.", 14, 178, 266, 86)

  local roles = section("Roles", "Roles", 16, 356, 148)
  control(roles, "roles", "Healer / tank / DPS", 44, function()
    if roleFrame:IsShown() then roleFrame:Hide() else roleFrame:Show() end
  end):SetText("Assign roles")
  textRegion(roles, "Manual assignments take priority, then group roles, then class fallback.\nShared assignments are edited by the leader.", 14, 80, 266, 58)

  local minimap = section("Minimap", "Minimap & visibility", 330, 356, 148)
  control(minimap, "minimap", "Minimap button", 44, function()
    db.minimap.hide = not db.minimap.hide
    RefreshMinimapButton()
  end)
  control(minimap, "autogroup", "Hide when solo", 76, function()
    db.autoGroupVisibility = not db.autoGroupVisibility
    ApplyAutoGroupVisibility()
    ApplyFrameSettings()
  end)
  control(minimap, "reset", "Window / icon position", 108, ResetPosition):SetText("Reset position")

  textRegion(optionsFrame, "Alert status", 18, 520, 604, 18, "GameFontNormal")
  optionsStatusText = textRegion(optionsFrame, "", 18, 544, 604, 34)
  optionsTestText = textRegion(optionsFrame, "Right-click the minimap icon or use the AddOn Compartment to open settings.", 18, 586, 604, 34)
  optionsFrame:SetScript("OnShow", RefreshOptionsUI)
end

local function BackgroundUpdate(_, elapsed)
  if not db or not mainFrame then
    return
  end

  elapsedSinceUpdate = elapsedSinceUpdate + elapsed
  commElapsed = commElapsed + elapsed
  ProcessAddonMessageQueue(elapsed)
  ProcessHealerAlertQueue(elapsed)
  if elapsedSinceUpdate < UPDATE_INTERVAL then return end
  elapsedSinceUpdate = 0
  EvaluateHealerAlerts()
  if optionsFrame and optionsFrame:IsShown() then
    RefreshOptionsUI()
  end

  if commElapsed >= COMM_INTERVAL then
    commElapsed = 0
    if IsInGroupNow() then
      local selfKey = GetPlayerKey()
      if selfKey then
        addonPeersByName[selfKey] = GetTime and GetTime() or 0
      end
      SendAddonPing()
    end
  end

  local now = GetTime and GetTime() or 0
  for nameKey, untilTime in pairs(recentDropUntilByName) do
    if untilTime <= now then
      recentDropUntilByName[nameKey] = nil
      dirty = true
    end
  end

  if dirty then
    dirty = false
    if mainFrame:IsShown() then
      Render()
    else
      BuildEntries()
    end
  end
end

local function CreateMainFrame()
  mainFrame = CreateFrame("Frame", "RaidManaForeverFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  mainFrame:SetWidth(300)
  mainFrame:SetHeight(32)
  mainFrame:SetClampedToScreen(true)
  mainFrame:SetMovable(true)
  mainFrame:EnableMouse(true)
  mainFrame:RegisterForDrag("LeftButton")

  if ENABLE_BACKGROUND then
    mainFrame:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true,
      tileSize = 8,
      edgeSize = 8,
      insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    mainFrame:SetBackdropColor(0, 0, 0, 0.25)
    mainFrame:SetBackdropBorderColor(0.3, 0.3, 0.3, 0.6)
  end

  mainFrame:SetScript("OnDragStart", function(self)
    if not db.locked then
      self:StartMoving()
    end
  end)

  mainFrame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SaveFramePosition()
  end)

  headerText = mainFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  headerText:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 6, -6)
  headerText:SetJustifyH("LEFT")
  headerText:SetWidth(288)
  headerText:SetWordWrap(false)
  headerText:SetText("Average Mana (All): 0.0%")

  for i = 1, MAX_LINES do
    local fs = mainFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetWidth(216)
    fs:SetWordWrap(false)
    fs:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 6, -6 - (i * 13))
    fs:Hide()
    linePool[i] = fs

    local value = mainFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    value:SetJustifyH("RIGHT")
    value:SetWidth(64)
    value:SetWordWrap(false)
    value:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -6, -6 - (i * 13))
    value:Hide()
    valuePool[i] = value
  end

end

local function HandleLauncherClick(button)
  if button == "RightButton" then
    ToggleOptionsUI()
    return
  end

  db.visible = not db.visible
  ApplyFrameSettings()
  RefreshOptionsUI()
end

local function AddLauncherTooltip(tooltip)
  tooltip:AddLine("Raid Mana Forever")
  tooltip:AddLine("Left Click: Show/Hide", 0.8, 0.8, 0.8)
  tooltip:AddLine("Right Click: Options UI", 0.8, 0.8, 0.8)
  tooltip:AddLine("Drag: Move button", 0.8, 0.8, 0.8)
end

local function CreateNativeMinimapButton()
  if not Minimap then
    return
  end

  nativeMinimapButton = CreateFrame("Button", "RaidManaForeverMinimapButton", Minimap)
  nativeMinimapButton:SetSize(32, 32)
  nativeMinimapButton:SetFrameStrata("MEDIUM")
  nativeMinimapButton:SetFrameLevel((Minimap.GetFrameLevel and Minimap:GetFrameLevel() or 0) + 8)
  nativeMinimapButton:SetMovable(true)
  nativeMinimapButton:SetClampedToScreen(true)
  nativeMinimapButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  nativeMinimapButton:RegisterForDrag("LeftButton")
  nativeMinimapButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local background = nativeMinimapButton:CreateTexture(nil, "BACKGROUND")
  background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  background:SetSize(24, 24)
  background:SetPoint("CENTER")

  local icon = nativeMinimapButton:CreateTexture(nil, "ARTWORK")
  icon:SetTexture("Interface\\AddOns\\RaidManaForever\\RaidManaForever.png")
  icon:SetSize(22, 22)
  icon:SetPoint("CENTER")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  local border = nativeMinimapButton:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(54, 54)
  border:SetPoint("TOPLEFT")

  nativeMinimapButton:SetScript("OnClick", function(_, button)
    HandleLauncherClick(button)
  end)
  nativeMinimapButton:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      AddLauncherTooltip(GameTooltip)
      GameTooltip:Show()
    end
  end)
  nativeMinimapButton:SetScript("OnLeave", function()
    if GameTooltip then
      GameTooltip:Hide()
    end
  end)
  nativeMinimapButton:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      if not GetCursorPosition or not Minimap.GetCenter then
        return
      end
      local scale = Minimap.GetEffectiveScale and Minimap:GetEffectiveScale() or 1
      local cursorX, cursorY = GetCursorPosition()
      local minimapX, minimapY = Minimap:GetCenter()
      local relativeX = (cursorX / scale) - minimapX
      local relativeY = (cursorY / scale) - minimapY
      local angleFunction = math.atan2 or _G.atan2
      if not angleFunction then
        return
      end
      local angle = math.deg(angleFunction(relativeY, relativeX))
      if angle < 0 then angle = angle + 360 end
      db.minimap.minimapPos = angle
      db.minimapAngle = angle
      ApplyNativeMinimapPosition()
    end)
  end)
  nativeMinimapButton:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
  end)

  ApplyNativeMinimapPosition()
end

local function CreateMinimapButton()
  local libStub = _G.LibStub
  local ldb = libStub and libStub("LibDataBroker-1.1", true)
  libDBIcon = libStub and libStub("LibDBIcon-1.0", true) or nil

  if ldb and libDBIcon then
    SyncMinimapSettings()
    ldbObject = ldb:NewDataObject(ADDON_NAME, {
      type = "data source",
      text = ADDON_NAME,
      icon = "Interface\\AddOns\\RaidManaForever\\RaidManaForever.png",
      OnClick = function(_, button)
        HandleLauncherClick(button)
      end,
      OnTooltipShow = AddLauncherTooltip,
    })
    libDBIcon:Register(ADDON_NAME, ldbObject, db.minimap)
    RefreshMinimapButton()
    return
  end

  libDBIcon = nil
  CreateNativeMinimapButton()
end

_G.RaidManaForever_OnAddonCompartmentClick = function()
  if db and optionsFrame then
    ToggleOptionsUI()
  end
end

_G.RaidManaForever_OnAddonCompartmentEnter = function(_, button)
  if GameTooltip and button then
    GameTooltip:SetOwner(button, "ANCHOR_LEFT")
    AddLauncherTooltip(GameTooltip)
    GameTooltip:Show()
  end
end

_G.RaidManaForever_OnAddonCompartmentLeave = function()
  if GameTooltip then
    GameTooltip:Hide()
  end
end

local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnUpdate", BackgroundUpdate)
eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4)
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON_NAME then return end

    _G[DB_NAME] = _G[DB_NAME] or {}
    db = _G[DB_NAME]
    CopyDefaults(db, DEFAULTS)
    SyncMinimapSettings()
    RegisterAddonPrefix()

    CreateMainFrame()
    CreateRoleOverrideUI()
    CreateOptionsUI()
    CreateMinimapButton()
    ApplyAutoGroupVisibility()
    ApplyFrameSettings()

    SLASH_RAIDMANAFOREVER1 = "/raidmana"
    SLASH_RAIDMANAFOREVER2 = "/rmana"
    SlashCmdList.RAIDMANAFOREVER = HandleSlash

    MarkDirty()
    return
  end

  if event == "CHAT_MSG_ADDON" then
    local prefix = arg1
    local msg = arg2
    local senderName = arg4

    if prefix ~= COMM_PREFIX then
      return
    end

    if msg == "PING" and senderName then
      local senderKey = NormalizeName(senderName)
      if senderKey then
        local now = GetTime and GetTime() or 0
        local wasKnown = addonPeersByName[senderKey] and (now - addonPeersByName[senderKey] <= COMM_STALE)
        addonPeersByName[senderKey] = now
        local myKey = GetPlayerKey()
        local leaderKey = GetGroupLeaderKey()
        local syncStale = (now - lastOverrideFullSyncAt) >= COMM_STALE
        if (not wasKnown or syncStale) and CanManageOverrides() and myKey and leaderKey and myKey == leaderKey then
          BroadcastOverrideFullSync()
        end
      end
      return
    end

    if senderName then
      local senderKey = NormalizeName(senderName)
      local leaderKey = GetGroupLeaderKey()
      if not senderKey or not leaderKey or senderKey ~= leaderKey then
        return
      end

      if string.sub(msg, 1, 9) == "OVR_SYNC:" then
        ApplyOverrideSyncChunk(senderKey, msg)
      elseif string.sub(msg, 1, 9) == "OVR_FULL:" then
        ApplySerializedOverrides(string.sub(msg, 10))
      elseif string.sub(msg, 1, 8) == "OVR_SET:" then
        local key, role = string.match(string.sub(msg, 9), "^([^:]+):([^:]+)$")
        if key and #key <= MAX_NAME_KEY_LENGTH and IsValidRole(role) then
          if type(db.roleOverrides) ~= "table" then db.roleOverrides = {} end
          db.roleOverrides[key] = role
          MarkDirty()
        end
      elseif string.sub(msg, 1, 8) == "OVR_DEL:" then
        local key = string.sub(msg, 9)
        if key and key ~= "" and #key <= MAX_NAME_KEY_LENGTH then
          if type(db.roleOverrides) ~= "table" then db.roleOverrides = {} end
          db.roleOverrides[key] = nil
          MarkDirty()
        end
      elseif msg == "OVR_CLR" then
        if type(db.roleOverrides) ~= "table" then db.roleOverrides = {} end
        wipe(db.roleOverrides)
        MarkDirty()
      end
    end
    return
  end

  if event == "PLAYER_ENTERING_WORLD" or event == "RAID_ROSTER_UPDATE" or event == "PARTY_MEMBERS_CHANGED" or event == "GROUP_ROSTER_UPDATE" then
    ApplyAutoGroupVisibility()
    ApplyFrameSettings()
    if not IsInGroupNow() then
      wipe(addonMessageQueue)
    end
    local selfKey = GetPlayerKey()
    if selfKey then
      addonPeersByName[selfKey] = GetTime and GetTime() or 0
    end
    SendAddonPing()
    BroadcastOverrideFullSync()
    if roleFrame and roleFrame:IsShown() then
      RefreshRoleOverrideUI()
    end
    MarkDirty()
    return
  end

  if event == "UNIT_POWER" or event == "UNIT_POWER_UPDATE" or event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER" then
    if not IsAccessibleValue(arg2) then
      MarkDirty()
      return
    end
    if arg2 and arg2 ~= "MANA" and arg2 ~= 0 and arg2 ~= "0" then
      return
    end
    MarkDirty()
    return
  end

  if event == "UNIT_AURA" or event == "UNIT_DISPLAYPOWER" or event == "UPDATE_SHAPESHIFT_FORM" then
    MarkDirty()
    return
  end

  if event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit = arg1
    local spellId = arg3
    if IsAccessibleValue(spellId) and spellId == INNERVATE_SPELL_ID and UnitExistsSafe(unit) then
      local sourceName = GetUnitDisplayName(unit)
      if sourceName then
        RecordInnervateCast(sourceName)
        MarkDirty()
      end
    end
    return
  end

  if event == "ADDON_RESTRICTION_STATE_CHANGED" then
    if not IsChatMessagingLocked(true) then
      SendAddonPing()
      BroadcastOverrideFullSync()
    end
    MarkDirty()
    return
  end
end)

eventFrame:RegisterEvent("ADDON_LOADED")
SafeRegister(eventFrame, "PLAYER_ENTERING_WORLD")
SafeRegister(eventFrame, "RAID_ROSTER_UPDATE")
SafeRegister(eventFrame, "PARTY_MEMBERS_CHANGED")
SafeRegister(eventFrame, "GROUP_ROSTER_UPDATE")
SafeRegister(eventFrame, "UNIT_POWER_UPDATE")
SafeRegister(eventFrame, "UNIT_POWER")
SafeRegister(eventFrame, "UNIT_POWER_FREQUENT")
SafeRegister(eventFrame, "UNIT_MAXPOWER")
SafeRegister(eventFrame, "UNIT_AURA")
SafeRegister(eventFrame, "UNIT_DISPLAYPOWER")
SafeRegister(eventFrame, "UPDATE_SHAPESHIFT_FORM")
SafeRegister(eventFrame, "CHAT_MSG_ADDON")
SafeRegister(eventFrame, "UNIT_SPELLCAST_SUCCEEDED")
SafeRegister(eventFrame, "ADDON_RESTRICTION_STATE_CHANGED")
