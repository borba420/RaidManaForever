-- Developer-only structural preview. This mock does not emulate WoW rendering.
local nodes, focus = {}, nil
local function noop() end
local methods = {}
local function new(kind, name, parent, layer)
    local node = { id = #nodes + 1, kind = kind, name = name, parent = parent,
        layer = layer, width = 0, height = 0, shown = true, enabled = true,
        level = parent and parent.level + 1 or 0, scripts = {}, events = {}, scale = 1, text = "" }
    setmetatable(node, { __index = function(_, method) return methods[method] or noop end })
    nodes[#nodes + 1] = node
    if name then _G[name] = node end
    return node
end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:SetWidth(w) self.width = w end
function methods:SetHeight(h) self.height = h end
function methods:SetPoint(point, relative, relativePoint, x, y)
    if type(relative) == "number" then x, y, relative, relativePoint = relative, relativePoint, self.parent, point end
    self.point = { point, relative or self.parent, relativePoint or point, x or 0, y or 0 }
end
function methods:ClearAllPoints() self.point = nil end
function methods:GetPoint() return table.unpack(self.point or {}) end
function methods:GetParent() return self.parent end
function methods:SetParent(parent)
    self.parent = parent
    if self.kind == "Texture" or self.kind == "FontString" then self.level = parent.level + 1 end
end
function methods:SetFrameLevel(value) self.level = value end
function methods:GetFrameLevel() return self.level end
function methods:CreateTexture(_, layer) return new("Texture", nil, self, layer) end
function methods:CreateFontString(_, layer, font)
    local node = new("FontString", nil, self, layer); node.font = font; return node
end
function methods:SetBackdrop(value) self.backdrop = value end
function methods:SetBackdropColor(...) self.background = { ... } end
function methods:SetBackdropBorderColor(...) self.border = { ... } end
function methods:SetColorTexture(...) self.color = { ... } end
function methods:SetTexture(value) self.texture = value end
function methods:SetTextColor(...) self.textColor = { ... } end
function methods:SetFontObject(font) self.font = font end
function methods:SetNormalFontObject(font) self.font = font end
function methods:SetJustifyH(justify) self.justify = justify end
function methods:SetWordWrap(value) self.wordWrap = value end
function methods:SetMultiLine(value) self.multiline = value end
function methods:SetTextInsets(left, right, top, bottom) self.insets = { left, right, top, bottom } end
function methods:SetText(text)
    self.text = text
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
end
function methods:GetText() return self.text end
function methods:GetStringHeight() return 36 end
function methods:SetScript(event, callback) self.scripts[event] = callback end
function methods:SetEnabled(value) self.enabled = value end
function methods:SetClampedToScreen(value) self.clamped = value end
function methods:Show() local was=self.shown; self.shown=true; if not was and self.scripts.OnShow then self.scripts.OnShow(self) end end
function methods:Hide() self.shown = false end
function methods:SetShown(value) if value then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:SetFocus()
    if focus and focus ~= self then focus:ClearFocus() end
    focus = self
    if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end
end
function methods:ClearFocus()
    if focus == self then focus = nil; if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end end
end
function methods:HasFocus() return focus == self end
function methods:SetScrollChild(child) self.scrollChild = child; child.parent = self; child.point = { "TOPLEFT", self, "TOPLEFT", 0, 0 } end
function methods:SetVerticalScroll(value) self.scrollOffset = value end
function methods:GetVerticalScroll() return self.scrollOffset or 0 end
function CreateFrame(kind, name, parent, template)
    local node=new(kind,name,parent); node.template=template
    if template == "UIPanelCloseButton" then node:SetSize(24,24); node:SetText("x") end
    return node
end
UIParent = new("Frame", "UIParent"); UIParent:SetSize(1100, 820)
SlashCmdList, UISpecialFrames = {}, {}
DEFAULT_CHAT_FRAME = { AddMessage = noop }
function canaccessvalue() return true end

function methods:RegisterEvent(event) self.events=self.events or {}; self.events[event]=true end
function methods:SetFormattedText(format, value) self:SetText(string.format(format,value)) end
function methods:HookScript(event, callback)
  local old=self.scripts[event]
  self.scripts[event]=function(...) if old then old(...) end; callback(...) end
end
function methods:SetScale(value) self.scale=value end
function methods:GetEffectiveScale() return self.scale or 1 end
function methods:GetCenter() return 1030, 80 end
function methods:GetWidth() return self.width end
function methods:GetHeight() return self.height end
function canaccesstable() return true end
function wipe(t) for k in pairs(t) do t[k]=nil end end
BackdropTemplateMixin={}
Enum={PowerType={Mana=0}, LuaCurveType={Linear=0}}
CurveConstants={ScaleTo100={}}
Constants={CharacterNameSeparatorConsts={CHARACTERNAME_SURNAME_SEPARATOR="-"}}
RAID_CLASS_COLORS={DRUID={r=1,g=.49,b=.04},PRIEST={r=1,g=1,b=1},MAGE={r=.25,g=.78,b=.92}}
local now=120
function GetTime() return now end
function GetServerTime() return 1800000000+now end
LE_PARTY_CATEGORY_INSTANCE=2
function IsInGroup(category) return category ~= LE_PARTY_CATEGORY_INSTANCE end
function IsInRaid() return false end
function UnitInRaid() return nil end
local units={
 player={name="Ada",surname="Oak",class="DRUID",mana=86,max=100,role="DAMAGER",level=40,leader=true},
 party1={name="Elara",surname="Moonfall",class="PRIEST",mana=38,max=100,role="HEALER",level=40},
 party2={name="Bran",surname="Stone",class="MAGE",mana=65,max=100,role="DAMAGER",level=40},
 party3={name="Lyria",surname="Dawnweaver",class="PRIEST",mana=12,max=100,role="HEALER",level=40},
}
function UnitExists(unit) return units[unit]~=nil end
function UnitName(unit) local u=units[unit]; return u and u.name,u and u.surname end
function UnitClass(unit) local u=units[unit]; return u and u.class,u and u.class end
function UnitLevel(unit) return units[unit].level end
function UnitIsConnected(unit) return units[unit].connected~=false end
function UnitIsDeadOrGhost(unit) return units[unit].dead==true end
function UnitIsGroupLeader(unit) return units[unit].leader==true end
function UnitIsUnit(a,b) return a==b end
function UnitGroupRolesAssigned(unit) return units[unit].role end
function UnitHasPowerType(unit) return units[unit].max>0 end
function UnitPowerMax(unit) return units[unit].max end
function UnitPower(unit) return units[unit].mana end
function UnitPowerPercent(unit) return units[unit].mana/units[unit].max*100 end
C_Spell={GetSpellInfo=function(id) return {name=id==29166 and "Innervate" or ("Spell"..id),iconID=136048} end,
 GetSpellLevelLearned=function() return 40 end}
C_UnitAuras={GetBuffDataByIndex=function() return nil end}
C_Secrets={ShouldAurasBeSecret=function() return false end,ShouldUnitAuraIndexBeSecret=function() return false end}
C_ChatInfo={RegisterAddonMessagePrefix=function() return 0 end,SendAddonMessage=function() return 0 end,
 SendChatMessage=noop,InChatMessagingLockdown=function() return false end,
 AreOutgoingAddonChatMessagesRestricted=function() return false end}
ChatFrameUtil={OpenChat=noop}
local minimap=new("Frame","Minimap",UIParent); minimap:SetSize(140,140); minimap:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-20,-20); minimap:Hide()
assert(loadfile("RaidManaForever.lua"))("RaidManaForever")
local eventFrame
for _,node in ipairs(nodes) do if rawget(node,"events") and node.events.ADDON_LOADED then eventFrame=node; break end end
assert(eventFrame,"missing addon event frame")
eventFrame.scripts.OnEvent(eventFrame,"ADDON_LOADED","RaidManaForever")
eventFrame.scripts.OnEvent(eventFrame,"PLAYER_ENTERING_WORLD")
eventFrame.scripts.OnUpdate(eventFrame,.3)
local mode=arg and arg[1] or "main"
if mode=="options" then
 SlashCmdList.RAIDMANAFOREVER("options"); RaidManaForeverFrame:Hide()
elseif mode=="roles" then
 units.party2.role="NONE"
 RaidManaForeverDB.roleOverrides["elara-moonfall"]="HEALER"
 RaidManaForeverRoleFrame:Show(); RaidManaForeverFrame:Hide()
end
local anchors = { TOPLEFT = { 0, 0 }, TOP = { 0.5, 0 }, TOPRIGHT = { 1, 0 }, LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 }, RIGHT = { 1, 0.5 }, BOTTOMLEFT = { 0, 1 }, BOTTOM = { 0.5, 1 }, BOTTOMRIGHT = { 1, 1 } }
local function extent(node)
    local text=type(node.text)=="string" and node.text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t","") or ""
    return node.width>0 and node.width or #text*6.2,node.height>0 and node.height or 14
end
local function position(node)
    if node == UIParent then return 0, 0 end
    local point = rawget(node, "point") or { "TOPLEFT", rawget(node, "parent") or UIParent, "TOPLEFT", 0, 0 }
    local relative = point[2] or UIParent
    local rx, ry = position(relative)
    local a, b = anchors[point[1]], anchors[point[3]]
    local nw,nh=extent(node); local rw,rh=extent(relative)
    local x, y = rx + rw * b[1] - nw * a[1] + point[4], ry + rh * b[2] - nh * a[2] - point[5]
    if rawget(node, "clamped") then
        x = math.max(0, math.min(UIParent.width - node.width, x))
        y = math.max(0, math.min(UIParent.height - node.height, y))
    end
    return x, y
end
local function visible(node)
    local parent = rawget(node, "parent")
    return node.shown and (not parent or visible(parent))
end
local function json(value)
    if value == nil then return "null" end
    if type(value) == "string" then return '"' .. value:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r'):gsub('\t', '\\t') .. '"' end
    if type(value) == "boolean" or type(value) == "number" then return tostring(value) end
    local items = {}
    if #value > 0 then for _, item in ipairs(value) do items[#items + 1] = json(item) end; return "[" .. table.concat(items, ",") .. "]" end
    for k, item in pairs(value) do items[#items + 1] = json(k) .. ":" .. json(item) end
    return "{" .. table.concat(items, ",") .. "}"
end
local output = {}
for _, node in ipairs(nodes) do
    if node ~= UIParent and visible(node) then
        local x, y = position(node)
        output[#output + 1] = { id = node.id, kind = node.kind, x = x, y = y, width = select(1,extent(node)),
            height = select(2,extent(node)), level = node.level, layer = rawget(node, "layer"), text = node.text,
            background = rawget(node, "background"), border = rawget(node, "border"), color = rawget(node, "color"),
            textColor = rawget(node, "textColor"), font = rawget(node, "font"), texture = rawget(node, "texture"),
            enabled = node.enabled, template = rawget(node,"template"), justify = rawget(node, "justify"), wordWrap = rawget(node, "wordWrap"),
            multiline = rawget(node, "multiline"), insets = rawget(node, "insets") }
    end
end
print(json(output))
