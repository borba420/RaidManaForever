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

local MANA_CLASSES = {
  DRUID = true,
  HUNTER = true,
  MAGE = true,
  PALADIN = true,
  PRIEST = true,
  SHAMAN = true,
  WARLOCK = true,
}
local ROLE_ORDER = { HEALER = 1, DAMAGER = 2, TANK = 3 }

local DEFAULTS = {
  visible = true,
  showManaHeader = true,
  locked = false,
  scale = 1.0,
  width = 300,
  point = "CENTER",
  x = 0,
  y = 0,
  view = "all",
  mode = "weighted",
  sort = "roles",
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
  "v0.1.0-beta.8",
  "- Default order: healers, DPS, tanks, then unassigned; class and name A-Z.",
  "- Role/class/name sorting stays active while mana is secret.",
  "- Auto prefers an addon-running leader, then the first addon user alphabetically.",
  "- Visible mana refreshes every 0.2 seconds, with client-evaluated urgency colors.",
  "- Removes duplicate aura scans, discarded alert text, and unchanged settings writes.",
}

local db
local dirty = true
local elapsedSinceUpdate = 0

local mainFrame
local headerText
local mainStatusText
local headerOffset = 0
local lineHitboxes = {}
local IsInGroupNow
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
local cooldownRefreshElapsed = 0
local roleEditNote
local manaSortRestricted = false
local alertElectionSignature
local alertElectionReadyAt = 0
local lastAutoAnnouncer
local lastAutoRoster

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

-- The client evaluates this curve; Lua never compares its secret result.
local function CreateManaColorCurve()
  if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor
    and Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step) then return nil end
  local curve = C_CurveUtil.CreateColorCurve()
  curve:SetType(Enum.LuaCurveType.Step)
  curve:AddPoint(0, CreateColor(1, 0.2, 0.2, 1))
  curve:AddPoint(0.10, CreateColor(1, 0.55, 0.1, 1))
  curve:AddPoint(0.25, CreateColor(1, 1, 0.2, 1))
  curve:AddPoint(0.70, CreateColor(0.2, 1, 0.2, 1))
  return curve
end
local MANA_COLOR_CURVE = CreateManaColorCurve()

local function ApplySecretManaColor(fontString, unit)
  fontString:SetTextColor(0.35, 0.75, 1.0, 1.0)
  if not MANA_COLOR_CURVE or not UnitPowerPercent then return end
  -- Some beta builds do not support color curves for power yet. Keep the
  -- percentage usable on those builds, with the existing neutral fallback.
  pcall(function()
    local color = UnitPowerPercent(unit, Enum.PowerType.Mana, false, MANA_COLOR_CURVE)
    fontString:SetTextColor(color:GetRGBA())
  end)
end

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

local function GetDruidAuras(unit)
  local inShapeshift, manaHidden, hasInnervate = false, false, false
  for i = 1, 40 do
    local name, spellId, restricted = GetHelpfulAura(unit, i)
    if restricted then
      return inShapeshift, manaHidden, hasInnervate, false
    end
    if not name and not spellId then
      break
    end
    if spellId == INNERVATE_SPELL_ID or name == INNERVATE_NAME then
      hasInnervate = true
    end
    if (spellId and DRUID_NONCAST_FORM_SPELL_SET[spellId]) or (name and DRUID_NONCAST_FORM_NAMES[name]) then
      inShapeshift = true
    end
    if (spellId and DRUID_MANA_HIDDEN_FORM_SPELL_SET[spellId]) or (name and DRUID_MANA_HIDDEN_FORM_NAMES[name]) then
      manaHidden = true
    end
  end
  return inShapeshift, manaHidden, hasInnervate, true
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
  db.scale = math.max(0.7, math.min(1.5, tonumber(db.scale) or 1))
  db.width = math.max(260, math.min(600, tonumber(db.width) or 300))
  mainFrame:SetScale(db.scale)
  mainFrame:SetWidth(db.width)
  ApplyFramePosition()

  if db.locked then
    mainFrame:EnableMouse(false)
  else
    mainFrame:EnableMouse(true)
  end

  for _, row in ipairs(lineHitboxes) do row:EnableMouse(not db.locked) end
  if db.visible and (not db.autoGroupVisibility or IsInGroupNow()) then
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
  nativeMinimapButton:SetShown(not db.minimap.hide)
  if nativeMinimapButton.GetParent and nativeMinimapButton:GetParent() ~= Minimap then return end
  local angle = math.rad(db.minimap.minimapPos or 225)
  local x, y = math.cos(angle), math.sin(angle)
  local radius = 80
  if GetMinimapShape and GetMinimapShape() == "SQUARE" then radius = radius / math.max(math.abs(x), math.abs(y)) end
  nativeMinimapButton:ClearAllPoints()
  nativeMinimapButton:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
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
  local role = db.roleOverrides[key]
  if role == "HEALER" or role == "TANK" or role == "DAMAGER" then return role end
  return nil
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

local function GetAutomaticRole(unit)
  if UnitGroupRolesAssigned then
    local ok, assignedRole = pcall(UnitGroupRolesAssigned, unit)
    if ok and IsAccessibleValue(assignedRole) and IsValidRole(assignedRole) then
      return assignedRole
    end
  end
  -- A healing-capable class does not establish the player's current role.
  return "NONE"
end

local function GetDisplayRole(unit, name)
  return GetOverrideRoleByName(name) or GetAutomaticRole(unit)
end

local function GetReadabilitySettings()
  if db.readability == "readable" then
    return "GameFontHighlightSmall", 14
  end
  return "GameFontHighlightSmall", 13
end

IsInGroupNow = function()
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
  if IsInGroup and LE_PARTY_CATEGORY_INSTANCE then
    local inInstanceGroup = IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
    if IsAccessibleValue(inInstanceGroup) and inInstanceGroup then
      return "INSTANCE_CHAT"
    end
  end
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

local function AreAddonCommsRestricted()
  return C_ChatInfo and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted
    and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted() or false
end

local function GetReadableManaPercent(unit, manaType, currentMana, maxMana)
  if IsAccessibleValue(currentMana) and IsAccessibleValue(maxMana)
    and type(currentMana) == "number" and type(maxMana) == "number" then
    if maxMana <= 0 then return nil, nil end
    local pct = currentMana / maxMana * 100
    return pct, pct
  end
  if UnitPowerPercent and MANA_PERCENT_CURVE then
    local ok, pct = pcall(UnitPowerPercent, unit, manaType, false, MANA_PERCENT_CURVE)
    if ok then
      if IsAccessibleValue(pct) and type(pct) == "number" then return pct, pct end
      return nil, pct -- A secret percentage may only go to the display sink.
    end
  end
  return nil, nil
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

local function GetTriagePrefix(entry)
  if entry.isDead or entry.isOffline then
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

local observedInnervateCooldowns = {}

local function GetCooldownWallTime()
  local clock = GetServerTime or time
  if not clock then return nil end
  local value = clock()
  if IsAccessibleValue(value) and type(value) == "number" then return value end
  return nil
end

local function GetOwnInnervateCooldown(unit, now)
  if not UnitIsUnit or not C_Spell or not C_Spell.GetSpellCooldown then
    return nil
  end
  local isPlayer = UnitIsUnit(unit, "player")
  if not IsAccessibleValue(isPlayer) or not isPlayer then return nil end
  local ok, info = pcall(C_Spell.GetSpellCooldown, INNERVATE_SPELL_ID)
  if not ok or not IsAccessibleTable(info) or not info then return nil end
  local startTime, duration, enabled = info.startTime, info.duration, info.isEnabled
  if not IsAccessibleValue(startTime) or not IsAccessibleValue(duration) or not IsAccessibleValue(enabled)
    or type(startTime) ~= "number" or type(duration) ~= "number" or enabled == false
  then
    return nil
  end
  local modRate = info.modRate
  if not IsAccessibleValue(modRate) then return nil end
  if modRate == nil then modRate = 1 end
  if type(modRate) ~= "number" or modRate <= 0 then return nil end
  -- A global cooldown does not establish that Innervate itself is unavailable.
  if duration > 0 and duration <= 1.5 then return nil end
  return math.max(now, startTime + duration / modRate)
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

  if state.hasInnervate then
    return string.format("|T%s:14:14:0:0:64:64|t", INNERVATE_ICON)
  end

  if not state.cooldownKnown then
    return string.format("|T%s:10:10:0:0:64:64|t|cff999999UNK|r", INNERVATE_ICON)
  end
  if state.readyAt > now then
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
  local wallNow = GetCooldownWallTime()
  local seen = {}
  for i = 1, #units do
    local unit = units[i]
    if UnitExistsSafe(unit) then
      local _, classFile = UnitClass(unit)
      if IsAccessibleValue(classFile) and classFile == "DRUID" then
        local name = GetUnitDisplayName(unit)
        local key = NormalizeName(name)
        if key then
          seen[key] = true
          local level = UnitLevel and UnitLevel(unit)
          local knowsInnervate = IsAccessibleValue(level)
            and type(level) == "number"
            and level >= INNERVATE_LEVEL
          local saved = db.innervateCooldowns[key]
          if type(saved) ~= "table" then
            -- Legacy uptime deadlines cannot survive a machine restart safely.
            db.innervateCooldowns[key] = nil
            saved = nil
          end
          local expiresAt = saved and saved.expiresAt
          local connected = GetUnitFlag(UnitIsConnected, unit, false)
          local inShapeshift, manaHidden, hasInnervate, auraReadable = GetDruidAuras(unit)
          if not connected or not auraReadable then observedInnervateCooldowns[key] = nil end
          local cooldownKnown = false
          if wallNow and type(expiresAt) == "number" then
            if expiresAt > wallNow then
              cooldownKnown = true
              if connected and auraReadable then observedInnervateCooldowns[key] = expiresAt end
            else
              -- An old expiry alone cannot prove that a remote player did not
              -- cast again while absent, offline, or outside observation.
              cooldownKnown = observedInnervateCooldowns[key] == expiresAt
            end
          end
          local readyAt = cooldownKnown and (now + math.max(0, expiresAt - wallNow)) or now
          local ownReadyAt = knowsInnervate and GetOwnInnervateCooldown(unit, now)
          if ownReadyAt then
            -- An observed cast is authoritative while the spell API catches up.
            readyAt = cooldownKnown and math.max(readyAt, ownReadyAt) or ownReadyAt
            cooldownKnown = true
          end
          innervateStateByDruid[key] = {
            name = name,
            readyAt = readyAt,
            key = key,
            isDead = GetUnitFlag(UnitIsDeadOrGhost, unit, true),
            connected = connected,
            inShapeshift = inShapeshift,
            manaHidden = manaHidden,
            hasInnervate = hasInnervate,
            auraReadable = auraReadable,
            knowsInnervate = knowsInnervate,
            cooldownKnown = cooldownKnown,
          }
        end
      end
    end
  end
  for key in pairs(observedInnervateCooldowns) do
    if not seen[key] then observedInnervateCooldowns[key] = nil end
  end
end

local function IsUsableInnervateCaster(data, excludedKey, now)
  return data ~= nil
    and data.key ~= excludedKey
    and data.knowsInnervate
    and data.cooldownKnown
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

  local ready
  for _, data in pairs(innervateStateByDruid) do
    if IsUsableInnervateCaster(data, casterExcludedKey, now)
      and (not ready or data.name < ready) then
      ready = data.name
    end
  end
  return ready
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
  local wallNow = GetCooldownWallTime()
  if wallNow then
    db.innervateCooldowns[sourceKey] = { expiresAt = wallNow + INNERVATE_COOLDOWN_SECONDS }
    observedInnervateCooldowns[sourceKey] = wallNow + INNERVATE_COOLDOWN_SECONDS
  else
    db.innervateCooldowns[sourceKey] = nil
    observedInnervateCooldowns[sourceKey] = nil
  end

  if not innervateStateByDruid[sourceKey] then
    RefreshGroupDruids()
  end
  if innervateStateByDruid[sourceKey] then
    innervateStateByDruid[sourceKey].readyAt = (GetTime and GetTime() or 0) + INNERVATE_COOLDOWN_SECONDS
    innervateStateByDruid[sourceKey].cooldownKnown = wallNow ~= nil
    innervateStateByDruid[sourceKey].knowsInnervate = true
  else
    innervateStateByDruid[sourceKey] = {
      key = sourceKey,
      name = sourceName,
      readyAt = (GetTime and GetTime() or 0) + INNERVATE_COOLDOWN_SECONDS,
      knowsInnervate = true,
      cooldownKnown = wallNow ~= nil,
    }
  end
end

local function SendChatMessageSafe(msg, channel)
  if not msg or not channel or IsChatMessagingLocked(false) then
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

local function QueueHealerAlert(nameKey, stage)
  if not db.healerAlerts then return end
  local now = GetTime and GetTime() or 0
  local cooldownKey = nameKey .. ":" .. tostring(stage)
  local lastSent = healerAlertLastSentByKey[cooldownKey]
  if lastSent and (now - lastSent) < ALERT_COOLDOWN then return end
  if not IsAlertSender() or not GetGroupChannel() then return end

  for _, queued in ipairs(healerAlertQueue) do
    if queued.nameKey == nameKey then
      if queued.stage ~= stage then
        queued.cooldownKey, queued.stage = cooldownKey, stage
        queued.queuedAt = now
      end
      return
    end
  end
  if #healerAlertQueue >= 20 then
    table.remove(healerAlertQueue, 1)
  end
  healerAlertQueue[#healerAlertQueue + 1] = {
    cooldownKey = cooldownKey,
    nameKey = nameKey,
    stage = stage,
    queuedAt = now,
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
  if not queued or IsChatMessagingLocked(false) then
    return
  end

  local now = GetTime and GetTime() or 0
  if queued.queuedAt > 0 and (now - queued.queuedAt) > ALERT_MESSAGE_MAX_AGE then
    table.remove(healerAlertQueue, 1)
    return
  end

  local targetUnit
  AddGroupUnits()
  for _, unit in ipairs(units) do
    if UnitExistsSafe(unit) and NormalizeName(GetUnitDisplayName(unit)) == queued.nameKey then
      local _, classFile = UnitClass(unit)
      if IsAccessibleValue(classFile) then
        targetUnit = unit
      end
      break
    end
  end

  if not targetUnit
    or not GetUnitFlag(UnitIsConnected, targetUnit, false)
    or GetUnitFlag(UnitIsDeadOrGhost, targetUnit, true)
    or GetDisplayRole(targetUnit, GetUnitDisplayName(targetUnit)) ~= "HEALER"
    or not IsAlertSender()
  then
    table.remove(healerAlertQueue, 1)
    return
  end

  local manaType = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
  local maxMana = UnitPowerMax(targetUnit, manaType)
  local currentMana = UnitPower(targetUnit, manaType)
  local currentPct = GetReadableManaPercent(targetUnit, manaType, currentMana, maxMana)
  if currentPct == nil then
    table.remove(healerAlertQueue, 1)
    return
  end
  -- The queue runs before the regular evaluator: escalate using current mana
  -- here too, so a newly critical healer is never announced as LOW first.
  if currentPct < 10 and queued.stage < 3 then
    queued.stage = 3
    queued.cooldownKey = queued.nameKey .. ":3"
  end
  local lastSent = healerAlertLastSentByKey[queued.cooldownKey]
  if lastSent and (now - lastSent) < ALERT_COOLDOWN then
    table.remove(healerAlertQueue, 1)
    return
  end
  local threshold = queued.stage == 3 and 10 or 25
  if currentPct >= threshold then
    table.remove(healerAlertQueue, 1)
    return
  end
  local currentChannel = GetGroupChannel()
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
  if IsChatMessagingLocked(false) then
    alertElectionSignature = nil
    return false
  end
  local playerKey = GetPlayerKey()
  if not playerKey then
    return false
  end

  local now = GetTime and GetTime() or 0
  local groupSet = {}
  local leaderKey, leaderFound
  AddGroupUnits()
  for _, unit in ipairs(units) do
    if UnitExistsSafe(unit) then
      local key = NormalizeName(GetUnitDisplayName(unit))
      if key then
        -- An offline token excludes the identity even if another token has
        -- the same name, matching the previous connected-roster filtering.
        if not GetUnitFlag(UnitIsConnected, unit, false) then
          groupSet[key] = false
        elseif groupSet[key] == nil then
          groupSet[key] = true
        end
      end
      if not leaderFound and GetUnitFlag(UnitIsGroupLeader, unit, false) then
        leaderKey, leaderFound = key, true
      end
    end
  end
  local roster = {}
  for nameKey, connected in pairs(groupSet) do
    if connected then roster[#roster + 1] = nameKey end
  end
  table.sort(roster)
  local signature = table.concat(roster, ";") .. ":" .. (leaderKey or "")
  if AreAddonCommsRestricted() then
    -- Keep the agreed sender only while the connected roster/leader is the
    -- same. A new election needs discovery; leadership alone proves nothing.
    alertElectionSignature = nil
    if signature ~= lastAutoRoster then
      lastAutoAnnouncer, lastAutoRoster = nil, nil
    end
    return lastAutoAnnouncer ~= nil and playerKey == lastAutoAnnouncer
  end
  PruneAddonPeers(groupSet, now)
  addonPeersByName[playerKey] = now
  if signature ~= alertElectionSignature then
    alertElectionSignature = signature
    alertElectionReadyAt = now + 3
    SendAddonPing()
  end
  -- Let initial group pings arrive before every client elects itself.
  if now < alertElectionReadyAt then return false end
  if leaderKey and groupSet[leaderKey] and addonPeersByName[leaderKey] then
    lastAutoAnnouncer, lastAutoRoster = leaderKey, signature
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

  lastAutoAnnouncer, lastAutoRoster = chosen, signature
  return chosen == playerKey
end

local function GetHealerAlertStage(pct, previousStage)
  if pct < 10 then
    return 3
  end
  if previousStage == 3 and pct < 15 then
    return 3
  end
  if pct < 25 then
    return 2
  end

  -- Hysteresis reset: don't clear stage until healer is clearly above threshold.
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
    local caster = GetReadyInnervateCaster(nameKey)
    if caster then
      msg = string.format("%s mana CRITICAL (%.1f%%) - Innervate now %s", name, pct, caster)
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
          and GetDisplayRole(unit, name) == "HEALER"
        if eligible then
          local currentMana = UnitPower(unit, manaType)
          local maxMana = UnitPowerMax(unit, manaType)
          local pct = GetReadableManaPercent(unit, manaType, currentMana, maxMana)
          if pct == nil then
            healerAlertRestrictedCount = healerAlertRestrictedCount + 1
            healerAlertStageByName[key] = nil
            healerAlertSentStageByName[key] = nil
          else
            healerAlertReadableCount = healerAlertReadableCount + 1
            local previousStage = healerAlertStageByName[key] or 0
            local stage = GetHealerAlertStage(pct, previousStage)
            local sentStage = healerAlertSentStageByName[key] or 0
            if stage < previousStage then
              sentStage = math.min(sentStage, stage)
              healerAlertSentStageByName[key] = sentStage
            end
            healerAlertStageByName[key] = stage
            if db.healerAlerts and stage >= 2 and stage > sentStage and IsInGroupNow() then
              QueueHealerAlert(key, stage)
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
  manaSortRestricted = false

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
        manaSortRestricted = true
        restrictedCount = restrictedCount + 1
        entries[#entries + 1] = {
          name = "Restricted " .. unit,
          classFile = nil,
          role = "NONE",
          restricted = true,
          hasSecretPct = false,
          innervateStatus = "",
          isDead = false,
          index = #entries + 1,
        }
      elseif connected ~= false or db.showOffline then
        local druidState = classFile == "DRUID" and innervateStateByDruid[NormalizeName(name)]
        local hiddenDruidForm = druidState and druidState.manaHidden
        local role = GetDisplayRole(unit, name)
        local matchesView = db.view ~= "healers" or role == "HEALER"

        if not hiddenDruidForm and matchesView and UnitUsesMana(unit, classFile) then
          local nameKey = NormalizeName(name) or name
          local isDead = GetUnitFlag(UnitIsDeadOrGhost, unit, false)
          local maxMana = UnitPowerMax(unit, manaType)
          local currentMana = connected == false and 0 or UnitPower(unit, manaType)
          local maxReadable = IsAccessibleValue(maxMana)
          local currentReadable = IsAccessibleValue(currentMana)

          if connected == false or isDead then
            entries[#entries + 1] = {
              name = name, classFile = classFile, role = role, pct = 0,
              isDead = isDead, isOffline = connected == false, restricted = false,
              innervateStatus = "", index = #entries + 1,
            }
          elseif not maxReadable or not currentReadable then
            local pct, powerPct = GetReadableManaPercent(unit, manaType, currentMana, maxMana)
            local pctReadable = IsAccessibleValue(powerPct)
            local hasSecretPct = not pctReadable or type(powerPct) == "number"
            if pct == nil then manaSortRestricted = true end
            restrictedCount = restrictedCount + 1
            entries[#entries + 1] = {
              name = name,
              classFile = classFile,
              role = role,
              restricted = pct == nil,
              pct = pct,
              secretPct = powerPct,
              unit = unit,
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

            if connected == true then
              count = count + 1
              totalCurrent = totalCurrent + currentMana
              totalMax = totalMax + maxMana
              totalPct = totalPct + pct
            end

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

  local roleOrder = db.sort == "roles" or manaSortRestricted
    table.sort(entries, function(a, b)
      if roleOrder then
        local aRole, bRole = ROLE_ORDER[a.role] or 4, ROLE_ORDER[b.role] or 4
        if aRole ~= bRole then return aRole < bRole end
        local aClass, bClass = a.classFile or "~", b.classFile or "~"
        if aClass ~= bClass then return aClass < bClass end
        if a.name ~= b.name then return a.name < b.name end
        return a.index < b.index
      end
      local aInactive = a.isDead or a.isOffline or false
      local bInactive = b.isDead or b.isOffline or false
      if aInactive ~= bInactive then
        return not aInactive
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
  local avg, count, restrictedCount = BuildEntries()
  local viewLabel = (db.view == "healers") and "Healers" or "All"
  -- Keep empty-state explanations even when the optional summary is off.
  local showHeader = db.showManaHeader or #entries == 0 or (count == 0 and restrictedCount == 0)
  local offset = showHeader and 0 or 16
  if offset ~= headerOffset then
    headerOffset = offset
    mainStatusText:ClearAllPoints()
    mainStatusText:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 6, -22 + offset)
  end

  if not showHeader then
    headerText:Hide()
  elseif restrictedCount > 0 then
    headerText:SetText(string.format(manaSortRestricted and "Mana (%s): roles/classes (secret)" or "Mana (%s): totals restricted", viewLabel))
  elseif #entries == 0 then
    headerText:SetText(db.view == "healers" and "No healers detected" or "No mana users")
  elseif count == 0 then
    headerText:SetText("No living, connected mana users")
  else
    headerText:SetText(string.format("Average Mana (%s): %.1f%%", viewLabel, avg))
  end

  if showHeader then headerText:Show() end
  local fontObject, lineSpacing = GetReadabilitySettings()
  local width = db.width or 300
  headerText:SetWidth(width - 12)
  local shown = math.min(#entries, MAX_LINES)
  for i = 1, shown do
    local rowY = -24 - (i * lineSpacing) + offset
    local e = entries[i]
    local nameColored = ColorizeName(e.name, e.classFile)
    if e.isDead or e.isOffline then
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
    if e.isOffline then pctColored = "|cff999999OFFLINE|r"; markerSuffix = "" end
    linePool[i]:SetFontObject(fontObject)
    linePool[i]:SetWidth(width - 84)
    linePool[i]:ClearAllPoints()
    linePool[i]:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 6, rowY)
    linePool[i]:SetText(string.format("%s%s%s:", prefix, nameColored, markerSuffix))
    linePool[i]:Show()

    valuePool[i]:SetFontObject(fontObject)
    valuePool[i]:ClearAllPoints()
    valuePool[i]:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -6, rowY)
    if e.restricted then
      valuePool[i]:SetTextColor(0.35, 0.75, 1.0, 1.0)
      if e.hasSecretPct then
        ApplySecretManaColor(valuePool[i], e.unit)
        valuePool[i]:SetFormattedText("%.1f%%", e.secretPct)
      else
        valuePool[i]:SetText("RESTRICTED")
      end
    else
      valuePool[i]:SetTextColor(1, 1, 1, 1)
      valuePool[i]:SetText(pctColored)
    end
    valuePool[i]:Show()
    local hitbox = lineHitboxes[i]
    if hitbox then
      hitbox.fullName = e.name
      hitbox:SetSize(width - 12, lineSpacing)
      hitbox:ClearAllPoints(); hitbox:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 6, rowY)
      hitbox:EnableMouse(not db.locked); hitbox:Show()
    end
  end

  for i = shown + 1, MAX_LINES do
    linePool[i]:Hide()
    valuePool[i]:Hide()
    if lineHitboxes[i] then lineHitboxes[i]:Hide() end
  end

  local height = 10 + 32 + (shown * lineSpacing) + 8 - offset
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
  Msg("/raidmana sort roles | low | high")
  Msg("/raidmana offline on | off")
  Msg("/raidmana alerts on | off")
  Msg("/raidmana innervate on | off")
  Msg("/raidmana sender leader | auto")
  Msg("/raidmana autogroup on | off")
  Msg("/raidmana readability normal | readable")
  Msg("/raidmana scale 0.7-1.5 | width 260-600")
  Msg("/raidmana message - prepare a group mana check")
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
  if not IsAlertSender() then
    if db.alertSenderMode == "auto" and AreAddonCommsRestricted() then
      return lastAutoAnnouncer and "Addon sync restricted: another agreed addon user is announcing."
        or "Addon sync restricted: Auto is waiting to discover addon users."
    end
    if db.alertSenderMode == "auto" and (GetTime and GetTime() or 0) < alertElectionReadyAt then
      return "Discovering the group announcer (3 seconds)."
    end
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
  if AreAddonCommsRestricted() then
    return "Ready for group chat; addon synchronization is restricted. Auto keeps the agreed announcer."
  end
  return string.format("Ready: watching %d healer(s). %d message(s) queued.", healerAlertReadableCount, #healerAlertQueue)
end

local function RefreshMainAlertStatus()
  if not mainStatusText then return end
  local status, r, g, b = "Ready", 0.4, 0.9, 0.5
  if not db.healerAlerts then status, r, g, b = "Alerts off", 0.65, 0.65, 0.65
  elseif not IsInGroupNow() then status = "Waiting for group"
  elseif IsChatMessagingLocked(false) then status, r, g, b = "Chat restricted (manual available)", 1, 0.7, 0.3
  elseif healerAlertRestrictedCount > 0 then status, r, g, b = "Mana restricted", 0.35, 0.75, 1
  elseif not IsAlertSender() then
    status = db.alertSenderMode == "auto" and AreAddonCommsRestricted()
      and (lastAutoAnnouncer and "Another announcer (sync restricted)" or "Auto waiting (sync restricted)")
      or db.alertSenderMode == "auto" and ((GetTime and GetTime() or 0) < alertElectionReadyAt
      and "Discovering announcer..." or "Another announcer active") or "Leader announces"
  elseif healerAlertReadableCount == 0 then status = "No healers detected"
  elseif lastChatError then status, r, g, b = "Chat error - see settings", 1, 0.5, 0.4
  elseif AreAddonCommsRestricted() then status = "Ready (addon sync restricted)" end
  mainStatusText:SetText(status); mainStatusText:SetTextColor(r, g, b)
  mainStatusText:SetWidth((db.width or 300) - 12)
end

local function PrepareGroupManaMessage()
  local channel = GetGroupChannel()
  if not channel then Msg("Join a party or raid to prepare a mana message."); return false end
  local list, restricted = {}, false
  AddGroupUnits()
  local manaType = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
  for _, unit in ipairs(units) do
    if UnitExistsSafe(unit) then
      local name = GetUnitDisplayName(unit)
      local _, classFile = UnitClass(unit)
      if name and IsAccessibleValue(classFile) and GetDisplayRole(unit, name) == "HEALER"
        and GetUnitFlag(UnitIsConnected, unit, false) and not GetUnitFlag(UnitIsDeadOrGhost, unit, true)
        and UnitUsesMana(unit, classFile) then
        local current, maximum = UnitPower(unit, manaType), UnitPowerMax(unit, manaType)
        local pct = GetReadableManaPercent(unit, manaType, current, maximum)
        if pct == nil then restricted = true
        else
          list[#list + 1] = { name = name:gsub("|", ""):gsub("[%c]", " "), pct = pct }
        end
      end
    end
  end
  local message = "[Raid Mana Forever] Mana check: healers, please confirm when ready."
  if restricted then
    message = "[Raid Mana Forever] Healer mana is restricted. Please confirm when ready."
  elseif #list > 0 then
    table.sort(list, function(a, b) if a.pct == b.pct then return a.name < b.name end; return a.pct < b.pct end)
    local parts = {}
    for i = 1, math.min(3, #list) do
      local part = string.format("%s %.1f%%", list[i].name, list[i].pct)
      if #table.concat(parts, ", ") + #part + 40 <= 255 then parts[#parts + 1] = part end
    end
    if #parts > 0 then message = "[Raid Mana Forever] Healer mana: " .. table.concat(parts, ", ") end
  end
  local open = ChatFrameUtil and ChatFrameUtil.OpenChat or ChatFrame_OpenChat
  if not open then Msg("Chat editor unavailable. Copy this message: " .. message); return false end
  local prefix = channel == "INSTANCE_CHAT" and "/i " or channel == "RAID" and "/raid " or "/p "
  local ok, result = pcall(open, prefix .. message)
  if not ok or result == false then Msg("Could not open chat. Copy this message: " .. message); return false end
  Msg("Mana message ready in chat. Review it and press Enter to send.")
  return true
end

local function SetOptionText(control, text)
  if control and control.rmfLastText ~= text then
    control:SetText(text)
    control.rmfLastText = text
  end
end

local function RefreshOptionsUI()
  if not optionsFrame then
    return
  end

  SetOptionText(optionsButtons.view, db.view == "healers" and "Healers" or "All mana users")
  SetOptionText(optionsButtons.mode, db.mode == "mean" and "Mean" or "Weighted")
  SetOptionText(optionsButtons.sort, (db.sort == "roles" or manaSortRestricted) and "Role / Class / A-Z" or db.sort == "high" and "Highest first" or "Lowest first")
  SetOptionText(optionsButtons.offline, db.showOffline and "On" or "Off")
  SetOptionText(optionsButtons.alerts, db.healerAlerts and "On" or "Off")
  SetOptionText(optionsButtons.innervateMarkers, db.showInnervateMarkers and "On" or "Off")
  SetOptionText(optionsButtons.sender, db.alertSenderMode == "auto" and "Auto single sender" or "Leader only")
  SetOptionText(optionsButtons.autogroup, db.autoGroupVisibility and "On" or "Off")
  SetOptionText(optionsButtons.readability, db.readability == "readable" and "Roomy" or "Compact")
  SetOptionText(optionsButtons.lock, db.locked and "Locked" or "Unlocked")
  SetOptionText(optionsButtons.visible, not db.visible and "Hidden" or (db.autoGroupVisibility and not IsInGroupNow()) and "Hidden (solo)" or "Shown")
  SetOptionText(optionsButtons.manaHeader, db.showManaHeader and "On" or "Off")
  SetOptionText(optionsButtons.scale, string.format("%.0f%%", (db.scale or 1) * 100))
  SetOptionText(optionsButtons.width, tostring(db.width or 300) .. " px")
  SetOptionText(optionsButtons.minimap, db.minimap.hide and "Hidden" or "Visible")
  SetOptionText(optionsStatusText, GetHealerAlertStatus())
end

local function ToggleOptionsUI()
  if not optionsFrame then
    return
  end

  if optionsFrame:IsShown() then
    optionsFrame:Hide()
  else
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
            automaticRole = GetAutomaticRole(unit),
          }
        end
      end
    end
  end

  table.sort(list, function(a, b) return a.name < b.name end)

  local pageCount = math.max(1, math.ceil(#list / ROLE_ROWS_PER_PAGE))
  rolePage = math.max(1, math.min(rolePage, pageCount))
  local pageStart = ((rolePage - 1) * ROLE_ROWS_PER_PAGE) + 1
  local canManage = CanManageOverrides()

  for i = 1, #roleRows do
    local row = roleRows[i]
    local item = list[pageStart + i - 1]
    if item then
      local role = GetOverrideRoleByName(item.name)
      local roleText = role and ("MANUAL:" .. role) or (item.automaticRole == "NONE" and "AUTO:UNASSIGNED" or ("AUTO:" .. item.automaticRole))
      row.name = item.name
      row.key = item.key
      row.roleDescription = role and ("Manual assignment: " .. role)
        or item.automaticRole == "NONE" and "No readable assigned role. Ask the leader to assign one."
        or ("Assigned group role: " .. item.automaticRole)
      row:SetText(string.format("%s [%s]", item.name, roleText))
      row:SetEnabled(canManage)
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
  if roleEditNote then
    roleEditNote:SetText(canManage and "Click to cycle: Auto / Heal / Tank / DPS" or "View only - group leader assigns roles")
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

  roleEditNote = roleFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  roleEditNote:SetPoint("TOP", roleFrame, "TOP", 0, -28)
  roleEditNote:SetWidth(316); roleEditNote:SetWordWrap(false)
  roleEditNote:SetText("Click to cycle: Auto / Heal / Tank / DPS")

  local closeButton = CreateFrame("Button", nil, roleFrame, "UIPanelCloseButton")
  closeButton:SetPoint("TOPRIGHT", roleFrame, "TOPRIGHT", -2, -2)

  for i = 1, ROLE_ROWS_PER_PAGE do
    local b = CreateFrame("Button", nil, roleFrame, "UIPanelButtonTemplate")
    b:SetSize(300, 20)
    b:SetPoint("TOP", roleFrame, "TOP", 0, -44 - ((i - 1) * 21))
    b:SetScript("OnEnter", function(self)
      if GameTooltip and self.name then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(self.name, 1, 1, 1)
        if self.roleDescription then GameTooltip:AddLine(self.roleDescription, 0.8, 0.8, 0.8, true) end
        GameTooltip:Show()
      end
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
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
  if UISpecialFrames then table.insert(UISpecialFrames, "RaidManaForeverRoleFrame") end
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
    ApplyFrameSettings()
    MarkDirty()
    Msg("Shown.")
    return
  end

  if cmd == "hide" then
    db.visible = false
    mainFrame:Hide()
    Msg("Hidden.")
    return
  end

  if cmd == "message" or cmd == "prepare" then PrepareGroupManaMessage(); return end
  if cmd == "scale" or cmd == "width" then
    local value = tonumber(rest)
    local minimum, maximum = cmd == "scale" and 0.7 or 260, cmd == "scale" and 1.5 or 600
    if not value or value ~= value or value < minimum or value > maximum then
      Msg("Usage: /raidmana " .. cmd .. " " .. minimum .. "-" .. maximum); return
    end
    db[cmd] = cmd == "width" and math.floor(value) or value
    ApplyFrameSettings(); MarkDirty(); RefreshOptionsUI()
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
    if rest == "roles" or rest == "low" or rest == "high" then
      db.sort = rest
      MarkDirty()
      Msg(manaSortRestricted and rest ~= "roles" and ("Sort preference saved: " .. rest .. ". Using role/class/name order while mana is secret.") or ("Sort set to " .. rest .. "."))
    else
      Msg("Usage: /raidmana sort roles | low | high")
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
  optionsFrame:SetSize(640, 700)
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

  local display = section("Display", "Display", 16, 64, 344)
  control(display, "view", "Players shown", 44, function()
    db.view = db.view == "all" and "healers" or "all"
  end)
  control(display, "mode", "Average calculation", 73, function()
    db.mode = db.mode == "weighted" and "mean" or "weighted"
  end)
  local sortControl = control(display, "sort", "Player order", 102, function()
    db.sort = db.sort == "roles" and "low" or db.sort == "low" and "high" or "roles"
  end)
  sortControl:SetEnabled(true)
  if sortControl.SetMotionScriptsWhileDisabled then sortControl:SetMotionScriptsWhileDisabled(true) end
  sortControl:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Player order", 1, 1, 1)
      GameTooltip:AddLine("Role / Class / A-Z: healers, DPS, tanks, then unassigned; class and name alphabetically within each role. Secret mana uses this order too. Lowest/Highest first uses readable mana percentages.", 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end
  end)
  sortControl:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  control(display, "offline", "Show offline players", 131, function() db.showOffline = not db.showOffline end)
  control(display, "readability", "Row spacing", 160, function()
    db.readability = db.readability == "normal" and "readable" or "normal"
  end)
  control(display, "lock", "Frame movement", 189, function()
    db.locked = not db.locked
    ApplyFrameSettings()
  end)
  control(display, "visible", "Mana window", 218, function()
    db.visible = not db.visible
    ApplyFrameSettings()
  end)
  control(display, "scale", "Window scale", 247, function()
    db.scale = (db.scale or 1) >= 1.49 and 0.7 or math.floor(((db.scale or 1) + 0.1) * 10 + 0.5) / 10
    ApplyFrameSettings()
  end)
  control(display, "width", "Window width", 276, function()
    db.width = (db.width or 300) + 60
    if db.width > 600 then db.width = 260 end
    ApplyFrameSettings()
  end)

  control(display, "manaHeader", "Show mana header", 305, function()
    db.showManaHeader = not db.showManaHeader
  end)

  local alerts = section("Alerts", "Healer alerts", 330, 64, 344)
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
    local channel = GetGroupChannel()
    local result
    if not channel then
      result = "Join a party or raid to send a test."
    elseif IsChatMessagingLocked(false) then
      result = "Test blocked: the client restricts outgoing chat."
    elseif SendChatMessageSafe("[Raid Mana Forever] Test message - group chat is available.", channel) then
      result = "Test submitted to " .. channel .. "."
    else
      result = lastChatError or "No chat API is available."
    end
    optionsTestText:SetText(result)
  end):SetText("Send test")
  control(alerts, "prepare", "Manual mana check", 172, function()
    optionsTestText:SetText(PrepareGroupManaMessage() and "Draft ready. Review chat and press Enter to send." or "Unable to prepare a draft. See chat for details.")
  end):SetText("Prepare message")
  textRegion(alerts, "LOW below 25%; recovers at 30%.\nCRITICAL below 10%; recovers at 15%.\nMessages are spaced 1.5 seconds apart.\nUse Prepare message for a manual check when automatic chat is restricted.", 14, 212, 266, 116)

  local roles = section("Roles", "Roles", 16, 420, 148)
  control(roles, "roles", "Healer / tank / DPS", 44, function()
    if roleFrame:IsShown() then roleFrame:Hide() else roleFrame:Show() end
  end):SetText("Assign roles")
  textRegion(roles, "Manual assignments take priority, then assigned group roles. No role means unassigned, never a class guess. The leader can assign missing roles.", 14, 80, 266, 58)

  local minimap = section("Minimap", "Minimap & visibility", 330, 420, 148)
  control(minimap, "minimap", "Minimap button", 44, function()
    db.minimap.hide = not db.minimap.hide
    RefreshMinimapButton()
  end)
  control(minimap, "autogroup", "Hide when solo", 76, function()
    db.autoGroupVisibility = not db.autoGroupVisibility
    ApplyFrameSettings()
  end)
  control(minimap, "reset", "Window / icon position", 108, ResetPosition):SetText("Reset position")

  textRegion(optionsFrame, "Alert status", 18, 584, 604, 18, "GameFontNormal")
  optionsStatusText = textRegion(optionsFrame, "", 18, 608, 604, 34)
  optionsTestText = textRegion(optionsFrame, "Right-click the minimap icon or use the AddOn Compartment to open settings.", 18, 650, 604, 34)
  optionsFrame:SetScript("OnShow", RefreshOptionsUI)
  if UISpecialFrames then table.insert(UISpecialFrames, "RaidManaForeverOptionsFrame") end
end

local function BackgroundUpdate(_, elapsed)
  if not db or not mainFrame then
    return
  end

  elapsedSinceUpdate = elapsedSinceUpdate + elapsed
  commElapsed = commElapsed + elapsed
  cooldownRefreshElapsed = cooldownRefreshElapsed + elapsed
  ProcessAddonMessageQueue(elapsed)
  ProcessHealerAlertQueue(elapsed)
  if elapsedSinceUpdate < UPDATE_INTERVAL then return end
  elapsedSinceUpdate = 0
  EvaluateHealerAlerts()
  RefreshMainAlertStatus()
  if cooldownRefreshElapsed >= 1 then
    cooldownRefreshElapsed = 0
    if next(innervateStateByDruid) then dirty = true end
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

  -- Power events are hints, not a reliable clock on restricted clients.
  -- Refresh visible UI at the existing 5 Hz cadence so spending, regeneration,
  -- secret display sinks, sorting and averages cannot retain an old snapshot.
  if dirty or mainFrame:IsShown() then
    dirty = false
    if mainFrame:IsShown() then
      Render()
    else
      BuildEntries()
    end
  end
  if optionsFrame and optionsFrame:IsShown() then RefreshOptionsUI() end
end

local function CreateMainFrame()
  mainFrame = CreateFrame("Frame", "RaidManaForeverFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  mainFrame:SetWidth(300)
  mainFrame:SetHeight(32)
  mainFrame:SetClampedToScreen(true)
  mainFrame:SetMovable(true)
  mainFrame:EnableMouse(true)
  mainFrame:RegisterForDrag("LeftButton")
  mainFrame:SetScript("OnShow", function() dirty = true end)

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
    local row = CreateFrame("Frame", nil, mainFrame)
    row:EnableMouse(not db.locked); row:Hide()
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function() if not db.locked then mainFrame:StartMoving() end end)
    row:SetScript("OnDragStop", function() mainFrame:StopMovingOrSizing(); SaveFramePosition() end)
    row:SetScript("OnEnter", function(self)
      if GameTooltip and self.fullName then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.fullName, 1, 1, 1)
        GameTooltip:Show()
      end
    end)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    lineHitboxes[i] = row
  end
  mainStatusText = mainFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  mainStatusText:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 6, -22)
  mainStatusText:SetWidth(288); mainStatusText:SetWordWrap(false)
  mainStatusText:SetText("Checking healer status...")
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
    if self.GetParent and self:GetParent() ~= Minimap then return end
    self:SetScript("OnUpdate", function()
      if self.GetParent and self:GetParent() ~= Minimap then self:SetScript("OnUpdate", nil); return end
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
    if db.visibilityVersion ~= 1 then
      -- Older versions also saved auto-hidden solo state in visible. Preserve
      -- explicit hides when automatic visibility was disabled; otherwise start
      -- with the window enabled and let the solo condition hide it transiently.
      if db.autoGroupVisibility ~= false then db.visible = true end
      db.visibilityVersion = 1
    end
    if db.sortVersion ~= 1 then
      db.sort, db.sortVersion = "roles", 1
    end
    CopyDefaults(db, DEFAULTS)
    SyncMinimapSettings()
    RegisterAddonPrefix()

    CreateMainFrame()
    CreateRoleOverrideUI()
    CreateOptionsUI()
    CreateMinimapButton()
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
    if not IsAccessibleValue(msg) or not IsAccessibleValue(senderName)
      or type(msg) ~= "string" or type(senderName) ~= "string" then return end
    local memberKey = NormalizeName(senderName)
    if not memberKey or not BuildGroupMemberKeySet()[memberKey] then return end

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
    if roleFrame and roleFrame:IsShown() then RefreshRoleOverrideUI() end
    return
  end

  if event == "PLAYER_ENTERING_WORLD" or event == "RAID_ROSTER_UPDATE" or event == "PARTY_MEMBERS_CHANGED" or event == "GROUP_ROSTER_UPDATE" then
    ApplyFrameSettings()
    if not IsInGroupNow() then
      wipe(addonMessageQueue)
      lastAutoAnnouncer, lastAutoRoster = nil, nil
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

  if event == "UNIT_CONNECTION" or event == "UNIT_HEALTH" or event == "UNIT_FLAGS"
    or event == "UNIT_NAME_UPDATE" or event == "PLAYER_ROLES_ASSIGNED" then
    MarkDirty()
    if roleFrame and roleFrame:IsShown() then RefreshRoleOverrideUI() end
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
SafeRegister(eventFrame, "UNIT_CONNECTION")
SafeRegister(eventFrame, "UNIT_HEALTH")
SafeRegister(eventFrame, "UNIT_FLAGS")
SafeRegister(eventFrame, "UNIT_NAME_UPDATE")
SafeRegister(eventFrame, "PLAYER_ROLES_ASSIGNED")
SafeRegister(eventFrame, "UNIT_DISPLAYPOWER")
SafeRegister(eventFrame, "UPDATE_SHAPESHIFT_FORM")
SafeRegister(eventFrame, "CHAT_MSG_ADDON")
SafeRegister(eventFrame, "UNIT_SPELLCAST_SUCCEEDED")
SafeRegister(eventFrame, "ADDON_RESTRICTION_STATE_CHANGED")
