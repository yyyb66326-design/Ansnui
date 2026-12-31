local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")
local Stats = game:GetService("Stats")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

-- Clean up a stale editor left by an older run, including the v16 exit-button issue.
do
    local parent
    if type(gethui)=="function" then pcall(function() parent=gethui() end) end
    if not parent then parent=LocalPlayer:WaitForChild("PlayerGui") end
    for _,name in ipairs({"AnsnHudEditor","AnsnHudDim"}) do
        local old=parent:FindFirstChild(name)
        while old do old:Destroy();old=parent:FindFirstChild(name) end
    end
end

local CONFIG = {
    ClientName = "Ansn",
    ServerName = nil,
    Announcement = "欢迎使用 Ansn UI。点击左侧图标切换页面，可在设置中选择主题、设置菜单键并保存配置。",
    IslandHeight = 40,
    NotifyDuration = 2.4,
}

-- Ansn UI 内置状态、配置与按键列表后端；无需外部 UI 库。
local AnsnState = {
    Flags={}, Options={}, Windows={}, _configLists={}, _keybinds={},
    ToggleKeys={Enum.KeyCode.Insert,Enum.KeyCode.RightShift},
    ConfigFolder="AnsnUI", Themes={}, ThemeName="", Theme=nil, _listening=false,
}
function AnsnState:SetMenuKey(key)
    self.ToggleKeys={Enum.KeyCode.Insert}
    if typeof(key)=="EnumItem" and key.EnumType==Enum.KeyCode and key~=Enum.KeyCode.Insert then
        table.insert(self.ToggleKeys,key)
    end
end
function AnsnState:SetTheme(name)
    local palette=self.Themes[name]
    if not palette then return false end
    self.ThemeName=name;self.Theme=palette
    local option=self.Options.theme
    if option and option.Set then pcall(option.Set,option,name,true) end
    if self.KeybindList and self.KeybindList.Refresh then pcall(self.KeybindList.Refresh,self.KeybindList) end
    return true
end
function AnsnState:SetGlass(value) self.Glass=value and true or false return self.Glass end
function AnsnState:GetGlass() return self.Glass==true end
function AnsnState:UpdateBlur() end -- 透明度不是背景模糊
local function configName(name)
    name=tostring(name or ""):match("^%s*(.-)%s*$"):gsub("[^%w _%-%(%) ]","")
    return name:sub(1,80)
end
local function ensureConfigFolder()
    if type(isfolder)~="function" or type(makefolder)~="function" then return false end
    local ok,result=pcall(function()
        if not isfolder(AnsnState.ConfigFolder) then makefolder(AnsnState.ConfigFolder) end
        return isfolder(AnsnState.ConfigFolder)
    end)
    return ok and result==true
end
local function encodeValue(v)
    if typeof(v)=="Color3" then return {__t="Color3",r=v.R,g=v.G,b=v.B} end
    if typeof(v)=="EnumItem" then
        return {__t="Enum",e=tostring(v.EnumType):gsub("^Enum%.",""),n=v.Name}
    end
    return v
end
local function decodeValue(v)
    if type(v)~="table" then return v end
    if v.__t=="Color3" then return Color3.new(v.r,v.g,v.b) end
    if v.__t=="Enum" and type(v.e)=="string" and type(v.n)=="string" then
        local kind=v.e:gsub("^Enum%.","")
        local ok,result=pcall(function() return Enum[kind][v.n] end)
        if ok then return result end
    end
    return v
end
-- 原配置仅复制到新目录，不修改或删除原文件。
function AnsnState:MigrateConfigs()
    if type(listfiles)~="function" or type(isfolder)~="function" or type(isfile)~="function" or type(readfile)~="function" or type(writefile)~="function" then return end
    if not ensureConfigFolder() then return end
    local legacyFolder="Next".."UI"
    pcall(function()
        if not isfolder(legacyFolder) then return end
        local marker=self.ConfigFolder.."/.legacy_imported"
        if isfile(marker) then return end
        for _,path in ipairs(listfiles(legacyFolder)) do
            local name=tostring(path):match("([^/\\]+)%.json$")
            if name and name~="_autosave" and name~="_autosave_backup" and configName(name)==name then
                local target=self.ConfigFolder.."/"..name..".json"
                if not isfile(target) then writefile(target,readfile(path)) end
            end
        end
        writefile(marker,"1")
    end)
end
function AnsnState:ListConfigs()
    self:MigrateConfigs()
    local names={}
    if type(listfiles)~="function" or type(isfolder)~="function" then return names end
    pcall(function()
        if not isfolder(self.ConfigFolder) then return end
        for _,path in ipairs(listfiles(self.ConfigFolder)) do
            local name=tostring(path):match("([^/\\]+)%.json$")
            if name and name~="_autosave" and name~="_autosave_backup" and configName(name)==name then table.insert(names,name) end
        end
    end)
    table.sort(names)
    return names
end
function AnsnState:RefreshConfigs(selectName)
    local names=self:ListConfigs()
    for _,list in ipairs(self._configLists) do
        pcall(function()
            local keep=selectName or list:Get()
            list:Refresh(names)
            for _,name in ipairs(names) do if keep==name then list:Set(name,true);break end end
        end)
    end
end
function AnsnState:SaveConfig(name)
    name=configName(name)
    if name=="" or (name:lower()=="_autosave" or name:lower()=="_autosave_backup") or type(writefile)~="function" or not ensureConfigFolder() then return false end
    local data={}
    for k,v in pairs(self.Flags) do if type(k)=="string" and k:sub(1,1)~="_" then data[k]=encodeValue(v) end end
    local ok=pcall(function() writefile(self.ConfigFolder.."/"..name..".json",HttpService:JSONEncode(data)) end)
    if ok then self:RefreshConfigs(name) end
    return ok
end
function AnsnState:CreateConfig(name)
    local base=configName(name)
    if base=="" or (base:lower()=="_autosave" or base:lower()=="_autosave_backup") then base="Config" end
    local occupied={}
    for _,v in ipairs(self:ListConfigs()) do occupied[v:lower()]=true end
    local result=base;local i=1
    while occupied[result:lower()] do result=base.." ("..i..")";i+=1 end
    if self:SaveConfig(result) then return result end
end
function AnsnState:UpdateConfig(name) return self:SaveConfig(name) end
function AnsnState:LoadConfig(name)
    name=configName(name)
    if name=="" or type(isfile)~="function" or type(readfile)~="function" then return false end
    self:MigrateConfigs()
    local path=self.ConfigFolder.."/"..name..".json"
    local ok,data=pcall(function() if not isfile(path) then return nil end return HttpService:JSONDecode(readfile(path)) end)
    if not ok or type(data)~="table" then return false end
    for k,v in pairs(data) do
        local option=self.Options[k]
        if option and option.Set then pcall(function() option:Set(decodeValue(v)) end) end
    end
    return true
end
-- Automatic state is isolated from manually named configurations.
function AnsnState:StartAutoSave(gui)
    if type(readfile)~="function" or type(writefile)~="function" or type(isfile)~="function" or not ensureConfigFolder() then
        if self._autoSaveLabel then self._autoSaveLabel.Text="自动保存不可用：缺少本地文件功能。" end
        return false
    end
    self._silentAutoRestore=true
    local loaded,restored=pcall(self.LoadConfig,self,"_autosave")
    if not loaded or not restored then pcall(self.LoadConfig,self,"_autosave_backup") end
    self._silentAutoRestore=false
    local function capture()
        local data,keys={},{}
        for k,v in pairs(self.Flags) do
            if type(k)=="string" and k:sub(1,1)~="_" then data[k]=encodeValue(v);table.insert(keys,k) end
        end
        table.sort(keys)
        local parts={}
        for _,k in ipairs(keys) do local v=HttpService:JSONEncode(data[k]);table.insert(parts,tostring(#k)..":"..k..tostring(#v)..":"..v) end
        return data,table.concat(parts,"|")
    end
    local ok,_,previous=pcall(capture)
    if not ok then
        if self._autoSaveLabel then self._autoSaveLabel.Text="自动保存不可用：配置序列化失败。" end
        return false
    end
    if self._autoSaveLabel then self._autoSaveLabel.Text="自动保存已开启 · 下次启动自动恢复" end
    self.FlushAutoSave=function(self)
        local success,data,signature=pcall(capture)
        if not success then
            if self._autoSaveLabel then self._autoSaveLabel.Text="自动保存失败：配置序列化失败。" end
            return false
        end
        if signature==previous then return true end
        local saved=pcall(function()
            local path=self.ConfigFolder.."/_autosave.json"
            local backup=self.ConfigFolder.."/_autosave_backup.json"
            local encoded=HttpService:JSONEncode(data)
            if isfile(path) then
                local oldOk,old=pcall(readfile,path)
                if oldOk then
                    local valid,doc=pcall(function() return HttpService:JSONDecode(old) end)
                    if valid and type(doc)=="table" then writefile(backup,old) end
                end
            end
            writefile(path,encoded)
        end)
        if saved then previous=signature end
        if self._autoSaveLabel then self._autoSaveLabel.Text=saved and "自动保存已开启 · 下次启动自动恢复" or "自动保存失败：无法写入本地文件。" end
        return saved
    end
    task.spawn(function()
        while gui and gui.Parent do
            task.wait(1)
            if not gui.Parent then break end
            -- Editing writes the final state on Done. Avoid JSON encoding and
            -- disk I/O every second while the user is dragging a HUD card.
            if not self.HudEditing and not self._detailInteracting then self:FlushAutoSave() end
        end
    end)
    return true
end

function AnsnState:DeleteConfig(name)
    name=configName(name)
    if name=="" or type(isfile)~="function" or type(delfile)~="function" then return false end
    local path=self.ConfigFolder.."/"..name..".json"
    local ok,result=pcall(function() if not isfile(path) then return false end delfile(path);return true end)
    if ok and result then self:RefreshConfigs() return true end
    return false
end

function AnsnState:CreateKeybindList(options)
    options=type(options)=="table" and options or {}
    if self.KeybindList and not self.KeybindList._dead then self.KeybindList:Destroy() end
    local parent
    if type(gethui)=="function" then pcall(function() parent=gethui() end) end
    if not parent then parent=LocalPlayer:WaitForChild("PlayerGui") end
    local old=parent:FindFirstChild("AnsnKeybindList")
    if old then old:Destroy() end
    local function obj(class,props,container)
        local o=Instance.new(class)
        for k,v in pairs(props or {}) do o[k]=v end
        if container then o.Parent=container end
        return o
    end
    local gui=obj("ScreenGui",{Name="AnsnKeybindList",ResetOnSpawn=false,IgnoreGuiInset=true,ZIndexBehavior=Enum.ZIndexBehavior.Sibling,DisplayOrder=2147483640},parent)
    -- Shadow is a sibling, so the CanvasGroup cannot clip it at the card edge.
    local shadow=obj("Frame",{Name="KeybindSoftShadow",BackgroundTransparency=1,BorderSizePixel=0,Active=false,Visible=false,ZIndex=1},gui)
    local shadowLayers={}
    for i=8,1,-1 do
        local layer=obj("Frame",{Name="SoftEdge"..i,BackgroundColor3=Color3.fromRGB(3,3,3),BackgroundTransparency=1-.12*(1-i/9)^2,BorderSizePixel=0,Active=false,Position=UDim2.fromOffset(-i,-i),Size=UDim2.new(1,i*2,1,i*2),ZIndex=1},shadow)
        local curve=obj("UICorner",{CornerRadius=UDim.new(0,8+i)},layer)
        table.insert(shadowLayers,{layer=layer,curve=curve,offset=i})
    end
    local root=obj("CanvasGroup",{Name="KeybindList",Size=UDim2.fromOffset(192,0),AutomaticSize=Enum.AutomaticSize.Y,Position=UDim2.new(0,5,.465,0),BorderSizePixel=0,BackgroundTransparency=.18,GroupTransparency=0,Active=false,ZIndex=2},gui)
    obj("UICorner",{CornerRadius=UDim.new(0,8)},root)
    obj("UIPadding",{PaddingLeft=UDim.new(0,9),PaddingRight=UDim.new(0,9),PaddingTop=UDim.new(0,8),PaddingBottom=UDim.new(0,8)},root)
    obj("UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder,Padding=UDim.new(0,3)},root)
    local header=obj("TextLabel",{Name="Title",Size=UDim2.new(1,0,0,20),BackgroundTransparency=1,Text="快捷键",TextSize=12,Font=Enum.Font.BuilderSansBold,TextXAlignment=Enum.TextXAlignment.Left,LayoutOrder=0},root)
    local list={Gui=root,Visible=options.Visible~=false,_dead=false,_rows={},_key=options.Key}
    local state=self
    local connections={}
    local function syncKeyShadow()
        local pos,size=root.AbsolutePosition,root.AbsoluteSize
        local origin=Vector2.new(0,0)
        if gui:IsA("GuiBase2d") then origin=gui.AbsolutePosition end
        shadow.Position=UDim2.fromOffset(pos.X-origin.X,pos.Y-origin.Y)
        shadow.Size=UDim2.fromOffset(size.X,size.Y)
        shadow.Visible=root.Visible and size.X>0 and size.Y>0
        local scaleNode=root:FindFirstChild("HudUserScale")
        local scale=scaleNode and scaleNode.Scale or 1
        for _,item in ipairs(shadowLayers) do item.curve.CornerRadius=UDim.new(0,8*scale+item.offset) end
    end
    for _,property in ipairs({"AbsolutePosition","AbsoluteSize","Visible"}) do
        table.insert(connections,root:GetPropertyChangedSignal(property):Connect(syncKeyShadow))
    end
    function list:Refresh()
        if self._dead then return end
        local t=state.Theme
        if t then
            root.BackgroundColor3=t.Window;header.TextColor3=t.Text
            local color=t.Window:Lerp(Color3.new(0,0,0),.65)
            for _,item in ipairs(shadowLayers) do item.layer.BackgroundColor3=color end
        end
        local seen={}
        local shown=0
        for i,entry in ipairs(state._keybinds) do
            if entry.frame and entry.frame:IsDescendantOf(game) then
                seen[entry]=true
                local row=self._rows[entry]
                if not row then
                    local f=obj("Frame",{Name="KeyRow",Size=UDim2.new(1,0,0,22),BackgroundTransparency=1},root)
                    local label=obj("TextLabel",{Size=UDim2.new(1,-70,1,0),BackgroundTransparency=1,TextSize=12,Font=Enum.Font.BuilderSansMedium,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd},f)
                    local key=obj("TextLabel",{AnchorPoint=Vector2.new(1,0),Position=UDim2.fromScale(1,0),Size=UDim2.fromOffset(68,22),BackgroundTransparency=1,TextSize=11,Font=Enum.Font.BuilderSansMedium,TextXAlignment=Enum.TextXAlignment.Right},f)
                    row={frame=f,label=label,key=key};self._rows[entry]=row
                end
                local okKey,key=pcall(entry.key)
                local okState,on=pcall(entry.state)
                on=okState and on==true
                row.frame.LayoutOrder=i
                row.frame.Visible=okKey and key~=nil and (not options.OnlyActive or on)
                if row.frame.Visible then shown+=1 end
                row.label.Text=tostring(entry.name or "")
                row.key.Text=key and ("["..tostring(key.Name or key).."]") or ""
                if t then row.label.TextColor3=on and t.Text or t.Sub;row.key.TextColor3=on and t.Accent or t.Sub end
            end
        end
        for entry,row in pairs(self._rows) do if not seen[entry] then row.frame:Destroy();self._rows[entry]=nil end end
        root.Visible=self.Visible and (shown>0 or not options.OnlyActive)
    end
    function list:SetKey(key) self._key=key end
    function list:GetKey() return self._key end
    function list:SetVisible(value) self.Visible=value and true or false;self:Refresh() end
    function list:Toggle() self:SetVisible(not self.Visible) end
    -- Position/scale are changed exclusively by the HUD editor; no direct drag.
    table.insert(connections,UserInputService.InputBegan:Connect(function(i,processed)
        if not processed and not self._listening and not UserInputService:GetFocusedTextBox() and list._key and i.KeyCode==list._key then list:Toggle() end
    end))
    function list:Destroy()
        if self._dead then return end
        self._dead=true
        for _,connection in ipairs(connections) do connection:Disconnect() end
        table.clear(connections)
        if gui.Parent then gui:Destroy() end
        if state.KeybindList==self then state.KeybindList=nil end
    end
    gui.Destroying:Connect(function() list:Destroy() end)
    self.KeybindList=list
    list:Refresh()
    syncKeyShadow()
    task.spawn(function() while not list._dead and gui.Parent do task.wait(.2);if not list._dead then list:Refresh() end end end)
    return list
end

local C = Color3.fromRGB

-- Ansn UI 的 19 套原创配色。
local AnsnThemes = (function()
    local specs = {
        {"曜夜",  12,14,20,   89,145,246,true},
        {"石墨",  21,23,27,  188,200,217,true},
        {"雾灰",  35,38,42,  168,190,198,true},
        {"月白",  241,243,246,  78,102,160,false},
        {"象牙",  246,242,233,  158,113,69,false},
        {"雾蓝",  226,235,242,  75,123,164,false},
        {"远海",  16,27,39,  73,167,208,true},
        {"深海",  8,23,35,  47,190,190,true},
        {"极光",  14,30,30,  90,209,164,true},
        {"青苔",  26,32,25,  146,183,100,true},
        {"森林",  12,27,20,  80,167,118,true},
        {"琥珀",  31,24,19,  221,162,84,true},
        {"琉璃",  19,23,41,  121,143,232,true},
        {"赤霞",  38,22,25,  222,116,107,true},
        {"樱雾",  247,234,237,  194,108,135,false},
        {"暮紫",  28,21,36,  171,135,215,true},
        {"葡萄",  32,20,33,  201,122,186,true},
        {"暖沙",  239,230,215,  173,122,72,false},
        {"青瓷",  224,238,230,  72,144,117,false},
    }
    local order, map = {}, {}
    for _, spec in ipairs(specs) do
        local name = spec[1]
        local bg, accent = C(spec[2],spec[3],spec[4]), C(spec[5],spec[6],spec[7])
        local dark = spec[8]
        local fg = dark and C(235,238,242) or C(34,37,42)
        local black = C(0,0,0)
        local luminance = .299*accent.R + .587*accent.G + .114*accent.B
        map[name] = {
            Window=bg, Side=bg:Lerp(black, dark and .18 or .045),
            Panel=bg:Lerp(fg,.035), Card=bg:Lerp(fg,.065), Element=bg:Lerp(fg,.105),
            Hover=bg:Lerp(fg,.15), Border=bg:Lerp(fg,.24), Accent=accent,
            Text=fg, Sub=fg:Lerp(bg,.4), Off=bg:Lerp(fg,.19),
            OnAccent=luminance>.57 and C(16,20,24) or C(255,255,255),
        }
        table.insert(order,name)
    end
    local themes = {Order=order, Map=map}
    AnsnState.Themes=map
    local aliases={Doir="曜夜",Noir="曜夜",Dark="石墨",Darker="曜夜",Onyx="石墨",Rose="樱雾",Crimson="赤霞",Light="月白",Aqua="深海",Lagoon="远海",Amethyst="暮紫",Emerald="森林",Toxic="青苔",Phoenix="赤霞",Nocturne="远海",Sun="暖沙",Gecko="青苔",Midnight="暮紫",Gold="琥珀"}
    function themes:Apply(name)
        local selected=self.Map[name] and name or aliases[name]
        if not selected then return false end
        local ok=AnsnState:SetTheme(selected)
        if ok then AnsnState.Flags.theme=selected end
        return ok
    end
    return themes
end)()

AnsnThemes:Apply("曜夜")
local createAnsnWindow = (function()
local function createAnsnWindow(AnsnState, CONFIG)
    local Players=game:GetService("Players")
    local TweenService=game:GetService("TweenService")
    local UIS=game:GetService("UserInputService")
    local player=Players.LocalPlayer
    local bindings,paints={},{}
    local connections={}
    local function hook(signal,callback)
        local connection=signal:Connect(callback)
        table.insert(connections,connection)
        return connection
    end
    local glassNodes={}
    local glassVisible=true
    local function registerGlass(object,alpha)
        table.insert(glassNodes,{object=object,alpha=alpha})
        object.BackgroundTransparency=glassVisible and alpha or 0
    end
    local ordering=setmetatable({}, {__mode="k"})
    local function make(class,props,parent)
        local o=Instance.new(class)
        for k,v in pairs(props or {}) do o[k]=v end
        if parent then
            if o:IsA("GuiObject") and not (props and props.LayoutOrder~=nil) then
                ordering[parent]=(ordering[parent] or 0)+1
                o.LayoutOrder=ordering[parent]
            end
            o.Parent=parent
        end
        return o
    end
    local function corner(parent,n) return make("UICorner",{CornerRadius=UDim.new(0,n or 8)},parent) end
    local function line(parent)
        return make("UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder,Padding=UDim.new(0,7)},parent)
    end
    local function pad(parent,l,r,t,b)
        return make("UIPadding",{PaddingLeft=UDim.new(0,l),PaddingRight=UDim.new(0,r),PaddingTop=UDim.new(0,t),PaddingBottom=UDim.new(0,b)},parent)
    end
    local function tween(o,properties,duration)
        local ok=pcall(function() TweenService:Create(o,TweenInfo.new(duration or .22,Enum.EasingStyle.Quart,Enum.EasingDirection.Out),properties):Play() end)
        if not ok then for k,v in pairs(properties) do o[k]=v end end
    end
    local function pruneBindings()
        for i=#bindings,1,-1 do if not bindings[i].object.Parent then table.remove(bindings,i) end end
    end
    local function bind(o,property,role)
        table.insert(bindings,{object=o,property=property,role=role})
        local value=AnsnState.Theme and AnsnState.Theme[role]
        if value then o[property]=value end
        return o
    end
    local function text(parent,content,props,role)
        local o=make("TextLabel",{BackgroundTransparency=1,Text=tostring(content or ""),Font=Enum.Font.BuilderSansMedium,TextSize=13,TextXAlignment=Enum.TextXAlignment.Left,TextColor3=Color3.new(1,1,1)},parent)
        for k,v in pairs(props or {}) do o[k]=v end
        return bind(o,"TextColor3",role or "Text")
    end
    local function clickable(parent,content,props)
        local o=make("TextButton",{Text=tostring(content or ""),AutoButtonColor=false,BorderSizePixel=0,Font=Enum.Font.BuilderSansMedium,TextSize=13},parent)
        for k,v in pairs(props or {}) do o[k]=v end
        return o
    end
--[[
Icon paths: Lucide icons used in the Morphicons studio (https://www.morphicons.com/).
SVG strokes were converted to local Roblox GUI lines and circles. Morphicons JS is not included.
ISC License

Copyright (c) 2026 Lucide Icons and Contributors

Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

---

The following Lucide icons are derived from the Feather project:

airplay, alert-circle, alert-octagon, alert-triangle, aperture, arrow-down-circle, arrow-down-left, arrow-down-right, arrow-down, arrow-left-circle, arrow-left, arrow-right-circle, arrow-right, arrow-up-circle, arrow-up-left, arrow-up-right, arrow-up, at-sign, calendar, cast, check, chevron-down, chevron-left, chevron-right, chevron-up, chevrons-down, chevrons-left, chevrons-right, chevrons-up, circle, clipboard, clock, code, columns, command, compass, corner-down-left, corner-down-right, corner-left-down, corner-left-up, corner-right-down, corner-right-up, corner-up-left, corner-up-right, crosshair, database, divide-circle, divide-square, dollar-sign, download, external-link, feather, frown, hash, headphones, help-circle, info, italic, key, layout, life-buoy, link-2, link, loader, lock, log-in, log-out, maximize, meh, minimize, minimize-2, minus-circle, minus-square, minus, monitor, moon, more-horizontal, more-vertical, move, music, navigation-2, navigation, octagon, pause-circle, percent, plus-circle, plus-square, plus, power, radio, rss, search, server, share, shopping-bag, sidebar, smartphone, smile, square, table-2, tablet, target, terminal, trash-2, trash, triangle, tv, type, upload, x-circle, x-octagon, x-square, x, zoom-in, zoom-out

The MIT License (MIT) (for the icons listed above)

Copyright (c) 2013-present Cole Bemis

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
]]
local IconPack={
    home={{"l",15,21,15,13},{"l",15,13,14.707,12.293},{"l",14.707,12.293,14,12},{"l",14,12,10,12},{"l",10,12,9.293,12.293},{"l",9.293,12.293,9,13},{"l",9,13,9,21},{"l",3,10,3.186,9.158},{"l",3.186,9.158,3.709,8.472},{"l",3.709,8.472,10.709,2.472},{"l",10.709,2.472,12,2},{"l",12,2,13.291,2.472},{"l",13.291,2.472,20.291,8.472},{"l",20.291,8.472,20.814,9.158},{"l",20.814,9.158,21,10},{"l",21,10,21,19},{"l",21,19,20.848,19.765},{"l",20.848,19.765,20.414,20.414},{"l",20.414,20.414,19.765,20.848},{"l",19.765,20.848,19,21},{"l",19,21,5,21},{"l",5,21,4.235,20.848},{"l",4.235,20.848,3.586,20.414},{"l",3.586,20.414,3.152,19.765},{"l",3.152,19.765,3,19},{"l",3,19,3,10}},
    combat={{"l",20,13,19.841,14.761},{"l",19.841,14.761,19.388,16.304},{"l",19.388,16.304,18.673,17.647},{"l",18.673,17.647,17.73,18.806},{"l",17.73,18.806,15.292,20.643},{"l",15.292,20.643,12.34,21.95},{"l",12.34,21.95,11.67,21.94},{"l",11.67,21.94,8.712,20.639},{"l",8.712,20.639,6.271,18.805},{"l",6.271,18.805,5.327,17.646},{"l",5.327,17.646,4.612,16.304},{"l",4.612,16.304,4.159,14.761},{"l",4.159,14.761,4,13},{"l",4,13,4,6},{"l",4,6,4.293,5.293},{"l",4.293,5.293,5,5},{"l",5,5,6.574,4.789},{"l",6.574,4.789,8.218,4.21},{"l",8.218,4.21,11.24,2.28},{"l",11.24,2.28,12,2},{"l",12,2,12.76,2.28},{"l",12.76,2.28,15.786,4.214},{"l",15.786,4.214,17.427,4.79},{"l",17.427,4.79,19,5},{"l",19,5,19.707,5.293},{"l",19.707,5.293,20,6},{"l",20,6,20,13}},
    movement={{"l",22,12,19.52,12},{"l",19.52,12,18.309,12.405},{"l",18.309,12.405,17.59,13.46},{"l",17.59,13.46,15.24,21.82},{"l",15.24,21.82,15,22},{"l",15,22,14.76,21.82},{"l",14.76,21.82,9.24,2.18},{"l",9.24,2.18,9,2},{"l",9,2,8.76,2.18},{"l",8.76,2.18,6.41,10.54},{"l",6.41,10.54,5.695,11.592},{"l",5.695,11.592,4.49,12},{"l",4.49,12,2,12}},
    player={{"l",19,21,19,19},{"l",19,19,18.696,17.469},{"l",18.696,17.469,17.828,16.172},{"l",17.828,16.172,16.531,15.304},{"l",16.531,15.304,15,15},{"l",15,15,9,15},{"l",9,15,7.469,15.304},{"l",7.469,15.304,6.172,16.172},{"l",6.172,16.172,5.304,17.469},{"l",5.304,17.469,5,19},{"l",5,19,5,21},{"c",12,7,4,false}},
    visual={{"l",2.062,12.348,2.062,11.652},{"l",2.062,11.652,3.682,8.94},{"l",3.682,8.94,6.021,6.817},{"l",6.021,6.817,8.875,5.465},{"l",8.875,5.465,12,5.001},{"l",12,5.001,15.125,5.465},{"l",15.125,5.465,17.979,6.817},{"l",17.979,6.817,20.318,8.94},{"l",20.318,8.94,21.938,11.652},{"l",21.938,11.652,21.938,12.348},{"l",21.938,12.348,20.318,15.06},{"l",20.318,15.06,17.979,17.183},{"l",17.979,17.183,15.125,18.535},{"l",15.125,18.535,12,18.999},{"l",12,18.999,8.875,18.535},{"l",8.875,18.535,6.021,17.183},{"l",6.021,17.183,3.682,15.06},{"l",3.682,15.06,2.062,12.348},{"c",12,12,3,false}},
    test={{"l",2,21,11.6,11.4},{"l",7.5,15.5,9.8,17.8},{"l",9.8,17.8,10.086,18.5},{"l",10.086,18.5,9.8,19.2},{"l",9.8,19.2,7.7,21.3},{"l",7.7,21.3,7,21.586},{"l",7,21.586,6.3,21.3},{"l",6.3,21.3,4,19},{"c",15.5,7.5,5.5,false}},
    settings={{"l",9.671,4.136,9.908,3.311},{"l",9.908,3.311,10.426,2.626},{"l",10.426,2.626,11.156,2.175},{"l",11.156,2.175,12,2.017},{"l",12,2.017,12.845,2.175},{"l",12.845,2.175,13.575,2.626},{"l",13.575,2.626,14.093,3.311},{"l",14.093,3.311,14.33,4.136},{"l",14.33,4.136,14.688,5.188},{"l",14.688,5.188,15.491,5.957},{"l",15.491,5.957,16.559,6.268},{"l",16.559,6.268,17.649,6.051},{"l",17.649,6.051,18.481,5.846},{"l",18.481,5.846,19.331,5.953},{"l",19.331,5.953,20.085,6.36},{"l",20.085,6.36,20.643,7.011},{"l",20.643,7.011,20.928,7.819},{"l",20.928,7.819,20.904,8.676},{"l",20.904,8.676,20.572,9.466},{"l",20.572,9.466,19.979,10.084},{"l",19.979,10.084,19.247,10.92},{"l",19.247,10.92,18.983,12},{"l",18.983,12,19.247,13.079},{"l",19.247,13.079,19.979,13.915},{"l",19.979,13.915,20.572,14.533},{"l",20.572,14.533,20.904,15.323},{"l",20.904,15.323,20.928,16.18},{"l",20.928,16.18,20.643,16.988},{"l",20.643,16.988,20.085,17.639},{"l",20.085,17.639,19.331,18.046},{"l",19.331,18.046,18.481,18.153},{"l",18.481,18.153,17.649,17.948},{"l",17.649,17.948,16.559,17.731},{"l",16.559,17.731,15.491,18.042},{"l",15.491,18.042,14.688,18.811},{"l",14.688,18.811,14.33,19.863},{"l",14.33,19.863,14.093,20.688},{"l",14.093,20.688,13.575,21.373},{"l",13.575,21.373,12.845,21.824},{"l",12.845,21.824,12,21.982},{"l",12,21.982,11.156,21.824},{"l",11.156,21.824,10.426,21.373},{"l",10.426,21.373,9.908,20.688},{"l",9.908,20.688,9.671,19.863},{"l",9.671,19.863,9.313,18.81},{"l",9.313,18.81,8.509,18.042},{"l",8.509,18.042,7.442,17.731},{"l",7.442,17.731,6.351,17.948},{"l",6.351,17.948,5.519,18.153},{"l",5.519,18.153,4.669,18.046},{"l",4.669,18.046,3.915,17.639},{"l",3.915,17.639,3.357,16.988},{"l",3.357,16.988,3.072,16.18},{"l",3.072,16.18,3.096,15.323},{"l",3.096,15.323,3.428,14.533},{"l",3.428,14.533,4.021,13.915},{"l",4.021,13.915,4.753,13.079},{"l",4.753,13.079,5.017,12},{"l",5.017,12,4.753,10.92},{"l",4.753,10.92,4.021,10.084},{"l",4.021,10.084,3.428,9.466},{"l",3.428,9.466,3.098,8.676},{"l",3.098,8.676,3.074,7.82},{"l",3.074,7.82,3.359,7.013},{"l",3.359,7.013,3.916,6.362},{"l",3.916,6.362,4.669,5.955},{"l",4.669,5.955,5.518,5.847},{"l",5.518,5.847,6.35,6.051},{"l",6.35,6.051,7.44,6.268},{"l",7.44,6.268,8.508,5.957},{"l",8.508,5.957,9.311,5.188},{"l",9.311,5.188,9.669,4.136},{"c",12,12,3,false}},
    music={{"l",3,14,6,14},{"l",6,14,6.765,14.152},{"l",6.765,14.152,7.414,14.586},{"l",7.414,14.586,7.848,15.235},{"l",7.848,15.235,8,16},{"l",8,16,8,19},{"l",8,19,7.848,19.765},{"l",7.848,19.765,7.414,20.414},{"l",7.414,20.414,6.765,20.848},{"l",6.765,20.848,6,21},{"l",6,21,5,21},{"l",5,21,4.235,20.848},{"l",4.235,20.848,3.586,20.414},{"l",3.586,20.414,3.152,19.765},{"l",3.152,19.765,3,19},{"l",3,19,3,12},{"l",3,12,3.173,10.244},{"l",3.173,10.244,3.685,8.556},{"l",3.685,8.556,4.517,7},{"l",4.517,7,5.636,5.636},{"l",5.636,5.636,7,4.517},{"l",7,4.517,8.556,3.685},{"l",8.556,3.685,10.244,3.173},{"l",10.244,3.173,12,3},{"l",12,3,13.756,3.173},{"l",13.756,3.173,15.444,3.685},{"l",15.444,3.685,17,4.517},{"l",17,4.517,18.364,5.636},{"l",18.364,5.636,19.483,7},{"l",19.483,7,20.315,8.556},{"l",20.315,8.556,20.827,10.244},{"l",20.827,10.244,21,12},{"l",21,12,21,19},{"l",21,19,20.848,19.765},{"l",20.848,19.765,20.414,20.414},{"l",20.414,20.414,19.765,20.848},{"l",19.765,20.848,19,21},{"l",19,21,18,21},{"l",18,21,17.235,20.848},{"l",17.235,20.848,16.586,20.414},{"l",16.586,20.414,16.152,19.765},{"l",16.152,19.765,16,19},{"l",16,19,16,16},{"l",16,16,16.152,15.235},{"l",16.152,15.235,16.586,14.586},{"l",16.586,14.586,17.235,14.152},{"l",17.235,14.152,18,14},{"l",18,14,21,14}},
    folder={{"l",20,20,20.765,19.848},{"l",20.765,19.848,21.414,19.414},{"l",21.414,19.414,21.848,18.765},{"l",21.848,18.765,22,18},{"l",22,18,22,8},{"l",22,8,21.848,7.235},{"l",21.848,7.235,21.414,6.586},{"l",21.414,6.586,20.765,6.152},{"l",20.765,6.152,20,6},{"l",20,6,12.1,6},{"l",12.1,6,11.14,5.765},{"l",11.14,5.765,10.41,5.1},{"l",10.41,5.1,9.6,3.9},{"l",9.6,3.9,8.878,3.239},{"l",8.878,3.239,7.93,3},{"l",7.93,3,4,3},{"l",4,3,3.235,3.152},{"l",3.235,3.152,2.586,3.586},{"l",2.586,3.586,2.152,4.235},{"l",2.152,4.235,2,5},{"l",2,5,2,18},{"l",2,18,2.152,18.765},{"l",2.152,18.765,2.586,19.414},{"l",2.586,19.414,3.235,19.848},{"l",3.235,19.848,4,20},{"l",4,20,20,20}},
    search={{"l",21,21,16.66,16.66},{"c",11,11,8,false}},
    theme={{"l",12,22,10.049,21.808},{"l",10.049,21.808,8.173,21.239},{"l",8.173,21.239,6.444,20.315},{"l",6.444,20.315,4.929,19.071},{"l",4.929,19.071,3.685,17.556},{"l",3.685,17.556,2.761,15.827},{"l",2.761,15.827,2.192,13.951},{"l",2.192,13.951,2,12},{"l",2,12,2.192,10.049},{"l",2.192,10.049,2.761,8.173},{"l",2.761,8.173,3.685,6.444},{"l",3.685,6.444,4.929,4.929},{"l",4.929,4.929,6.444,3.685},{"l",6.444,3.685,8.173,2.761},{"l",8.173,2.761,10.049,2.192},{"l",10.049,2.192,12,2},{"l",12,2,13.951,2.173},{"l",13.951,2.173,15.827,2.685},{"l",15.827,2.685,17.556,3.517},{"l",17.556,3.517,19.071,4.636},{"l",19.071,4.636,20.315,6},{"l",20.315,6,21.239,7.556},{"l",21.239,7.556,21.808,9.244},{"l",21.808,9.244,22,11},{"l",22,11,21.619,12.913},{"l",21.619,12.913,20.536,14.536},{"l",20.536,14.536,18.913,15.619},{"l",18.913,15.619,17,16},{"l",17,16,14.75,16},{"l",14.75,16,13.83,16.261},{"l",13.83,16.261,13.185,16.967},{"l",13.185,16.967,13.007,17.907},{"l",13.007,17.907,13.35,18.8},{"l",13.35,18.8,13.65,19.2},{"l",13.65,19.2,13.993,20.093},{"l",13.993,20.093,13.815,21.033},{"l",13.815,21.033,13.17,21.739},{"l",13.17,21.739,12.25,22},{"l",12.25,22,12,22},{"c",13.5,6.5,0.5,true},{"c",17.5,10.5,0.5,true},{"c",6.5,12.5,0.5,true},{"c",8.5,7.5,0.5,true}},
    arrow={{"l",6,9,12,15},{"l",12,15,18,9}},
}

    local function icon(parent,name,props)
        local holder=make("Frame",{Name="Icon_"..name,BackgroundTransparency=1,Size=UDim2.fromOffset(24,24),ZIndex=props and props.ZIndex or 5},parent)
        for k,v in pairs(props or {}) do holder[k]=v end
        local iconScale=make("UIScale",{Scale=1},holder)
        local parts={}
        for _,shape in ipairs(IconPack[name] or IconPack.home) do
            if shape[1]=="l" then
                local x1,y1,x2,y2=shape[2],shape[3],shape[4],shape[5]
                local dx,dy=x2-x1,y2-y1
                local length=math.sqrt(dx*dx+dy*dy)
                local segment=make("Frame",{Name="IconStroke",AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale((x1+x2)/48,(y1+y2)/48),Size=UDim2.fromScale((length+2)/24,2/24),Rotation=math.deg(math.atan2(dy,dx)),BackgroundTransparency=0,BorderSizePixel=0,ZIndex=holder.ZIndex+1},holder)
                corner(segment,1)
                table.insert(parts,{object=segment,property="BackgroundColor3"})
            elseif shape[1]=="c" then
                local x,y,r,filled=shape[2],shape[3],shape[4],shape[5]
                local diameter=filled and (r*2+2) or (r*2)
                local circle=make("Frame",{Name="IconCircle",AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale(x/24,y/24),Size=UDim2.fromScale(diameter/24,diameter/24),BackgroundTransparency=filled and 0 or 1,BorderSizePixel=0,ZIndex=holder.ZIndex+1},holder)
                make("UICorner",{CornerRadius=UDim.new(1,0)},circle)
                if filled then table.insert(parts,{object=circle,property="BackgroundColor3"})
                else
                    local stroke=make("UIStroke",{Thickness=2},circle)
                    table.insert(parts,{object=stroke,property="Color"})
                end
            end
        end
        local obj={Frame=holder,Scale=iconScale}
        function obj:SetColor(color) for _,part in ipairs(parts) do if part.object.Parent then part.object[part.property]=color end end end
        obj:SetColor(AnsnState.Theme.Sub)
        return obj
    end
    local function safe(fn,...)
        if type(fn)=="function" then pcall(fn,...) end
    end
    local function flag(o,obj,value)
        if type(o.Flag)=="string" and o.Flag~="" then
            AnsnState.Flags[o.Flag]=value
            AnsnState.Options[o.Flag]=obj
        end
    end
    local rootParent
    if type(gethui)=="function" then pcall(function() rootParent=gethui() end) end
    if not rootParent then rootParent=player:WaitForChild("PlayerGui") end
    local old=rootParent:FindFirstChild("AnsnCustomUI")
    if old then old:Destroy() end
    local gui=make("ScreenGui",{Name="AnsnCustomUI",ResetOnSpawn=false,IgnoreGuiInset=true,DisplayOrder=2147483646,ZIndexBehavior=Enum.ZIndexBehavior.Sibling},rootParent)
    local camera=workspace.CurrentCamera
    local vp=camera and camera.ViewportSize or Vector2.new(1280,720)
    local width=math.min(820,math.max(250,vp.X-16))
    local compact=width<600
    local splitRailWidth=64
    local joinedRailWidth=compact and 110 or 150
    local railWidth=splitRailWidth
    local gap=compact and 10 or 14
    -- Choose compact control layouts for either mode, including after switching.
    local narrow=(width-joinedRailWidth)<300
    local height=math.min(560,math.max(220,vp.Y-16))
    local shadowBase=make("Frame",{Name="WindowShadow",BackgroundTransparency=1,BorderSizePixel=0,Active=false,ZIndex=1},gui)
    local shadowScale=make("UIScale",{Scale=1},shadowBase)
    local shadowLayers={}
    local railShadow=make("Frame",{Name="TabShadow",Size=UDim2.new(0,railWidth,1,0),BackgroundTransparency=1,BorderSizePixel=0,ZIndex=1},shadowBase)
    local contentShadow=make("Frame",{Name="ContentShadow",Position=UDim2.fromOffset(railWidth+gap,0),Size=UDim2.new(1,-railWidth-gap,1,0),BackgroundTransparency=1,BorderSizePixel=0,ZIndex=1},shadowBase)
    for _,panel in ipairs({railShadow,contentShadow}) do
        for i=10,1,-1 do
            local layer=make("Frame",{Name="SoftEdge"..i,BackgroundColor3=Color3.fromRGB(3,3,3),BackgroundTransparency=1-0.12*(1-i/11)^2,BorderSizePixel=0,Active=false,Position=UDim2.fromOffset(-i,-i),Size=UDim2.new(1,i*2,1,i*2),ZIndex=1},panel)
            corner(layer,12+i)
            table.insert(shadowLayers,{object=layer,amount=0.12*(1-i/11)^2})
        end
    end
    local main=make("CanvasGroup",{ZIndex=2,Name="AnsnMain",AnchorPoint=Vector2.new(0,0),Position=UDim2.new(.5,-width/2,.5,-height/2),Size=UDim2.fromOffset(width,height),BackgroundTransparency=1,BorderSizePixel=0,GroupTransparency=0,ClipsDescendants=true,Active=false},gui)
    local scale=make("UIScale",{Scale=1},main)
    local mainCorner=corner(main,0)
    -- Avoid repainting the twenty shadow layers on every pointer movement.
    -- The rail can be temporarily detached for the split-panel trailing effect.
    local function syncShadowGeometry()
        shadowBase.AnchorPoint=main.AnchorPoint
        shadowBase.Position=main.Position
        shadowBase.Size=main.Size
        shadowBase.Visible=main.Visible
        shadowScale.Scale=scale.Scale
    end
    local function syncShadowAlpha()
        local alpha=1-math.clamp(main.GroupTransparency,0,1)
        for _,item in ipairs(shadowLayers) do item.object.BackgroundTransparency=1-item.amount*alpha end
    end
    local function syncShadow() syncShadowGeometry();syncShadowAlpha() end
    hook(main:GetPropertyChangedSignal("Position"),function()
        if shadowBase.Position~=main.Position then shadowBase.Position=main.Position end
    end)
    hook(main:GetPropertyChangedSignal("AnchorPoint"),function() shadowBase.AnchorPoint=main.AnchorPoint end)
    hook(main:GetPropertyChangedSignal("Size"),function() shadowBase.Size=main.Size end)
    hook(main:GetPropertyChangedSignal("Visible"),function() shadowBase.Visible=main.Visible end)
    hook(main:GetPropertyChangedSignal("GroupTransparency"),syncShadowAlpha)
    hook(scale:GetPropertyChangedSignal("Scale"),function() shadowScale.Scale=scale.Scale end)
    table.insert(paints,function()
        local color=AnsnState.Theme.Window:Lerp(Color3.new(0,0,0),.65)
        for _,item in ipairs(shadowLayers) do item.object.BackgroundColor3=color end
    end)
    syncShadow()
    local initialShadowColor=AnsnState.Theme.Window:Lerp(Color3.new(0,0,0),.65)
    for _,item in ipairs(shadowLayers) do item.object.BackgroundColor3=initialShadowColor end
    local rail=make("Frame",{Name="NavigationRail",Size=UDim2.new(0,railWidth,1,0),BackgroundColor3=AnsnState.Theme.Side,BorderSizePixel=0,ClipsDescendants=true},main)
    bind(rail,"BackgroundColor3","Side");local railCorner=corner(rail,12);registerGlass(rail,.1)
    local avatar=make("ImageLabel",{Name="RailPlayerAvatar",Position=UDim2.new(.5,-19,0,14),Size=UDim2.fromOffset(38,38),BackgroundTransparency=.3,BorderSizePixel=0,Image="rbxthumb://type=AvatarHeadShot&id="..tostring(player.UserId).."&w=150&h=150"},rail)
    bind(avatar,"BackgroundColor3","Element");corner(avatar,11)
    local railName=text(rail,"@"..tostring(player.Name),{Name="RailPlayerName",Position=compact and UDim2.fromOffset(4,51) or UDim2.fromOffset(57,15),Size=compact and UDim2.new(1,-8,0,17) or UDim2.new(1,-63,0,20),Visible=false,Font=Enum.Font.BuilderSansBold,TextSize=compact and 11 or 12,TextTruncate=Enum.TextTruncate.AtEnd,TextXAlignment=compact and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left},"Text")
    local railId=text(rail,"ID: "..tostring(player.UserId),{Name="RailPlayerId",Position=compact and UDim2.fromOffset(4,68) or UDim2.fromOffset(57,36),Size=compact and UDim2.new(1,-8,0,15) or UDim2.new(1,-63,0,15),Visible=false,TextSize=10,TextScaled=true,TextXAlignment=compact and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left},"Sub")
    make("UITextSizeConstraint",{MinTextSize=6,MaxTextSize=10},railId)
    local nav=make("ScrollingFrame",{Name="CategoryRail",Position=UDim2.fromOffset(6,66),Size=UDim2.new(1,-12,1,-80),BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=0,CanvasSize=UDim2.fromOffset(0,0),AutomaticCanvasSize=Enum.AutomaticSize.Y},rail)
    line(nav)
    local content=make("Frame",{Name="FunctionPanel",Position=UDim2.fromOffset(railWidth+gap,0),Size=UDim2.new(1,-railWidth-gap,1,0),BackgroundColor3=AnsnState.Theme.Window,BorderSizePixel=0,ClipsDescendants=true},main)
    bind(content,"BackgroundColor3","Window");local contentCorner=corner(content,12);registerGlass(content,.14)
    local background=make("Frame",{Name="DynamicBackground",Size=UDim2.fromScale(1,1),BorderSizePixel=0,BackgroundTransparency=.94,ZIndex=1},content)
    bind(background,"BackgroundColor3","Accent")
    local gradient=make("UIGradient",{Rotation=25,Offset=Vector2.new(-.45,0),Transparency=NumberSequence.new({NumberSequenceKeypoint.new(0,1),NumberSequenceKeypoint.new(.5,.38),NumberSequenceKeypoint.new(1,1)})},background)
    local bgTween
    local dynamicEnabled=true
    pcall(function() bgTween=TweenService:Create(gradient,TweenInfo.new(7,Enum.EasingStyle.Sine,Enum.EasingDirection.InOut,-1,true),{Offset=Vector2.new(.45,0)}) bgTween:Play() end)
    local header=make("Frame",{Name="Header",Size=UDim2.new(1,0,0,70),BackgroundTransparency=1,Active=true,ZIndex=3},content)
    local heading=text(header,"主页",{Position=UDim2.fromOffset(18,9),Size=UDim2.new(1,-105,0,20),Font=Enum.Font.BuilderSansBold,TextSize=16,ZIndex=3},"Text")
    local close=clickable(header,"",{Name="CloseWindow",Position=UDim2.new(1,-35,0,10),Size=UDim2.fromOffset(18,18),BackgroundColor3=Color3.fromRGB(215,77,77),ZIndex=9})
    corner(close,9)
    make("Frame",{Position=UDim2.fromOffset(5,8),Size=UDim2.fromOffset(8,1),Rotation=45,BackgroundColor3=Color3.new(1,1,1),BorderSizePixel=0,ZIndex=10},close)
    make("Frame",{Position=UDim2.fromOffset(5,8),Size=UDim2.fromOffset(8,1),Rotation=-45,BackgroundColor3=Color3.new(1,1,1),BorderSizePixel=0,ZIndex=10},close)
    local searchWrap=make("Frame",{Name="SearchBar",Position=UDim2.fromOffset(17,37),Size=UDim2.new(1,-101,0,26),BorderSizePixel=0,ZIndex=5},header)
    bind(searchWrap,"BackgroundColor3","Element");corner(searchWrap,6)
    local searchIcon=icon(searchWrap,"search",{Position=UDim2.fromOffset(4,2),ZIndex=6})
    local searchBox=make("TextBox",{Name="FunctionSearch",Position=UDim2.fromOffset(28,0),Size=UDim2.new(1,-34,1,0),BackgroundTransparency=1,ClearTextOnFocus=false,PlaceholderText="搜索功能",Text="",Font=Enum.Font.BuilderSansMedium,TextSize=12,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=7},searchWrap)
    bind(searchBox,"TextColor3","Text");bind(searchBox,"PlaceholderColor3","Sub")
    local themeButton=clickable(header,"",{Name="ThemeShortcut",Position=UDim2.new(1,-77,0,37),Size=UDim2.fromOffset(27,26),BackgroundTransparency=1,ZIndex=6})
    local themeIcon=icon(themeButton,"theme",{Position=UDim2.fromOffset(2,1),ZIndex=7})
    local settingsButton=clickable(header,"",{Name="SettingsShortcut",Position=UDim2.new(1,-46,0,37),Size=UDim2.fromOffset(27,26),BackgroundTransparency=1,ZIndex=6})
    local settingsIcon=icon(settingsButton,"settings",{Position=UDim2.fromOffset(2,1),ZIndex=7})
    table.insert(paints,function() searchIcon:SetColor(AnsnState.Theme.Sub);themeIcon:SetColor(AnsnState.Theme.Sub);settingsIcon:SetColor(AnsnState.Theme.Sub) end)
    local divider=make("Frame",{Position=UDim2.new(0,20,1,-1),Size=UDim2.new(1,-40,0,1),BackgroundTransparency=.55,BorderSizePixel=0,ZIndex=3},header)
    bind(divider,"BackgroundColor3","Border")
    local pageHost=make("Frame",{Name="PageHost",Position=UDim2.fromOffset(0,70),Size=UDim2.new(1,0,1,-70),BackgroundTransparency=1,ClipsDescendants=true,ZIndex=2},content)
    local searchIndex={}
    local results=make("Frame",{Name="FunctionSearchResults",Position=UDim2.fromOffset(17,68),Size=UDim2.new(1,-34,0,225),BorderSizePixel=0,Visible=false,ZIndex=50},content)
    bind(results,"BackgroundColor3","Panel");corner(results,8)
    local resultList=make("ScrollingFrame",{Name="SearchResultsList",Position=UDim2.fromOffset(5,5),Size=UDim2.new(1,-10,1,-10),BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=3,CanvasSize=UDim2.fromOffset(0,0),AutomaticCanvasSize=Enum.AutomaticSize.Y,ZIndex=51},results)
    line(resultList)
    local selectionOverlay=make("Frame",{Name="SelectionOverlay",Size=UDim2.fromScale(1,1),BackgroundColor3=Color3.new(0,0,0),BackgroundTransparency=1,BorderSizePixel=0,Visible=false,ZIndex=70},main)
    local dismiss=clickable(selectionOverlay,"",{Name="DismissSelection",Size=UDim2.fromScale(1,1),BackgroundTransparency=1,ZIndex=71})
    local dialog=make("Frame",{Name="SelectionDialog",AnchorPoint=Vector2.new(0,0),Position=UDim2.fromOffset(0,0),Size=UDim2.fromOffset(180,120),BorderSizePixel=0,ZIndex=72},selectionOverlay)
    bind(dialog,"BackgroundColor3","Window");corner(dialog,8)
    local popupStroke=make("UIStroke",{Thickness=1,Transparency=.35},dialog);bind(popupStroke,"Color","Border")
    local optionSearch=make("TextBox",{Name="SelectionSearch",Position=UDim2.fromOffset(5,5),Size=UDim2.new(1,-10,0,28),BorderSizePixel=0,ClearTextOnFocus=false,Text="",PlaceholderText="搜索选项",Font=Enum.Font.BuilderSansMedium,TextSize=12,ZIndex=73},dialog)
    bind(optionSearch,"BackgroundColor3","Element");bind(optionSearch,"TextColor3","Text");bind(optionSearch,"PlaceholderColor3","Sub");corner(optionSearch,5)
    local optionList=make("ScrollingFrame",{Name="SelectionList",Position=UDim2.fromOffset(5,5),Size=UDim2.new(1,-10,1,-10),BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=2,CanvasSize=UDim2.fromOffset(0,0),AutomaticCanvasSize=Enum.AutomaticSize.Y,ZIndex=73},dialog)
    make("UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder,Padding=UDim.new(0,2)},optionList)
    local selectionProvider,themeControl
    local function closeSelection()
        selectionOverlay.Visible=false;selectionProvider=nil
        selectionOverlay.ZIndex=70
        pcall(function() optionSearch:ReleaseFocus() end)
    end
    dismiss.Activated:Connect(closeSelection)
    optionSearch:GetPropertyChangedSignal("Text"):Connect(function() if selectionProvider then selectionProvider() end end)
    local window={Gui=gui,_main=main,_scale=scale,_syncShadow=syncShadow,Visible=true,Tabs={},_pageHost=pageHost}
    local navCategories,navTabs={},{}
    local function applyNavTab(item,connected,animated)
        item.label.Visible=connected
        local target=connected and UDim2.new(0,20,.5,0) or UDim2.fromScale(.5,.5)
        if animated then tween(item.icon.Frame,{Position=target},.32) else item.icon.Frame.Position=target end
        if connected and animated then item.label.TextTransparency=1;tween(item.label,{TextTransparency=0},.32) end
    end
    local function applyNavCategory(item,connected,animated)
        local target=UDim2.new(1,0,0,connected and 19 or 5)
        if animated then tween(item.frame,{Size=target},.32) else item.frame.Size=target end
        item.label.Visible=connected
        if connected and animated then item.label.TextTransparency=1;tween(item.label,{TextTransparency=0},.32) end
    end
    -- During split-mode dragging, render the rail outside the clipping bounds
    -- of the main CanvasGroup. Reparent it back after the trailing offset settles.
    local railFloat=make("CanvasGroup",{Name="TrailingRailLayer",BackgroundTransparency=1,BorderSizePixel=0,Active=false,Visible=false,GroupTransparency=0,ZIndex=3},gui)
    local railFloatScale=make("UIScale",{Scale=1},railFloat)
    local railLag={active=false,holding=false,x=0,y=0}
    function railLag:Place()
        if not self.active then return end
        local p=main.Position
        local factor=math.max(.01,scale.Scale)
        railFloat.Position=UDim2.new(p.X.Scale,p.X.Offset+self.x*factor,p.Y.Scale,p.Y.Offset+self.y*factor)
        railFloat.Size=main.Size;railFloatScale.Scale=factor
        railFloat.GroupTransparency=main.GroupTransparency
        railShadow.Position=UDim2.fromOffset(self.x,self.y)
    end
    function railLag:Reset()
        self.active=false;self.holding=false;self.x=0;self.y=0
        if rail.Parent~=main then rail.Parent=main end
        railShadow.Position=UDim2.fromOffset(0,0)
        railFloat.Visible=false
    end
    function railLag:Begin()
        if AnsnState.Flags.rail_delay_enabled==false or window.PanelsConnected or window._panelsTransitioning or not window.Visible or AnsnState.HudEditing then return end
        if not self.active then
            self.active=true;self.x=0;self.y=0
            railFloat.Visible=true;rail.Parent=railFloat
        end
        self.holding=true;self:Place()
    end
    function railLag:Move(dx,dy)
        if not self.active then return end
        local factor=math.max(.01,scale.Scale)
        -- The rail follows behind when moving left, but its right edge must
        -- not collide with the content panel. Keep at least 6 layout pixels
        -- (or the full gap on narrower layouts) between the two panels.
        local minimumGap=math.min(6,gap)
        local maxTowardContent=math.max(0,gap-minimumGap)
        self.x=math.clamp(self.x-dx/factor,-24,maxTowardContent)
        self.y=math.clamp(self.y-dy/factor,-20,20)
    end
    function railLag:Release() self.holding=false end
    hook(RunService.RenderStepped,function(dt)
        if not railLag.active then return end
        if AnsnState.Flags.rail_delay_enabled==false or not window.Visible or window.PanelsConnected then railLag:Reset();return end
        local ease=1-math.exp(-20*math.clamp(dt,0,.1))
        railLag.x*=1-ease;railLag.y*=1-ease
        if not railLag.holding and math.abs(railLag.x)<.15 and math.abs(railLag.y)<.15 then railLag:Reset() else railLag:Place() end
    end)
    function window:SetRailDelayEnabled(value)
        AnsnState.Flags.rail_delay_enabled=value and true or false
        if not value then railLag:Reset() end
    end
    local shadowTransition=0
    function window:SetPanelsConnected(value)
        railLag:Reset()
        local connected=value and true or false
        local newGap=connected and 0 or gap
        railWidth=connected and joinedRailWidth or splitRailWidth
        closeSelection()
        tween(rail,{Size=UDim2.new(0,railWidth,1,0)},.32)
        tween(railShadow,{Size=UDim2.new(0,railWidth,1,0)},.32)
        tween(avatar,{Position=connected and (compact and UDim2.new(.5,-19,0,10) or UDim2.fromOffset(12,14)) or UDim2.new(.5,-19,0,14)},.32)
        railName.Visible=connected
        railId.Visible=connected
        if connected then
            railName.TextTransparency=1;railId.TextTransparency=1
            tween(railName,{TextTransparency=0},.32);tween(railId,{TextTransparency=0},.32)
        end
        local navTop=connected and (compact and 90 or 72) or 66
        tween(nav,{Position=UDim2.fromOffset(6,navTop),Size=UDim2.new(1,-12,1,-navTop-14)},.32)
        for _,item in ipairs(navTabs) do applyNavTab(item,connected,true) end
        for _,item in ipairs(navCategories) do applyNavCategory(item,connected,true) end
        tween(content,{Position=UDim2.fromOffset(railWidth+newGap,0),Size=UDim2.new(1,-railWidth-newGap,1,0)},.32)
        -- CanvasGroup clips the combined outline; square inner edges do not double-paint.
        mainCorner.CornerRadius=UDim.new(0,connected and 12 or 0)
        railCorner.CornerRadius=UDim.new(0,connected and 0 or 12)
        contentCorner.CornerRadius=UDim.new(0,connected and 0 or 12)
        shadowTransition+=1
        local ticket=shadowTransition
        self._panelsTransitioning=true
        task.delay(.32,function() if ticket==shadowTransition then self._panelsTransitioning=false end end)
        railShadow.Visible=false
        if connected then
            tween(contentShadow,{Position=UDim2.fromOffset(0,0),Size=UDim2.new(1,0,1,0)},.32)
        else
            tween(contentShadow,{Position=UDim2.fromOffset(railWidth+gap,0),Size=UDim2.new(1,-railWidth-gap,1,0)},.32)
            task.delay(.32,function() if ticket==shadowTransition and railShadow.Parent then railShadow.Visible=true end end)
        end
        self.PanelsConnected=connected
    end
    window.PanelsConnected=false
    table.insert(AnsnState.Windows,window)
    AnsnState.Gui=gui
    local priorGlass=AnsnState.SetGlass
    AnsnState.SetGlass=function(self,value)
        local result=priorGlass(self,value)
        glassVisible=value and true or false
        for i=#glassNodes,1,-1 do
            local node=glassNodes[i]
            if not node.object.Parent then table.remove(glassNodes,i)
            else tween(node.object,{BackgroundTransparency=glassVisible and node.alpha or 0},.2) end
        end
        return result
    end
    AnsnState:SetMenuKey(Enum.KeyCode.RightShift)
    local paintUI
    local priorTheme=AnsnState.SetTheme
    AnsnState.SetTheme=function(self,...)
        local ok=priorTheme(self,...)
        if ok and paintUI then paintUI(true) end
        return ok
    end
    paintUI=function(animated)
        local theme=AnsnState.Theme
        for i=#bindings,1,-1 do
            local entry=bindings[i]
            if not entry.object.Parent then table.remove(bindings,i) continue end
            local value=theme and theme[entry.role]
            if value and entry.object.Parent then
                if animated then tween(entry.object,{[entry.property]=value},.25) else entry.object[entry.property]=value end
            end
        end
        for _,fn in ipairs(paints) do pcall(fn,animated) end
    end
    -- Main window and detail panels share non-overshooting animation styles.
    -- Retain old configuration fields, but never revive their rebound effects.
    local function interfaceAnimationStyle(legacyFlag, closing)
        local selected=AnsnState.Flags.ui_animation_style
        if selected=="linear" then return Enum.EasingStyle.Linear end
        if selected=="sine" then return Enum.EasingStyle.Sine end
        if selected=="quad" then return Enum.EasingStyle.Quad end
        return Enum.EasingStyle.Quart
    end
    -- The detailed panel is part of this window, not another ScreenGui.
    local closeDetailedSettings
    do
        local modal=make("Frame",{Name="IslandDetailOverlay",Size=UDim2.fromScale(1,1),BackgroundTransparency=1,BorderSizePixel=0,Visible=false,ZIndex=90},main)
        local shade=clickable(modal,"",{Name="DetailDismiss",Size=UDim2.fromScale(1,1),BackgroundTransparency=1,BorderSizePixel=0,ZIndex=91})
        -- Darken just the window panels, not the game between split panels.
        local dimRail=make("Frame",{Name="DetailDimRail",BackgroundColor3=Color3.new(0,0,0),BackgroundTransparency=1,BorderSizePixel=0,Active=false,ZIndex=91},shade);corner(dimRail,12)
        local dimContent=make("Frame",{Name="DetailDimContent",BackgroundColor3=Color3.new(0,0,0),BackgroundTransparency=1,BorderSizePixel=0,Active=false,ZIndex=91},shade);corner(dimContent,12)
        local dimCombined=make("Frame",{Name="DetailDimJoined",Size=UDim2.fromScale(1,1),BackgroundColor3=Color3.new(0,0,0),BackgroundTransparency=1,BorderSizePixel=0,Active=false,ZIndex=91},shade);corner(dimCombined,12)
        local dimParts,dimTweens={dimRail,dimContent,dimCombined},{}
        local function setDim(value,duration)
            for i,part in ipairs(dimParts) do
                if dimTweens[i] then dimTweens[i]:Cancel();dimTweens[i]=nil end
                if duration then
                    local ok,animation=pcall(function() return TweenService:Create(part,TweenInfo.new(duration,Enum.EasingStyle.Quart,Enum.EasingDirection.Out),{BackgroundTransparency=value}) end)
                    if ok and animation then dimTweens[i]=animation;animation:Play() else part.BackgroundTransparency=value end
                else part.BackgroundTransparency=value end
            end
        end
        local panel=make("CanvasGroup",{Name="IslandDetailPanel",AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale(.5,.5),Size=UDim2.new(1,-24,1,-24),BackgroundTransparency=0,GroupTransparency=0,BorderSizePixel=0,ZIndex=92},modal)
        make("UISizeConstraint",{MaxSize=Vector2.new(450,440)},panel)
        bind(panel,"BackgroundColor3","Window");corner(panel,12)
        local border=make("UIStroke",{Thickness=1,Transparency=.35},panel);bind(border,"Color","Border")
        local panelScale=make("UIScale",{Scale=1},panel)
        local panelTitle=text(panel,"灵动岛 · 详细设置",{Name="DetailTitle",Position=UDim2.fromOffset(16,11),Size=UDim2.new(1,-67,0,24),Font=Enum.Font.BuilderSansBold,TextSize=15,TextTruncate=Enum.TextTruncate.AtEnd,ZIndex=93},"Text")
        local closeDetailButton=clickable(panel,"×",{Name="CloseIslandDetails",AnchorPoint=Vector2.new(1,0),Position=UDim2.new(1,-10,0,9),Size=UDim2.fromOffset(30,28),BackgroundTransparency=.25,TextSize=19,ZIndex=95})
        bind(closeDetailButton,"BackgroundColor3","Element");bind(closeDetailButton,"TextColor3","Text");corner(closeDetailButton,7)
        local scroll=make("ScrollingFrame",{Name="IslandDetailsList",Position=UDim2.fromOffset(12,48),Size=UDim2.new(1,-24,1,-60),BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=3,CanvasSize=UDim2.fromOffset(0,0),AutomaticCanvasSize=Enum.AutomaticSize.Y,ZIndex=93},panel)
        line(scroll);pad(scroll,1,5,1,4)
        local islandScroll=scroll
        local uiScroll=make("ScrollingFrame",{Name="InterfaceDetailsList",Position=UDim2.fromOffset(12,48),Size=UDim2.new(1,-24,1,-60),BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=3,CanvasSize=UDim2.fromOffset(0,0),AutomaticCanvasSize=Enum.AutomaticSize.Y,Visible=false,ZIndex=93},panel)
        line(uiScroll);pad(uiScroll,1,5,1,4)
        text(islandScroll,"这里只调整灵动岛；修改会自动保存。",{Name="IslandDetailInfo",Size=UDim2.new(1,-2,0,30),TextWrapped=true,TextSize=11,ZIndex=94},"Sub")
        text(uiScroll,"弹窗后方界面会变暗；屏幕 UI 不支持直接模糊。",{Name="InterfaceDetailInfo",Size=UDim2.new(1,-2,0,36),TextWrapped=true,TextSize=11,ZIndex=94},"Sub")
        local activeSlider,modalToken,closing=nil,0,false
        local function addRow(name,height)
            local row=make("Frame",{Name=name,Size=UDim2.new(1,-2,0,height),BackgroundTransparency=.42,BorderSizePixel=0,ZIndex=94},scroll)
            bind(row,"BackgroundColor3","Element");corner(row,7)
            return row
        end
        local function addToggle(id,title,default,onUserChanged,onSet)
            local row=addRow("Detail_"..id,44)
            text(row,title,{Position=UDim2.fromOffset(10,0),Size=UDim2.new(1,-68,1,0),Font=Enum.Font.BuilderSansMedium,TextSize=12,TextTruncate=Enum.TextTruncate.AtEnd,ZIndex=95},"Text")
            local track=clickable(row,"",{Name="DetailToggle_"..id,AnchorPoint=Vector2.new(1,.5),Position=UDim2.new(1,-9,.5,0),Size=UDim2.fromOffset(38,22),ZIndex=95})
            corner(track,11)
            local knob=make("Frame",{AnchorPoint=Vector2.new(0,.5),Position=UDim2.new(0,3,.5,0),Size=UDim2.fromOffset(16,16),BackgroundColor3=Color3.new(1,1,1),BorderSizePixel=0,ZIndex=96},track);corner(knob,8)
            local value=default;local obj={}
            local function paint()
                track.BackgroundColor3=value and AnsnState.Theme.Accent or AnsnState.Theme.Off
                knob.Position=UDim2.new(0,value and 19 or 3,.5,0)
            end
            function obj:Set(v) value=v and true or false;AnsnState.Flags[id]=value;paint();if onSet then safe(onSet,value) end end
            function obj:Get() return value end
            AnsnState.Options[id]=obj;obj:Set(default);table.insert(paints,paint)
            track.Activated:Connect(function()
                obj:Set(not value)
                if onUserChanged then safe(onUserChanged,value) end
            end)
        end
        local function addSlider(id,title,mn,mx,step,default,unit,callback,onUserReleased)
            local row=addRow("Detail_"..id,68)
            text(row,title,{Position=UDim2.fromOffset(10,5),Size=UDim2.new(1,-100,0,21),Font=Enum.Font.BuilderSansMedium,TextSize=12,TextTruncate=Enum.TextTruncate.AtEnd,ZIndex=95},"Text")
            local number=text(row,"",{Name="DetailValue_"..id,AnchorPoint=Vector2.new(1,0),Position=UDim2.new(1,-10,0,5),Size=UDim2.fromOffset(80,21),TextSize=12,TextXAlignment=Enum.TextXAlignment.Right,ZIndex=95},"Sub")
            local hit=clickable(row,"",{Name="DetailSlider_"..id,Position=UDim2.new(0,10,1,-32),Size=UDim2.new(1,-20,0,25),BackgroundTransparency=1,Active=true,ZIndex=95})
            local rail=make("Frame",{Position=UDim2.new(0,0,.5,-3),Size=UDim2.new(1,0,0,6),BorderSizePixel=0,ZIndex=95},hit);bind(rail,"BackgroundColor3","Off");corner(rail,3)
            local fill=make("Frame",{Size=UDim2.fromScale(0,1),BorderSizePixel=0,ZIndex=96},rail);bind(fill,"BackgroundColor3","Accent");corner(fill,3)
            local value=default;local obj={}
            function obj:Set(v)
                local n=tonumber(v);if not n or n~=n or n==math.huge or n==-math.huge then return end
                value=math.clamp(mn+math.floor((math.clamp(n,mn,mx)-mn)/step+.5)*step,mn,mx)
                AnsnState.Flags[id]=value
                fill.Size=UDim2.fromScale((value-mn)/(mx-mn),1)
                number.Text=unit=="s" and string.format("%.2f 秒",value) or (unit=="%" and string.format("%.0f%%",value) or string.format("%.0f",value))
                if callback then safe(callback,value) end
            end
            function obj:Get() return value end
            AnsnState.Options[id]=obj;obj:Set(default)
            local function fromInput(i)
                local width=hit.AbsoluteSize.X
                if width>0 then obj:Set(mn+math.clamp((i.Position.X-hit.AbsolutePosition.X)/width,0,1)*(mx-mn)) end
            end
            hit.InputBegan:Connect(function(i)
                if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then
                    activeSlider={input=i,touch=i.UserInputType==Enum.UserInputType.Touch,update=fromInput,done=onUserReleased};AnsnState._detailInteracting=true;fromInput(i)
                end
            end)
        end
        local function refreshIsland()
            if type(AnsnState.UpdateIslandDetails)=="function" then AnsnState:UpdateIslandDetails() end
        end
        -- Keep the old saved rebound behavior for existing configurations,
        -- but remove its visible button as requested.
        AnsnState.Flags.island_rebound_enabled=false
        AnsnState.Options.island_rebound_enabled={
            Set=function(_,v) AnsnState.Flags.island_rebound_enabled=v and true or false end,
            Get=function() return AnsnState.Flags.island_rebound_enabled end,
        }
        addSlider("island_rebound_duration","灵动岛动画时间",.10,.80,.05,.35,"s")
        addSlider("island_notice_duration","岛通知停留时间",1,8,.2,2.4,"s",function(value) CONFIG.NotifyDuration=value end)
        addSlider("island_corner_radius","灵动岛圆角",0,20,1,20,"",refreshIsland)
        addSlider("island_transparency","灵动岛透明度",0,60,5,10,"%",refreshIsland)
        local function refreshIslandContent()
            if type(AnsnState.RefreshIslandContent)=="function" then AnsnState:RefreshIslandContent() end
        end
        addToggle("island_show_client","显示客户端名称",true,nil,refreshIslandContent)
        addToggle("island_show_avatar","显示玩家头像",true,nil,refreshIslandContent)
        addToggle("island_show_place","显示地图名称",true,nil,refreshIslandContent)
        addToggle("island_show_ping","显示 Ping",true,nil,refreshIslandContent)
        addToggle("island_show_fps","显示 FPS",true,nil,refreshIslandContent)
        addToggle("island_show_lyric","显示音乐歌词",true,nil,refreshIslandContent)
        addToggle("island_show_music_icon","显示歌曲封面（点击打开播放器）",true,nil,refreshIslandContent)
        addSlider("island_jelly_strength","果冻强度",25,100,5,80,"%",nil,function()
            if AnsnState.Flags.island_jelly_enabled and type(AnsnState.PreviewIslandJelly)=="function" then AnsnState:PreviewIslandJelly(true) end
        end)
        -- The jelly toggle is deliberately the last item in island settings.
        addToggle("island_jelly_enabled","灵动岛果冻效果",false,function(value)
            if type(AnsnState.PreviewIslandJelly)=="function" then AnsnState:PreviewIslandJelly(value) end
        end)
        scroll=uiScroll
        -- Remove only the visible switches, not the legacy flags/options.
        for _,id in ipairs({"ui_rebound_enabled","detail_bounce_enabled"}) do
            AnsnState.Flags[id]=true
            AnsnState.Options[id]={
                Set=function(_,v) AnsnState.Flags[id]=v and true or false end,
                Get=function() return AnsnState.Flags[id] end,
            }
        end
        do
            local choices={
                {id="smooth",label="平滑"}, {id="sine",label="柔和"},
                {id="quad",label="轻快"}, {id="linear",label="线性"},
            }
            local row=addRow("Detail_ui_animation_style",54)
            text(row,"统一动画方式",{Position=UDim2.fromOffset(10,0),Size=UDim2.new(1,-155,1,0),Font=Enum.Font.BuilderSansMedium,TextSize=12,TextTruncate=Enum.TextTruncate.AtEnd,ZIndex=95},"Text")
            local button=clickable(row,"",{Name="DetailChoice_ui_animation_style",AnchorPoint=Vector2.new(1,.5),Position=UDim2.new(1,-9,.5,0),Size=UDim2.fromOffset(138,32),TextSize=12,ZIndex=95})
            bind(button,"BackgroundColor3","Off");bind(button,"TextColor3","Text");corner(button,7)
            local selected=1;local obj={}
            function obj:Set(v)
                local found=1
                for i,choice in ipairs(choices) do if choice.id==v then found=i;break end end
                selected=found;AnsnState.Flags.ui_animation_style=choices[found].id
                button.Text=choices[found].label.."  ›"
            end
            function obj:Get() return choices[selected].id end
            AnsnState.Options.ui_animation_style=obj;obj:Set("smooth")
            button.Activated:Connect(function()
                -- Reuse the normal Ansn selection overlay above this modal.
                closeSelection();results.Visible=false
                selectionOverlay.ZIndex=100;selectionOverlay.Visible=true
                optionSearch.Visible=false;optionSearch.Text=""
                local sw,sh=main.Size.X.Offset,main.Size.Y.Offset
                local sx=selectionOverlay.AbsoluteSize.X>0 and selectionOverlay.AbsoluteSize.X/math.max(sw,1) or 1
                local sy=selectionOverlay.AbsoluteSize.Y>0 and selectionOverlay.AbsoluteSize.Y/math.max(sh,1) or 1
                local w=math.min(220,math.max(150,math.min(sw-12,button.AbsoluteSize.X/sx+12)))
                local h=math.min(math.max(38,#choices*32+10),math.max(80,math.min(220,sh-12)))
                dialog.Size=UDim2.fromOffset(w,h)
                optionList.Position=UDim2.fromOffset(5,5);optionList.Size=UDim2.new(1,-10,1,-10)
                local x=(button.AbsolutePosition.X-selectionOverlay.AbsolutePosition.X)/sx
                local top=(button.AbsolutePosition.Y-selectionOverlay.AbsolutePosition.Y)/sy
                local y=top+button.AbsoluteSize.Y/sy+4
                x=math.clamp(x,4,math.max(4,sw-w-4))
                if y+h>sh-4 then y=top-h-4 end
                dialog.Position=UDim2.fromOffset(x,math.clamp(y,4,math.max(4,sh-h-4)))
                selectionProvider=function()
                    for _,v in ipairs(optionList:GetChildren()) do if v:IsA("TextButton") or v:IsA("TextLabel") then v:Destroy() end end
                    pruneBindings()
                    for i,choice in ipairs(choices) do
                        local entry=clickable(optionList,(i==selected and "✓  " or "    ")..choice.label,{Name="Option_"..choice.label,Size=UDim2.new(1,0,0,30),TextSize=12,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=74})
                        bind(entry,"BackgroundColor3","Element");bind(entry,"TextColor3","Text");corner(entry,5)
                        entry.BackgroundTransparency=i==selected and .65 or 1
                        entry.MouseEnter:Connect(function() entry.BackgroundColor3=AnsnState.Theme.Accent;entry.BackgroundTransparency=.72 end)
                        entry.MouseLeave:Connect(function() entry.BackgroundColor3=AnsnState.Theme.Element;entry.BackgroundTransparency=i==selected and .65 or 1 end)
                        entry.Activated:Connect(function() obj:Set(choice.id);closeSelection() end)
                    end
                end
                selectionProvider();optionList.CanvasPosition=Vector2.new(0,0)
            end)
        end
        addSlider("ui_rebound_duration","主界面动画时间",.10,.80,.05,.25,"s")
        addSlider("ui_rebound_amount","主界面弹入幅度",0,12,1,4,"%")
        addSlider("detail_animation_duration","弹窗动画时间",.15,.75,.05,.35,"s")
        addSlider("detail_dim_strength","后方界面遮暗强度",0,70,5,45,"%",function(value) if modal.Visible then setDim(1-value/100) end end)
        hook(UIS.InputChanged,function(i)
            local a=activeSlider;if not a or not modal.Visible then return end
            if (a.touch and i==a.input) or (not a.touch and i.UserInputType==Enum.UserInputType.MouseMovement) then a.update(i) end
        end)
        hook(UIS.InputEnded,function(i)
            local a=activeSlider;if a and ((a.touch and i==a.input) or (not a.touch and i.UserInputType==Enum.UserInputType.MouseButton1)) then
                activeSlider=nil;AnsnState._detailInteracting=false
                if a.done then safe(a.done) end
            end
        end)
        closeDetailedSettings=function(immediate)
            local wasVisible=modal.Visible
            if not wasVisible then activeSlider=nil;AnsnState._detailInteracting=false;return end
            if closing and not immediate then return end
            closing=true;modalToken+=1;local ticket=modalToken
            -- Hide the stroke before scaling/fading the CanvasGroup: otherwise
            -- its outline can leave a bright edge during the close transition.
            border.Enabled=false
            closeSelection()
            activeSlider=nil;AnsnState._detailInteracting=false
            if type(AnsnState.FlushAutoSave)=="function" then task.defer(function() pcall(AnsnState.FlushAutoSave,AnsnState) end) end
            if immediate then modal.Visible=false;closing=false;return end
            local duration=math.clamp((tonumber(AnsnState.Flags.detail_animation_duration) or .35)*.5,.10,.25)
            tween(panel,{GroupTransparency=1,Position=UDim2.new(.5,0,.5,10)},duration)
            local style=interfaceAnimationStyle("detail_bounce_enabled",true)
            local ok=pcall(function() TweenService:Create(panelScale,TweenInfo.new(duration,style,Enum.EasingDirection.Out),{Scale=.94}):Play() end)
            if not ok then panelScale.Scale=.94 end
            setDim(1,duration)
            task.delay(duration+.02,function()
                if modalToken==ticket and modal.Parent then modal.Visible=false;closing=false end
            end)
        end
        shade.Activated:Connect(function() closeDetailedSettings(false) end)
        closeDetailButton.Activated:Connect(function() closeDetailedSettings(false) end)
        hook(UIS.InputBegan,function(i)
            if modal.Visible and i.UserInputType==Enum.UserInputType.Keyboard and i.KeyCode==Enum.KeyCode.Escape and not UIS:GetFocusedTextBox() then
                if selectionOverlay.Visible then closeSelection() else closeDetailedSettings(false) end
            end
        end)
        local function openDetails(mode)
            if not window.Visible or AnsnState.HudEditing then return end
            railLag:Reset()
            modalToken+=1;closing=false;activeSlider=nil;AnsnState._detailInteracting=false
            closeSelection();results.Visible=false
            local isIsland=mode=="island"
            panelTitle.Text=isIsland and "灵动岛 · 详细设置" or "界面 · 动画设置"
            islandScroll.Visible=isIsland;uiScroll.Visible=not isIsland
            border.Enabled=true
            modal.Visible=true
            local duration=math.clamp(tonumber(AnsnState.Flags.detail_animation_duration) or .35,.15,.75)
            local dim=math.clamp(tonumber(AnsnState.Flags.detail_dim_strength) or 45,0,70)/100
            dimRail.Position=rail.Position;dimRail.Size=rail.Size
            dimContent.Position=content.Position;dimContent.Size=content.Size
            dimCombined.Visible=window.PanelsConnected==true
            dimRail.Visible=not dimCombined.Visible;dimContent.Visible=not dimCombined.Visible
            setDim(1);panel.GroupTransparency=1
            panel.Position=UDim2.new(.5,0,.5,14);panelScale.Scale=.86
            setDim(1-dim,duration)
            tween(panel,{GroupTransparency=0,Position=UDim2.fromScale(.5,.5)},duration)
            local style=interfaceAnimationStyle("detail_bounce_enabled",false)
            local ok=pcall(function() TweenService:Create(panelScale,TweenInfo.new(duration,style,Enum.EasingDirection.Out),{Scale=1}):Play() end)
            if not ok then panelScale.Scale=1 end
        end
        function window:OpenIslandSettings() openDetails("island") end
        function window:OpenInterfaceSettings() openDetails("interface") end
    end
    local transition=0
    function window:Toggle(value)
        if value==nil then value=not self.Visible end
        if AnsnState.HudEditing and value~=false then return end
        self.Visible=value and true or false
        if not self.Visible then railLag:Reset();closeSelection();if closeDetailedSettings then closeDetailedSettings(true) end;results.Visible=false;pcall(function() searchBox:ReleaseFocus() end) end
        if bgTween then if self.Visible and dynamicEnabled then bgTween:Play() else bgTween:Pause() end end
        if type(AnsnState.UpdateBlur)=="function" then pcall(AnsnState.UpdateBlur) end
        transition+=1
        local id=transition
        if self.Visible then
            main.Visible=true
            local amount=math.clamp(tonumber(AnsnState.Flags.ui_rebound_amount) or 4,0,12)
            local duration=math.clamp(tonumber(AnsnState.Flags.ui_rebound_duration) or .25,.1,.8)
            scale.Scale=1-amount/100
            main.GroupTransparency=.18
            local style=interfaceAnimationStyle("ui_rebound_enabled",false)
            local ok=pcall(function() TweenService:Create(scale,TweenInfo.new(duration,style,Enum.EasingDirection.Out),{Scale=1}):Play() end)
            if not ok then scale.Scale=1 end
            tween(main,{GroupTransparency=0},math.min(duration,.25))
        else
            local style=interfaceAnimationStyle("ui_rebound_enabled",true)
            local ok=pcall(function() TweenService:Create(scale,TweenInfo.new(.18,style,Enum.EasingDirection.Out),{Scale=.965}):Play() end)
            if not ok then scale.Scale=.965 end
            tween(main,{GroupTransparency=1},.18)
            task.delay(.19,function() if transition==id and not self.Visible and main.Parent then main.Visible=false end end)
        end
    end
    close.Activated:Connect(function() window:Toggle(false) end)
    settingsButton.Activated:Connect(function() for _,tab in ipairs(window.Tabs) do if tab.Name=="Settings" then tab:Select();break end end end)
    themeButton.Activated:Connect(function() if themeControl then themeControl:Open(themeButton) end end)
    local drag,startMouse,startPosition,dragTouch
    local menuHeld={}
    header.InputBegan:Connect(function(i)
        if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then
            drag=true;startMouse=i.Position;startPosition=main.Position
            dragTouch=i.UserInputType==Enum.UserInputType.Touch and i or nil
            railLag:Begin()
        end
    end)
    hook(UIS.InputChanged,function(i)
        if drag and window.Visible and startMouse and ((dragTouch and i==dragTouch) or (not dragTouch and i.UserInputType==Enum.UserInputType.MouseMovement)) then
            local d=i.Position-startMouse
            local position=UDim2.new(startPosition.X.Scale,startPosition.X.Offset+d.X,startPosition.Y.Scale,startPosition.Y.Offset+d.Y)
            local previous=main.Position
            railLag:Move(position.X.Offset-previous.X.Offset,position.Y.Offset-previous.Y.Offset)
            shadowBase.Position=position
            main.Position=position
            railLag:Place()
        end
    end)
    hook(UIS.InputEnded,function(i)
        if (dragTouch and i==dragTouch) or (not dragTouch and i.UserInputType==Enum.UserInputType.MouseButton1) then drag=false;dragTouch=nil;railLag:Release() end
        if i.UserInputType==Enum.UserInputType.Keyboard then menuHeld[i.KeyCode]=nil end
    end)
    hook(UIS.WindowFocusReleased,function() drag=false;dragTouch=nil;railLag:Release();table.clear(menuHeld) end)
    hook(UIS.InputBegan,function(i)
        if i.UserInputType~=Enum.UserInputType.Keyboard or UIS:GetFocusedTextBox() then return end
        if menuHeld[i.KeyCode] then return end
        menuHeld[i.KeyCode]=true
        for _,key in ipairs(AnsnState.ToggleKeys or {}) do if i.KeyCode==key then window:Toggle() break end end
    end)
    gui.Destroying:Connect(function()
        if closeDetailedSettings then closeDetailedSettings(true) end
        for _,connection in ipairs(connections) do connection:Disconnect() end
        table.clear(connections)
        if bgTween then bgTween:Cancel() end
        local at=table.find(AnsnState.Windows,window)
        if at then table.remove(AnsnState.Windows,at) end
        if type(AnsnState.UpdateBlur)=="function" then pcall(AnsnState.UpdateBlur) end
    end)
    function window:AddCategory(name)
        local label=(name=="Modules" and "功能") or (name=="Misc" and "其他") or (name=="Config" and "设置") or tostring(name or "")
        local category=make("Frame",{Name="CategoryGap",Size=UDim2.new(1,0,0,5),BackgroundTransparency=1,BorderSizePixel=0},nav)
        local title=text(category,label,{Name="NavCategory_"..label,Position=UDim2.fromOffset(6,0),Size=UDim2.new(1,-12,1,0),TextSize=10,Visible=false,TextTruncate=Enum.TextTruncate.AtEnd},"Sub")
        local item={frame=category,label=title}
        table.insert(navCategories,item)
        applyNavCategory(item,self.PanelsConnected)
    end
    local iconNames={["主页"]="home",Combat="combat",Movement="movement",Player="player",Visual="visual",["测试"]="test",Settings="settings",Configs="folder",["音乐"]="music"}
    local displayNames={Settings="设置",Configs="配置"}
    local current
    function window:AddTab(name,ignoredIcon)
        local tab={Name=name}
        local tabButton=clickable(nav,"",{Name="Nav_"..name,Size=UDim2.new(1,0,0,42),BackgroundTransparency=1})
        bind(tabButton,"BackgroundColor3","Element");corner(tabButton,6)
        local tabIcon=icon(tabButton,iconNames[name] or "home",{AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale(.5,.5),ZIndex=3})
        local tabLabel=text(tabButton,displayNames[name] or name,{Name="TabLabel_"..name,Position=UDim2.fromOffset(38,0),Size=UDim2.new(1,-40,1,0),TextSize=compact and 11 or 12,TextTruncate=Enum.TextTruncate.AtEnd,Visible=false,ZIndex=3},"Sub")
        local navItem={icon=tabIcon,label=tabLabel}
        table.insert(navTabs,navItem)
        applyNavTab(navItem,self.PanelsConnected)
        local indicator=make("Frame",{Name="ActiveMarker",AnchorPoint=Vector2.new(0,.5),Position=UDim2.new(0,0,.5,0),Size=UDim2.fromOffset(2,18),BorderSizePixel=0,Visible=false,ZIndex=4},tabButton)
        bind(indicator,"BackgroundColor3","Accent");corner(indicator,1)
        local page=make("CanvasGroup",{Name="Page_"..name,Size=UDim2.fromScale(1,1),BackgroundTransparency=1,Visible=false,GroupTransparency=0,ZIndex=2},pageHost)
        local scroll=make("ScrollingFrame",{Name="Scroll",Position=UDim2.fromOffset(narrow and 10 or 20,12),Size=UDim2.new(1,narrow and -20 or -40,1,-24),BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=3,CanvasSize=UDim2.fromOffset(0,0),AutomaticCanvasSize=Enum.AutomaticSize.Y,ZIndex=2},page)
        line(scroll);pad(scroll,1,4,2,12)
        tab._page=page
        tab.Scroll=scroll
        function tab:Select()
            if current==self then return end
            if current then current._page.Visible=false current._button.BackgroundTransparency=1 current._icon:SetColor(AnsnState.Theme.Sub) current._label.TextColor3=AnsnState.Theme.Sub current._indicator.Visible=false end
            current=self
            self._icon:SetColor(AnsnState.Theme.Accent)
            self._label.TextColor3=AnsnState.Theme.Text
            self._icon.Scale.Scale=.9
            tween(self._icon.Scale,{Scale=1},.23)
            self._indicator.Visible=true
            self._page.Visible=true
            self._page.Position=UDim2.fromOffset(10,0)
            self._page.GroupTransparency=.25
            self._button.BackgroundTransparency=.08
            heading.Text=displayNames[self.Name] or self.Name
            tween(self._page,{Position=UDim2.fromOffset(0,0),GroupTransparency=0},.22)
        end
        tab._button=tabButton
        tab._icon=tabIcon
        tab._label=tabLabel
        tab._indicator=indicator
        table.insert(paints,function() tabIcon:SetColor(current==tab and AnsnState.Theme.Accent or AnsnState.Theme.Sub);tabLabel.TextColor3=current==tab and AnsnState.Theme.Text or AnsnState.Theme.Sub end)
        tabButton.Activated:Connect(function() tab:Select() end)
        local function makeRow(body,height)
            local row=make("Frame",{Name="FunctionRow",Size=UDim2.new(1,0,0,height or 52),BackgroundTransparency=.42,BorderSizePixel=0,ZIndex=3},body)
            bind(row,"BackgroundColor3","Element");corner(row,5)
            return row
        end
        function tab:AddSection(o)
            o=o or {}
            local card=make("Frame",{Name="Section_"..tostring(o.Title or ""),Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,BorderSizePixel=0,ZIndex=3},scroll)
            bind(card,"BackgroundColor3","Card");corner(card,11);registerGlass(card,.08)
            local wrap=make("Frame",{Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,BackgroundTransparency=1,ZIndex=3},card)
            pad(wrap,narrow and 10 or 14,narrow and 10 or 14,10,12)
            line(wrap)
            local title=text(wrap,o.Title or "",{Size=UDim2.new(1,0,0,22),Font=Enum.Font.BuilderSansBold,TextSize=14,ZIndex=4},"Text")
            local body=make("Frame",{Name="SectionBody",Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,BackgroundTransparency=1,ZIndex=3},wrap)
            line(body)
            local section={Body=body}
            local function rowTitle(row,o,right,stacked)
                local hasDesc=type(o.Description)=="string" and o.Description~=""
                local name=text(row,o.Title or "",{Position=UDim2.fromOffset(9,hasDesc and 4 or 0),Size=UDim2.new(1,-(right or 0)-9,0,(hasDesc or stacked) and 21 or row.Size.Y.Offset),Font=Enum.Font.BuilderSansMedium,TextSize=13,ZIndex=4},"Text")
                name.TextTruncate=Enum.TextTruncate.AtEnd
                if hasDesc then
                    local desc=text(row,o.Description,{Position=UDim2.fromOffset(9,25),Size=UDim2.new(1,-(right or 0)-9,0,18),TextSize=11,ZIndex=4},"Sub")
                    desc.TextTruncate=Enum.TextTruncate.AtEnd
                end
                return name
            end
            function section:AddToggle(o)
                o=o or {}
                local row=makeRow(body,o.Description and 52 or 44)
                if tab.Name=="Combat" or tab.Name=="Movement" or tab.Name=="Player" or tab.Name=="Visual" or tab.Name=="测试" then
                    table.insert(searchIndex,{name=tostring(o.Title or ""),tab=tab,row=row})
                end
                rowTitle(row,o,62)
                local track=clickable(row,"",{Name="Switch_"..tostring(o.Title or ""),AnchorPoint=Vector2.new(1,.5),Position=UDim2.new(1,-8,.5,0),Size=UDim2.fromOffset(38,22),ZIndex=5})
                corner(track,11)
                local knob=make("Frame",{AnchorPoint=Vector2.new(0,.5),Position=UDim2.new(0,3,.5,0),Size=UDim2.fromOffset(16,16),BackgroundColor3=Color3.new(1,1,1),BorderSizePixel=0,ZIndex=6},track)
                corner(knob,8)
                local value=o.Default==true
                local obj={}
                -- Repaint both halves from the same state, without stale tweens
                -- restoring a previous theme or a previous on/off value later.
                local function paint()
                    track.BackgroundColor3=value and AnsnState.Theme.Accent or AnsnState.Theme.Off
                    knob.BackgroundColor3=Color3.new(1,1,1)
                    knob.Position=UDim2.new(0,value and 19 or 3,.5,0)
                end
                table.insert(paints,paint)
                function obj:Set(v,silent)
                    value=v and true or false
                    if o.Flag then AnsnState.Flags[o.Flag]=value end
                    paint(true)
                    if not silent then safe(o.Callback,value) end
                end
                function obj:Get() return value end
                flag(o,obj,value)
                paint(false)
                track.Activated:Connect(function() obj:Set(not value) end)
                return obj
            end
            function section:AddButton(o)
                o=o or {}
                local row=makeRow(body,o.Description and 52 or 44)
                rowTitle(row,o,35)
                local button=clickable(row,"›",{Name="Button_"..tostring(o.Title or ""),Size=UDim2.fromScale(1,1),BackgroundTransparency=1,TextXAlignment=Enum.TextXAlignment.Right,TextSize=24,ZIndex=5})
                bind(button,"TextColor3","Sub")
                button.Activated:Connect(function() safe(o.Callback) end)
                return {Button=button}
            end
            function section:AddLabel(value)
                local label=text(body,value,{Size=UDim2.new(1,0,0,25),TextSize=12,ZIndex=4},"Sub")
                return {Set=function(_,v) label.Text=tostring(v or "") end,Get=function() return label.Text end}
            end
            function section:AddParagraph(o)
                local row=make("Frame",{Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,BackgroundTransparency=1,ZIndex=3},body)
                line(row)
                local title=text(row,o.Title or "",{Size=UDim2.new(1,0,0,20),Font=Enum.Font.BuilderSansMedium,TextSize=13,ZIndex=4},"Text")
                local desc=text(row,o.Content or "",{Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,TextWrapped=true,TextSize=11,ZIndex=4},"Sub")
                return {Set=function(_,a,b) if a~=nil then title.Text=tostring(a) end if b~=nil then desc.Text=tostring(b) end end}
            end
            function section:AddTextbox(o)
                local row=makeRow(body,narrow and (o.Description and 96 or 72) or (o.Description and 56 or 46))
                rowTitle(row,o,narrow and 0 or 160,narrow)
                local box=make("TextBox",{AnchorPoint=narrow and Vector2.new(0,1) or Vector2.new(1,.5),Position=narrow and UDim2.new(0,9,1,-7) or UDim2.new(1,-8,.5,0),Size=narrow and UDim2.new(1,-18,0,30) or UDim2.fromOffset(150,30),BorderSizePixel=0,Text=tostring(o.Default or ""),PlaceholderText=o.Placeholder or "",ClearTextOnFocus=false,TextSize=12,Font=Enum.Font.BuilderSansMedium,ZIndex=5},row)
                bind(box,"BackgroundColor3","Element");bind(box,"TextColor3","Text");bind(box,"PlaceholderColor3","Sub");corner(box,7)
                local obj={}
                function obj:Set(v) box.Text=tostring(v or "") if o.Flag then AnsnState.Flags[o.Flag]=box.Text end end
                function obj:Get() return box.Text end
                box.FocusLost:Connect(function(enter)
                    if o.Flag then AnsnState.Flags[o.Flag]=box.Text end
                    if o.Finished==false or enter then safe(o.Callback,box.Text,enter) end
                end)
                flag(o,obj,box.Text)
                return obj
            end
            function section:AddDropdown(o)
                local row=makeRow(body,narrow and (o.Description and 96 or 72) or (o.Description and 52 or 44))
                rowTitle(row,o,narrow and 0 or 164,narrow)
                local pick=clickable(row,"选择",{Name="Select_"..tostring(o.Title or ""),AnchorPoint=narrow and Vector2.new(0,1) or Vector2.new(1,.5),Position=narrow and UDim2.new(0,9,1,-7) or UDim2.new(1,-8,.5,0),Size=narrow and UDim2.new(1,-18,0,30) or UDim2.fromOffset(154,30),TextSize=12,ZIndex=5})
                bind(pick,"BackgroundColor3","Element");bind(pick,"TextColor3","Text");corner(pick,6)
                local values=table.clone(o.Values or {})
                local current=o.Default
                local obj={}
                function obj:Set(v,silent)
                    current=v
                    pick.Text=v~=nil and tostring(v) or "选择"
                    if o.Flag then AnsnState.Flags[o.Flag]=v end
                    if not silent then safe(o.Callback,v) end
                end
                function obj:Get() return current end
                function obj:Refresh(v) values=table.clone(v or {});if selectionProvider==obj._render then obj._render() end end
                function obj._render()
                    for _,v in ipairs(optionList:GetChildren()) do if v:IsA("TextButton") or v:IsA("TextLabel") then v:Destroy() end end
                    pruneBindings()
                    local query=optionSearch.Text:lower():match("^%s*(.-)%s*$")
                    local count=0
                    for _,value in ipairs(values) do
                        local label=tostring(value)
                        if query=="" or label:lower():find(query,1,true) then
                            count+=1
                            local button=clickable(optionList,(value==current and "✓  " or "    ")..label,{Name="Option_"..label,Size=UDim2.new(1,0,0,30),TextSize=12,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=74})
                            bind(button,"BackgroundColor3","Element");bind(button,"TextColor3","Text");corner(button,5)
                            button.BackgroundTransparency=value==current and .65 or 1
                            button.MouseEnter:Connect(function() button.BackgroundColor3=AnsnState.Theme.Accent;button.BackgroundTransparency=.72 end)
                            button.MouseLeave:Connect(function() button.BackgroundColor3=AnsnState.Theme.Element;button.BackgroundTransparency=value==current and .65 or 1 end)
                            button.Activated:Connect(function() obj:Set(value);closeSelection() end)
                        end
                    end
                    if count==0 then text(optionList,"没有匹配的选项",{Name="NoSelectionResults",Size=UDim2.new(1,0,0,32),TextSize=12,ZIndex=74},"Sub") end
                end
                function obj:Open(anchor)
                    results.Visible=false;selectionOverlay.Visible=true
                    local trigger=anchor or pick
                    local sw,sh=main.Size.X.Offset,main.Size.Y.Offset
                    local searchable=o.Flag=="theme" or o.Search==true
                    optionSearch.Visible=searchable
                    local top=searchable and 37 or 5
                    local h=math.min(math.max(38,#values*32+top+5),math.max(80,math.min(220,sh-12)))
                    local sx=selectionOverlay.AbsoluteSize.X>0 and selectionOverlay.AbsoluteSize.X/math.max(sw,1) or 1
                    local sy=selectionOverlay.AbsoluteSize.Y>0 and selectionOverlay.AbsoluteSize.Y/math.max(sh,1) or 1
                    local w=math.min(220,math.max(150,math.min(sw-12,trigger.AbsoluteSize.X/sx+12)))
                    dialog.Size=UDim2.fromOffset(w,h)
                    optionList.Position=UDim2.fromOffset(5,top)
                    optionList.Size=UDim2.new(1,-10,1,-top-5)
                    local x=(trigger.AbsolutePosition.X-selectionOverlay.AbsolutePosition.X)/sx
                    local topY=(trigger.AbsolutePosition.Y-selectionOverlay.AbsolutePosition.Y)/sy
                    local bottomY=topY+trigger.AbsoluteSize.Y/sy
                    local y=bottomY+4
                    x=math.clamp(x,4,math.max(4,sw-w-4))
                    if y+h>sh-4 then y=topY-h-4 end
                    dialog.Position=UDim2.fromOffset(x,math.clamp(y,4,math.max(4,sh-h-4)))
                    optionSearch.Text="";selectionProvider=obj._render;obj._render()
                    optionList.CanvasPosition=Vector2.new(0,0)
                end
                pick.Activated:Connect(function() obj:Open(pick) end)
                obj:Set(current,true);flag(o,obj,current)
                if o.Flag=="theme" then themeControl=obj end
                return obj
            end
            function section:AddSlider(o)
                local row=makeRow(body,70)
                rowTitle(row,o,80)
                local valueText=text(row,"",{AnchorPoint=Vector2.new(1,0),Position=UDim2.new(1,0,0,3),Size=UDim2.fromOffset(76,20),TextXAlignment=Enum.TextXAlignment.Right,TextSize=12,ZIndex=5},"Sub")
                local bar=clickable(row,"",{Name="Slider_"..tostring(o.Title or ""),Position=UDim2.new(0,9,1,-27),Size=UDim2.new(1,-18,0,24),BackgroundTransparency=1,ZIndex=5})
                local rail=make("Frame",{Position=UDim2.new(0,0,.5,-3),Size=UDim2.new(1,0,0,6),BorderSizePixel=0,ZIndex=5},bar)
                bind(rail,"BackgroundColor3","Off");corner(rail,3)
                local fill=make("Frame",{Size=UDim2.fromScale(0,1),BorderSizePixel=0,ZIndex=6},rail)
                bind(fill,"BackgroundColor3","Accent");corner(fill,3)
                local mn,mx,step=o.Min or 0,o.Max or 100,o.Increment or 1
                local value=tonumber(o.Default) or mn
                local obj={}
                function obj:Set(v,silent)
                    local x=math.clamp(tonumber(v) or mn,mn,mx)
                    x=math.clamp(mn+math.floor((x-mn)/step+.5)*step,mn,mx)
                    value=x
                    fill.Size=UDim2.fromScale((x-mn)/math.max(mx-mn,.00001),1)
                    valueText.Text=string.format("%.1f%s",x,o.Suffix or "")
                    if o.Flag then AnsnState.Flags[o.Flag]=x end
                    if not silent then safe(o.Callback,x) end
                end
                function obj:Get() return value end
                local moving=false
                local touchInput
                local function fromInput(i)
                    local w=bar.AbsoluteSize.X
                    if w>0 then obj:Set(mn+math.clamp((i.Position.X-bar.AbsolutePosition.X)/w,0,1)*(mx-mn)) end
                end
                bar.InputBegan:Connect(function(i) if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then moving=true;touchInput=i.UserInputType==Enum.UserInputType.Touch and i or nil;fromInput(i) end end)
                hook(UIS.InputChanged,function(i) if moving and ((touchInput and i==touchInput) or (not touchInput and i.UserInputType==Enum.UserInputType.MouseMovement)) then fromInput(i) end end)
                hook(UIS.InputEnded,function(i) if (touchInput and i==touchInput) or (not touchInput and i.UserInputType==Enum.UserInputType.MouseButton1) then moving=false;touchInput=nil end end)
                obj:Set(value,true);flag(o,obj,value)
                return obj
            end
            function section:AddKeybind(o)
                local row=makeRow(body,narrow and 70 or 44)
                rowTitle(row,o,narrow and 0 or 95,narrow)
                local cap=clickable(row,"",{AnchorPoint=narrow and Vector2.new(0,1) or Vector2.new(1,.5),Position=narrow and UDim2.new(0,9,1,-7) or UDim2.new(1,-8,.5,0),Size=UDim2.fromOffset(78,28),TextSize=12,ZIndex=5})
                bind(cap,"BackgroundColor3","Element");bind(cap,"TextColor3","Text");corner(cap,7)
                local value=o.Default
                local obj={}
                function obj:Set(k)
                    value=k
                    cap.Text=k and k.Name or "None"
                    if o.MenuKey then AnsnState:SetMenuKey(k) end
                    if o.Flag then AnsnState.Flags[o.Flag]=k and k.Name or "" end
                end
                function obj:Get() return value end
                cap.Activated:Connect(function() safe(o.IslandSelect) end)
                obj:Set(value)
                flag(o,obj,value)
                return obj
            end
            function section:AddConfigManager()
                local intro=text(body,"自动保存准备中…",{Name="ConfigIntro",Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,TextWrapped=true,TextSize=11,ZIndex=4},"Sub")
                AnsnState._autoSaveLabel=intro
                local pending,confirm,message
                local list=self:AddDropdown({Title="已保存配置",Flag="_config_select",Values=AnsnState:ListConfigs(),Callback=function()
                    pending=nil
                    if confirm then confirm.Visible=false end
                    if message then message.Text="已切换配置，请选择操作。" end
                end})
                table.insert(AnsnState._configLists,list)
                local input=self:AddTextbox({Title="新配置名称",Placeholder="例如 Default",Default="Default"})
                message=text(body,"选择配置后可加载、更新或删除。",{Name="ConfigStatus",Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,TextWrapped=true,TextSize=11,ZIndex=4},"Sub")
                -- Use the same Ansn function-card rows as the rest of Settings.
                local actionGrid=make("Frame",{Name="ConfigActions",Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,BackgroundTransparency=1,ZIndex=3},body)
                line(actionGrid)
                confirm=make("Frame",{Name="ConfigConfirmBar",Size=UDim2.new(1,0,0,38),BackgroundTransparency=1,Visible=false,ZIndex=4},body)
                make("UIGridLayout",{CellSize=UDim2.new(.5,-4,0,38),CellPadding=UDim2.fromOffset(8,0),SortOrder=Enum.SortOrder.LayoutOrder},confirm)
                local function messageSet(value) message.Text=value end
                local function action(parent,title,primary,callback)
                    local row=makeRow(parent,parent==confirm and 38 or 44)
                    row.Name="ConfigAction_"..title
                    rowTitle(row,{Title=title},35)
                    local button=clickable(row,"›",{Name="Button_"..title,Size=UDim2.fromScale(1,1),BackgroundTransparency=1,TextXAlignment=Enum.TextXAlignment.Right,TextSize=24,ZIndex=5})
                    bind(button,"TextColor3","Sub")
                    button.Activated:Connect(callback)
                    return button
                end
                local function selected()
                    local name=list:Get()
                    if name and name~="" then return name end
                    local typed=input:Get():match("^%s*(.-)%s*$"):gsub("[^%w _%-]","")
                    if typed~="" then return typed end
                    messageSet("请先选择或输入配置名称。")
                end
                local function clearPending() pending=nil;confirm.Visible=false end
                action(actionGrid,"保存配置",true,function()
                    clearPending()
                    local name=AnsnState:CreateConfig(input:Get())
                    if name then list:Refresh(AnsnState:ListConfigs());list:Set(name,true);messageSet("已保存："..name)
                    else messageSet("保存失败：本地文件功能不可用。") end
                end)
                action(actionGrid,"加载配置",true,function()
                    clearPending();local name=selected();if not name then return end
                    messageSet(AnsnState:LoadConfig(name) and ("已加载："..name) or "加载失败：配置不存在或不可用。")
                end)
                action(actionGrid,"更新配置",false,function()
                    clearPending();local name=selected();if not name then return end
                    messageSet(AnsnState:UpdateConfig(name) and ("已更新："..name) or "更新失败：本地文件功能不可用。")
                end)
                action(actionGrid,"删除配置",false,function()
                    pending=selected();confirm.Visible=pending~=nil
                    if pending then messageSet("确认删除："..pending.."？") end
                end)
                action(confirm,"确认删除",false,function()
                    if not pending then messageSet("请先选择删除配置。") return end
                    local name=pending;clearPending()
                    if AnsnState:DeleteConfig(name) then
                        list:Refresh(AnsnState:ListConfigs());list:Set(nil,true);messageSet("已删除："..name)
                    else messageSet("删除失败：配置不存在或文件功能不可用。") end
                end)
                action(confirm,"取消删除",false,function() clearPending();messageSet("已取消删除。") end)
                return list
            end
            return section
        end
        table.insert(self.Tabs,tab)
        return tab
    end
    local function updateFunctionSearch()
        for _,v in ipairs(resultList:GetChildren()) do if v:IsA("TextButton") or v:IsA("TextLabel") then v:Destroy() end end
        pruneBindings()
        local query=searchBox.Text:lower():match("^%s*(.-)%s*$")
        results.Visible=query~=""
        if query=="" then return end
        local count=0
        for _,entry in ipairs(searchIndex) do
            if entry.name:lower():find(query,1,true) then
                count+=1
                local button=clickable(resultList,entry.name.."  ·  "..entry.tab.Name,{Name="SearchResult_"..entry.name,Size=UDim2.new(1,0,0,34),TextSize=12,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=52})
                bind(button,"BackgroundColor3","Element");bind(button,"TextColor3","Text");corner(button,5)
                button.Activated:Connect(function()
                    entry.tab:Select()
                    local scroll=entry.tab.Scroll
                    task.delay(.03,function()
                        if not scroll.Parent or not entry.row.Parent then return end
                        local currentY=(scroll.CanvasPosition and scroll.CanvasPosition.Y) or 0
                        local y=math.max(0,entry.row.AbsolutePosition.Y-scroll.AbsolutePosition.Y+currentY-10)
                        scroll.CanvasPosition=Vector2.new(0,y)
                    end)
                    searchBox.Text="";results.Visible=false;pcall(function() searchBox:ReleaseFocus() end)
                end)
                if count>=50 then break end
            end
        end
        if count==0 then text(resultList,"没有找到相关功能",{Name="NoSearchResults",Size=UDim2.new(1,0,0,34),TextSize=12,ZIndex=52},"Sub") end
    end
    searchBox:GetPropertyChangedSignal("Text"):Connect(updateFunctionSearch)
    function window:CreateHome()
        local home=self:AddTab("主页","home")
        local section=home:AddSection({Title="个人主页"})
        local profile=make("Frame",{Name="HomeProfile",Size=UDim2.new(1,0,0,narrow and 145 or 104),BackgroundTransparency=1},section.Body)
        local avatar=make("ImageLabel",{Name="PlayerAvatar",Position=UDim2.fromOffset(0,3),Size=UDim2.fromOffset(82,82),BorderSizePixel=0,Image="rbxthumb://type=AvatarHeadShot&id="..tostring(player.UserId).."&w=150&h=150"},profile)
        bind(avatar,"BackgroundColor3","Element");corner(avatar,41)
        text(profile,"个人主页",{Position=UDim2.fromOffset(100,7),Size=UDim2.new(1,-100,0,17),TextSize=11},"Sub")
        local display=text(profile,player.DisplayName or player.Name,{Name="PlayerDisplayName",Position=UDim2.fromOffset(100,27),Size=UDim2.new(1,-100,0,27),Font=Enum.Font.BuilderSansBold,TextSize=20},"Text")
        display.TextTruncate=Enum.TextTruncate.AtEnd
        local handle=text(profile,"@"..player.Name,{Position=UDim2.fromOffset(100,58),Size=UDim2.new(1,-100,0,19),TextSize=12},"Sub")
        handle.TextTruncate=Enum.TextTruncate.AtEnd
        local label=text(profile,"已连接",{Position=UDim2.fromOffset(100,80),Size=UDim2.new(1,-100,0,17),TextSize=11},"Accent")
        if narrow then
            avatar.Position=UDim2.new(.5,-28,0,0);avatar.Size=UDim2.fromOffset(56,56)
            display.Position=UDim2.fromOffset(0,78);display.Size=UDim2.new(1,0,0,24);display.TextSize=17;display.TextXAlignment=Enum.TextXAlignment.Center
            handle.Position=UDim2.fromOffset(0,102);handle.Size=UDim2.new(1,0,0,18);handle.TextXAlignment=Enum.TextXAlignment.Center
            label.Position=UDim2.fromOffset(0,123);label.Size=UDim2.new(1,0,0,17);label.TextXAlignment=Enum.TextXAlignment.Center
            for _,node in ipairs(profile:GetChildren()) do
                if node:IsA("TextLabel") and node.Text=="个人主页" then node.Position=UDim2.fromOffset(0,59);node.Size=UDim2.new(1,0,0,17);node.TextXAlignment=Enum.TextXAlignment.Center end
            end
        end
        local announcement=home:AddSection({Title="Ansn UI 公告"})
        local message=make("Frame",{Name="AnnouncementCard",Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,BorderSizePixel=0},announcement.Body)
        bind(message,"BackgroundColor3","Element");corner(message,10);pad(message,14,14,13,13);line(message)
        text(message,"公告",{Size=UDim2.new(1,0,0,19),Font=Enum.Font.BuilderSansBold,TextSize=12},"Accent")
        text(message,CONFIG.Announcement or "欢迎使用 Ansn UI。可在设置中切换主题、设置菜单键并保存配置。",{Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,TextWrapped=true,TextSize=13},"Text")
        local tip=home:AddSection({Title="快速使用"})
        tip:AddParagraph({Title="界面与灵动岛",Content="点击左侧图标切换页面；点击灵动岛或使用菜单键开关界面。"})
        home:Select()
        return home
    end
    function window:SetDynamicBackground(value)
        dynamicEnabled=value and true or false
        background.Visible=dynamicEnabled
        if bgTween then if dynamicEnabled and self.Visible then bgTween:Play() else bgTween:Pause() end end
    end
    function window:Paint() paintUI(true) end
    return window
end
return createAnsnWindow

end)()
local Window = createAnsnWindow(AnsnState, CONFIG)

local nativeGlass = (function()
    local records = {}
    local enabled = true
    local function attach(frame, role)
        if not frame then return false end
        local effect
        local ok = pcall(function()
            effect = Instance.new("UIBlur")
            effect.Name = "AnsnFrostedGlass"
            effect.Strength = Enum.UIBlurStrength.Medium
            effect.Transparency = 0.48
            local theme = AnsnState.Theme
            effect.Color = type(theme) == "table" and (theme[role] or theme.Window) or Color3.fromRGB(15, 15, 15)
            effect.Enabled = enabled
            effect.Parent = frame
            if effect.Parent ~= frame then error("blur could not be attached") end
        end)
        if not ok then
            if effect then pcall(function() effect:Destroy() end) end
            return false
        end
        table.insert(records, { effect = effect, role = role })
        return true
    end
    local supported = attach(Window._main, "Window")
    return {
        supported = supported,
        AddSection = function(_, section)
            if not supported or not section or not section.Body then return end
            local wrap = section.Body.Parent
            local card = wrap and wrap.Parent
            if card and card:IsA("GuiObject") then attach(card, "Card") end
        end,
        SetEnabled = function(_, value)
            enabled = value and true or false
            for _, record in ipairs(records) do pcall(function() record.effect.Enabled = enabled end) end
        end,
        SetTheme = function(_, theme)
            if type(theme) ~= "table" then return end
            for _, record in ipairs(records) do
                local color = theme[record.role] or theme.Window
                if color then pcall(function() record.effect.Color = color end) end
            end
        end,
    }
end)()

local useNativeGlass = false
nativeGlass:SetEnabled(false)
local originalSetGlass = AnsnState.SetGlass
AnsnState.SetGlass = function(self, value)
    local activeNative = value and useNativeGlass and nativeGlass.supported
    nativeGlass:SetEnabled(activeNative)
    if type(self.SetGlassBlur) == "function" then self:SetGlassBlur(value and not activeNative) end
    return originalSetGlass(self, value)
end
AnsnState:SetGlass(true)

local IslandGui = Instance.new("ScreenGui")
IslandGui.Name = "AnsnIsland"
IslandGui.ResetOnSpawn = false
IslandGui.IgnoreGuiInset = true
IslandGui.Enabled = true
IslandGui.DisplayOrder = 2147483647
IslandGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
if Window.Gui then Window.Gui.DisplayOrder = 2147483646 end
if type(gethui) == "function" then pcall(function() IslandGui.Parent = gethui() end) end
if not IslandGui.Parent then IslandGui.Parent = LocalPlayer:WaitForChild("PlayerGui") end

local Island = Instance.new("Frame")
Island.AnchorPoint = Vector2.new(0.5, 0)
Island.Position = UDim2.new(0.5, 0, 0, 10)
Island.Size = UDim2.fromOffset(300, CONFIG.IslandHeight)
Island.BackgroundColor3 = Color3.fromRGB(10, 8, 9)
Island.BackgroundTransparency = 0.1
Island.BorderSizePixel = 0
Island.ClipsDescendants = true

local islandSoftEdge = (function()
    local base = Instance.new("Frame")
    base.Name = "IslandSoftEdge"
    base.BackgroundTransparency = 1
    base.BorderSizePixel = 0
    base.Active = false
    base.ZIndex = 1
    base.Parent = IslandGui
    local layers = {}
    for i = 10, 1, -1 do
        local layer = Instance.new("Frame")
        layer.Name = "SoftEdge" .. i
        layer.BackgroundColor3 = Color3.fromRGB(3, 3, 3)
        local amount = 0.12 * (1 - i / 11) ^ 2
        layer.BackgroundTransparency = 1 - amount
        layer.BorderSizePixel = 0
        layer.Active = false
        layer.Position = UDim2.fromOffset(-i, -i)
        layer.Size = UDim2.new(1, i * 2, 1, i * 2)
        layer.ZIndex = 1
        layer.Parent = base
        local curve = Instance.new("UICorner")
        curve.CornerRadius = UDim.new(0, CONFIG.IslandHeight / 2 + i)
        curve.Parent = layer
        table.insert(layers, layer)
    end
    local shadowScale=Instance.new("UIScale");shadowScale.Name="HudUserScale";shadowScale.Scale=1;shadowScale.Parent=base
    local function sync()
        base.AnchorPoint = Island.AnchorPoint
        base.Position = Island.Position
        base.Size = Island.Size
        base.Visible = Island.Visible
    end
    for _, property in ipairs({ "AnchorPoint", "Position", "Size", "Visible" }) do
        Island:GetPropertyChangedSignal(property):Connect(sync)
    end
    sync()
    local currentRadius, currentStrength = CONFIG.IslandHeight / 2, 0.12
    return {
        SetTheme = function(_, theme)
            local color = theme.Window:Lerp(Color3.new(0, 0, 0), 0.65)
            for _, layer in ipairs(layers) do layer.BackgroundColor3 = color end
        end,
        SetScale = function(_,value) shadowScale.Scale=value end,
        -- These translucent shapes are a soft shadow, not a real background blur.
        SetShape = function(_, radius, strength)
            if radius == currentRadius and strength == currentStrength then return end
            currentRadius, currentStrength = radius, strength
            for _, layer in ipairs(layers) do
                local offset=tonumber(layer.Name:match("%d+$")) or 0
                local curve=layer:FindFirstChildOfClass("UICorner")
                if curve then curve.CornerRadius=UDim.new(0,radius+offset) end
                local amount=strength*(1-offset/11)^2
                layer.BackgroundTransparency=1-math.clamp(amount,0,1)
            end
        end,
    }
end)()
Island.Parent = IslandGui

local iCorner = Instance.new("UICorner")
iCorner.CornerRadius = UDim.new(0, CONFIG.IslandHeight / 2)
iCorner.Parent = Island

local iStroke = Instance.new("UIStroke")
iStroke.Thickness = 1
iStroke.Transparency = 0.88
iStroke.Parent = Island

local themed = {}
local function reg(inst, role)
    table.insert(themed, { inst = inst, role = role })
    return inst
end

local function curTheme()

    local t = AnsnState.Theme
    if type(t) == "table" and t.Window and t.Border and t.Accent and t.Text and t.Sub and t.Off then
        return t
    end
    return { Window = C(10, 8, 9), Border = C(104, 97, 101), Accent = C(4, 0, 255), Text = C(250, 240, 245), Sub = C(150, 125, 136), Off = C(44, 32, 38) }
end

-- Keep compact content in one group so it can fade during player transitions.
local compactGroup = Instance.new("CanvasGroup")
compactGroup.Name = "IslandCompactContent"
compactGroup.Size = UDim2.fromScale(1, 1)
compactGroup.BackgroundTransparency = 1
compactGroup.BorderSizePixel = 0
compactGroup.Parent = Island

local function makeBar(name)
    local bar = Instance.new("Frame")
    bar.Name = name
    bar.Parent = compactGroup
    bar.AnchorPoint = Vector2.new(0.5, 0.5)
    bar.Position = UDim2.new(0.5, 0, 0.5, 0)
    bar.BackgroundTransparency = 1
    bar.Size = UDim2.fromOffset(0, CONFIG.IslandHeight)
    bar.AutomaticSize = Enum.AutomaticSize.X
    local l = Instance.new("UIListLayout")
    l.FillDirection = Enum.FillDirection.Horizontal
    l.SortOrder = Enum.SortOrder.LayoutOrder
    l.VerticalAlignment = Enum.VerticalAlignment.Center
    l.Padding = UDim.new(0, 9)
    l.Parent = bar
    return bar
end

local IdleBar = makeBar("IdleBar")
local idleScale = Instance.new("UIScale")
idleScale.Parent = IdleBar
local lyricsActive = false
local playerExpanded = false
local playerShowLyrics = true
local LyricLabel = reg(Instance.new("TextLabel"), "Text")
LyricLabel.Name = "MusicLyric"
LyricLabel.Parent = compactGroup
LyricLabel.BackgroundTransparency = 1
LyricLabel.AnchorPoint = Vector2.new(0, 0.5)
LyricLabel.Position = UDim2.new(0, 14, 0.5, 0)
LyricLabel.Size = UDim2.fromOffset(50, CONFIG.IslandHeight - 10)
LyricLabel.TextXAlignment = Enum.TextXAlignment.Left
LyricLabel.TextYAlignment = Enum.TextYAlignment.Center
LyricLabel.TextWrapped = true
LyricLabel.Font = Enum.Font.GothamBold
LyricLabel.TextSize = 17
LyricLabel.TextTruncate = Enum.TextTruncate.AtEnd
LyricLabel.Text = ""
LyricLabel.Visible = false
local LyricSeparator = reg(Instance.new("TextLabel"), "Sub")
LyricSeparator.Name = "LyricSeparator"
LyricSeparator.Parent = compactGroup
LyricSeparator.BackgroundTransparency = 1
LyricSeparator.AnchorPoint = Vector2.new(0, 0.5)
LyricSeparator.Size = UDim2.fromOffset(8, 18)
LyricSeparator.Font = Enum.Font.GothamBold
LyricSeparator.TextSize = 13
LyricSeparator.Text = "·"
LyricSeparator.Visible = false
local idleOrder = 0
local SyncWidth

local IdleClick = Instance.new("TextButton")
IdleClick.Name = "IslandClick"
IdleClick.Parent = compactGroup
IdleClick.Size = UDim2.fromScale(1, 1)
IdleClick.BackgroundTransparency = 1
IdleClick.BorderSizePixel = 0
IdleClick.Text = ""
IdleClick.AutoButtonColor = false
IdleClick.ZIndex = 10
IdleClick.Activated:Connect(function()
    Window:Toggle()
end)

local function barText(parent, text, role, bold, size)
    local l = Instance.new("TextLabel")
    if parent == IdleBar then
        idleOrder += 1
        l.LayoutOrder = idleOrder
    end
    l.Parent = parent
    l.BackgroundTransparency = 1
    l.Size = UDim2.fromOffset(0, 18)
    l.AutomaticSize = Enum.AutomaticSize.X
    l.Text = text
    l.Font = bold and Enum.Font.GothamBold or Enum.Font.GothamMedium
    l.TextSize = size or 13
    return reg(l, role)
end

local function barIcon(parent, w, h)
    local f = Instance.new("Frame")
    if parent == IdleBar then
        idleOrder += 1
        f.LayoutOrder = idleOrder
    end
    f.Parent = parent
    f.BackgroundTransparency = 1
    f.Size = UDim2.fromOffset(w, h)
    return f
end

local function round(parent, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = r
    c.Parent = parent
    return c
end

local playerMini = Instance.new("TextButton")
playerMini.Name = "OpenMusicPlayer"
playerMini.Parent = compactGroup
playerMini.AnchorPoint = Vector2.new(0, 0.5)
playerMini.Size = UDim2.fromOffset(24, 24)
playerMini.BackgroundTransparency = 1
playerMini.BorderSizePixel = 0
playerMini.AutoButtonColor = false
playerMini.Font = Enum.Font.GothamBold
playerMini.TextSize = 17
playerMini.Text = "♫"
playerMini.ZIndex = 12
playerMini.Visible = false
local miniCover = Instance.new("ImageLabel")
miniCover.Name = "SongCover"
miniCover.Parent = playerMini
miniCover.Size = UDim2.fromScale(1, 1)
miniCover.BackgroundTransparency = 1
miniCover.BorderSizePixel = 0
miniCover.ScaleType = Enum.ScaleType.Crop
miniCover.ZIndex = 13
miniCover.Visible = false
round(miniCover, UDim.new(1, 0))

local playerPanel = Instance.new("CanvasGroup")
playerPanel.Name = "MusicPlayer"
playerPanel.Parent = Island
playerPanel.AnchorPoint = Vector2.new(0.5, 0)
playerPanel.Position = UDim2.new(0.5, 0, 0, 5)
playerPanel.Size = UDim2.new(1, -24, 0, 170)
playerPanel.BackgroundTransparency = 1
playerPanel.Visible = false
playerPanel.ZIndex = 2
local playerPanelScale = Instance.new("UIScale")
playerPanelScale.Parent = playerPanel

local playerBackdrop = Instance.new("TextButton")
playerBackdrop.Parent = playerPanel
playerBackdrop.Size = UDim2.fromScale(1, 1)
playerBackdrop.BackgroundTransparency = 1
playerBackdrop.Text = ""
playerBackdrop.AutoButtonColor = false
playerBackdrop.ZIndex = 2
playerBackdrop.Activated:Connect(function() Window:Toggle() end)

local playerCover = Instance.new("ImageLabel")
playerCover.Parent = playerPanel
playerCover.Position = UDim2.fromOffset(2, 5)
playerCover.Size = UDim2.fromOffset(48, 48)
playerCover.BorderSizePixel = 0
playerCover.ScaleType = Enum.ScaleType.Crop
playerCover.ZIndex = 3
round(playerCover, UDim.new(0, 11))
local playerCoverFallback = Instance.new("TextLabel")
playerCoverFallback.Parent = playerCover
playerCoverFallback.Size = UDim2.fromScale(1, 1)
playerCoverFallback.BackgroundTransparency = 1
playerCoverFallback.Font = Enum.Font.GothamBold
playerCoverFallback.TextSize = 25
playerCoverFallback.Text = "♫"
playerCoverFallback.ZIndex = 4

local function playerText(x, y, w, h, text, size, bold)
    local v = Instance.new("TextLabel")
    v.Parent = playerPanel
    v.BackgroundTransparency = 1
    v.Position = UDim2.new(x, y, 0, w)
    v.Size = h
    v.Text = text
    v.Font = bold and Enum.Font.GothamBold or Enum.Font.GothamMedium
    v.TextSize = size
    v.TextXAlignment = Enum.TextXAlignment.Left
    v.TextTruncate = Enum.TextTruncate.AtEnd
    v.ZIndex = 3
    return v
end
local playerName = playerText(0, 62, 5, UDim2.new(1, -100, 0, 23), "未播放", 16, true)
local playerArtist = playerText(0, 62, 31, UDim2.new(1, -100, 0, 18), "酷狗概念版", 12, false)
local playerLyric = playerText(0, 4, 56, UDim2.new(1, -8, 0, 22), "♪", 14, true)
playerLyric.TextXAlignment = Enum.TextXAlignment.Center
local playerFoot = playerText(0, 4, 153, UDim2.new(1, -8, 0, 16), "", 10, false)
playerFoot.TextXAlignment = Enum.TextXAlignment.Center

local function playerButton(text, x, y, w, h, size)
    local b = Instance.new("TextButton")
    b.Parent = playerPanel
    b.Position = UDim2.new(x, 0, 0, y)
    b.AnchorPoint = Vector2.new(0.5, 0)
    b.Size = UDim2.fromOffset(w, h)
    b.BackgroundTransparency = 1
    b.BorderSizePixel = 0
    b.AutoButtonColor = false
    b.Font = Enum.Font.GothamBold
    b.TextSize = size
    b.Text = text
    b.ZIndex = 5
    return b
end
local playerClose = playerButton("×", 1, 1, 34, 34, 24)
playerClose.Position = UDim2.new(1, -15, 0, 1)
local playerHeart = Instance.new("TextButton")
playerHeart.Parent = playerPanel
playerHeart.AnchorPoint = Vector2.new(0.5, 0)
playerHeart.Position = UDim2.new(0.09, 0, 0, 82)
playerHeart.Size = UDim2.fromOffset(38, 38)
playerHeart.BackgroundTransparency = 1
playerHeart.BorderSizePixel = 0
playerHeart.AutoButtonColor = false
playerHeart.Font = Enum.Font.GothamBold
playerHeart.TextSize = 28
playerHeart.Text = "♥"
playerHeart.ZIndex = 5
local playerPrev = playerButton("◀◀", 0.29, 78, 60, 48, 32)
local playerPause = playerButton("Ⅱ", 0.50, 76, 60, 52, 42)
local playerNext = playerButton("▶▶", 0.71, 78, 60, 48, 32)
local playerWords = playerButton("词", 0.91, 78, 48, 48, 30)


local playerElapsed = playerText(0, 2, 128, UDim2.fromOffset(45, 20), "0:00", 12, false)
local playerDuration = playerText(1, -47, 128, UDim2.fromOffset(45, 20), "0:00", 12, false)
playerDuration.TextXAlignment = Enum.TextXAlignment.Right
local playerSeek = Instance.new("TextButton")
playerSeek.Parent = playerPanel
playerSeek.Position = UDim2.new(0, 52, 0, 128)
playerSeek.Size = UDim2.new(1, -104, 0, 20)
playerSeek.BackgroundTransparency = 1
playerSeek.Text = ""
playerSeek.AutoButtonColor = false
playerSeek.ZIndex = 5
local playerRail = Instance.new("Frame")
playerRail.Parent = playerSeek
playerRail.Position = UDim2.new(0, 0, 0.5, -3)
playerRail.Size = UDim2.new(1, 0, 0, 5)
playerRail.BorderSizePixel = 0
playerRail.ZIndex = 5
round(playerRail, UDim.new(1, 0))
local playerFill = Instance.new("Frame")
playerFill.Parent = playerRail
playerFill.Size = UDim2.fromScale(0, 1)
playerFill.BorderSizePixel = 0
playerFill.ZIndex = 6
round(playerFill, UDim.new(1, 0))

playerMini.Activated:Connect(function()
    playerExpanded = true
    if SyncWidth then SyncWidth() end
end)
playerClose.Activated:Connect(function()
    playerExpanded = false
    if SyncWidth then SyncWidth() end
end)
playerWords.Activated:Connect(function()
    playerShowLyrics = not playerShowLyrics
    playerLyric.Visible = playerShowLyrics
    playerWords.TextTransparency = playerShowLyrics and 0 or 0.55
end)

do
    local function spinner(parent,name)
        local holder=parent==IdleBar and barIcon(parent,18,18) or Instance.new("Frame")
        holder.Name=name
        if parent~=IdleBar then
            holder.Parent=parent;holder.Position=UDim2.new(1,-58,0,10);holder.Size=UDim2.fromOffset(18,18)
            holder.BackgroundTransparency=1;holder.BorderSizePixel=0
        end
        holder.Visible=false;holder.ZIndex=15
        local ring=Instance.new("Frame");ring.Name="Ring";ring.Parent=holder;ring.Size=UDim2.fromScale(1,1);ring.BackgroundTransparency=1;ring.BorderSizePixel=0;ring.ZIndex=16
        round(ring,UDim.new(1,0))
        local outline=reg(Instance.new("UIStroke"),"Sub");outline.Thickness=1.5;outline.Transparency=.65;outline.Parent=ring
        local dot=reg(Instance.new("Frame"),"Accent");dot.Parent=ring;dot.Position=UDim2.new(.5,-2,0,-1);dot.Size=UDim2.fromOffset(4,4);dot.BorderSizePixel=0;dot.ZIndex=17;round(dot,UDim.new(1,0))
        local anim=TweenService:Create(ring,TweenInfo.new(.8,Enum.EasingStyle.Linear,Enum.EasingDirection.InOut,-1,false),{Rotation=360})
        return holder,anim
    end
    local idle,spinIdle=spinner(IdleBar,"MusicLoadingIdle")
    local player,spinPlayer=spinner(playerPanel,"MusicLoadingPlayer")
    local notice,spinNotice=spinner(Island,"MusicLoadingNotice")
    notice.Position=UDim2.new(1,-24,0,9)
    AnsnState.NoticeLoading=notice
    AnsnState.SetMusicLoading=function(_,value)
        value=value and true or false
        if idle.Visible==value then return end
        idle.Visible=value;player.Visible=value;AnsnState.MusicLoading=value
        if value then spinIdle:Play();spinPlayer:Play();spinNotice:Play() else spinIdle:Pause();spinPlayer:Pause();spinNotice:Pause() end
        if SyncWidth then SyncWidth() end
    end
end

local function dotSep(parent)
    return barText(parent, "·", "Sub", true)
end

local clientLabel = barText(IdleBar, CONFIG.ClientName, "Text", true)

local userIcon = barIcon(IdleBar, 20, 20)
local head = reg(Instance.new("Frame"), "Text")
head.Parent = userIcon
head.Size = UDim2.fromOffset(6, 6)
head.Position = UDim2.new(0.5, -3, 0, 3)
head.BorderSizePixel = 0
round(head, UDim.new(1, 0))
local body = reg(Instance.new("Frame"), "Text")
body.Parent = userIcon
body.Size = UDim2.fromOffset(12, 7)
body.Position = UDim2.new(0.5, -6, 0, 10)
body.BorderSizePixel = 0
round(body, UDim.new(1, 0))

local avatar = Instance.new("ImageLabel")
avatar.Name = "PlayerAvatar"
avatar.Parent = userIcon
avatar.Size = UDim2.fromScale(1, 1)
avatar.BackgroundTransparency = 1
avatar.BorderSizePixel = 0
avatar.Visible = false
round(avatar, UDim.new(1, 0))

task.spawn(function()
    for attempt = 1, 10 do
        if not IslandGui.Parent then return end
        local okThumb, image, isReady = pcall(function()
            return Players:GetUserThumbnailAsync(
                LocalPlayer.UserId,
                Enum.ThumbnailType.HeadShot,
                Enum.ThumbnailSize.Size48x48
            )
        end)
        if okThumb and isReady and image and image ~= "" then
            avatar.Image = image
            avatar.Visible = true
            head.Visible = false
            body.Visible = false
            return
        end
        if attempt < 10 then task.wait(2) end
    end
end)

-- 当前 Place 的名称由 Roblox 获取；网络失败时显示 Place ID，不显示玩家名字。
local serverLabel = barText(IdleBar, "地图: " .. tostring(game.PlaceId), "Sub", false)
serverLabel.Name = "IslandPlaceName"
serverLabel.AutomaticSize = Enum.AutomaticSize.None
serverLabel.TextXAlignment = Enum.TextXAlignment.Left
serverLabel.TextTruncate = Enum.TextTruncate.AtEnd
local function setIslandPlaceName(name)
    if type(name) ~= "string" or name == "" then name = tostring(game.PlaceId) end
    serverLabel.Text = "地图: " .. name
    serverLabel.Size = UDim2.fromOffset(math.clamp(math.ceil(
        TextService:GetTextSize(serverLabel.Text, serverLabel.TextSize, serverLabel.Font, Vector2.new(10000, 18)).X
    ), 1, 160), 18)
    if SyncWidth then SyncWidth() end
end
setIslandPlaceName(tostring(game.PlaceId))
task.spawn(function()
    local ok, info = pcall(function()
        return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId, Enum.InfoType.Asset)
    end)
    if ok and type(info) == "table" and type(info.Name) == "string" and info.Name ~= "" and IslandGui.Parent then
        setIslandPlaceName(info.Name)
    end
end)
local placePingSep = dotSep(IdleBar)

local pingLabel = barText(IdleBar, "Ping: --ms", "Accent", true)
local pingFpsSep = dotSep(IdleBar)

local fpsLabel = barText(IdleBar, "0 fps", "Text", true)
-- Reserve a stable slot so numeric FPS updates do not alter the island width.
fpsLabel.AutomaticSize=Enum.AutomaticSize.None
-- Keep reserved space after the text, not as a visible gap before FPS.
fpsLabel.TextXAlignment=Enum.TextXAlignment.Left
fpsLabel.TextTruncate=Enum.TextTruncate.AtEnd
local fpsSlotWidth=0
for n=0,9 do
    local sample=string.rep(tostring(n),4).." fps"
    fpsSlotWidth=math.max(fpsSlotWidth,math.ceil(TextService:GetTextSize(sample,fpsLabel.TextSize,fpsLabel.Font,Vector2.new(10000,18)).X))
end
fpsSlotWidth=math.max(fpsSlotWidth,math.ceil(TextService:GetTextSize("9999+ fps",fpsLabel.TextSize,fpsLabel.Font,Vector2.new(10000,18)).X))
fpsLabel.Size=UDim2.fromOffset(fpsSlotWidth+2,18)

local NOTICE_HEIGHT = 46
local NOTICE_PADDING = 4
local notifications = {}

local NotifyList = Instance.new("ScrollingFrame")
NotifyList.Name = "NotifyList"
NotifyList.Parent = Island
NotifyList.Position = UDim2.fromOffset(12, 6)
NotifyList.Size = UDim2.new(1, -24, 1, -12)
NotifyList.BackgroundTransparency = 1
NotifyList.BorderSizePixel = 0
NotifyList.ScrollBarThickness = 3
NotifyList.ScrollingDirection = Enum.ScrollingDirection.Y
NotifyList.CanvasSize = UDim2.fromOffset(0, 0)
NotifyList.Visible = false

local notifyLayout = Instance.new("UIListLayout")
notifyLayout.FillDirection = Enum.FillDirection.Vertical
notifyLayout.SortOrder = Enum.SortOrder.LayoutOrder
notifyLayout.Padding = UDim.new(0, NOTICE_PADDING)
notifyLayout.Parent = NotifyList

local bindingActive = false
local bindingKey = nil
local bindingTarget = "test"
local menuBindingKey = Enum.KeyCode.RightShift
local menuControl
local setMenuBinding
local keyButtons = {}
local selectBinding

local KeyboardPanel = Instance.new("Frame")
KeyboardPanel.Name = "KeyboardPanel"
KeyboardPanel.Parent = Island
KeyboardPanel.BackgroundTransparency = 1
KeyboardPanel.Position = UDim2.fromOffset(10, 5)
KeyboardPanel.Size = UDim2.new(1, -20, 1, -10)
KeyboardPanel.Visible = false

local keyboardTitle = Instance.new("TextLabel")
keyboardTitle.Parent = KeyboardPanel
keyboardTitle.BackgroundTransparency = 1
keyboardTitle.Position = UDim2.fromOffset(5, 0)
keyboardTitle.Size = UDim2.new(1, -72, 0, 30)
keyboardTitle.Font = Enum.Font.BuilderSansBold
keyboardTitle.TextSize = 14
keyboardTitle.TextXAlignment = Enum.TextXAlignment.Left
keyboardTitle.TextTruncate = Enum.TextTruncate.AtEnd
keyboardTitle.Text = "请点击岛上的按键进行绑定"

local cancelButton = Instance.new("TextButton")
cancelButton.Parent = KeyboardPanel
cancelButton.Position = UDim2.new(1, -62, 0, 2)
cancelButton.Size = UDim2.fromOffset(60, 26)
cancelButton.Text = "取消"
cancelButton.Font = Enum.Font.BuilderSansMedium
cancelButton.TextSize = 12
cancelButton.AutoButtonColor = true
cancelButton.BorderSizePixel = 0
round(cancelButton, UDim.new(0, 6))

local keyRows = {
    {{"Esc", "Escape", 1.1}, {"F1", "F1"}, {"F2", "F2"}, {"F3", "F3"}, {"F4", "F4"}, {"F5", "F5"}, {"F6", "F6"}, {"F7", "F7"}, {"F8", "F8"}, {"F9", "F9"}, {"F10", "F10"}, {"F11", "F11"}, {"F12", "F12"}},
    {{"`", "Backquote"}, {"1", "One"}, {"2", "Two"}, {"3", "Three"}, {"4", "Four"}, {"5", "Five"}, {"6", "Six"}, {"7", "Seven"}, {"8", "Eight"}, {"9", "Nine"}, {"0", "Zero"}, {"-", "Minus"}, {"=", "Equals"}, {"Back", "Backspace", 1.8}},
    {{"Tab", "Tab", 1.5}, {"Q", "Q"}, {"W", "W"}, {"E", "E"}, {"R", "R"}, {"T", "T"}, {"Y", "Y"}, {"U", "U"}, {"I", "I"}, {"O", "O"}, {"P", "P"}, {"[", "LeftBracket"}, {"]", "RightBracket"}, {"\\", "BackSlash", 1.3}},
    {{"Caps", "CapsLock", 1.8}, {"A", "A"}, {"S", "S"}, {"D", "D"}, {"F", "F"}, {"G", "G"}, {"H", "H"}, {"J", "J"}, {"K", "K"}, {"L", "L"}, {";", "Semicolon"}, {"'", "Quote"}, {"Enter", "Return", 2.1}},
    {{"Shift", "LeftShift", 2.2}, {"Z", "Z"}, {"X", "X"}, {"C", "C"}, {"V", "V"}, {"B", "B"}, {"N", "N"}, {"M", "M"}, {",", "Comma"}, {".", "Period"}, {"/", "Slash"}, {"RShift", "RightShift", 2.3}},
    {{"Ctrl", "LeftControl", 1.3}, {"Alt", "LeftAlt", 1.3}, {"Space", "Space", 5.7}, {"RAlt", "RightAlt", 1.3}, {"RCtrl", "RightControl", 1.3}},
}

local keyboardViewport = Instance.new("ScrollingFrame")
keyboardViewport.Parent = KeyboardPanel
keyboardViewport.Position = UDim2.fromOffset(0, 34)
keyboardViewport.Size = UDim2.new(1, 0, 1, -38)
keyboardViewport.BackgroundTransparency = 1
keyboardViewport.BorderSizePixel = 0
keyboardViewport.ScrollBarThickness = 4
keyboardViewport.ScrollingDirection = Enum.ScrollingDirection.X
keyboardViewport.CanvasSize = UDim2.fromOffset(850, 0)

local keysContainer = Instance.new("Frame")
keysContainer.Parent = keyboardViewport
keysContainer.Size = UDim2.fromOffset(850, 0)
keysContainer.BackgroundTransparency = 1

local function updateKeyboardSize()
    local width = math.max(850, keyboardViewport.AbsoluteSize.X)
    keyboardViewport.CanvasSize = UDim2.fromOffset(width, 0)
    keysContainer.Size = UDim2.new(0, width, 1, -5)
end
keyboardViewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateKeyboardSize)
updateKeyboardSize()

for rowIndex, rowKeys in ipairs(keyRows) do
    local total = 0
    for _, spec in ipairs(rowKeys) do total += spec[3] or 1 end
    local row = Instance.new("Frame")
    row.Parent = keysContainer
    row.BackgroundTransparency = 1
    row.Position = UDim2.new(0, 0, (rowIndex - 1) / #keyRows, 0)
    row.Size = UDim2.new(0.69, -3, 1 / #keyRows, -3)
    local offset = 0
    for _, spec in ipairs(rowKeys) do
        local width = (spec[3] or 1) / total
        local button = Instance.new("TextButton")
        button.Parent = row
        button.Position = UDim2.new(offset, 1, 0, 1)
        button.Size = UDim2.new(width, -2, 1, -2)
        button.BorderSizePixel = 0
        button.AutoButtonColor = true
        button.Text = spec[1]
        button.Font = Enum.Font.BuilderSansMedium
        button.TextScaled = true
        round(button, UDim.new(0, 5))
        local constraint = Instance.new("UITextSizeConstraint")
        constraint.MinTextSize = 8
        constraint.MaxTextSize = 15
        constraint.Parent = button
        table.insert(keyButtons, button)
        local keyName = spec[2]
        button:SetAttribute("BindingKeyName", keyName)
        button.Activated:Connect(function()
            if selectBinding then
                local okKey, key = pcall(function() return Enum.KeyCode[keyName] end)
                if okKey and key then selectBinding(key) end
            end
        end)
        offset += width
    end
end

local function addGridKey(label, keyName, x, y, w, h, areaX, areaW)
    local button = Instance.new("TextButton")
    button.Parent = keysContainer
    button.Position = UDim2.new(areaX + areaW * x, 1, y / 6, 1)
    button.Size = UDim2.new(areaW * w, -2, h / 6, -5)
    button.BorderSizePixel = 0
    button.AutoButtonColor = true
    button.Text = label
    button.Font = Enum.Font.BuilderSansMedium
    button.TextScaled = true
    round(button, UDim.new(0, 5))
    local constraint = Instance.new("UITextSizeConstraint")
    constraint.MinTextSize = 8
    constraint.MaxTextSize = 15
    constraint.Parent = button
    table.insert(keyButtons, button)
    button:SetAttribute("BindingKeyName", keyName)
    button.Activated:Connect(function()
        if selectBinding then
            local okKey, key = pcall(function() return Enum.KeyCode[keyName] end)
            if okKey and key then selectBinding(key) end
        end
    end)
end

local navKeys = {
    {"Prt", "Print", 0, 0}, {"Scr", "ScrollLock", 1, 0}, {"Pause", "Pause", 2, 0},
    {"Ins", "Insert", 0, 1}, {"Home", "Home", 1, 1}, {"PgUp", "PageUp", 2, 1},
    {"Del", "Delete", 0, 2}, {"End", "End", 1, 2}, {"PgDn", "PageDown", 2, 2},
    {"↑", "Up", 1, 4}, {"←", "Left", 0, 5}, {"↓", "Down", 1, 5}, {"→", "Right", 2, 5},
}
for _, key in ipairs(navKeys) do
    addGridKey(key[1], key[2], key[3] / 3, key[4], 1 / 3, 1, 0.69, 0.13)
end

local numKeys = {
    {"Num", "NumLock", 0, 1, 1, 1}, {"/", "KeypadDivide", 1, 1, 1, 1},
    {"*", "KeypadMultiply", 2, 1, 1, 1}, {"-", "KeypadMinus", 3, 1, 1, 1},
    {"7", "KeypadSeven", 0, 2, 1, 1}, {"8", "KeypadEight", 1, 2, 1, 1},
    {"9", "KeypadNine", 2, 2, 1, 1}, {"+", "KeypadPlus", 3, 2, 1, 2},
    {"4", "KeypadFour", 0, 3, 1, 1}, {"5", "KeypadFive", 1, 3, 1, 1},
    {"6", "KeypadSix", 2, 3, 1, 1},
    {"1", "KeypadOne", 0, 4, 1, 1}, {"2", "KeypadTwo", 1, 4, 1, 1},
    {"3", "KeypadThree", 2, 4, 1, 1}, {"Enter", "KeypadEnter", 3, 4, 1, 2},
    {"0", "KeypadZero", 0, 5, 2, 1}, {".", "KeypadPeriod", 2, 5, 1, 1},
}
for _, key in ipairs(numKeys) do
    addGridKey(key[1], key[2], key[3] / 4, key[4], key[5] / 4, key[6], 0.82, 0.18)
end

local function applyNoticeTheme(item, t)
    item.switchBg.BackgroundColor3 = item.enabled and t.Accent or t.Off
    item.knob.BackgroundColor3 = t.Text
    item.title.TextColor3 = t.Text
    item.desc.TextColor3 = t.Sub
end

local function ApplyTheme()
    local t = curTheme()
    nativeGlass:SetTheme(t)
    islandSoftEdge:SetTheme(t)
    Island.BackgroundColor3 = t.Window
    iStroke.Color = t.Border
    for _, e in ipairs(themed) do
        local c = e.role == "Text" and t.Text
            or e.role == "Sub" and t.Sub
            or e.role == "Accent" and t.Accent
            or e.role == "Off" and t.Off
            or e.role == "Window" and t.Window
        if c then
            if e.inst:IsA("TextLabel") or e.inst:IsA("Frame") then
                e.inst.BackgroundColor3 = e.inst:IsA("Frame") and c or e.inst.BackgroundColor3
                if e.inst:IsA("TextLabel") then e.inst.TextColor3 = c end
            elseif e.inst:IsA("UIStroke") then
                e.inst.Color = c
            end
        end
    end
    playerMini.TextColor3 = t.Text
    if playerHeart:GetAttribute("FavoriteState") == "yes" then
        playerHeart.TextColor3 = Color3.fromRGB(238, 65, 80)
    else
        playerHeart.TextColor3 = t.Sub
    end
    playerCover.BackgroundColor3 = t.Element or t.Off
    playerCoverFallback.TextColor3 = t.Text
    playerName.TextColor3 = t.Text
    playerArtist.TextColor3 = t.Sub
    playerLyric.TextColor3 = t.Text
    playerFoot.TextColor3 = t.Sub
    playerElapsed.TextColor3 = t.Sub
    playerDuration.TextColor3 = t.Sub
    playerRail.BackgroundColor3 = t.Off
    playerFill.BackgroundColor3 = t.Text
    for _, button in ipairs({playerClose, playerPrev, playerPause, playerNext, playerWords}) do
        button.TextColor3 = t.Text
    end
    keyboardTitle.TextColor3 = t.Text
    cancelButton.TextColor3 = t.Text
    cancelButton.BackgroundColor3 = t.Element or t.Off
    for _, button in ipairs(keyButtons) do
        local selectedKey = bindingTarget == "menu" and menuBindingKey or bindingKey
        local selected = selectedKey and button:GetAttribute("BindingKeyName") == selectedKey.Name
        button.TextColor3 = selected and (t.OnAccent or t.Text) or t.Text
        button.BackgroundColor3 = selected and t.Accent or (t.Element or t.Off)
    end
    keyboardViewport.ScrollBarImageColor3 = t.Sub
    NotifyList.ScrollBarImageColor3 = t.Sub
    for _, item in ipairs(notifications) do
        applyNoticeTheme(item, t)
    end
end

local originalSetTheme = AnsnState.SetTheme
AnsnState.SetTheme = function(self, ...)
    local changed = originalSetTheme(self, ...)
    if changed and IslandGui.Parent then
        ApplyTheme()
    end
    return changed
end

task.spawn(function()
    local last = nil
    while IslandGui.Parent do
        task.wait(0.4)
        local name = AnsnState.ThemeName
        if name ~= last then
            last = name
            ApplyTheme()
        end
    end
end)

local islandTween
local islandMotionVersion = 0
local islandMotionMode = nil
local nextNoticeOrder = 0
local islandTransition = { token=0, lastMode=nil, compactTween=nil, playerTween=nil, targetW=nil, targetH=nil }


local function viewportSize()
    local camera = workspace.CurrentCamera
    return camera and camera.ViewportSize or Vector2.new(1280, 720)
end

local function idleContentWidth()
    local width, count = 0, 0
    for _, child in ipairs(IdleBar:GetChildren()) do
        if child:IsA("GuiObject") and child.Visible then
            count += 1
            if child:IsA("TextLabel") and child.AutomaticSize == Enum.AutomaticSize.X then
                local textSize = TextService:GetTextSize(child.Text, child.TextSize, child.Font, Vector2.new(10000, 1000))
                width += math.ceil(textSize.X)
            else
                width += child.Size.X.Offset
            end
        end
    end
    return width + math.max(0, count - 1) * 9
end

SyncWidth = function(preview)
    local physicalViewport = viewportSize()
    local scaleNode=Island:FindFirstChild("HudUserScale")
    local scale=scaleNode and scaleNode.Scale or 1
    local viewport = Vector2.new(physicalViewport.X/scale,physicalViewport.Y/scale)
    local maxWidth = math.max(120, viewport.X - 20)
    local width, height

    local flags = AnsnState.Flags
    clientLabel.Visible = flags.island_show_client ~= false
    userIcon.Visible = flags.island_show_avatar ~= false
    serverLabel.Visible = flags.island_show_place ~= false
    pingLabel.Visible = flags.island_show_ping ~= false
    fpsLabel.Visible = flags.island_show_fps ~= false
    -- Separators only appear when there is content on both sides.
    local beforePing = clientLabel.Visible or userIcon.Visible or serverLabel.Visible or AnsnState.MusicLoading == true
    placePingSep.Visible = pingLabel.Visible and beforePing
    pingFpsSep.Visible = fpsLabel.Visible and (beforePing or pingLabel.Visible)
    local compactMusic = lyricsActive and not playerExpanded and not bindingActive and #notifications == 0
    LyricLabel.Visible = compactMusic and flags.island_show_lyric ~= false
    playerMini.Visible = compactMusic and flags.island_show_music_icon ~= false
    LyricSeparator.Visible = (LyricLabel.Visible or playerMini.Visible) and idleContentWidth() > 0
    playerPanel.Visible = false
    if AnsnState.NoticeLoading then
        AnsnState.NoticeLoading.Visible=AnsnState.MusicLoading==true and #notifications>0 and not (playerExpanded and lyricsActive) and not bindingActive and not AnsnState.IslandQRActive
    end

    local islandRadius=AnsnState.IslandQRActive and 28 or math.clamp(tonumber(AnsnState.Flags.island_corner_radius) or CONFIG.IslandHeight/2,0,CONFIG.IslandHeight/2)
    iCorner.CornerRadius=UDim.new(0,islandRadius)
    islandSoftEdge:SetShape(islandRadius, AnsnState.IslandQRActive and 0.035 or 0.12)
    if AnsnState.IslandQRActive then
        local compact=viewport.X<440
        width=math.min(compact and 300 or 480,maxWidth)
        height=math.min(compact and 350 or 244,math.max(CONFIG.IslandHeight,viewport.Y-20))
        LyricLabel.Visible=false;LyricSeparator.Visible=false;playerMini.Visible=false
        KeyboardPanel.Visible=false;NotifyList.Visible=false;IdleBar.Visible=false;IdleClick.Visible=false
    elseif bindingActive then
        local maxHeight = math.max(CONFIG.IslandHeight, viewport.Y - 20)
        local hasNotices = #notifications > 0
        local keyboardHeight = math.min(275, math.max(CONFIG.IslandHeight, maxHeight - (hasNotices and 58 or 0)))
        local contentHeight = hasNotices and (#notifications * NOTICE_HEIGHT + (#notifications - 1) * NOTICE_PADDING) or 0
        local noticeHeight = hasNotices and math.min(contentHeight + 12, math.max(0, maxHeight - keyboardHeight)) or 0
        width = math.min(940, maxWidth)
        height = keyboardHeight + noticeHeight
        KeyboardPanel.Size = UDim2.new(1, -20, 0, math.max(0, keyboardHeight - 10))
        KeyboardPanel.Visible = true
        NotifyList.Position = UDim2.fromOffset(12, keyboardHeight + 6)
        NotifyList.Size = UDim2.new(1, -24, 0, math.max(0, noticeHeight - 12))
        NotifyList.CanvasSize = UDim2.fromOffset(0, contentHeight)
        NotifyList.ScrollingEnabled = contentHeight > noticeHeight - 12
        NotifyList.Visible = hasNotices
        IdleBar.Visible = false
        IdleClick.Visible = false
    elseif playerExpanded and lyricsActive then
        local maxHeight = math.max(CONFIG.IslandHeight, viewport.Y - 20)
        local hasNotices = #notifications > 0
        local panelHeight = math.min(180, math.max(CONFIG.IslandHeight, maxHeight - (hasNotices and 58 or 0)))
        local contentHeight = hasNotices and (#notifications * NOTICE_HEIGHT + (#notifications - 1) * NOTICE_PADDING) or 0
        local noticeHeight = hasNotices and math.min(contentHeight + 12, math.max(0, maxHeight - panelHeight)) or 0
        width = math.min(350, maxWidth)
        height = panelHeight + noticeHeight
        local panelScale = math.min(1, math.max(0.1, (panelHeight - 10) / 170))
        playerPanelScale.Scale = panelScale
        playerPanel.Size = UDim2.new(1 / panelScale, -24 / panelScale, 0, 170)
        playerPanel.Visible = true
        KeyboardPanel.Visible = false
        IdleBar.Visible = false
        IdleClick.Visible = false
        NotifyList.Position = UDim2.fromOffset(12, panelHeight + 6)
        NotifyList.Size = UDim2.new(1, -24, 0, math.max(0, noticeHeight - 12))
        NotifyList.CanvasSize = UDim2.fromOffset(0, contentHeight)
        NotifyList.ScrollingEnabled = contentHeight > noticeHeight - 12
        NotifyList.Visible = hasNotices
    elseif #notifications > 0 then
        KeyboardPanel.Visible = false
        NotifyList.Position = UDim2.fromOffset(12, 6)
        NotifyList.Size = UDim2.new(1, -24, 1, -12)
        local contentHeight = #notifications * NOTICE_HEIGHT + (#notifications - 1) * NOTICE_PADDING
        local desiredWidth = 120
        for _, item in ipairs(notifications) do
            desiredWidth = math.max(desiredWidth, item.width)
        end
        width = math.min(desiredWidth, maxWidth)

        height = math.min(contentHeight + 12, math.max(CONFIG.IslandHeight, viewport.Y - 20))
        NotifyList.CanvasSize = UDim2.fromOffset(0, contentHeight)
        NotifyList.ScrollingEnabled = contentHeight > height - 12
        IdleBar.Visible = false
        IdleClick.Visible = false
        NotifyList.Visible = true
    else
        if LyricLabel.Visible or playerMini.Visible then
            local lyricWidth = 0
            if LyricLabel.Visible then
                local natural = TextService:GetTextSize(LyricLabel.Text, LyricLabel.TextSize, LyricLabel.Font, Vector2.new(10000, 1000))
                lyricWidth = math.min(math.max(math.ceil(natural.X) + 2, 20), math.max(20, math.floor(maxWidth * 0.4)))
            end
            local baseWidth = idleContentWidth()
            local sepWidth = LyricSeparator.Visible and 16 or 0
            local iconWidth = playerMini.Visible and 24 or 0
            local iconGap = playerMini.Visible and LyricLabel.Visible and 4 or 0
            local fixedWidth = 28 + sepWidth + iconWidth + iconGap + lyricWidth
            local availableForBar = math.max(0, maxWidth - fixedWidth)
            idleScale.Scale = baseWidth > 0 and math.min(1, availableForBar / baseWidth) or 1
            local barWidth = math.ceil(baseWidth * idleScale.Scale)
            width = math.min(maxWidth, fixedWidth + barWidth)
            height = CONFIG.IslandHeight
            if LyricLabel.Visible then
                local wrapped = TextService:GetTextSize(LyricLabel.Text, LyricLabel.TextSize, LyricLabel.Font, Vector2.new(lyricWidth, 1000))
                height = math.min(math.max(CONFIG.IslandHeight, math.ceil(wrapped.Y) + 18), math.max(CONFIG.IslandHeight, viewport.Y - 20))
            end
            IdleBar.AnchorPoint = Vector2.new(0, 0.5)
            IdleBar.Position = UDim2.new(0, 14, 0.5, 0)
            LyricSeparator.Position = UDim2.new(0, 14 + barWidth + 4, 0.5, 0)
            playerMini.Position = UDim2.new(0, 14 + barWidth + sepWidth, 0.5, 0)
            LyricLabel.Position = UDim2.new(0, 14 + barWidth + sepWidth + iconWidth + iconGap, 0.5, 0)
            LyricLabel.Size = UDim2.new(0, lyricWidth, 1, -10)
        else
            local baseWidth = idleContentWidth()
            idleScale.Scale = baseWidth > 0 and math.min(1, math.max(.1, (maxWidth - 28) / baseWidth)) or 1
            IdleBar.AnchorPoint = Vector2.new(0.5, 0.5)
            IdleBar.Position = UDim2.new(0.5, 0, 0.5, 0)
            width = math.min(math.max(math.ceil(baseWidth * idleScale.Scale) + 28, 120), maxWidth)
            height = CONFIG.IslandHeight
        end
        KeyboardPanel.Visible = false
        NotifyList.Visible = false
        IdleBar.Visible = true
        IdleClick.Visible = true
    end

    -- Temporarily fit the enlarged QR island on screen, then restore the user's position.
    if AnsnState.IslandQRActive then
        if not AnsnState._hudQrPosition then AnsnState._hudQrPosition=Island.Position end
        local desired=AnsnState._hudQrPosition
        local px=desired.X.Scale*physicalViewport.X+desired.X.Offset
        local py=desired.Y.Scale*physicalViewport.Y+desired.Y.Offset
        local half=width*scale*.5
        AnsnState._hudTemporaryPosition=true
        Island.Position=UDim2.fromOffset(math.clamp(px,half,math.max(half,physicalViewport.X-half)),math.clamp(py,0,math.max(0,physicalViewport.Y-height*scale)))
        AnsnState._hudTemporaryPosition=false
    elseif AnsnState._hudQrPosition then
        AnsnState._hudTemporaryPosition=true;Island.Position=AnsnState._hudQrPosition;AnsnState._hudTemporaryPosition=false;AnsnState._hudQrPosition=nil
    end
    -- Only real content-mode changes should wobble the island. Changes to
    -- FPS, ping, text length, viewport, etc. may resize it but are not events.
    local mode
    if AnsnState.IslandQRActive then mode="qr"
    elseif bindingActive then mode="keyboard:"..#notifications
    elseif playerExpanded and lyricsActive then mode="player:"..#notifications
    elseif #notifications>0 then mode="notice:"..#notifications
    elseif LyricLabel.Visible or playerMini.Visible then mode="lyric"
    else mode="idle" end
    local modeChanged=islandMotionMode~=nil and islandMotionMode~=mode
    local closingPlayer = modeChanged and islandMotionMode and islandMotionMode:sub(1,7)=="player:" and (mode=="lyric" or mode=="idle") and not AnsnState.HudEditing
    islandMotionMode=mode
    -- Cross-fade the old player out and the compact content in. A separate
    -- token prevents late callbacks from reviving stale content after a reopen.
    local tr=islandTransition
    if modeChanged then
        tr.token+=1
        if tr.compactTween then tr.compactTween:Cancel();tr.compactTween=nil end
        if tr.playerTween then tr.playerTween:Cancel();tr.playerTween=nil end
        if closingPlayer then
            local token=tr.token
            playerPanel.Visible=true;playerPanel.GroupTransparency=0
            compactGroup.GroupTransparency=1
            tr.playerTween=TweenService:Create(playerPanel,TweenInfo.new(.10,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),{GroupTransparency=1})
            tr.playerTween:Play()
            task.delay(.10,function()
                if token~=tr.token or not Island.Parent then return end
                playerPanel.Visible=false;playerPanel.GroupTransparency=0;tr.playerTween=nil
                tr.compactTween=TweenService:Create(compactGroup,TweenInfo.new(.18,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),{GroupTransparency=0})
                tr.compactTween:Play()
            end)
        else
            compactGroup.GroupTransparency=0;playerPanel.GroupTransparency=0
        end
    elseif tr.playerTween then
        playerPanel.Visible=true
    end
    -- Repeated sync calls for unchanged content must not restart a running
    -- shrink or jelly animation (for example while updating a lyric).
    if not modeChanged and preview~=true and preview~="cancel" and not AnsnState.HudEditing then
        if tr.jellyActive then
            -- Let a real mode transition finish even if song lyrics, loading,
            -- ping or FPS update during it; reconcile the newest size afterward.
            if tr.targetW~=width or tr.targetH~=height then tr.pendingSync=true end
            return
        end
        if tr.targetW==width and tr.targetH==height then return end
    end
    tr.targetW,tr.targetH=width,height
    tr.jellyActive=false;tr.pendingSync=false
    islandMotionVersion+=1
    local motionId=islandMotionVersion
    if islandTween then islandTween:Cancel();islandTween=nil end
    -- Continuous editor scaling should track the pointer, not repeatedly start
    -- a new 0.35 second island size tween.
    if AnsnState.HudEditing then Island.Size=UDim2.fromOffset(width,height);return end
    local configuredTime=math.clamp(tonumber(AnsnState.Flags.island_rebound_duration) or .35,.1,.8)
    -- Fast resizing is only for ordinary lyric text changes, never a mode
    -- transition or explicit preview: those use the full configured duration.
    local resizeTime=(LyricLabel.Visible and not modeChanged and preview~=true) and math.max(.05,configuredTime*(.10/.35)) or configuredTime
    local currentW,currentH=Island.Size.X.Offset,Island.Size.Y.Offset
    local deltaW,deltaH=width-currentW,height-currentH
    local jelly=AnsnState.Flags.island_jelly_enabled==true and not AnsnState.IslandQRActive
        and (preview==true or (modeChanged and (math.abs(deltaW)>1 or math.abs(deltaH)>1)))
    if jelly then
        -- A stronger damped jelly motion with visible horizontal stretch and
        -- vertical squash, followed by two smaller opposite oscillations.
        local strength=math.clamp(tonumber(AnsnState.Flags.island_jelly_strength) or 80,25,100)/80
        local direction=deltaW < -1 and -1 or 1
        local extraW=direction*math.min(52,math.max(18,width*.115,math.abs(deltaW)*.22)*strength)
        local extraH=math.clamp(deltaH*.14-direction*math.max(height*.20,8)*strength,-16,16)
        local limitH=math.max(height,viewport.Y-20)
        local function sizeAt(factor)
            return UDim2.fromOffset(math.clamp(width+extraW*factor,1,math.max(width,maxWidth)),math.clamp(height+extraH*factor,1,limitH))
        end
        local function runStage(target,duration,style)
            islandTween=TweenService:Create(Island,TweenInfo.new(duration,style,Enum.EasingDirection.Out),{Size=target})
            islandTween:Play()
        end
        tr.jellyActive=true
        local jellyTime=resizeTime*1.8
        local t1,t2,t3,t4=jellyTime*.28,jellyTime*.21,jellyTime*.19,jellyTime*.32
        runStage(sizeAt(1),t1,Enum.EasingStyle.Quart)
        task.delay(t1,function()
            if motionId~=islandMotionVersion or not Island.Parent or AnsnState.HudEditing then return end
            runStage(sizeAt(-.52),t2,Enum.EasingStyle.Quad)
            task.delay(t2,function()
                if motionId~=islandMotionVersion or not Island.Parent or AnsnState.HudEditing then return end
                runStage(sizeAt(.22),t3,Enum.EasingStyle.Quad)
                task.delay(t3,function()
                    if motionId~=islandMotionVersion or not Island.Parent or AnsnState.HudEditing then return end
                    runStage(UDim2.fromOffset(width,height),t4,Enum.EasingStyle.Quad)
                    task.delay(t4,function()
                        if motionId~=islandMotionVersion or not Island.Parent or AnsnState.HudEditing then return end
                        tr.jellyActive=false
                        local needsSync=tr.pendingSync;tr.pendingSync=false
                        if needsSync then SyncWidth() end
                    end)
                end)
            end)
        end)
    else
        local style=modeChanged and AnsnState.Flags.island_rebound_enabled and Enum.EasingStyle.Back or Enum.EasingStyle.Quart
        islandTween=TweenService:Create(Island,TweenInfo.new(resizeTime,style,Enum.EasingDirection.Out),{Size=UDim2.fromOffset(width,height)})
        islandTween:Play()
    end
end

function AnsnState:RefreshIslandContent()
    if IslandGui.Parent and SyncWidth then SyncWidth() end
end

function AnsnState:PreviewIslandJelly(enabled)
    if IslandGui.Parent and IslandGui.Enabled and not self.HudEditing and SyncWidth then SyncWidth(enabled==true and true or "cancel") end
end

function AnsnState:UpdateIslandDetails()
    Island.BackgroundTransparency=math.clamp((tonumber(self.Flags.island_transparency) or 10)/100,0,.6)
    local radius=self.IslandQRActive and 28 or math.clamp(tonumber(self.Flags.island_corner_radius) or CONFIG.IslandHeight/2,0,CONFIG.IslandHeight/2)
    iCorner.CornerRadius=UDim.new(0,radius)
    islandSoftEdge:SetShape(radius,self.IslandQRActive and 0.035 or 0.12)
end

local function IslandNotify(moduleName, enabled, keyName, messageTitle, messageText)
    if AnsnState._silentAutoRestore then return end
    nextNoticeOrder += 1
    local titleText = messageTitle or (keyName and "按键绑定成功" or "Module Toggled")
    local description = messageText or (keyName and (moduleName .. " 已绑定 " .. keyName)
        or (moduleName .. " has been " .. (enabled and "Enabled!" or "Disabled!")))

    local row = Instance.new("TextButton")
    row.Name = "Notice"
    row.Text = ""
    row.AutoButtonColor = false
    row.BackgroundTransparency = 1
    row.BorderSizePixel = 0
    row.Size = UDim2.new(1, -4, 0, NOTICE_HEIGHT)
    row.LayoutOrder = nextNoticeOrder
    row.Parent = NotifyList

    row.Activated:Connect(function()
        Window:Toggle()
    end)

    local switchBg = Instance.new("Frame")
    switchBg.Size = UDim2.fromOffset(34, 18)
    switchBg.Position = UDim2.new(0, 0, 0.5, -9)
    switchBg.BorderSizePixel = 0
    switchBg.Parent = row
    round(switchBg, UDim.new(1, 0))

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(14, 14)
    knob.Position = enabled and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7)
    knob.BorderSizePixel = 0
    knob.Parent = switchBg
    round(knob, UDim.new(1, 0))

    local title = Instance.new("TextLabel")
    title.BackgroundTransparency = 1
    title.Position = UDim2.fromOffset(43, 5)
    title.Size = UDim2.new(1, -43, 0, 18)
    title.Text = titleText
    title.Font = Enum.Font.GothamBold
    title.TextSize = 13
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextTruncate = Enum.TextTruncate.AtEnd
    title.Parent = row

    local desc = Instance.new("TextLabel")
    desc.BackgroundTransparency = 1
    desc.Position = UDim2.fromOffset(43, 23)
    desc.Size = UDim2.new(1, -43, 0, 18)
    desc.Font = Enum.Font.GothamMedium
    desc.TextSize = 12
    desc.TextXAlignment = Enum.TextXAlignment.Left
    desc.TextTruncate = Enum.TextTruncate.AtEnd

    local safeName = tostring(moduleName):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
    desc.RichText = not (keyName or messageText)
    desc.Text = (keyName or messageText) and description or (safeName .. " has been " .. (enabled
        and '<font color="rgb(120,220,140)">Enabled!</font>'
        or '<font color="rgb(255,110,110)">Disabled!</font>'))
    desc.Parent = row

    local textWidth = math.max(
        TextService:GetTextSize(titleText, 13, Enum.Font.GothamBold, Vector2.new(10000, 18)).X,
        TextService:GetTextSize(description, 12, Enum.Font.GothamMedium, Vector2.new(10000, 18)).X
    )
    local item = {
        row = row, switchBg = switchBg, knob = knob, title = title, desc = desc,
        enabled = enabled, width = math.ceil(textWidth + 43 + 28 + 4),
    }
    table.insert(notifications, item)
    applyNoticeTheme(item, curTheme())
    SyncWidth()

    if NotifyList.ScrollingEnabled then
        task.delay(0.35, function()
            if row.Parent and NotifyList.Visible and NotifyList.ScrollingEnabled then
                NotifyList.CanvasPosition = Vector2.new(0, math.max(0, NotifyList.CanvasSize.Y.Offset - NotifyList.AbsoluteSize.Y))
            end
        end)
    end

    task.delay(CONFIG.NotifyDuration + 0.35, function()
        for index, active in ipairs(notifications) do
            if active == item then
                table.remove(notifications, index)
                row:Destroy()
                SyncWidth()
                break
            end
        end
    end)
end

local function watchCamera(camera)
    if camera then
        camera:GetPropertyChangedSignal("ViewportSize"):Connect(SyncWidth)
    end
end
watchCamera(workspace.CurrentCamera)
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    watchCamera(workspace.CurrentCamera)
    SyncWidth()
end)

local frames, lastTime = 0, os.clock()
RunService.RenderStepped:Connect(function()
    frames += 1
    local now = os.clock()
    if now - lastTime >= 0.5 then
        local fps=math.floor(frames/(now-lastTime))
        fpsLabel.Text=(fps>=10000 and "9999+" or tostring(fps)).." fps"
        frames, lastTime = 0, now
    end
end)

task.spawn(function()
    while IslandGui.Parent do

        local okStats, milliseconds = pcall(function()
            return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
        end)
        local text
        if okStats and type(milliseconds) == "number" and milliseconds == milliseconds and milliseconds >= 0 then
            text = "Ping: " .. math.floor(milliseconds + 0.5) .. "ms"
        else

            local okPing, seconds = pcall(function() return LocalPlayer:GetNetworkPing() end)
            if okPing and type(seconds) == "number" and seconds == seconds and seconds >= 0 then
                text = "Ping: ~" .. math.floor(seconds * 2000 + 0.5) .. "ms"
            else
                text = "Ping: --ms"
            end
        end
        if pingLabel.Text ~= text then
            pingLabel.Text = text
            RunService.RenderStepped:Wait()
            if IslandGui.Parent then SyncWidth() end
        end
        task.wait(1)
    end
end)

local setNameTags = (function()
    local activeGui
    local function createNameTags()
        local CONFIG = {
            ShowHealth = true,
            ShowDistance = true,
            MaxDistanceMeters = 1000,
            StudToMeter = 0.28,
            Font = Enum.Font.GothamBold,
            TextSize = 14,
            NameColor = Color3.fromRGB(255, 255, 255),
            HealthColor = Color3.fromRGB(145, 235, 62),
            DistanceColor = Color3.fromRGB(205, 209, 216),
            Background = Color3.fromRGB(15, 17, 20),
        }

        local parent
        pcall(function() if type(gethui) == "function" then parent = gethui() end end)
        if not parent then pcall(function() parent = game:GetService("CoreGui") end) end
        if not parent then parent = LocalPlayer:WaitForChild("PlayerGui") end
        local old = parent:FindFirstChild("AnsnNameDrawingIntegrated")
        if old then old:Destroy() end

        local gui = Instance.new("ScreenGui")
        gui.Name = "AnsnNameDrawingIntegrated"
        gui.ResetOnSpawn = false
        gui.IgnoreGuiInset = true
        gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        gui.DisplayOrder = 999
        if not pcall(function() gui.Parent = parent end) then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end

        local function corner(frame, radius)
            local object = Instance.new("UICorner")
            object.CornerRadius = UDim.new(0, radius)
            object.Parent = frame
        end
        local function pill(container, textColor)
            local group = Instance.new("Frame")
            group.Name = "Label"
            group.BackgroundTransparency = 1
            group.BorderSizePixel = 0
            group.Active = false
            group.ZIndex = 1
            group.Parent = container
            local edgeBase = Instance.new("Frame")
            edgeBase.Name = "SoftEdge"
            edgeBase.Size = UDim2.fromScale(1, 1)
            edgeBase.BackgroundTransparency = 1
            edgeBase.BorderSizePixel = 0
            edgeBase.Active = false
            edgeBase.ZIndex = 1
            edgeBase.Parent = group
            for i = 5, 1, -1 do
                local edge = Instance.new("Frame")
                edge.Size = UDim2.new(1, i * 2, 1, i * 2)
                edge.Position = UDim2.fromOffset(-i, -i)
                edge.BackgroundColor3 = CONFIG.Background
                edge.BackgroundTransparency = 1 - 0.13 * (1 - i / 6) ^ 2
                edge.BorderSizePixel = 0
                edge.Active = false
                edge.ZIndex = 1
                edge.Parent = edgeBase
                corner(edge, 9 + i)
            end
            local body = Instance.new("Frame")
            body.Name = "Body"
            body.Size = UDim2.fromScale(1, 1)
            body.BackgroundColor3 = CONFIG.Background
            body.BackgroundTransparency = 0.25
            body.BorderSizePixel = 0
            body.Active = false
            body.ZIndex = 2
            body.Parent = group
            corner(body, 9)
            local label = Instance.new("TextLabel")
            label.BackgroundTransparency = 1
            label.Size = UDim2.fromScale(1, 1)
            label.Text = ""
            label.Font = CONFIG.Font
            label.TextSize = CONFIG.TextSize
            label.TextColor3 = textColor
            label.TextStrokeTransparency = 0.7
            label.TextTruncate = Enum.TextTruncate.AtEnd
            label.ZIndex = 3
            label.Parent = body
            return group, label
        end

        local entries = {}
        local connections = {}
        local function removePlayer(player)
            local entry = entries[player]
            if entry then
                entry.frame:Destroy()
                entries[player] = nil
            end
        end
        local function addPlayer(player)
            if player == LocalPlayer or entries[player] then return end
            local frame = Instance.new("Frame")
            frame.Name = "PlayerTag"
            frame.AnchorPoint = Vector2.new(0.5, 1)
            frame.Size = UDim2.fromOffset(200, 24)
            frame.BackgroundTransparency = 1
            frame.BorderSizePixel = 0
            frame.Active = false
            frame.Visible = false
            frame.ZIndex = 1
            frame.Parent = gui
            local healthBox, healthLabel = pill(frame, CONFIG.HealthColor)
            local nameBox, nameLabel = pill(frame, CONFIG.NameColor)
            local distanceBox, distanceLabel = pill(frame, CONFIG.DistanceColor)
            nameLabel.Text = player.Name
            local width = math.ceil(TextService:GetTextSize(player.Name, CONFIG.TextSize, CONFIG.Font, Vector2.new(1000, 30)).X) + 18
            width = math.clamp(width, 65, 190)
            entries[player] = { frame = frame, healthBox = healthBox, healthLabel = healthLabel,
                nameBox = nameBox, nameLabel = nameLabel, nameWidth = width,
                distanceBox = distanceBox, distanceLabel = distanceLabel, lastHealth = nil, lastDistance = nil }
        end
        for _, player in ipairs(Players:GetPlayers()) do addPlayer(player) end
        connections[#connections + 1] = Players.PlayerAdded:Connect(addPlayer)
        connections[#connections + 1] = Players.PlayerRemoving:Connect(removePlayer)

        local layoutElapsed = 0
        local function updateEntry(player, entry, camera, origin, refresh)
            local character = player.Character
            local head = character and character:FindFirstChild("Head")
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            if not head or not head:IsA("BasePart") or not humanoid or humanoid.Health <= 0 or not origin then
                entry.frame.Visible = false
                return
            end
            local meters = math.floor((head.Position - origin).Magnitude * CONFIG.StudToMeter + 0.5)
            if meters > CONFIG.MaxDistanceMeters then entry.frame.Visible = false return end
            local point, visible = camera:WorldToViewportPoint(head.Position + Vector3.new(0, head.Size.Y * 0.5 + 0.65, 0))
            if not visible or point.Z <= 0 then entry.frame.Visible = false return end
            entry.frame.Visible = true
            entry.frame.Position = UDim2.fromOffset(math.floor(point.X + 0.5), math.floor(point.Y + 0.5))
            if not refresh and entry.lastHealth ~= nil then return end

            local health = math.max(0, math.ceil(humanoid.Health))
            if entry.lastHealth ~= health then
                entry.healthLabel.Text = "♥ " .. tostring(health)
                entry.lastHealth = health
            end
            if entry.lastDistance ~= meters then
                entry.distanceLabel.Text = tostring(meters) .. "m"
                entry.lastDistance = meters
            end
            local gap, h = 5, 24
            local x = 0
            entry.healthBox.Visible = CONFIG.ShowHealth
            if CONFIG.ShowHealth then
                local hpWidth = math.max(42, math.ceil(TextService:GetTextSize(entry.healthLabel.Text, CONFIG.TextSize, CONFIG.Font, Vector2.new(1000, 30)).X) + 15)
                entry.healthBox.Position = UDim2.fromOffset(x, 0)
                entry.healthBox.Size = UDim2.fromOffset(hpWidth, h)
                x += hpWidth + gap
            end
            entry.nameBox.Position = UDim2.fromOffset(x, 0)
            entry.nameBox.Size = UDim2.fromOffset(entry.nameWidth, h)
            x += entry.nameWidth
            entry.distanceBox.Visible = CONFIG.ShowDistance
            if CONFIG.ShowDistance then
                x += gap
                local distanceWidth = math.max(35, math.ceil(TextService:GetTextSize(entry.distanceLabel.Text, CONFIG.TextSize, CONFIG.Font, Vector2.new(1000, 30)).X) + 14)
                entry.distanceBox.Position = UDim2.fromOffset(x, 0)
                entry.distanceBox.Size = UDim2.fromOffset(distanceWidth, h)
                x += distanceWidth
            end
            entry.frame.Size = UDim2.fromOffset(x, h)
        end
        connections[#connections + 1] = RunService.RenderStepped:Connect(function(dt)
            local camera = workspace.CurrentCamera
            if not camera then
                for _, entry in pairs(entries) do entry.frame.Visible = false end
                return
            end
            layoutElapsed += dt
            local refresh = layoutElapsed >= 0.15
            if refresh then layoutElapsed = 0 end
            local character = LocalPlayer.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            local origin = root and root:IsA("BasePart") and root.Position or camera.CFrame.Position
            for player, entry in pairs(entries) do
                local ok = pcall(updateEntry, player, entry, camera, origin, refresh)
                if not ok then entry.frame.Visible = false end
            end
        end)
        connections[#connections + 1] = gui.Destroying:Connect(function()
            for _, connection in ipairs(connections) do connection:Disconnect() end
            table.clear(connections)
            table.clear(entries)
        end)

        return gui
    end
    IslandGui.Destroying:Connect(function()
        if activeGui then activeGui:Destroy() activeGui = nil end
    end)
    return function(value)
        if value then
            if not activeGui or not activeGui.Parent then activeGui = createNameTags() end
        elseif activeGui then
            activeGui:Destroy()
            activeGui = nil
        end
    end
end)()

local function addModules(section, list)
    nativeGlass:AddSection(section)
    for _, name in ipairs(list) do
        section:AddToggle({
            Title = name,
            Flag = "mod_" .. name:lower():gsub(" ", "_"),
            Style = "Switch",
            Callback = function(state)
                if name == "Name Tags" then setNameTags(state) end
                IslandNotify(name, state)
            end
        })
    end
end

local Home = Window:CreateHome()
Window:AddCategory("Modules")
local Combat = Window:AddTab("Combat", "sword")
local Movement = Window:AddTab("Movement", "activity")
local PlayerTab = Window:AddTab("Player", "user")
local Visual = Window:AddTab("Visual", "eye")
local TestTab = Window:AddTab("测试", "keyboard")

Window:AddCategory("Misc")
local Settings = Window:AddTab("Settings", "settings")
local MusicTab = Window:AddTab("音乐", "music")
Window:AddCategory("Config")
local Configs = Window:AddTab("Configs", "folder")

addModules(Combat:AddSection({ Title = "Combat", Icon = "sword" }),
    { "Aim Assist", "Anti Bot", "Auto Clicker", "Auto Rod", "Criticals", "Kill Aura", "Sprint Reset", "Trigger Bot", "Velocity" })
addModules(Movement:AddSection({ Title = "Movement", Icon = "activity" }),
    { "Anti Swim", "Auto Walk", "Blink", "Flight", "Inv Move", "Keep Sprint", "Long Jump", "Move Fix", "No Slow", "Speed", "Sprint", "Stasis", "Timer" })
addModules(PlayerTab:AddSection({ Title = "Player", Icon = "user" }),
    { "Auto Head", "Auto Tool", "Backtrack", "Bed Aura", "Chest Stealer", "Eagle", "Fast Mine", "Fast Place", "Inv Manager", "Lag Range", "No Fall", "No Jump Delay", "Scaffold" })
addModules(Visual:AddSection({ Title = "Visual", Icon = "eye" }),
    { "Ambience", "Animations", "Anti Fire", "Bed Plates", "Cape" })
addModules(Visual:AddSection({ Title = "Click GUI", Icon = "layers" }),
    { "Full Bright", "HUD", "Name Tags", "No Hurt Cam", "Player ESP", "Scoreboard" })

local TestSection = TestTab:AddSection({ Title = "测试", Icon = "keyboard" })
nativeGlass:AddSection(TestSection)
local testToggle = TestSection:AddToggle({
    Title = "测试功能",
    Description = "用来测试快捷键和通知",
    Flag = "test_feature",
    Style = "Switch",
    Callback = function(state) IslandNotify("测试功能", state) end,
})

local bindingInfo = TestSection:AddLabel("当前绑定：未设置")

local function reservedKey(key)
    for _, menuKey in ipairs(AnsnState.ToggleKeys or {}) do
        if menuKey == key then return true end
    end
    return false
end

local function setBinding(key)
    bindingKey = key
    AnsnState.Flags.test_feature_key = key and key.Name or ""
    bindingInfo:Set("当前绑定：" .. (key and key.Name or "未设置"))
    ApplyTheme()
end

AnsnState.Flags.test_feature_key = ""
AnsnState.Options.test_feature_key = {
    Set = function(_, name)
        if type(name) ~= "string" then return end
        if name == "" then
            setBinding(nil)
            return
        end
        local okKey, key = pcall(function() return Enum.KeyCode[name] end)
        if okKey and key and key.Value ~= 0 and key ~= Enum.KeyCode.Escape then
            if reservedKey(key) then
                task.defer(function()
                    if not reservedKey(key) then setBinding(key) end
                end)
            else
                setBinding(key)
            end
        end
    end,
    Get = function() return AnsnState.Flags.test_feature_key end,
}

setMenuBinding = function(key, fromConfig)
    if typeof(key) ~= "EnumItem" or key.EnumType ~= Enum.KeyCode or key.Value == 0 or key == Enum.KeyCode.Escape then return false end
    if bindingKey == key then
        if fromConfig then setBinding(nil) else return false end
    end
    menuBindingKey = key
    AnsnState.Flags.menu_key = key.Name
    if menuControl then menuControl:Set(key) else AnsnState:SetMenuKey(key) end
    ApplyTheme()
    return true
end
AnsnState.Options.menu_key = {
    Set = function(_, value)
        local key = value
        if type(value) == "string" then
            local okKey, result = pcall(function() return Enum.KeyCode[value] end)
            if not okKey then return end
            key = result
        end
        setMenuBinding(key, true)
    end,
    Get = function() return menuBindingKey.Name end,
}
setMenuBinding(menuBindingKey, true)

local keybindList
local keybindListToggle
if type(AnsnState.CreateKeybindList) == "function" then
    AnsnState._keybinds = AnsnState._keybinds or {}
    table.insert(AnsnState._keybinds, {
        name = "菜单",
        frame = Window._main,
        key = function() return menuBindingKey end,
        mode = function() return "Menu" end,
        state = function() return Window.Visible == true end,
    })
    table.insert(AnsnState._keybinds, {
        name = "菜单备用",
        frame = Window._main,
        key = function()
            if menuBindingKey ~= Enum.KeyCode.Insert then return Enum.KeyCode.Insert end
            return nil
        end,
        mode = function() return "Menu" end,
        state = function() return Window.Visible == true end,
    })
    table.insert(AnsnState._keybinds, {
        name = "测试功能",
        frame = Window._main,
        key = function() return bindingKey end,
        mode = function() return "Toggle" end,
        state = function() return testToggle:Get() end,
    })
    keybindList = AnsnState:CreateKeybindList({ Margin = 5, OnlyActive = false })
    keybindList.Gui.AnchorPoint = Vector2.new(0, 0)
    keybindList.Gui.Position = UDim2.new(0, 5, 0.465, 0)
    keybindList:SetKey(nil)
    local originalSetVisible = keybindList.SetVisible
    keybindList.SetVisible = function(self, value)
        originalSetVisible(self, value)
        if keybindListToggle and keybindListToggle:Get() ~= self.Visible then
            keybindListToggle:Set(self.Visible, true)
        end
    end
end

local function cancelBinding()
    if not bindingActive then return end
    bindingActive = false
    AnsnState._listening = false
    SyncWidth()
end
cancelButton.Activated:Connect(cancelBinding)
IslandGui:GetPropertyChangedSignal("Enabled"):Connect(function()
    if not IslandGui.Enabled then cancelBinding() end
end)

selectBinding = function(key)
    if not bindingActive then return end
    if key == Enum.KeyCode.Escape then
        cancelBinding()
        return
    end
    if key.Value == 0 then return end
    if bindingTarget == "menu" then
        if not setMenuBinding(key, false) then
            keyboardTitle.Text = "该键已绑定测试功能，请选择其他按键"
            return
        end
        bindingActive = false
        AnsnState._listening = false
        IslandNotify("菜单开关", true, key.Name)
    else
        if reservedKey(key) then
            keyboardTitle.Text = "该键用于菜单，请选择其他按键"
            return
        end
        setBinding(key)
        bindingActive = false
        AnsnState._listening = false
        IslandNotify("测试功能", true, key.Name)
    end
end

local function openBindingKeyboard(target)
    if not IslandGui.Enabled then
        local islandOption = AnsnState.Options and AnsnState.Options.island
        if islandOption and islandOption.Set then islandOption:Set(true) else IslandGui.Enabled = true end
    end
    local focused = UserInputService:GetFocusedTextBox()
    if focused then focused:ReleaseFocus() end
    bindingTarget = target
    local title = target == "menu" and "菜单键：点击岛上按键" or "测试功能：点击岛上按键"
    keyboardTitle.Text = viewportSize().X < 890 and (title .. " · 左右滑动") or title
    keyboardViewport.CanvasPosition = Vector2.zero
    bindingActive = true
    AnsnState._listening = true
    ApplyTheme()
    SyncWidth()
end

TestSection:AddButton({
    Title = "设置快捷键",
    Description = "点击灵动岛上的键盘选择按键",
    Callback = function() openBindingKeyboard("test") end,
})

TestSection:AddButton({
    Title = "清除快捷键",
    Description = "移除测试功能当前的绑定",
    Callback = function()
        setBinding(nil)
        cancelBinding()
    end,
})

local heldKeys = {}
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Keyboard then
        heldKeys[input.KeyCode] = nil
    end
end)
UserInputService.WindowFocusReleased:Connect(function()
    table.clear(heldKeys)
end)
UserInputService.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if heldKeys[input.KeyCode] then return end
    heldKeys[input.KeyCode] = true
    if UserInputService:GetFocusedTextBox() then return end
    if not bindingKey or input.KeyCode ~= bindingKey then return end
    if reservedKey(bindingKey) then return end
    testToggle:Set(not testToggle:Get())
end)

local qrgen = (function()
--- The qrcode library is licensed under the 3-clause BSD license (aka "new BSD")
--- To get in contact with the author, mail to <gundlach@speedata.de>.
---
--- Please report bugs on the [github project page](http://speedata.github.io/luaqrcode/).
-- Copyright (c) 2012-2020, Patrick Gundlach and contributors, see https://github.com/speedata/luaqrcode
-- All rights reserved.
--
-- Redistribution and use in source and binary forms, with or without
-- modification, are permitted provided that the following conditions are met:
--	 * Redistributions of source code must retain the above copyright
--	   notice, this list of conditions and the following disclaimer.
--	 * Redistributions in binary form must reproduce the above copyright
--	   notice, this list of conditions and the following disclaimer in the
--	   documentation and/or other materials provided with the distribution.
--	 * Neither the name of SPEEDATA nor the
--	   names of its contributors may be used to endorse or promote products
--	   derived from this software without specific prior written permission.
--
-- THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
-- ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
-- WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
-- DISCLAIMED. IN NO EVENT SHALL SPEEDATA GMBH BE LIABLE FOR ANY
-- DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
-- (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
-- LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
-- ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
-- (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
-- SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
local max,min=math.max,math.min
local floor,abs=math.floor,math.abs
local byte,sub,rep=string.byte,string.sub,string.rep
local gsub,match,format=string.gsub,string.match,string.format
local concat = table.concat

local xor_lookup = {}
do

	local function slow_xor(a,b)
		local result = 0
		local bitval = 1
		while a > 0 or b > 0 do
			if (a % 2) ~= (b % 2) then
				result = result + bitval
			end
			a = floor(a / 2)
			b = floor(b / 2)
			bitval = bitval * 2
		end
		return result
	end

	for i=0,255 do
		local row = {}
		for j=0,255 do
			row[j] = bit32.bxor(i,j)
		end
		xor_lookup[i] = row
	end
end

local decToHexTable={
	["0"]="0000",["1"]="0001",["2"]="0010",["3"]="0011",
	["4"]="0100",["5"]="0101",["6"]="0110",["7"]="0111",
	["8"]="1000",["9"]="1001",["a"]="1010",["b"]="1011",
	["c"]="1100",["d"]="1101",["e"]="1110",["f"]="1111",
}
local function decToHex(d) return decToHexTable[d] end

local function binary(x,digits)
	local s = format("%x",x)
	s = gsub(s,"(.)",decToHex)
	s = gsub(s,"^0+","")
	return rep("0",digits - #s) .. s
end

local function fill_matrix_position(matrix,bitstr,x,y)
	matrix[x][y] = bitstr == "1" and 2 or -2
end

local function get_mode(str)
	if match(str,"^[0-9]+$") then
		return 1
	elseif match(str,"^[0-9A-Z $%%*./:+-]+$") then
		return 2
	else
		return 4
	end
	assert(false,"never reached")
	return nil
end

local capacity = {
	{  19,   16,   13,    9},{  34,   28,   22,   16},{  55,   44,   34,   26},{  80,   64,   48,   36},
	{ 108,   86,   62,   46},{ 136,  108,   76,   60},{ 156,  124,   88,   66},{ 194,  154,  110,   86},
	{ 232,  182,  132,  100},{ 274,  216,  154,  122},{ 324,  254,  180,  140},{ 370,  290,  206,  158},
	{ 428,  334,  244,  180},{ 461,  365,  261,  197},{ 523,  415,  295,  223},{ 589,  453,  325,  253},
	{ 647,  507,  367,  283},{ 721,  563,  397,  313},{ 795,  627,  445,  341},{ 861,  669,  485,  385},
	{ 932,  714,  512,  406},{1006,  782,  568,  442},{1094,  860,  614,  464},{1174,  914,  664,  514},
	{1276, 1000,  718,  538},{1370, 1062,  754,  596},{1468, 1128,  808,  628},{1531, 1193,  871,  661},
	{1631, 1267,  911,  701},{1735, 1373,  985,  745},{1843, 1455, 1033,  793},{1955, 1541, 1115,  845},
	{2071, 1631, 1171,  901},{2191, 1725, 1231,  961},{2306, 1812, 1286,  986},{2434, 1914, 1354, 1054},
	{2566, 1992, 1426, 1096},{2702, 2102, 1502, 1142},{2812, 2216, 1582, 1222},{2956, 2334, 1666, 1276},
}

local function get_version_eclevel(len,mode,requested_ec_level)
	local local_mode = mode
	if mode == 4 then
		local_mode = 3
	elseif mode == 8 then
		local_mode = 4
	end
	assert( local_mode <= 4 )

	local bits, digits, modebits, c
	local tab = { {10,9,8,8},{12,11,16,10},{14,13,16,12} }
	local minversion = 99
	local maxec_level = requested_ec_level or 1
	local minlv,maxlv = 1, 4
	if requested_ec_level and requested_ec_level >= 1 and requested_ec_level <= 4 then
		minlv = requested_ec_level
		maxlv = requested_ec_level
	end
	for ec_level=minlv,maxlv do
		for version=1,#capacity do
			bits = capacity[version][ec_level] * 8
			bits = bits - 4
			if version < 10 then
				digits = tab[1][local_mode]
			elseif version < 27 then
				digits = tab[2][local_mode]
			elseif version <= 40 then
				digits = tab[3][local_mode]
			end
			modebits = bits - digits
			if local_mode == 1 then
				c = floor(modebits * 3 / 10)
			elseif local_mode == 2 then
				c = floor(modebits * 2 / 11)
			elseif local_mode == 3 then
				c = floor(modebits * 1 / 8)
			else
				c = floor(modebits * 1 / 13)
			end
			if c >= len then
				if version <= minversion then
					minversion = version
					maxec_level = ec_level
				end
				break
			end
		end
	end
	assert(minversion<=40,"Data too long to encode in QR code")
	return minversion, maxec_level
end

local function get_length(str,version,mode)
	local i = mode
	if mode == 4 then
		i = 3
	elseif mode == 8 then
		i = 4
	end
	assert( i <= 4 )
	local tab = { {10,9,8,8},{12,11,16,10},{14,13,16,12} }
	local digits
	if version < 10 then
		digits = tab[1][i]
	elseif version < 27 then
		digits = tab[2][i]
	elseif version <= 40 then
		digits = tab[3][i]
	else
		assert(false, "get_length, version > 40 not supported")
	end
	local len = binary(#str,digits)
	return len
end

local function get_version_eclevel_mode_bistringlength(str,requested_ec_level,mode)
	local local_mode
	if mode then
		assert(false,"not implemented")

		local_mode = mode
	else
		local_mode = get_mode(str)
	end
	local version, ec_level
	version, ec_level = get_version_eclevel(#str,local_mode,requested_ec_level)
	local length_string = get_length(str,version,local_mode)
	return version,ec_level,binary(local_mode,4),local_mode,length_string
end

local asciitbl = {
	    -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
	-1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
	36, -1, -1, -1, 37, 38, -1, -1, -1, -1, 39, 40, -1, 41, 42, 43,
	 0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 44, -1, -1, -1, -1, -1,
	-1, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24,
	25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, -1, -1, -1, -1, -1,
  }

local function encode_string_numeric(str)
	local encodebuffer = {}
	for i = 1, #str, 3 do
		local a = sub(str,i,i+2)

		encodebuffer[#encodebuffer+1]=binary(tonumber(a), #a * 3 + 1)
	end
	return table.concat(encodebuffer)
end

local function encode_string_ascii(str)
	local encodebuffer = {}
	local int
	local b1, b2
	for i = 1, #str, 2 do
		local a = sub(str,i,i+1)
		if #a == 2 then
			b1 = asciitbl[byte(sub(a,1,1))]
			b2 = asciitbl[byte(sub(a,2,2))]
			int = b1 * 45 + b2
			encodebuffer[#encodebuffer+1] = binary(int,11)
		else
			int = asciitbl[byte(a)]
			encodebuffer[#encodebuffer+1] = binary(int,6)
		end
	end
	return table.concat(encodebuffer)
end

local function encode_string_binary(str)
	local encodebuffer = {}
	for i = 1, #str do
		encodebuffer[i] = binary(byte(str,i),8)
	end
	return table.concat(encodebuffer)
end

local function encode_data(str,mode)
	if mode == 1 then
		return encode_string_numeric(str)
	elseif mode == 2 then
		return encode_string_ascii(str)
	elseif mode == 4 then
		return encode_string_binary(str)
	else
		assert(false,"not implemented yet")
	end
end

local function add_pad_data(version,ec_level,data)
	local cpty = capacity[version][ec_level] * 8
	local buffer = {data}
	local buffer_len = #data
	local count_to_pad = min(4,cpty - buffer_len)
	if count_to_pad > 0 then
		buffer[#buffer + 1] = rep("0",count_to_pad)
		buffer_len = buffer_len + count_to_pad
	end
	if buffer_len % 8 ~= 0 then
		local missing = 8 - buffer_len % 8
		buffer[#buffer + 1] = rep("0",missing)
		buffer_len = buffer_len + missing
	end

	local remaining_bytes = (cpty - buffer_len) / 8
	for i=1,remaining_bytes do
		buffer[#buffer + 1] = i % 2 == 1 and "11101100" or "00010001"
	end
	return concat(buffer)
end

local alpha_int = {
	[0] = 1,
	  2,   4,   8,  16,  32,  64, 128,  29,  58, 116, 232, 205, 135,  19,  38,  76,
	152,  45,  90, 180, 117, 234, 201, 143,   3,   6,  12,  24,  48,  96, 192, 157,
	 39,  78, 156,  37,  74, 148,  53, 106, 212, 181, 119, 238, 193, 159,  35,  70,
	140,   5,  10,  20,  40,  80, 160,  93, 186, 105, 210, 185, 111, 222, 161,  95,
	190,  97, 194, 153,  47,  94, 188, 101, 202, 137,  15,  30,  60, 120, 240, 253,
	231, 211, 187, 107, 214, 177, 127, 254, 225, 223, 163,  91, 182, 113, 226, 217,
	175,  67, 134,  17,  34,  68, 136,  13,  26,  52, 104, 208, 189, 103, 206, 129,
	 31,  62, 124, 248, 237, 199, 147,  59, 118, 236, 197, 151,  51, 102, 204, 133,
	 23,  46,  92, 184, 109, 218, 169,  79, 158,  33,  66, 132,  21,  42,  84, 168,
	 77, 154,  41,  82, 164,  85, 170,  73, 146,  57, 114, 228, 213, 183, 115, 230,
	209, 191,  99, 198, 145,  63, 126, 252, 229, 215, 179, 123, 246, 241, 255, 227,
	219, 171,  75, 150,  49,  98, 196, 149,  55, 110, 220, 165,  87, 174,  65, 130,
	 25,  50, 100, 200, 141,   7,  14,  28,  56, 112, 224, 221, 167,  83, 166,  81,
	162,  89, 178, 121, 242, 249, 239, 195, 155,  43,  86, 172,  69, 138,   9,  18,
	 36,  72, 144,  61, 122, 244, 245, 247, 243, 251, 235, 203, 139,  11,  22,  44,
	 88, 176, 125, 250, 233, 207, 131,  27,  54, 108, 216, 173,  71, 142,   0,   0
}

local int_alpha = {
	[0] = 256,
	0,   1,  25,   2,  50,  26, 198,   3, 223,  51, 238,  27, 104, 199,  75,   4,
	100, 224,  14,  52, 141, 239, 129,  28, 193, 105, 248, 200,   8,  76, 113,   5,
	138, 101,  47, 225,  36,  15,  33,  53, 147, 142, 218, 240,  18, 130,  69,  29,
	181, 194, 125, 106,  39, 249, 185, 201, 154,   9, 120,  77, 228, 114, 166,   6,
	191, 139,  98, 102, 221,  48, 253, 226, 152,  37, 179,  16, 145,  34, 136,  54,
	208, 148, 206, 143, 150, 219, 189, 241, 210,  19,  92, 131,  56,  70,  64,  30,
	 66, 182, 163, 195,  72, 126, 110, 107,  58,  40,  84, 250, 133, 186,  61, 202,
	 94, 155, 159,  10,  21, 121,  43,  78, 212, 229, 172, 115, 243, 167,  87,   7,
	112, 192, 247, 140, 128,  99,  13, 103,  74, 222, 237,  49, 197, 254,  24, 227,
	165, 153, 119,  38, 184, 180, 124,  17,  68, 146, 217,  35,  32, 137,  46,  55,
	 63, 209,  91, 149, 188, 207, 205, 144, 135, 151, 178, 220, 252, 190,  97, 242,
	 86, 211, 171,  20,  42,  93, 158, 132,  60,  57,  83,  71, 109,  65, 162,  31,
	 45,  67, 216, 183, 123, 164, 118, 196,  23,  73, 236, 127,  12, 111, 246, 108,
	161,  59,  82,  41, 157,  85, 170, 251,  96, 134, 177, 187, 204,  62,  90, 203,
	 89,  95, 176, 156, 169, 160,  81,  11, 245,  22, 235, 122, 117,  44, 215,  79,
	174, 213, 233, 230, 231, 173, 232, 116, 214, 244, 234, 168,  80,  88, 175
}

local generator_polynomial = {
	 [7] = { 21, 102, 238, 149, 146, 229,  87,   0},
	[10] = { 45,  32,  94,  64,  70, 118,  61,  46,  67, 251,   0 },
	[13] = { 78, 140, 206, 218, 130, 104, 106, 100,  86, 100, 176, 152,  74,   0 },
	[15] = {105,  99,   5, 124, 140, 237,  58,  58,  51,  37, 202,  91,  61, 183,   8,   0},
	[16] = {120, 225, 194, 182, 169, 147, 191,  91,   3,  76, 161, 102, 109, 107, 104, 120,   0},
	[17] = {136, 163, 243,  39, 150,  99,  24, 147, 214, 206, 123, 239,  43,  78, 206, 139,  43,   0},
	[18] = {153,  96,  98,   5, 179, 252, 148, 152, 187,  79, 170, 118,  97, 184,  94, 158, 234, 215,   0},
	[20] = {190, 188, 212, 212, 164, 156, 239,  83, 225, 221, 180, 202, 187,  26, 163,  61,  50,  79,  60,  17,   0},
	[22] = {231, 165, 105, 160, 134, 219,  80,  98, 172,   8,  74, 200,  53, 221, 109,  14, 230,  93, 242, 247, 171, 210,   0},
	[24] = { 21, 227,  96,  87, 232, 117,   0, 111, 218, 228, 226, 192, 152, 169, 180, 159, 126, 251, 117, 211,  48, 135, 121, 229,   0},
	[26] = { 70, 218, 145, 153, 227,  48, 102,  13, 142, 245,  21, 161,  53, 165,  28, 111, 201, 145,  17, 118, 182, 103,   2, 158, 125, 173,   0},
	[28] = {123,   9,  37, 242, 119, 212, 195,  42,  87, 245,  43,  21, 201, 232,  27, 205, 147, 195, 190, 110, 180, 108, 234, 224, 104, 200, 223, 168,   0},
	[30] = {180, 192,  40, 238, 216, 251,  37, 156, 130, 224, 193, 226, 173,  42, 125, 222,  96, 239,  86, 110,  48,  50, 182, 179,  31, 216, 152, 145, 173, 41, 0}}

local function convert_bitstring_to_bytes(data)
	local msg = {}
	for i=1, #data / 8 do
		msg[i] = tonumber(sub(data,(i - 1) * 8 + 1,i * 8),2)
	end
	return msg
end

local function get_generator_polynomial_adjusted(num_ec_codewords,highest_exponent)
	local gp_alpha = {[0]=0}
	for i=0,highest_exponent - num_ec_codewords - 1 do
		gp_alpha[i] = 0
	end
	local gp = generator_polynomial[num_ec_codewords]
	for i=1,num_ec_codewords + 1 do
		gp_alpha[highest_exponent - num_ec_codewords + i - 1] = gp[i]
	end
	return gp_alpha
end

local function calculate_error_correction(data,num_ec_codewords)
	local mp
	if type(data)=="string" then
		mp = convert_bitstring_to_bytes(data)
	elseif type(data)=="table" then
		mp = data
	else
		assert(false,format("Unknown type for data: %s",type(data)))
	end
	local len_message = #mp

	local highest_exponent = len_message + num_ec_codewords - 1
	local gp_alpha
	local mp_int = {}

	for i=1,len_message do
		mp_int[highest_exponent - i + 1] = mp[i]
	end
	for i=1,highest_exponent - len_message do
		mp_int[i] = 0
	end
	mp_int[0] = 0

	while highest_exponent >= num_ec_codewords do
		gp_alpha = get_generator_polynomial_adjusted(num_ec_codewords,highest_exponent)

		local exp = int_alpha[mp_int[highest_exponent]]
		for i=highest_exponent,highest_exponent - num_ec_codewords,-1 do
			if exp ~= 256 then
				gp_alpha[i] = (gp_alpha[i] + exp) % 255
			else
				gp_alpha[i] = 256
			end
		end
		for i=highest_exponent - num_ec_codewords - 1,0,-1 do
			gp_alpha[i] = 256
		end

		for i=highest_exponent,0,-1 do
			mp_int[i] = xor_lookup[alpha_int[gp_alpha[i]]][mp_int[i]]
		end

		for i=highest_exponent,num_ec_codewords,-1 do
			if mp_int[i]==0 then
				highest_exponent=i-1
			else
				break
			end
		end

		if highest_exponent<num_ec_codewords then break end
	end
	local ret = {}

	for i=highest_exponent,0,-1 do
		ret[#ret + 1] = mp_int[i]
	end
	return ret
end

local ecblocks = {
	{{  1,{ 26, 19, 2}                 },   {  1,{26,16, 4}},                  {  1,{26,13, 6}},                  {  1, {26, 9, 8}               }},
	{{  1,{ 44, 34, 4}                 },   {  1,{44,28, 8}},                  {  1,{44,22,11}},                  {  1, {44,16,14}               }},
	{{  1,{ 70, 55, 7}                 },   {  1,{70,44,13}},                  {  2,{35,17, 9}},                  {  2, {35,13,11}               }},
	{{  1,{100, 80,10}                 },   {  2,{50,32, 9}},                  {  2,{50,24,13}},                  {  4, {25, 9, 8}               }},
	{{  1,{134,108,13}                 },   {  2,{67,43,12}},                  {  2,{33,15, 9},  2,{34,16, 9}},   {  2, {33,11,11},  2,{34,12,11}}},
	{{  2,{ 86, 68, 9}                 },   {  4,{43,27, 8}},                  {  4,{43,19,12}},                  {  4, {43,15,14}               }},
	{{  2,{ 98, 78,10}                 },   {  4,{49,31, 9}},                  {  2,{32,14, 9},  4,{33,15, 9}},   {  4, {39,13,13},  1,{40,14,13}}},
	{{  2,{121, 97,12}                 },   {  2,{60,38,11},  2,{61,39,11}},   {  4,{40,18,11},  2,{41,19,11}},   {  4, {40,14,13},  2,{41,15,13}}},
	{{  2,{146,116,15}                 },   {  3,{58,36,11},  2,{59,37,11}},   {  4,{36,16,10},  4,{37,17,10}},   {  4, {36,12,12},  4,{37,13,12}}},
	{{  2,{ 86, 68, 9},  2,{ 87, 69, 9}},   {  4,{69,43,13},  1,{70,44,13}},   {  6,{43,19,12},  2,{44,20,12}},   {  6, {43,15,14},  2,{44,16,14}}},
	{{  4,{101, 81,10}                 },   {  1,{80,50,15},  4,{81,51,15}},   {  4,{50,22,14},  4,{51,23,14}},   {  3, {36,12,12},  8,{37,13,12}}},
	{{  2,{116, 92,12},  2,{117, 93,12}},   {  6,{58,36,11},  2,{59,37,11}},   {  4,{46,20,13},  6,{47,21,13}},   {  7, {42,14,14},  4,{43,15,14}}},
	{{  4,{133,107,13}                 },   {  8,{59,37,11},  1,{60,38,11}},   {  8,{44,20,12},  4,{45,21,12}},   { 12, {33,11,11},  4,{34,12,11}}},
	{{  3,{145,115,15},  1,{146,116,15}},   {  4,{64,40,12},  5,{65,41,12}},   { 11,{36,16,10},  5,{37,17,10}},   { 11, {36,12,12},  5,{37,13,12}}},
	{{  5,{109, 87,11},  1,{110, 88,11}},   {  5,{65,41,12},  5,{66,42,12}},   {  5,{54,24,15},  7,{55,25,15}},   { 11, {36,12,12},  7,{37,13,12}}},
	{{  5,{122, 98,12},  1,{123, 99,12}},   {  7,{73,45,14},  3,{74,46,14}},   { 15,{43,19,12},  2,{44,20,12}},   {  3, {45,15,15}, 13,{46,16,15}}},
	{{  1,{135,107,14},  5,{136,108,14}},   { 10,{74,46,14},  1,{75,47,14}},   {  1,{50,22,14}, 15,{51,23,14}},   {  2, {42,14,14}, 17,{43,15,14}}},
	{{  5,{150,120,15},  1,{151,121,15}},   {  9,{69,43,13},  4,{70,44,13}},   { 17,{50,22,14},  1,{51,23,14}},   {  2, {42,14,14}, 19,{43,15,14}}},
	{{  3,{141,113,14},  4,{142,114,14}},   {  3,{70,44,13}, 11,{71,45,13}},   { 17,{47,21,13},  4,{48,22,13}},   {  9, {39,13,13}, 16,{40,14,13}}},
	{{  3,{135,107,14},  5,{136,108,14}},   {  3,{67,41,13}, 13,{68,42,13}},   { 15,{54,24,15},  5,{55,25,15}},   { 15, {43,15,14}, 10,{44,16,14}}},
	{{  4,{144,116,14},  4,{145,117,14}},   { 17,{68,42,13}},                  { 17,{50,22,14},  6,{51,23,14}},   { 19, {46,16,15},  6,{47,17,15}}},
	{{  2,{139,111,14},  7,{140,112,14}},   { 17,{74,46,14}},                  {  7,{54,24,15}, 16,{55,25,15}},   { 34, {37,13,12}               }},
	{{  4,{151,121,15},  5,{152,122,15}},   {  4,{75,47,14}, 14,{76,48,14}},   { 11,{54,24,15}, 14,{55,25,15}},   { 16, {45,15,15}, 14,{46,16,15}}},
	{{  6,{147,117,15},  4,{148,118,15}},   {  6,{73,45,14}, 14,{74,46,14}},   { 11,{54,24,15}, 16,{55,25,15}},   { 30, {46,16,15},  2,{47,17,15}}},
	{{  8,{132,106,13},  4,{133,107,13}},   {  8,{75,47,14}, 13,{76,48,14}},   {  7,{54,24,15}, 22,{55,25,15}},   { 22, {45,15,15}, 13,{46,16,15}}},
	{{ 10,{142,114,14},  2,{143,115,14}},   { 19,{74,46,14},  4,{75,47,14}},   { 28,{50,22,14},  6,{51,23,14}},   { 33, {46,16,15},  4,{47,17,15}}},
	{{  8,{152,122,15},  4,{153,123,15}},   { 22,{73,45,14},  3,{74,46,14}},   {  8,{53,23,15}, 26,{54,24,15}},   { 12, {45,15,15}, 28,{46,16,15}}},
	{{  3,{147,117,15}, 10,{148,118,15}},   {  3,{73,45,14}, 23,{74,46,14}},   {  4,{54,24,15}, 31,{55,25,15}},   { 11, {45,15,15}, 31,{46,16,15}}},
	{{  7,{146,116,15},  7,{147,117,15}},   { 21,{73,45,14},  7,{74,46,14}},   {  1,{53,23,15}, 37,{54,24,15}},   { 19, {45,15,15}, 26,{46,16,15}}},
	{{  5,{145,115,15}, 10,{146,116,15}},   { 19,{75,47,14}, 10,{76,48,14}},   { 15,{54,24,15}, 25,{55,25,15}},   { 23, {45,15,15}, 25,{46,16,15}}},
	{{ 13,{145,115,15},  3,{146,116,15}},   {  2,{74,46,14}, 29,{75,47,14}},   { 42,{54,24,15},  1,{55,25,15}},   { 23, {45,15,15}, 28,{46,16,15}}},
	{{ 17,{145,115,15}            	 },   { 10,{74,46,14}, 23,{75,47,14}},   { 10,{54,24,15}, 35,{55,25,15}},   { 19, {45,15,15}, 35,{46,16,15}}},
	{{ 17,{145,115,15},  1,{146,116,15}},   { 14,{74,46,14}, 21,{75,47,14}},   { 29,{54,24,15}, 19,{55,25,15}},   { 11, {45,15,15}, 46,{46,16,15}}},
	{{ 13,{145,115,15},  6,{146,116,15}},   { 14,{74,46,14}, 23,{75,47,14}},   { 44,{54,24,15},  7,{55,25,15}},   { 59, {46,16,15},  1,{47,17,15}}},
	{{ 12,{151,121,15},  7,{152,122,15}},   { 12,{75,47,14}, 26,{76,48,14}},   { 39,{54,24,15}, 14,{55,25,15}},   { 22, {45,15,15}, 41,{46,16,15}}},
	{{  6,{151,121,15}, 14,{152,122,15}},   {  6,{75,47,14}, 34,{76,48,14}},   { 46,{54,24,15}, 10,{55,25,15}},   {  2, {45,15,15}, 64,{46,16,15}}},
	{{ 17,{152,122,15},  4,{153,123,15}},   { 29,{74,46,14}, 14,{75,47,14}},   { 49,{54,24,15}, 10,{55,25,15}},   { 24, {45,15,15}, 46,{46,16,15}}},
	{{  4,{152,122,15}, 18,{153,123,15}},   { 13,{74,46,14}, 32,{75,47,14}},   { 48,{54,24,15}, 14,{55,25,15}},   { 42, {45,15,15}, 32,{46,16,15}}},
	{{ 20,{147,117,15},  4,{148,118,15}},   { 40,{75,47,14},  7,{76,48,14}},   { 43,{54,24,15}, 22,{55,25,15}},   { 10, {45,15,15}, 67,{46,16,15}}},
	{{ 19,{148,118,15},  6,{149,119,15}},   { 18,{75,47,14}, 31,{76,48,14}},   { 34,{54,24,15}, 34,{55,25,15}},   { 20, {45,15,15}, 61,{46,16,15}}}
}

local remainder = {0, 7, 7, 7, 7, 7, 0, 0, 0, 0, 0, 0, 0, 3, 3, 3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 4, 4, 3, 3, 3, 3, 3, 3, 3, 0, 0, 0, 0, 0, 0}

local function arrange_codewords_and_calculate_ec(version,ec_level,data)
	if type(data)=="table" then
		local tmp = {}
		for i=1,#data do
			tmp[i] = binary(data[i],8)
		end
		data = concat(tmp)
	end

	local blocks = ecblocks[version][ec_level]
	local size_datablock_bytes, size_ecblock_bytes
	local datablocks = {}
	local final_ecblocks = {}
	local pos = 0
	for i=1,#blocks/2 do
		size_datablock_bytes = blocks[2*i][2]
		size_ecblock_bytes   = blocks[2*i][1] - size_datablock_bytes
		for _=1,blocks[2*i - 1] do
			datablocks[#datablocks + 1] = sub(data, pos * 8 + 1,( pos + size_datablock_bytes)*8)
			local tmp_tab = calculate_error_correction(datablocks[#datablocks],size_ecblock_bytes)
			local tmp_str = {}
			for x=1,#tmp_tab do
				tmp_str[#tmp_str + 1] = binary(tmp_tab[x],8)
			end
			final_ecblocks[#final_ecblocks + 1] = concat(tmp_str)
			pos = pos + size_datablock_bytes
		end
	end

	local arranged_data = {}
	local maxBlockLen = 0
	for i = 1, #datablocks do maxBlockLen = max(maxBlockLen, #datablocks[i]) end
	for p = 1, maxBlockLen, 8 do
		for i = 1, #datablocks do
			arranged_data[#arranged_data + 1] = sub(datablocks[i], p, p + 7)
		end
	end

	maxBlockLen = 0
	for i = 1, #final_ecblocks do maxBlockLen = max(maxBlockLen, #final_ecblocks[i]) end
	for p = 1, maxBlockLen, 8 do
		for i = 1, #final_ecblocks do
			arranged_data[#arranged_data + 1] = sub(final_ecblocks[i], p, p + 7)
		end
	end
	return concat(arranged_data)
end

local function add_position_detection_patterns(tab_x)
	local size = #tab_x

	for i=1,8 do
		for j=1,8 do
			tab_x[i][j] = -2
			tab_x[size - 8 + i][j] = -2
			tab_x[i][size - 8 + j] = -2
		end
	end

	for i=1,7 do

		tab_x[1][i]=2
		tab_x[7][i]=2
		tab_x[i][1]=2
		tab_x[i][7]=2

		tab_x[size][i]=2
		tab_x[size - 6][i]=2
		tab_x[size - i + 1][1]=2
		tab_x[size - i + 1][7]=2

		tab_x[1][size - i + 1]=2
		tab_x[7][size - i + 1]=2
		tab_x[i][size - 6]=2
		tab_x[i][size]=2
	end

	for i=1,3 do
		for j=1,3 do

			tab_x[2+j][i+2]=2

			tab_x[size - j - 1][i+2]=2

			tab_x[2 + j][size - i - 1]=2
		end
	end
end

local function add_timing_pattern(tab_x)
	local line,col=7,9
	for i=col,#tab_x-8 do
		tab_x[i][line] = i%2==0 and -2 or 2
		tab_x[line][i] = i%2==0 and -2 or 2
	end
end

local alignment_pattern = {
	{},{6,18},{6,22},{6,26},{6,30},{6,34},
	{6,22,38},{6,24,42},{6,26,46},{6,28,50},{6,30,54},{6,32,58},{6,34,62},
	{6,26,46,66},{6,26,48,70},{6,26,50,74},{6,30,54,78},{6,30,56,82},{6,30,58,86},{6,34,62,90},
	{6,28,50,72,94},{6,26,50,74,98},{6,30,54,78,102},{6,28,54,80,106},{6,32,58,84,110},{6,30,58,86,114},{6,34,62,90,118},
	{6,26,50,74,98 ,122},{6,30,54,78,102,126},{6,26,52,78,104,130},{6,30,56,82,108,134},{6,34,60,86,112,138},{6,30,58,86,114,142},{6,34,62,90,118,146},
	{6,30,54,78,102,126,150}, {6,24,50,76,102,128,154},{6,28,54,80,106,132,158},{6,32,58,84,110,136,162},{6,26,54,82,110,138,166},{6,30,58,86,114,142,170}
}

local function add_alignment_pattern(tab_x)
	local version = (#tab_x - 17) / 4
	local ap = alignment_pattern[version]
	local pos_x, pos_y
	for x=1,#ap do
		for y=1,#ap do

			if not (x == 1 and y == 1 or x == #ap and y == 1 or x == 1 and y == #ap ) then
				pos_x,pos_y=ap[x]+1,ap[y]+1
				for dy=-2,2 do
					for dx=-2,2 do

						tab_x[pos_x+dx][pos_y+dy]=max(abs(dx),abs(dy))%2==0 and 2 or -2
					end
				end
			end
		end
	end
end

local typeinfo = {
	{ [-1]= "111111111111111", [0] = "111011111000100", "111001011110011", "111110110101010", "111100010011101", "110011000101111", "110001100011000", "110110001000001", "110100101110110" },
	{ [-1]= "111111111111111", [0] = "101010000010010", "101000100100101", "101111001111100", "101101101001011", "100010111111001", "100000011001110", "100111110010111", "100101010100000" },
	{ [-1]= "111111111111111", [0] = "011010101011111", "011000001101000", "011111100110001", "011101000000110", "010010010110100", "010000110000011", "010111011011010", "010101111101101" },
	{ [-1]= "111111111111111", [0] = "001011010001001", "001001110111110", "001110011100111", "001100111010000", "000011101100010", "000001001010101", "000110100001100", "000100000111011" }
}

local function add_typeinfo_to_matrix(matrix,ec_level,mask)
	local ec_mask_type = typeinfo[ec_level][mask]

	local bit

	for i=1,7 do
		bit = sub(ec_mask_type,i,i)
		fill_matrix_position(matrix,bit,9,#matrix - i + 1)
	end
	for i=8,9 do
		bit = sub(ec_mask_type,i,i)
		fill_matrix_position(matrix,bit,9,17-i)
	end
	for i=10,15 do
		bit = sub(ec_mask_type,i,i)
		fill_matrix_position(matrix,bit,9,16 - i)
	end

	for i=1,6 do
		bit = sub(ec_mask_type,i,i)
		fill_matrix_position(matrix,bit,i,9)
	end
	bit = sub(ec_mask_type,7,7)
	fill_matrix_position(matrix,bit,8,9)
	for i=8,15 do
		bit = sub(ec_mask_type,i,i)
		fill_matrix_position(matrix,bit,#matrix - 15 + i,9)
	end
end

local version_information = {
	"001010010011111000", "001111011010000100", "100110010101100100", "110010110010010100",
	"011011111101110100", "010001101110001100", "111000100001101100", "101100000110011100", "000101001001111100",
	"000111101101000010", "101110100010100010", "111010000101010010", "010011001010110010", "011001011001001010",
	"110000010110101010", "100100110001011010", "001101111110111010", "001000110111000110", "100001111000100110",
	"110101011111010110", "011100010000110110", "010110000011001110", "111111001100101110", "101011101011011110",
	"000010100100111110", "101010111001000001", "000011110110100001", "010111010001010001", "111110011110110001",
	"110100001101001001", "011101000010101001", "001001100101011001", "100000101010111001", "100101100011000101",
}

local function add_version_information(matrix,version)
	if version < 7 then return end
	local size = #matrix
	local bitstring = version_information[version - 6]
	local x,y, bit
	local start_x, start_y

	start_x = size - 10
	start_y = 1
	for i=1,#bitstring do
		bit = sub(bitstring,i,i)
		x = start_x + (i - 1) % 3
		y = start_y + floor((i - 1) / 3)
		fill_matrix_position(matrix,bit,x,y)
	end

	start_x = 1
	start_y = size - 10
	for i=1,#bitstring do
		bit = sub(bitstring,i,i)
		x = start_x + floor((i - 1) / 3)
		y = start_y + (i - 1) % 3
		fill_matrix_position(matrix,bit,x,y)
	end
end

local function prepare_matrix_with_mask(version,ec_level,mask)
	local size = version * 4 + 17
	local tab_x = {}

	for i=1,size do
		tab_x[i]={}
		for j=1,size do
			tab_x[i][j] = 0
		end
	end
	add_position_detection_patterns(tab_x)
	add_timing_pattern(tab_x)
	add_version_information(tab_x,version)

	tab_x[9][size - 7] = 2
	add_alignment_pattern(tab_x)
	add_typeinfo_to_matrix(tab_x,ec_level, mask)
	return tab_x
end

local maskFunc={
	[-1]=function(_,_) return false end,
	[0]=function(x,y) return (y+x)%2==0 end,
	function(_,y) return y%2==0 end,
	function(x,_) return x%3==0 end,
	function(x,y) return (y+x)%3==0 end,
	function(x,y) return (y%4-1.5)*(x%6-2.5)>0 end,
	function(x,y) return (y*x)%2+(y*x)%3==0 end,
	function(x,y) return ((y*x)%3+y*x)%2==0 end,
	function(x,y) return ((y*x)%3+y+x)%2==0 end,
}

local function get_pixel_with_mask(mask,x,y,dataBit)
	local invert = maskFunc[mask](x-1,y-1)
	return (dataBit==0)==invert and 1 or -1

end

local function add_data_to_matrix(matrix,data,mask)
	local size = #matrix

	local ptr=1
	local x,y=size,size
	local x_dir,y_dir=-1,-1
	while true do

		if matrix[x][y]==0 then
			matrix[x][y] = get_pixel_with_mask(mask,x,y,byte(data,ptr)-48)
			ptr = ptr + 1
			if ptr > #data or x < 0 then return matrix end
		end

		x = x + x_dir

		if x_dir == 1 then

			y = y + y_dir

			if not matrix[y] then
				x = x - 2
				if x == 7 then x = 6 end
				y = y_dir == -1 and 1 or size
				y_dir = -y_dir
			end
		end

		x_dir = -x_dir
	end
end

local function calculate_penalty(matrix)
	local penalty1, penalty2, penalty3 = 0,0,0
	local size = #matrix

	local number_of_dark_cells = 0

	local last_bit_blank
	local is_blank
	local number_of_consecutive_bits

	for x=1,size do
		number_of_consecutive_bits = 0
		last_bit_blank = nil
		for y = 1,size do
			if matrix[x][y] > 0 then

				number_of_dark_cells = number_of_dark_cells + 1
				is_blank = false
			else
				is_blank = true
			end
			if last_bit_blank == is_blank then
				number_of_consecutive_bits = number_of_consecutive_bits + 1
			else
				if number_of_consecutive_bits >= 5 then
					penalty1 = penalty1 + number_of_consecutive_bits - 2
				end
				number_of_consecutive_bits = 1
			end
			last_bit_blank = is_blank
		end
		if number_of_consecutive_bits >= 5 then
			penalty1 = penalty1 + number_of_consecutive_bits - 2
		end
	end

	for y=1,size do
		number_of_consecutive_bits = 0
		last_bit_blank = nil
		for x = 1,size do
			is_blank = matrix[x][y] < 0
			if last_bit_blank == is_blank then
				number_of_consecutive_bits = number_of_consecutive_bits + 1
			else
				if number_of_consecutive_bits >= 5 then
					penalty1 = penalty1 + number_of_consecutive_bits - 2
				end
				number_of_consecutive_bits = 1
			end
			last_bit_blank = is_blank
		end
		if number_of_consecutive_bits >= 5 then
			penalty1 = penalty1 + number_of_consecutive_bits - 2
		end
	end
	for x=1,size do
		for y=1,size do

			if (y < size - 1) and (x < size - 1) and (
				(matrix[x][y] < 0 and matrix[x+1][y] < 0 and matrix[x][y+1] < 0 and matrix[x+1][y+1] < 0) or
				(matrix[x][y] > 0 and matrix[x+1][y] > 0 and matrix[x][y+1] > 0 and matrix[x+1][y+1] > 0)
			) then penalty2 = penalty2 + 3 end

			if (y + 6 < size and
				matrix[x][y] > 0 and
				matrix[x][y +  1] < 0 and
				matrix[x][y +  2] > 0 and
				matrix[x][y +  3] > 0 and
				matrix[x][y +  4] > 0 and
				matrix[x][y +  5] < 0 and
				matrix[x][y +  6] > 0 and
				((y + 10 < size and
					matrix[x][y +  7] < 0 and
					matrix[x][y +  8] < 0 and
					matrix[x][y +  9] < 0 and
					matrix[x][y + 10] < 0) or
				 (y - 4 >= 1 and
					matrix[x][y -  1] < 0 and
					matrix[x][y -  2] < 0 and
					matrix[x][y -  3] < 0 and
					matrix[x][y -  4] < 0))) then penalty3 = penalty3 + 40 end
			if (x + 6 <= size and
				matrix[x][y] > 0 and
				matrix[x +  1][y] < 0 and
				matrix[x +  2][y] > 0 and
				matrix[x +  3][y] > 0 and
				matrix[x +  4][y] > 0 and
				matrix[x +  5][y] < 0 and
				matrix[x +  6][y] > 0 and
				((x + 10 <= size and
					matrix[x +  7][y] < 0 and
					matrix[x +  8][y] < 0 and
					matrix[x +  9][y] < 0 and
					matrix[x + 10][y] < 0) or
				 (x - 4 >= 1 and
					matrix[x -  1][y] < 0 and
					matrix[x -  2][y] < 0 and
					matrix[x -  3][y] < 0 and
					matrix[x -  4][y] < 0))) then penalty3 = penalty3 + 40 end
		end
	end

	local dark_ratio = number_of_dark_cells / (size * size)
	local penalty4 = floor(abs(dark_ratio * 100 - 50)) * 2
	return penalty1 + penalty2 + penalty3 + penalty4
end

local function get_matrix_and_penalty(version,ec_level,data,mask)
	local tab = prepare_matrix_with_mask(version,ec_level,mask)
	add_data_to_matrix(tab,data,mask)
	local penalty = calculate_penalty(tab)
	return tab, penalty
end

local function get_matrix_with_lowest_penalty(version,ec_level,data)
	local tab, penalty
	local tab_min_penalty, min_penalty

	tab_min_penalty, min_penalty = get_matrix_and_penalty(version,ec_level,data,0)
	for i=1,7 do
		tab, penalty = get_matrix_and_penalty(version,ec_level,data,i)
		if penalty < min_penalty then
			tab_min_penalty = tab
			min_penalty = penalty
		end
	end
	return tab_min_penalty
end

local function qrcode(str,ec_level,mode_enc)
	local arranged_data, version, data_raw, mode, len_bitstring
	version, ec_level, data_raw, mode, len_bitstring = get_version_eclevel_mode_bistringlength(str,ec_level,mode_enc)
	data_raw = data_raw .. len_bitstring
	data_raw = data_raw .. encode_data(str,mode)
	data_raw = add_pad_data(version,ec_level,data_raw)
	arranged_data = arrange_codewords_and_calculate_ec(version,ec_level,data_raw)
	if #arranged_data % 8 ~= 0 then
		return false, format("Arranged data %% 8 != 0: data length = %d, mod 8 = %d",#arranged_data, #arranged_data % 8)
	end
	arranged_data = arranged_data .. rep("0",remainder[version])
	local tab = get_matrix_with_lowest_penalty(version,ec_level,arranged_data)
	return true, tab
end

if false then
	return {
		encode_string_numeric = encode_string_numeric,
		encode_string_ascii = encode_string_ascii,
		encode_string_binary = encode_string_binary,
		encode_data = encode_data,
		add_position_detection_patterns = add_position_detection_patterns,
		add_timing_pattern = add_timing_pattern,
		add_alignment_pattern = add_alignment_pattern,
		fill_matrix_position = fill_matrix_position,
		add_typeinfo_to_matrix = add_typeinfo_to_matrix,
		add_version_information = add_version_information,
		prepare_matrix_with_mask = prepare_matrix_with_mask,
		add_data_to_matrix = add_data_to_matrix,
		qrcode = qrcode,
		binary = binary,
		get_mode = get_mode,
		get_length = get_length,
		add_pad_data = add_pad_data,
		get_generator_polynominal_adjusted = get_generator_polynomial_adjusted,
		get_pixel_with_mask = get_pixel_with_mask,
		get_version_eclevel_mode_bistringlength = get_version_eclevel_mode_bistringlength,
		remainder = remainder,
		arrange_codewords_and_calculate_ec = arrange_codewords_and_calculate_ec,
		calculate_error_correction = calculate_error_correction,
		convert_bitstring_to_bytes = convert_bitstring_to_bytes,
		xor_lookup = xor_lookup,
		calculate_penalty = calculate_penalty,
		get_matrix_and_penalty = get_matrix_and_penalty,
	}
end

return {
	qrcode = qrcode
}
end)()

local function md5(message)
    local shift = {
        7,12,17,22, 7,12,17,22, 7,12,17,22, 7,12,17,22,
        5,9,14,20, 5,9,14,20, 5,9,14,20, 5,9,14,20,
        4,11,16,23, 4,11,16,23, 4,11,16,23, 4,11,16,23,
        6,10,15,21, 6,10,15,21, 6,10,15,21, 6,10,15,21,
    }
    local k = {}
    for i = 1, 64 do k[i] = math.floor(math.abs(math.sin(i)) * 4294967296) end
    local function le(n)
        return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256)
    end
    local length = #message
    message = message .. string.char(128)
    message = message .. string.rep("\0", (56 - (#message % 64)) % 64)
        .. le((length * 8) % 4294967296) .. le(math.floor(length / 536870912))
    local h0, h1, h2, h3 = 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476
    for offset = 1, #message, 64 do
        local words = {}
        for j = 0, 15 do
            local a,b,c,d = message:byte(offset + j*4, offset + j*4 + 3)
            words[j] = a + b*256 + c*65536 + d*16777216
        end
        local a,b,c,d = h0,h1,h2,h3
        for i = 0, 63 do
            local f,g
            if i < 16 then
                f = bit32.bor(bit32.band(b,c), bit32.band(bit32.bnot(b),d))
                g = i
            elseif i < 32 then
                f = bit32.bor(bit32.band(d,b), bit32.band(bit32.bnot(d),c))
                g = (5*i + 1) % 16
            elseif i < 48 then
                f = bit32.bxor(b,c,d)
                g = (3*i + 5) % 16
            else
                f = bit32.bxor(c, bit32.bor(b, bit32.bnot(d)))
                g = (7*i) % 16
            end
            local sum = (a + f + k[i+1] + words[g]) % 4294967296
            a,b,c,d = d, (b + bit32.lrotate(sum, shift[i+1])) % 4294967296, b, c
        end
        h0 = (h0+a) % 4294967296
        h1 = (h1+b) % 4294967296
        h2 = (h2+c) % 4294967296
        h3 = (h3+d) % 4294967296
    end
    local raw = le(h0)..le(h1)..le(h2)..le(h3)
    return (raw:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end


local function setupMusic()
local MusicSection = MusicTab:AddSection({ Title = "酷狗概念版账户", Icon = "user" })
local webActions = {}
local lyricOffset = 0
webActions.lyricSlider = MusicSection:AddSlider({
    Title = "歌词时间微调",
    Description = "正数让歌词提前，负数让歌词延后",
    Min = -5, Max = 5, Increment = 0.1, Default = 0, Suffix = "秒",
    Flag = "lyrics_offset",
    Callback = function(value) lyricOffset = value end,
})
local loginStatus = MusicSection:AddParagraph({
    Title = "登录状态",
    Content = "未登录。点击下方按钮生成二维码。",
})
webActions.loginMessage = "未登录。"
do
    local originalSet = loginStatus.Set
    function loginStatus:Set(title, content)
        webActions.loginMessage = tostring(content or "")
        return originalSet(self, title, content)
    end
end
local kugouSession = nil
local loginGeneration = 0
local deviceId = HttpService:GenerateGUID(false):gsub("-", ""):lower()

local overlay = Instance.new("Frame")
overlay.Name = "KugouLoginOverlay"
overlay.Parent = Island
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = Color3.new(0, 0, 0)
overlay.BackgroundTransparency = 1
overlay.ClipsDescendants = true
overlay.BorderSizePixel = 0
overlay.Active = true
overlay.Visible = false
overlay.ZIndex = 100

local dialog = Instance.new("Frame")
dialog.Parent = overlay
dialog.AnchorPoint = Vector2.new(0.5, 0.5)
dialog.Position = UDim2.fromScale(0.5, 0.5)
dialog.Name = "IslandQRCodeContent"
dialog.Size = UDim2.fromOffset(300, 350)
dialog.BackgroundTransparency = 1
dialog.BorderSizePixel = 0
dialog.ZIndex = 101
local dialogScale = Instance.new("UIScale")
dialogScale.Parent = dialog

local qrTitle = Instance.new("TextLabel")
qrTitle.Parent = dialog
qrTitle.BackgroundTransparency = 1
qrTitle.Position = UDim2.fromOffset(22, 12)
qrTitle.Size = UDim2.new(1, -70, 0, 22)
qrTitle.Font = Enum.Font.BuilderSansBold
qrTitle.TextSize = 14
qrTitle.TextXAlignment = Enum.TextXAlignment.Left
qrTitle.Text = "酷狗概念版"
qrTitle.ZIndex = 102

do
    local caption = reg(Instance.new("TextLabel"), "Sub")
    caption.Name = "QRSubtitle"
    caption.Parent = dialog
    caption.BackgroundTransparency = 1
    caption.Position = UDim2.fromOffset(22, 34)
    caption.Size = UDim2.new(1, -70, 0, 16)
    caption.Font = Enum.Font.BuilderSansMedium
    caption.TextSize = 11
    caption.TextXAlignment = Enum.TextXAlignment.Left
    caption.Text = "扫码登录"
    caption.TextColor3 = curTheme().Sub
    caption.ZIndex = 102
end

local closeQr = Instance.new("TextButton")
closeQr.Name = "IslandQRClose"
closeQr.Parent = dialog
closeQr.Position = UDim2.new(1, -46, 0, 14)
closeQr.Size = UDim2.fromOffset(28, 28)
closeQr.Text = "×"
closeQr.TextSize = 20
closeQr.Font = Enum.Font.BuilderSansMedium
closeQr.BorderSizePixel = 0
closeQr.AutoButtonColor = true
closeQr.ZIndex = 102
round(closeQr, UDim.new(1, 0))

local qrBox = Instance.new("Frame")
qrBox.Name = "IslandQRCode"
qrBox.Parent = dialog
qrBox.AnchorPoint = Vector2.new(0.5, 0)
qrBox.Position = UDim2.new(0.5, 0, 0, 57)
qrBox.Size = UDim2.fromOffset(220, 220)
qrBox.BackgroundColor3 = Color3.new(1, 1, 1)
qrBox.BorderSizePixel = 0
qrBox.ClipsDescendants = true
qrBox.ZIndex = 102
round(qrBox, UDim.new(0, 12))

local qrMessage = Instance.new("TextLabel")
qrMessage.Parent = dialog
qrMessage.BackgroundTransparency = 1
qrMessage.Position = UDim2.fromOffset(20, 283)
qrMessage.Size = UDim2.new(1, -40, 0, 50)
qrMessage.Font = Enum.Font.BuilderSansMedium
qrMessage.TextSize = 12
qrMessage.TextWrapped = true
qrMessage.Text = "请使用酷狗音乐扫描二维码"
qrMessage.ZIndex = 102

local function updateDialogTheme()
    local t = curTheme()
    qrTitle.TextColor3 = t.Text
    qrMessage.TextColor3 = t.Sub
    closeQr.TextColor3 = t.Text
    closeQr.BackgroundColor3 = t.Element or t.Off
    local camera = workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)
    local scaleNode=Island:FindFirstChild("HudUserScale")
    local scale=scaleNode and scaleNode.Scale or 1
    viewport=Vector2.new(viewport.X/scale,viewport.Y/scale)
    local compact=viewport.X<440
    local w,h=compact and 300 or 480,compact and 350 or 244
    dialog.Size=UDim2.fromOffset(w,h)
    dialogScale.Scale=math.min(1,math.max(.1,(viewport.X-20)/w),math.max(.1,(viewport.Y-20)/h))
    qrTitle.Position=UDim2.fromOffset(22,compact and 12 or 20)
    qrTitle.Size=UDim2.new(1,compact and -70 or -260,0,22)
    local subtitle=dialog:FindFirstChild("QRSubtitle")
    if subtitle then subtitle.Position=UDim2.fromOffset(22,compact and 34 or 44);subtitle.Size=UDim2.new(1,compact and -70 or -260,0,16);subtitle.TextColor3=t.Sub end
    closeQr.Position=UDim2.new(1,-46,0,compact and 14 or 12)
    qrBox.Position=compact and UDim2.new(.5,0,0,57) or UDim2.new(1,-112,0,48)
    qrBox.Size=UDim2.fromOffset(compact and 220 or 180,compact and 220 or 180)
    qrMessage.Position=UDim2.fromOffset(20,compact and 283 or 86)
    qrMessage.Size=compact and UDim2.new(1,-40,0,50) or UDim2.fromOffset(220,118)
    qrMessage.TextXAlignment=compact and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
    qrMessage.TextYAlignment=compact and Enum.TextYAlignment.Center or Enum.TextYAlignment.Top
end

if workspace.CurrentCamera then
    workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function() if overlay.Visible then updateDialogTheme() end end)
end

local function clearQr()
    for _, child in ipairs(qrBox:GetChildren()) do if not child:IsA("UICorner") then child:Destroy() end end
end

local function renderQr(text)
    local ok, matrix = qrgen.qrcode(text)
    if not ok or type(matrix) ~= "table" then error("QR encode failed") end
    clearQr()
    local count = #matrix
    local whole = count + 8
    for y = 1, count do
        local x = 1
        while x <= count do
            if matrix[y][x] > 0 then
                local first = x
                repeat x += 1 until x > count or matrix[y][x] <= 0
                local pixels = Instance.new("Frame")
                pixels.BackgroundColor3 = Color3.new(0, 0, 0)
                pixels.BorderSizePixel = 0
                pixels.Position = UDim2.fromScale((first + 3) / whole, (y + 3) / whole)
                pixels.Size = UDim2.fromScale((x - first) / whole, 1 / whole)
                pixels.ZIndex = 103
                pixels.Parent = qrBox
            else
                x += 1
            end
        end
    end
end

local function signedRequest(path, extra)
    if type(request) ~= "function" then error("HTTP request unavailable") end
    local timestamp = os.time()
    local params = {
        dfid = "-", mid = deviceId, uuid = "-", appid = 3116,
        clientver = 11440, clienttime = timestamp,
    }
    for key, value in pairs(extra) do params[key] = value end
    local pairsForSign = {}
    for key, value in pairs(params) do table.insert(pairsForSign, key .. "=" .. tostring(value)) end
    table.sort(pairsForSign)
    local salt = "NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt"
    params.signature = md5(salt .. table.concat(pairsForSign) .. salt)
    local query = {}
    for key, value in pairs(params) do
        table.insert(query, HttpService:UrlEncode(key) .. "=" .. HttpService:UrlEncode(tostring(value)))
    end
    local result = request({
        Url = "https://login-user.kugou.com" .. path .. "?" .. table.concat(query, "&"),
        Method = "GET",
        Headers = {
            ["User-Agent"] = "Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi",
            ["dfid"] = "-", ["mid"] = deviceId, ["clienttime"] = tostring(timestamp),
        },
    })
    local statusCode = type(result) == "table" and tonumber(result.StatusCode)
    if not statusCode or statusCode < 200 or statusCode >= 300 then
        error("HTTP request failed")
    end
    local decoded = HttpService:JSONDecode(result.Body)
    if type(decoded) ~= "table" or decoded.status ~= 1 or type(decoded.data) ~= "table" then
        error("Kugou rejected request")
    end
    return decoded.data
end

local function endQr()
    loginGeneration += 1
    overlay.Visible = false
    AnsnState.IslandQRActive=false
    clearQr()
    if SyncWidth then SyncWidth() end
end
closeQr.Activated:Connect(function()
    endQr()
    if not kugouSession then loginStatus:Set("登录状态", "已取消扫码登录。") end
end)
IslandGui:GetPropertyChangedSignal("Enabled"):Connect(function()
    if not IslandGui.Enabled and overlay.Visible then
        endQr()
        if not kugouSession then loginStatus:Set("登录状态", "灵动岛已关闭，扫码已取消。") end
    end
end)

local SoundService = game:GetService("SoundService")
local favoritesGeneration = 0
local playGeneration = 0
local currentSound = nil
local currentAudioFile = nil
local currentCoverFile = nil
local currentPlaylist = nil
local currentTrackIndex = nil
local currentTrack = nil
local playQueue = {}
local playMode = "顺序播放"
local browseTracks = {}
local browseSource = "favorites"
local selectedBrowseIndex = nil
local selectedQueueIndex = nil
local browsePicker, queuePicker, musicStatus, searchBox
local refreshQueueUI, refreshBrowseUI, refreshFavoriteHeart
local onTrackEnded
-- One bounded next-track cache, scoped to the in-memory login session.
local audioFast = {entry=nil}
local favoriteIndex = {}
local favoriteComplete = false
local favoriteIndexGeneration = 0
local favoriteScanRunning = false
local favoriteLookupPending = false
local favoriteBusy = false
local favoriteListId = nil
local favoriteGlobalId = nil
local favoritePage = 1
local favoritePageSize = 50
local favoriteHasNext = false

local songStatus = Instance.new("TextLabel")
songStatus.Text = "请选择或搜索歌曲。"

local function stopAudio()
    playGeneration += 1
    audioFast.entry = nil
    audioFast.reschedule = false
    AnsnState:SetMusicLoading(false)
    playerExpanded = false
    currentPlaylist = nil
    currentTrackIndex = nil
    currentTrack = nil
    playerCover.Image = ""
    playerCoverFallback.Visible = true
    miniCover.Image = ""; miniCover.Visible = false; playerMini.TextTransparency = 0
    if currentCoverFile and type(delfile) == "function" then pcall(delfile, currentCoverFile) end
    currentCoverFile = nil
    lyricsActive = false
    LyricLabel.Text = ""
    SyncWidth()
    if currentSound then
        currentSound:Stop()
        currentSound:Destroy()
        currentSound = nil
    end
    if currentAudioFile and type(delfile) == "function" then
        pcall(delfile, currentAudioFile)
    end
    currentAudioFile = nil
end

local function callKugou(path, method, extra, body, router, deviceFingerprint, baseUrl)
    if not kugouSession then error("not logged in") end
    if type(request) ~= "function" then error("HTTP unavailable") end
    local ts = os.time()
    local params = {
        dfid = deviceFingerprint or "-", mid = deviceId, uuid = "-", appid = 3116,
        clientver = 11440, clienttime = ts,
        token = kugouSession.token, userid = kugouSession.userid,
    }
    for k, v in pairs(extra or {}) do params[k] = v end
    local bodyText = body and HttpService:JSONEncode(body) or ""
    local parts = {}
    for k, v in pairs(params) do table.insert(parts, k .. "=" .. tostring(v)) end
    table.sort(parts)
    local salt = "LnT6xpN3khm36zse0QzvmgTZ3waWdRSA"
    params.signature = md5(salt .. table.concat(parts) .. bodyText .. salt)
    local query = {}
    for k, v in pairs(params) do
        table.insert(query, HttpService:UrlEncode(k) .. "=" .. HttpService:UrlEncode(tostring(v)))
    end
    local args = {
        Url = (baseUrl or "https://gateway.kugou.com") .. path .. "?" .. table.concat(query, "&"),
        Method = method,
        Headers = {
            ["User-Agent"] = "Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi",
            ["dfid"] = tostring(params.dfid), ["mid"] = deviceId,
            ["clienttime"] = tostring(ts), ["x-router"] = router,
        },
    }
    if body then
        args.Body = bodyText
        args.Headers["Content-Type"] = "application/json"
    end
    local response = request(args)
    local httpStatus = type(response) == "table" and tonumber(response.StatusCode)
    if not httpStatus or httpStatus < 200 or httpStatus >= 300 or type(response.Body) ~= "string" then
        error("request failed")
    end
    local decoded = HttpService:JSONDecode(response.Body)
    if type(decoded) ~= "table" then error("invalid response") end
    return decoded
end

-- VIP expiration comes only from a successful authenticated response; unavailable data is never guessed.
webActions.vipStatus="未登录"
webActions.vipGeneration=0
function webActions.refreshVip()
    webActions.vipGeneration+=1
    local generation=webActions.vipGeneration
    local session=kugouSession
    if not session then webActions.vipStatus="请先登录酷狗概念版。" return end
    webActions.vipStatus="正在读取会员信息…"
    local uid=tonumber(session.userid)
    if not uid or uid<=0 then webActions.vipStatus="会员信息读取失败：账号 ID 无效。" return end
    local ok,res=pcall(callKugou,"/v2/batch_union_vipinfo","POST",{}, {useridlist={uid},get_type=2,busi_type="concept",clientappid="3116",kugouid=tostring(session.userid),clienttoken=session.token},nil,nil,"https://kugouvip.kugou.com")
    if session~=kugouSession or generation~=webActions.vipGeneration then return end
    if not ok or type(res)~="table" or tonumber(res.status)~=1 or type(res.data)~="table" then
        ok,res=pcall(callKugou,"/v1/get_union_vip","GET",{busi_type="concept"},nil,nil,nil,"https://kugouvip.kugou.com")
        if session~=kugouSession or generation~=webActions.vipGeneration then return end
    end
    if not ok or type(res)~="table" or tonumber(res.status)~=1 or type(res.data)~="table" then webActions.vipStatus="会员信息读取失败，请在酷狗查看。" return end
    local best,bestDisplay,bestProduct,foundActive=nil,nil,nil,false
    local seen={}
    local function walk(node,depth)
        if type(node)~="table" or depth>7 or seen[node] then return end
        seen[node]=true
        local owner=node.userid or node.user_id
        if owner and tostring(owner)~=tostring(session.userid) then return end
        local active=tonumber(node.is_vip)==1
        if active and (node.busi_type==nil or node.busi_type=="concept") then
            foundActive=true
            local raw=node.vip_end_time or node.end_time or node.expire_time
            local timestamp=tonumber(raw)
            if timestamp and timestamp>1e12 then timestamp=math.floor(timestamp/1000) end
            if not timestamp and type(raw)=="string" then
                local y,mo,d,h,mi,se=raw:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)%s+(%d%d):(%d%d):(%d%d)")
                if y then local good,dt=pcall(function() return DateTime.fromUniversalTime(tonumber(y),tonumber(mo),tonumber(d),tonumber(h),tonumber(mi),tonumber(se)).UnixTimestamp-28800 end);if good then timestamp=dt end end
            end
            if timestamp and (not best or timestamp>best) then best=timestamp;bestDisplay=type(raw)=="string" and raw:find("-",1,true) and raw or nil;bestProduct=tostring(node.product_type or "会员") end
        end
        for _,value in pairs(node) do if type(value)=="table" then walk(value,depth+1) end end
    end
    walk(res.data,0)
    if best then
        local remaining=math.max(0,math.floor(best-os.time()))
        local date=bestDisplay or os.date("!%Y-%m-%d %H:%M",best+28800)
        webActions.vipStatus=remaining>0 and ("可读取的 "..bestProduct.." 剩余 "..math.floor(remaining/86400).." 天 "..math.floor(remaining%86400/3600).." 小时 · 到期 "..date.."（北京时间，可能不含全部权益）") or ("可读取的 "..bestProduct.." 已到期 · "..date.."（北京时间，可能不含全部权益）")
    elseif foundActive then webActions.vipStatus="会员已开通，但接口未返回可识别的到期时间。"
    elseif tonumber(res.data.is_vip)==0 then webActions.vipStatus="接口未显示有效会员，具体权益请以酷狗为准。"
    else webActions.vipStatus="会员到期信息暂不可用，请在酷狗查看。" end
end

local function findFavorite(info)
    if type(info) ~= "table" then return nil end
    local preferred, fallback
    for _, entry in ipairs(info) do
        if type(entry) == "table" then
            local name = tostring(entry.name or entry.listname or entry.list_name or "")
            if name == "我喜欢" or name == "我喜欢的音乐" then preferred = entry end
            if tonumber(entry.is_def) == 1 then fallback = fallback or entry end
        end
    end
    local entry = preferred or fallback
    if not entry then return nil end
    return entry.listid or entry.list_id or entry.list_create_listid,
        entry.global_collection_id or entry.globalCollectionId
end

local function getFavoriteId()
    local account = kugouSession
    local response = callKugou("/v7/get_all_list", "POST", { plat = 1 }, {
        userid = account.userid, token = account.token, total_ver = 979,
        type = 2, page = 1, pagesize = 100,
    }, "cloudlist.service.kugou.com")
    if tonumber(response.status) ~= 1 or type(response.data) ~= "table" then error("playlist unavailable") end
    local id, globalId = findFavorite(response.data.info or response.data.list or response.data.lists)
    if not id or tostring(id) == "" then error("favorites not found") end
    return id, globalId
end

local function trackIdentityKeys(track)
    local keys = {}
    local hash = track and (track.hash or track.filehash or track.FileHash)
    if type(hash) == "string" and #hash == 32 and not hash:find("[^a-fA-F0-9]") then
        table.insert(keys, "h:" .. hash:lower())
    end
    local mix = track and (track.mixsongid or track.album_audio_id or track.add_mixsongid or track.MixSongID)
    if mix and tostring(mix) ~= "" and tostring(mix) ~= "0" then table.insert(keys, "m:" .. tostring(mix)) end
    return keys
end

local function favoriteEntry(track)
    for _, key in ipairs(trackIdentityKeys(track)) do
        if favoriteIndex[key] then return favoriteIndex[key] end
    end
    return nil
end

local function indexFavorite(map, track)
    for _, key in ipairs(trackIdentityKeys(track)) do map[key] = track end
end

local function favoriteState(track)
    if not track then return nil end
    if favoriteEntry(track) then return true end
    if favoriteComplete then return false end
    return nil
end

refreshFavoriteHeart = function()
    local state = favoriteState(currentTrack)
    playerHeart:SetAttribute("FavoriteState", state == true and "yes" or (state == false and "no" or "unknown"))
    playerHeart.Text = state == true and "♥" or "♡"
    playerHeart.TextColor3 = state == true and Color3.fromRGB(238, 65, 80) or curTheme().Sub
end

local function scanFavorites()
    if not kugouSession or not favoriteListId then return end
    favoriteIndexGeneration += 1
    local generation, session, listId, gid = favoriteIndexGeneration, kugouSession, favoriteListId, favoriteGlobalId
    favoriteScanRunning = true
    favoriteComplete = false
    refreshFavoriteHeart()
    task.spawn(function()
        local collected = {}
        local complete = false
        for page = 1, 100 do
            local ok, result = pcall(function()
                if type(gid) == "string" and gid ~= "" then
                    local data = callKugou("/pubsongs/v2/get_other_list_file_nofilt", "GET", {
                        area_code = 1, begin_idx = (page - 1) * favoritePageSize,
                        plat = 1, type = 1, mode = 1, personal_switch = 1,
                        extend_fields = "abtags,hot_cmt,popularization", pagesize = favoritePageSize,
                        global_collection_id = gid,
                    }, nil, nil)
                    if tonumber(data.status) == 1 and type(data.data) == "table" then return data.data end
                end
                local data = callKugou("/v4/get_list_all_file_v3", "POST", {}, {
                    listid = listId, userid = session.userid, type = 0, page = page,
                    pagesize = favoritePageSize, area_code = 1, allplatform = 1,
                    show_cover = 1, token = session.token,
                }, "cloudlist.service.kugou.com")
                if tonumber(data.status) == 1 and type(data.data) == "table" then return data.data end
                error("favorites unavailable")
            end)
            if generation ~= favoriteIndexGeneration or session ~= kugouSession then return end
            local rows = ok and type(result) == "table" and (result.info or result.songs or result.list or result.lists)
            if type(rows) ~= "table" then break end
            for _, track in ipairs(rows) do if type(track) == "table" then indexFavorite(collected, track) end end
            local total = tonumber(result.count or result.total)
            if #rows < favoritePageSize or (total and total > 0 and page * favoritePageSize >= total) then
                complete = true
                break
            end
            task.wait(0.15)
        end
        if generation ~= favoriteIndexGeneration or session ~= kugouSession then return end
        for key, track in pairs(collected) do favoriteIndex[key] = track end
        if complete then favoriteIndex = collected end
        favoriteComplete = complete
        favoriteScanRunning = false
        refreshFavoriteHeart()
    end)
end

local function ensureFavoriteLookup()
    if favoriteComplete or favoriteScanRunning or favoriteLookupPending or not kugouSession then return end
    if favoriteListId then scanFavorites() return end
    favoriteLookupPending = true
    local session = kugouSession
    task.spawn(function()
        local ok, id, globalId = pcall(getFavoriteId)
        favoriteLookupPending = false
        if session ~= kugouSession then return end
        if ok and id then
            favoriteListId, favoriteGlobalId = id, globalId
            scanFavorites()
        end
    end)
end

local function resolveAudioUrl(track)
    local hash = tostring(track.hash or track.filehash or track.FileHash or ""):lower()
    if #hash ~= 32 or hash:find("[^0-9a-f]") then
        return nil, "歌曲信息缺少有效的音频标识，请刷新列表后重试。"
    end
    local account = kugouSession
    local fingerprint = account.dfid or deviceId:sub(1, 24)
    local app = 3116
    local playKey = md5(hash .. "185672dd44712f60bb1736df5a377e82" .. app .. deviceId .. tostring(account.userid))
    local okResponse, response = pcall(callKugou, "/v5/url", "GET", {
        key = playKey, album_id = tonumber(track.album_id or track.albumid) or 0,
        area_code = 1, hash = hash, ssa_flag = "is_fromtrack", version = 11430,
        page_id = 967177915, quality = 128,
        album_audio_id = tonumber(track.album_audio_id or track.mixsongid or track.add_mixsongid) or 0,
        behavior = "play", pid = 411, cmd = 26, pidversion = 3001, IsFreePart = 0,
        ppage_id = "356753938,823673182,967485191", cdnBackup = 1, module = "", clientver = 11430,
    }, nil, "trackercdn.kugou.com", fingerprint)
    if not okResponse or type(response) ~= "table" then
        return nil, "播放地址接口请求失败，请检查网络后重试。"
    end
    local code
    for _, field in ipairs({"error_code", "errcode", "err_code", "code"}) do
        local value = tonumber(response[field])
        if value and value ~= 0 then code = value break end
    end
    local status = tonumber(response.status)
    if status ~= 1 then
        local requiresVerification = code == 20028
        for _, field in ipairs({"error_msg", "error", "msg", "message"}) do
            if type(response[field]) == "string" and response[field]:find("验证", 1, true) then
                requiresVerification = true
            end
        end
        if requiresVerification then
            return nil, "酷狗播放接口要求验证" .. (code and ("（" .. code .. "）") or "") .. "。"
        end
        if code == 20017 or code == 20018 then
            return nil, "酷狗登录状态可能已过期（" .. code .. "），请重新扫码。"
        end
        if status == 2 and type(response.fail_process) == "table" then
            for _, reason in ipairs(response.fail_process) do
                if reason == "buy" then
                    return nil, "酷狗提示此曲可能需要购买或会员（状态 2），请在酷狗确认。"
                end
            end
        end
        local details = status and ("状态 " .. status) or "状态未知"
        if code then details ..= "，代码 " .. code end
        return nil, "酷狗未返回播放地址（" .. details .. "）。"
    end
    local data = type(response.data) == "table" and response.data or response
    if type(data[1]) == "table" then data = data[1] end
    local secureUrls, insecureUrls, seenSecure, seenInsecure = {}, {}, {}, {}
    local function collect(value)
        if type(value) == "table" then
            for i = 1, math.min(#value, 4) do collect(value[i]) end
        elseif type(value) == "string" and #value <= 8192 then
            local secure
            if value:match("^https://") then
                secure = value
            elseif value:match("^http://") then
                secure = "https://" .. value:sub(8)
                if not seenInsecure[value] and #insecureUrls < 4 then
                    seenInsecure[value] = true
                    table.insert(insecureUrls, value)
                end
            end
            if secure and not seenSecure[secure] and #secureUrls < 4 then
                seenSecure[secure] = true
                table.insert(secureUrls, secure)
            end
        end
    end
    collect(data.url)
    collect(data.play_url)
    collect(data.backupUrl)
    collect(data.backup_url)
    if data ~= response then
        collect(response.url)
        collect(response.play_url)
        collect(response.backupUrl)
        collect(response.backup_url)
    end
    if #secureUrls == 0 then
        return nil, "酷狗返回成功，但没有提供受支持的播放地址。"
    end
    return secureUrls, nil, insecureUrls
end

--[[
zzlib.luau, modified for embedding and output limits.
Copyright (c) 2016-2024 Francois Galea; Copyright (c) 2024 xhayper.
Source: https://github.com/Khaomi/zzlib.luau
DO WHAT THE **** YOU WANT TO PUBLIC LICENSE
                    Version 2, December 2004

 Copyright (C) 2004 Sam Hocevar <sam@hocevar.net>

 Everyone is permitted to copy and distribute verbatim or modified
 copies of this license document, and changing it is allowed as long
 as the name is changed.

            DO WHAT THE **** YOU WANT TO PUBLIC LICENSE
   TERMS AND CONDITIONS FOR COPYING, DISTRIBUTION AND MODIFICATION

  0. You just DO WHAT THE **** YOU WANT TO.
]]
local function makeKrcInflater()
local infl = (function()














local inflate = {}

local band, bnot, bxor, lshift, rshift = bit32.band, bit32.bnot, bit32.bxor, bit32.lshift, bit32.rshift

type BitStreamImpl = {
	__index: BitStreamImpl,

	flushb: (self: BitStream, n: number) -> (),
	next_byte: (self: BitStream) -> number,
	peekb: (self: BitStream, n: number) -> number,
	getb: (self: BitStream, n: number) -> number,
	getv: (self: BitStream, hufftable: HuffTable, n: number) -> number,
}

type BitStreamProto = {
	buf: string,
	len: number,
	pos: number,
	b: number,
	n: number,
}

type BitStream = typeof(setmetatable({} :: BitStreamProto, {} :: BitStreamImpl))
type HuffTable = { [number]: number }

function inflate.bitstream_init(data: string): BitStream
	local bs = {} :: BitStreamImpl
	bs.__index = bs


	function bs.flushb(self: BitStream, n: number)
		self.n = self.n - n
		self.b = rshift(self.b, n)
	end

	function bs.next_byte(self: BitStream): number
		self.pos += 1
		return self.buf:byte(self.pos - 1)
	end

	function bs.peekb(self: BitStream, n: number): number
		while self.n < n do
			self.b += lshift(self:next_byte(), self.n)
			self.n += 8
		end
		return band(self.b, lshift(1, n) - 1)
	end

	function bs.getb(self: BitStream, n: number): number
		local ret = self:peekb(n)
		self.n -= n
		self.b = rshift(self.b, n)
		return ret
	end

	function bs.getv(self: BitStream, hufftable: HuffTable, n: number): number
		local e = hufftable[self:peekb(n)]
		local len = band(e, 15)
		local ret = rshift(e, 4)
		self.n -= len
		self.b = rshift(self.b, len)
		return ret
	end

	return setmetatable(
		{
			buf = data,
			len = data:len(),
			pos = 1,
			b = 0,
			n = 0,
		} :: BitStreamProto,
		bs :: BitStreamImpl
	)
end

local function hufftable_create(depths: { [number]: number }): (HuffTable, number)
	local nvalues = #depths
	local nbits = 1
	local bl_count = {}
	local next_code = {}
	for i = 1, nvalues do
		local d = depths[i]
		if d > nbits then
			nbits = d
		end
		bl_count[d] = (bl_count[d] or 0) + 1
	end
	local table = {}
	local code = 0
	bl_count[0] = 0
	for i = 1, nbits do
		code = (code + (bl_count[i - 1] or 0)) * 2
		next_code[i] = code
	end
	for i = 1, nvalues do
		local len = depths[i] or 0
		if len > 0 then
			local e = (i - 1) * 16 + len
			local code = next_code[len]
			local rcode = 0
			for j = 1, len do
				rcode += lshift(band(1, rshift(code, j - 1)), len - j)
			end
			for j = 0, 2 ^ nbits - 1, 2 ^ len do
				table[j + rcode] = e
			end
			next_code[len] += 1
		end
	end
	return table, nbits
end

local function block_loop(
	out: { number },
	bs: BitStream,
	nlit: number,
	ndist: number,
	littable: HuffTable,
	disttable: HuffTable
)
	local lit
	repeat
		lit = bs:getv(littable, nlit)
		if lit < 256 then
			if #out >= 262144 then error("inflate limit") end
			table.insert(out, lit)
		elseif lit > 256 then
			local nbits = 0
			local size = 3
			local dist = 1
			if lit < 265 then
				size += lit - 257
			elseif lit < 285 then
				nbits = rshift(lit - 261, 2)
				size += lshift(band(lit - 261, 3) + 4, nbits)
			else
				size = 258
			end
			if nbits > 0 then
				size += bs:getb(nbits)
			end
			local v = bs:getv(disttable, ndist)
			if v < 4 then
				dist += v
			else
				nbits = rshift(v - 2, 1)
				dist += lshift(band(v, 1) + 2, nbits)
				dist += bs:getb(nbits)
			end
			local p = #out - dist + 1
			if p < 1 or #out + size > 262144 then error("inflate limit") end
			while size > 0 do
				table.insert(out, out[p])
				p += 1
				size = size - 1
			end
		end
	until lit == 256
end

local function block_dynamic(out: { number }, bs: BitStream)
	local order = { 17, 18, 19, 1, 9, 8, 10, 7, 11, 6, 12, 5, 13, 4, 14, 3, 15, 2, 16 }
	local hlit = 257 + bs:getb(5)
	local hdist = 1 + bs:getb(5)
	local hclen = 4 + bs:getb(4)
	local depths = {}
	for i = 1, hclen do
		local v = bs:getb(3)
		depths[order[i]] = v
	end
	for i = hclen + 1, 19 do
		depths[order[i]] = 0
	end
	local lengthtable, nlen = hufftable_create(depths)
	local i = 1
	while i <= hlit + hdist do
		local v = bs:getv(lengthtable, nlen)
		if v < 16 then
			depths[i] = v
			i += 1
		elseif v < 19 then
			local nbt = { 2, 3, 7 }
			local nb = nbt[v - 15]
			local c = 0
			local n = 3 + bs:getb(nb)
			if v == 16 then
				c = depths[i - 1]
			elseif v == 18 then
				n += 8
			end
			for _ = 1, n do
				depths[i] = c
				i += 1
			end
		else
			error(`wrong entry in depth table for literal/length alphabet: {v}`)
		end
	end
	local litdepths = {}
	for i = 1, hlit do
		table.insert(litdepths, depths[i])
	end
	local littable, nlit = hufftable_create(litdepths)
	local distdepths = {}
	for i = hlit + 1, #depths do
		table.insert(distdepths, depths[i])
	end
	local disttable, ndist = hufftable_create(distdepths)
	block_loop(out, bs, nlit, ndist, littable, disttable)
end

local function block_static(out: { number }, bs: BitStream)
	local cnt = { 144, 112, 24, 8 }
	local dpt = { 8, 9, 7, 8 }
	local depths = {}
	for i = 1, 4 do
		local d = dpt[i]
		for _ = 1, cnt[i] do
			table.insert(depths, d)
		end
	end
	local littable, nlit = hufftable_create(depths)
	depths = {}
	for i = 1, 32 do
		depths[i] = 5
	end
	local disttable, ndist = hufftable_create(depths)
	block_loop(out, bs, nlit, ndist, littable, disttable)
end

local function block_uncompressed(out: { number }, bs: BitStream)
	bs:flushb(band(bs.n, 7))
	local len = bs:getb(16)
	if bs.n > 0 then
		error("Unexpected.. should be zero remaining bits in buffer.")
	end
	local nlen = bs:getb(16)
	if bxor(len, nlen) ~= 65535 then
		error("LEN and NLEN don't match")
	end
	if #out + len > 262144 then error("inflate limit") end
	for _ = 1, len do
		table.insert(out, bs:next_byte())
	end
end

function inflate.main(bs: BitStream): { number }
	local last, type
	local output = {}
	repeat
		last = bs:getb(1)
		type = bs:getb(2)
		if type == 0 then
			block_uncompressed(output, bs)
		elseif type == 1 then
			block_static(output, bs)
		elseif type == 2 then
			block_dynamic(output, bs)
		else
			error("unsupported block type")
		end
	until last == 1
	bs:flushb(band(bs.n, 7))
	return output
end

local crc32_table
function inflate.crc32(s: string, crc: number?): number
	if not crc32_table then
		crc32_table = {}
		for i = 0, 255 do
			local r = i
			for _ = 1, 8 do
				r = bxor(rshift(r, 1), band(0xedb88320, bnot(band(r, 1) - 1)))
			end
			crc32_table[i] = r
		end
	end
	local new_crc = bnot(crc or 0)
	for i = 1, #s do
		local c = s:byte(i)
		new_crc = bxor(crc32_table[bxor(c, band(new_crc, 0xff))], rshift(new_crc, 8))
	end
	new_crc = bnot(new_crc)
	if new_crc < 0 then

		new_crc += 4294967296
	end
	return new_crc
end

return inflate
end)()

















local band, rshift = bit32.band, bit32.rshift

local zzlib = {}

local function arraytostr(array: { number }): string
	local tmp = {}
	local size = #array
	local pos = 1
	local imax = 1
	while size > 0 do
		local bsize = size >= 2048 and 2048 or size
		local s = string.char(table.unpack(array, pos, pos + bsize - 1))
		pos += bsize
		size -= bsize
		local i = 1
		while tmp[i] do
			s = tmp[i] .. s
			tmp[i] = nil
			i += 1
		end
		if i > imax then
			imax = i
		end
		tmp[i] = s
	end
	local str = ""
	for i = 1, imax do
		if tmp[i] then
			str = tmp[i] .. str
		end
	end
	return str
end

local function inflate_gzip(bs): string
	local id1, id2, cm, flg = bs.buf:byte(1, 4)
	if id1 ~= 31 or id2 ~= 139 then
		error("invalid gzip header")
	end
	if cm ~= 8 then
		error("only deflate format is supported")
	end
	bs.pos = 11
	if band(flg, 4) ~= 0 then
		local xl1, xl2 = bs.buf.byte(tostring(bs.pos), bs.pos + 1)
		local xlen = xl2 * 256 + xl1
		bs.pos = bs.pos + xlen + 2
	end
	if band(flg, 8) ~= 0 then
		local pos = bs.buf:find("\0", bs.pos) or bs.pos
		bs.pos = pos + 1
	end
	if band(flg, 16) ~= 0 then
		local pos = bs.buf:find("\0", bs.pos) or bs.pos
		bs.pos = pos + 1
	end
	if band(flg, 2) ~= 0 then

		bs.pos += 2
	end
	local result = arraytostr(infl.main(bs))
	local crc = bs:getb(8) + 256 * (bs:getb(8) + 256 * (bs:getb(8) + 256 * bs:getb(8)))
	if crc ~= infl.crc32(result) then
		error("checksum verification failed")
	end
	return result
end


local function adler32(s: string): number
	local s1 = 1
	local s2 = 0
	for i = 1, #s do
		local c = s:byte(i)
		s1 = (s1 + c) % 65521
		s2 = (s2 + s1) % 65521
	end
	return s2 * 65536 + s1
end

local function inflate_zlib(bs): string
	local cmf = bs.buf:byte(1)
	local flg = bs.buf:byte(2)
	if (cmf * 256 + flg) % 31 ~= 0 then
		error("zlib header check bits are incorrect")
	end
	if band(cmf, 15) ~= 8 then
		error("only deflate format is supported")
	end
	if rshift(cmf, 4) ~= 7 then
		error("unsupported window size")
	end
	if band(flg, 32) ~= 0 then
		error("preset dictionary not implemented")
	end
	bs.pos = 3
	local result = arraytostr(infl.main(bs))
	local adler = ((bs:getb(8) * 256 + bs:getb(8)) * 256 + bs:getb(8)) * 256 + bs:getb(8)
	if adler ~= adler32(result) then
		error("checksum verification failed")
	end
	return result
end

local function inflate_raw(buf: string, offset: number?, crc: number?): string
	local bs = infl.bitstream_init(buf)
	bs.pos = offset or 1
	local result = arraytostr(infl.main(bs))
	if crc and crc ~= infl.crc32(result) then
		error("checksum verification failed")
	end
	return result
end

function zzlib.gunzip(str: string): string
	return inflate_gzip(infl.bitstream_init(str))
end

function zzlib.inflate(str: string): string
	return inflate_zlib(infl.bitstream_init(str))
end

function zzlib.unzip(input: string, offset: number?, crc: number?): string
	return inflate_raw(input, offset, crc)
end

return zzlib
end
local KrcInflater = makeKrcInflater()

local function lyricKey(value)
    if type(value) ~= "string" then return "" end
    return value:lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
end

local function parseTimedLyrics(text)
    local lines = {}
    if type(text) ~= "string" then return lines end
    for line in text:gmatch("[^\r\n]+") do
        local words = line:gsub("%[%d+:%d+%.?%d*%]", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if words ~= "" then
            for mm, ss, fraction in line:gmatch("%[(%d+):(%d+)%.(%d+)%]") do
                local seconds = tonumber(mm) * 60 + tonumber(ss) + tonumber("0." .. fraction)
                table.insert(lines, { time = seconds, text = words })
            end
            for mm, ss in line:gmatch("%[(%d+):(%d+)%]") do
                table.insert(lines, { time = tonumber(mm) * 60 + tonumber(ss), text = words })
            end
        end
    end
    table.sort(lines, function(a, b) return a.time < b.time end)
    return lines
end

local function base64Decode(text)
    local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local lookup = {}
    for i = 1, #alphabet do lookup[alphabet:sub(i, i)] = i - 1 end
    local bytes, bits, value = {}, 0, 0
    for i = 1, #text do
        local c = text:sub(i, i)
        if c == "=" then break end
        local digit = lookup[c]
        if digit then
            value = value * 64 + digit
            bits += 6
            if bits >= 8 then
                bits -= 8
                local divisor = 2 ^ bits
                table.insert(bytes, string.char(math.floor(value / divisor)))
                value = value % divisor
            end
        elseif not c:match("%s") then
            return nil
        end
    end
    return table.concat(bytes)
end

local function parseKrc(text)
    local lines = {}
    for line in text:gmatch("[^\r\n]+") do
        local start, duration, body = line:match("^%[(%d+),(%d+)%](.*)$")
        if start then
            local words = {}
            for offset, length, word in body:gmatch("<(%d+),(%d+),%d+>([^<]*)") do
                table.insert(words, { time = (tonumber(start) + tonumber(offset)) / 1000, text = word })
            end
            if #words > 0 then
                table.insert(lines, { time = tonumber(start) / 1000, words = words })
            end
        end
    end
    table.sort(lines, function(a, b) return a.time < b.time end)
    return lines
end

local function fetchKrcLyrics(track, sound)
    local hash = tostring(track.hash or track.filehash or track.FileHash or "")
    if #hash ~= 32 or hash:find("[^0-9a-fA-F]") then return nil end
    local function getJson(url)
        local ok, response = pcall(request, { Url = url, Method = "GET" })
        if not ok or type(response) ~= "table" or tonumber(response.StatusCode) ~= 200
            or type(response.Body) ~= "string" or #response.Body > 200000 then return nil end
        local valid, data = pcall(function() return HttpService:JSONDecode(response.Body) end)
        return valid and type(data) == "table" and data or nil
    end
    local duration = sound.TimeLength > 0 and math.floor(sound.TimeLength * 1000 + 0.5) or 0
    local search = getJson("https://lyrics.kugou.com/search?ver=1&man=yes&client=mobi&hash=" .. HttpService:UrlEncode(hash) .. "&duration=" .. duration)
    if type(search) ~= "table" or type(search.candidates) ~= "table" then return nil end
    local best, bestDifference
    for _, candidate in ipairs(search.candidates) do
        if type(candidate) == "table" and candidate.id and candidate.accesskey then
            local candidateDuration = tonumber(candidate.duration) or 0
            local difference = duration > 0 and candidateDuration > 0 and math.abs(candidateDuration - duration) or 0
            if difference <= 8000 and (not bestDifference or difference < bestDifference) then
                best, bestDifference = candidate, difference
            end
        end
    end
    if not best then return nil end
    local download = getJson("https://lyrics.kugou.com/download?ver=1&client=pc&fmt=krc&charset=utf8&id=" .. HttpService:UrlEncode(tostring(best.id)) .. "&accesskey=" .. HttpService:UrlEncode(tostring(best.accesskey)))
    if not download or type(download.content) ~= "string" or #download.content > 180000 then return nil end
    local encrypted = base64Decode(download.content)
    if not encrypted or encrypted:sub(1, 4) ~= "krc1" then return nil end
    local key = {64,71,97,119,94,50,116,71,81,54,49,45,206,210,110,105}
    local decoded = {}
    for i = 5, #encrypted do
        decoded[#decoded + 1] = string.char(bit32.bxor(encrypted:byte(i), key[(i - 5) % #key + 1]))
    end
    local ok, text = pcall(KrcInflater.inflate, table.concat(decoded))
    if not ok or type(text) ~= "string" then return nil end
    local lines = parseKrc(text)
    return #lines > 0 and lines or nil
end

local function setIslandLyric(text)
    if LyricLabel.Text ~= text then
        LyricLabel.Text = text
        playerLyric.Text = text
        if lyricsActive and not playerExpanded then SyncWidth() end
    end
end

local function showLyricsForSound(track, label, sound)
    lyricsActive = true
    LyricLabel.Text = "正在查找歌词…"
    playerLyric.Text = LyricLabel.Text
    SyncWidth()
    task.spawn(function()
        local okKrc, lines = pcall(fetchKrcLyrics, track, sound)
        if currentSound ~= sound or not sound.Parent then return end
        if not okKrc or not lines then
            local artist = track.singername or track.singer_name or track.author_name or track.artist
            if type(artist) ~= "string" then artist = "" end
            local title = label
            local labelArtist, labelTitle = label:match("^(.-)%s+%-%s+(.+)$")
            if labelArtist and labelTitle then
                if artist == "" then artist = labelArtist end
                title = labelTitle
            end
            local query = "https://lrclib.net/api/search?track_name=" .. HttpService:UrlEncode(title)
            if artist ~= "" then query ..= "&artist_name=" .. HttpService:UrlEncode(artist) end
            local ok, response = pcall(request, { Url = query, Method = "GET", Headers = { ["User-Agent"] = "AnsnLyrics/1.0" } })
            if currentSound ~= sound or not sound.Parent then return end
            local results
            if ok and type(response) == "table" and tonumber(response.StatusCode) == 200 and type(response.Body) == "string" then
                local valid, decoded = pcall(function() return HttpService:JSONDecode(response.Body) end)
                if valid and type(decoded) == "table" then results = decoded end
            end
            local synced
            for _, item in ipairs(results or {}) do
                if type(item) == "table" and lyricKey(item.trackName) == lyricKey(title)
                    and (artist == "" or lyricKey(item.artistName) == lyricKey(artist))
                    and type(item.syncedLyrics) == "string" and item.syncedLyrics ~= "" then
                    synced = item.syncedLyrics
                    break
                end
            end
            lines = parseTimedLyrics(synced)
        end
        if not lines or #lines == 0 then
            setIslandLyric("暂无同步歌词")
            return
        end
        local lastText
        while currentSound == sound and sound.Parent do
            local time = math.max(0, sound.TimePosition + lyricOffset)
            local current
            for _, line in ipairs(lines) do
                if line.time > time then break end
                current = line
            end
            local text = "♪"
            if current then
                if current.words then
                    local parts = {}
                    for _, word in ipairs(current.words) do
                        if word.time > time then break end
                        parts[#parts + 1] = word.text
                    end
                    local sung = table.concat(parts)
                    if sung ~= "" then text = sung end
                else
                    text = current.text
                end
            end
            if text ~= lastText then
                setIslandLyric(text)
                lastText = text
            end
            task.wait(0.04)
        end
    end)
end

local function audioRequestError(value)
    if type(value) ~= "string" then return "本地环境没有返回响应" end
    local message = value:lower()
    if message:find("timed out", 1, true) or message:find("timeout", 1, true) then return "连接超时" end
    if message:find("ssl", 1, true) or message:find("tls", 1, true) or message:find("certificate", 1, true) then return "安全连接失败" end
    if message:find("memory", 1, true) or message:find("too large", 1, true) then return "内存或响应大小受限" end
    if message:find("blocked", 1, true) or message:find("not allowed", 1, true) or message:find("forbidden", 1, true) then return "请求被限制" end
    if message:find("connect", 1, true) or message:find("network", 1, true) or message:find("resolve", 1, true) then return "无法连接音频服务器" end
    return "本地环境请求报错"
end

local function requestAudio(url, generation, session)
    local methods = {}
    if type(request) == "function" then table.insert(methods, request) end
    if type(http_request) == "function" and http_request ~= request then table.insert(methods, http_request) end
    local reason = "没有可用的请求函数"
    for _, method in ipairs(methods) do
        local ok, result = pcall(method, { Url = url, Method = "GET" })
        if (generation ~= nil and generation ~= playGeneration) or session ~= kugouSession then return nil, nil end
        if ok and type(result) == "table" then return result, nil end
        reason = ok and "本地环境没有返回有效响应" or audioRequestError(result)
    end
    return nil, reason
end

local function trackLabel(track)
    local name = tostring(track.name or track.filename or track.FileName or track.songname or "未知歌曲")
    return name:gsub("%.[Mm][Pp]3$", ""):gsub("%.[Ff][Ll][Aa][Cc]$", "")
end

local function setPlayerTrack(track, label, sound)
    local artist, title = label:match("^(.-)%s+%-%s+(.+)$")
    if not title then
        title = label
        artist = track.singername or track.singer_name or track.author_name or track.artist or "未知歌手"
        if type(artist) ~= "string" then artist = "未知歌手" end
    end
    playerName.Text = title
    playerArtist.Text = artist
    playerCover.Image = ""
    playerCoverFallback.Visible = true
    miniCover.Image = ""; miniCover.Visible = false; playerMini.TextTransparency = 0
    if currentCoverFile and type(delfile) == "function" then pcall(delfile, currentCoverFile) end
    currentCoverFile = nil
    task.spawn(function()
        local function current()
            return currentSound == sound and sound.Parent ~= nil
        end
        local function loadCover(raw)
            if type(raw) ~= "string" or raw == "" or #raw > 4096 then return false end
            raw = raw:gsub("{size}", "240"):gsub("^http://", "https://")
            local host = raw:match("^https://([^/%?#:]+)")
            if not host then return false end
            host = host:lower()
            if host ~= "imge.kugou.com" and host ~= "singerimg.kugou.com" then return false end
            local ok, res = pcall(request, {Url = raw, Method = "GET"})
            if not current() then return false end
            if not ok or type(res) ~= "table" or tonumber(res.StatusCode) ~= 200 or type(res.Body) ~= "string" or #res.Body > 2 * 1024 * 1024 then return false end
            local bytes = res.Body
            local ext = bytes:sub(1, 8) == "\137PNG\r\n\26\n" and ".png" or (bytes:sub(1, 2) == "\255\216" and ".jpg" or nil)
            if not ext then return false end
            local path = "AnsnCover_" .. HttpService:GenerateGUID(false):gsub("-", "") .. ext
            local saved, asset = pcall(function() writefile(path, bytes) return getcustomasset(path) end)
            if not current() or not saved or type(asset) ~= "string" or asset == "" then
                if type(delfile) == "function" then pcall(delfile, path) end
                return false
            end
            currentCoverFile = path
            playerCover.Image = asset
            playerCoverFallback.Visible = false
            miniCover.Image = asset
            miniCover.Visible = true
            playerMini.TextTransparency = 1
            return true
        end
        -- Sources differ across search, favorites, and rankings. Try known
        -- fields first, then query Kugou's public HTTPS song metadata by hash.
        for _, key in ipairs({"album_img", "cover_url", "cover", "imgurl", "imgUrl", "img", "AlbumImage", "Image"}) do
            if not current() then return end
            if loadCover(track[key]) then return end
        end
        local hash = tostring(track.hash or track.filehash or track.FileHash or "")
        if #hash ~= 32 or hash:find("[^%da-fA-F]") or not current() then return end
        local ok, res = pcall(request, {Url="https://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash="..hash, Method="GET"})
        if not current() or not ok or type(res)~="table" or tonumber(res.StatusCode)~=200 or type(res.Body)~="string" or #res.Body>1024*1024 then return end
        local decodedOk, data = pcall(function() return HttpService:JSONDecode(res.Body) end)
        if not decodedOk or type(data)~="table" or tonumber(data.status)~=1 then return end
        for _, key in ipairs({"album_img", "cover_url", "cover", "imgurl", "imgUrl"}) do
            if not current() then return end
            if loadCover(data[key]) then return end
        end
    end)
end

-- Persistent cache stores only validated audio bytes, never tokens. Files are segregated by account.
audioFast.cacheEpoch=0
audioFast.cacheNotice="本地缓存：最多 40 首，单首不超过 20 MB。"
function audioFast.cacheCheck(bytes)
    local sum=0;local step=math.max(1,math.floor(#bytes/4096))
    for i=1,#bytes,step do sum=(sum*33+bytes:byte(i))%2147483647 end
    return tostring(#bytes)..":"..tostring(sum)
end
function audioFast.cacheBase(track,session)
    local id=tostring(session and session.userid or "")
    local hash=tostring(track.hash or track.filehash or track.FileHash or ""):lower()
    local album=tostring(track.album_audio_id or track.mixsongid or track.add_mixsongid or "0")
    local albumId=tostring(track.album_id or track.albumid or "0")
    if not albumId:match("^%d+$") then albumId="0" end
    if not id:match("^%d+$") or #hash~=32 or hash:find("[^0-9a-f]") then return nil end
    if not album:match("^%d+$") then album="0" end
    if #id>24 or #album>24 or #albumId>24 then return nil end
    return "AnsnUI/MusicCache/"..id.."_"..hash.."_"..album.."_"..albumId.."_128"
end
function audioFast.cacheRead(track,session)
    if type(isfile)~="function" or type(readfile)~="function" then return nil end
    local base=audioFast.cacheBase(track,session);if not base then return nil end
    for _,ext in ipairs({".mp3",".ogg"}) do
        local path=base..ext
        local ok,bytes,marker=pcall(function() if isfile(path) and isfile(path..".check") then return readfile(path),readfile(path..".check") end end)
        if ok and type(bytes)=="string" and #bytes>3 and #bytes<=20*1024*1024 and marker==audioFast.cacheCheck(bytes) then
            if (ext==".ogg" and bytes:sub(1,4)=="OggS") or (ext==".mp3" and (bytes:sub(1,3)=="ID3" or (bytes:byte(1)==255 and bytes:byte(2) and bit32.band(bytes:byte(2),224)==224))) then return bytes,ext end
        end
    end
end
function audioFast.cacheWrite(track,session,bytes,ext,epoch)
    if epoch~=audioFast.cacheEpoch then return end
    if #bytes>20*1024*1024 then audioFast.cacheNotice="单首超过 20 MB，未保存缓存。" return end
    if type(writefile)~="function" or type(isfolder)~="function" or type(makefolder)~="function" or type(listfiles)~="function" then audioFast.cacheNotice="本地缓存不可用：缺少文件功能。" return end
    local base=audioFast.cacheBase(track,session);if not base then audioFast.cacheNotice="歌曲没有稳定标识，未保存缓存。" return end
    local ok,result=pcall(function()
        if not isfolder("AnsnUI") then makefolder("AnsnUI") end
        if not isfolder("AnsnUI/MusicCache") then makefolder("AnsnUI/MusicCache") end
        local files=listfiles("AnsnUI/MusicCache");local count=0
        for _,file in ipairs(files) do if tostring(file):match("[%da-f]+_[%da-f]+_%d+_%d+_128%.mp3$") or tostring(file):match("[%da-f]+_[%da-f]+_%d+_%d+_128%.ogg$") then count+=1 end end
        if count>=40 and not (type(isfile)=="function" and isfile(base..ext)) then return false end
        if epoch~=audioFast.cacheEpoch then return false end
        writefile(base..ext,bytes)
        if epoch~=audioFast.cacheEpoch then if type(delfile)=="function" then pcall(delfile,base..ext) end return false end
        writefile(base..ext..".check",audioFast.cacheCheck(bytes))
        return true
    end)
    audioFast.cacheNotice=ok and (result and "本地缓存：已保存，最多 40 首。" or "本地缓存已满或已清理，新歌曲未缓存。") or "本地缓存写入失败，仍可正常在线播放。"
end
function audioFast.clearCache()
    if type(listfiles)~="function" or type(delfile)~="function" then return false,0 end
    audioFast.cacheEpoch+=1
    audioFast.entry=nil;audioFast.reschedule=false
    local count=0
    local ok=pcall(function()
        if type(isfolder)=="function" and not isfolder("AnsnUI/MusicCache") then return end
        for _,path in ipairs(listfiles("AnsnUI/MusicCache")) do
            local name=tostring(path):match("([^/\\]+)$") or ""
            if name:match("^%d+_[%da-f]+_%d+_%d+_128%.mp3$") or name:match("^%d+_[%da-f]+_%d+_%d+_128%.ogg$") then
                local deleted=pcall(delfile,"AnsnUI/MusicCache/"..name);if deleted then count+=1 end
                pcall(delfile,"AnsnUI/MusicCache/"..name..".check")
            end
        end
    end)
    return ok,count
end

-- Fetch/validate once.  Foreground and next-track prefetch share the same security and size checks.
function audioFast.fetch(track, session, valid, progress)
    local cacheEpoch=audioFast.cacheEpoch
    if not valid() then return nil, nil, nil end
    if progress then progress("正在获取：") end
    local okUrl, urls, reason, insecureUrls = pcall(resolveAudioUrl, track)
    if not valid() then return nil, nil, nil end
    if not okUrl then return nil, nil, "处理歌曲信息时出现错误，请刷新列表后重试。" end
    if not urls then return nil, nil, reason or "未取得播放地址。" end
    if progress then progress("正在加载：") end
    local cached,cacheExt=audioFast.cacheRead(track,session)
    if not valid() then return nil,nil,nil end
    if cached then return cached,cacheExt,nil end
    local lastReason
    local function tryUrls(list)
        for _, candidate in ipairs(list or {}) do
            if not valid() then return nil end
            local result, requestReason = requestAudio(candidate, nil, session)
            if not valid() then return nil end
            if result then
                local code = tonumber(result.StatusCode)
                local bytes = result.Body
                if not code then lastReason = "本地环境没有返回 HTTP 状态码"
                elseif code < 200 or code >= 300 then lastReason = "音频服务器返回 HTTP " .. tostring(code)
                elseif type(bytes) ~= "string" or #bytes == 0 then lastReason = "音频下载内容为空或格式异常"
                elseif #bytes > 60 * 1024 * 1024 then lastReason = string.format("音频 %.1f MB，超过 60 MB 的处理限制", #bytes / (1024 * 1024))
                else
                    local ext
                    if bytes:sub(1, 4) == "OggS" then ext = ".ogg"
                    elseif bytes:sub(1, 3) == "ID3" or (bytes:byte(1) == 255 and bytes:byte(2) and bit32.band(bytes:byte(2), 224) == 224) then ext = ".mp3" end
                    if ext then return bytes, ext end
                    lastReason = "音频格式暂不支持（仅 MP3 / OGG）"
                end
            else
                lastReason = requestReason or "未知原因"
            end
        end
    end
    local bytes, ext = tryUrls(urls)
    if not valid() then return nil, nil, nil end
    if not bytes and type(insecureUrls) == "table" and #insecureUrls > 0 then bytes, ext = tryUrls(insecureUrls) end
    if not valid() then return nil, nil, nil end
    if not bytes then return nil, nil, "音频请求失败：" .. (lastReason or "未知原因") .. "。" end
    audioFast.cacheWrite(track,session,bytes,ext,cacheEpoch)
    if not valid() then return nil,nil,nil end
    return bytes, ext, nil
end

local function playTrack(track, label, playlist, trackIndex)
    playGeneration += 1
    local generation = playGeneration
    local session = kugouSession
    if not session then AnsnState:SetMusicLoading(false);songStatus.Text = "请先登录。" return end
    if type(request) ~= "function" or type(writefile) ~= "function" or type(getcustomasset) ~= "function" then
        AnsnState:SetMusicLoading(false)
        songStatus.Text = "当前执行环境不支持音频加载。"
        return
    end
    local function valid() return generation == playGeneration and session == kugouSession end
    AnsnState:SetMusicLoading(true)
    local entry = audioFast.entry
    local bytes, ext, reason
    if entry and entry.track == track and entry.session == session then
        songStatus.Text = "正在加载：" .. label
        entry.claimed=true
        local started = os.clock()
        while valid() and audioFast.entry == entry and entry.pending and os.clock() - started < 1.5 do task.wait(.04) end
        if not valid() then return end
        if audioFast.entry == entry and entry.bytes then bytes, ext = entry.bytes, entry.ext end
        if audioFast.entry == entry then audioFast.entry = nil end
    else
        -- Drop unrelated speculative data, including any still-running prefetch.
        audioFast.entry = nil
    end
    if not bytes then
        bytes, ext, reason = audioFast.fetch(track, session, valid, function(prefix) songStatus.Text=prefix..label end)
    end
    if not valid() then return end
    if not bytes then songStatus.Text = reason or "音频加载失败。" return end
    local path = "AnsnAudio_" .. HttpService:GenerateGUID(false):gsub("-", "") .. ext
    local okFile, asset = pcall(function()
        writefile(path, bytes)
        return getcustomasset(path)
    end)
    if not valid() then
        if type(delfile) == "function" then pcall(delfile, path) end
        return
    end
    if not okFile or type(asset) ~= "string" or asset == "" then
        if type(delfile) == "function" then pcall(delfile, path) end
        songStatus.Text = "本地音频加载失败。"
        return
    end
    if currentSound then currentSound:Stop() currentSound:Destroy() end
    if currentAudioFile and type(delfile) == "function" then pcall(delfile, currentAudioFile) end
    currentAudioFile = path
    local sound = Instance.new("Sound")
    sound.Name = "AnsnKugouAudio"
    sound.SoundId = asset
    sound.Volume = 0.5
    sound.Parent = SoundService
    currentSound = sound
    -- Respond to Loaded immediately rather than waiting for the next 0.2 second poll.
    local finished, loadedConnection = false, nil
    local function beginPlayback()
        if finished then return end
        if not valid() or currentSound ~= sound or not sound.Parent then
            finished=true
            if loadedConnection then loadedConnection:Disconnect() end
            return
        end
        finished=true
        if loadedConnection then loadedConnection:Disconnect() end
        sound.Ended:Connect(function()
            if currentSound == sound and generation == playGeneration and onTrackEnded then onTrackEnded(sound, label) end
        end)
        sound:Play()
        currentPlaylist = playlist
        currentTrackIndex = trackIndex
        currentTrack = track
        refreshFavoriteHeart()
        setPlayerTrack(track, label, sound)
        -- Keep the current compact/expanded state instead of forcing the full
        -- player open. Compact music content appears as soon as playback starts.
        showLyricsForSound(track, label, sound)
        songStatus.Text = "正在播放：" .. label
        -- A large now-playing toast would immediately cover the compact icon.
        -- Keep it for the expanded player; the music status still updates in both cases.
        if playerExpanded then IslandNotify("", true, nil, "酷狗音乐", "正在播放：" .. label) end
        if audioFast.schedule then audioFast.schedule() end
    end
    loadedConnection = sound.Loaded:Connect(beginPlayback)
    if sound.IsLoaded then beginPlayback() end
    task.delay(15,function()
        if finished then return end
        finished=true
        if loadedConnection then loadedConnection:Disconnect() end
        if valid() and currentSound == sound then stopAudio();songStatus.Text = "音频加载超时。" end
    end)
end

local function queuePosition(track)
    for i, item in ipairs(playQueue) do if item == track then return i end end
    return nil
end

local function nextQueueIndex(position, count, mode, automatic, delta)
    if count <= 0 then return nil end
    if not position or position < 1 or position > count then return nil end
    if automatic and mode == "单曲循环" then return position end
    if delta > 0 and mode == "随机播放" then
        if count == 1 then return 1 end
        local n = math.random(1, count - 1)
        return n >= position and n + 1 or n
    end
    local n = position + delta
    if n >= 1 and n <= count then return n end
    if mode == "列表循环" then return n < 1 and count or 1 end
    return nil
end

-- Prefetch only the predictable next queue entry, bounded to one 12 MB result.
function audioFast.schedule()
    if not kugouSession or not currentTrack or playMode == "随机播放" or playMode == "单曲循环" then audioFast.entry=nil;audioFast.reschedule=false;return end
    local position=queuePosition(currentTrack)
    local nextIndex=nextQueueIndex(position,#playQueue,playMode,true,1)
    local track=nextIndex and playQueue[nextIndex]
    if not track or track==currentTrack then audioFast.entry=nil;audioFast.reschedule=false;return end
    if audioFast.entry and audioFast.entry.track==track and audioFast.entry.session==kugouSession then return end
    if audioFast.running then audioFast.entry=nil;audioFast.reschedule=true;return end
    local entry={track=track,session=kugouSession,pending=true}
    audioFast.entry=entry
    audioFast.running=true
    audioFast.reschedule=false
    task.spawn(function()
        local function valid() return audioFast.entry==entry and kugouSession==entry.session end
        local ok,bytes,ext=pcall(audioFast.fetch,track,entry.session,valid,nil)
        if not ok then bytes=nil end
        audioFast.running=false
        if not valid() then
            if audioFast.reschedule then audioFast.reschedule=false;audioFast.schedule() end
            return
        end
        entry.pending=false
        if bytes and (#bytes<=12*1024*1024 or entry.claimed) then entry.bytes=bytes;entry.ext=ext else entry.skipped=true end
    end)
end

local function playRelative(delta, automatic)
    local position = queuePosition(currentTrack)
    local nextIndex = nextQueueIndex(position, #playQueue, playMode, automatic, delta)
    if not nextIndex then
        if automatic then
            stopAudio()
            songStatus.Text = "播放队列已结束。"
        else
            playerFoot.Text = delta < 0 and "已是队列第一首" or "已是队列最后一首"
        end
        return
    end
    if automatic and playMode == "单曲循环" and currentSound then
        currentSound.TimePosition = 0
        currentSound:Play()
        return
    end
    local track = playQueue[nextIndex]
    task.spawn(playTrack, track, trackLabel(track), playQueue, nextIndex)
end
onTrackEnded = function(sound, label)
    if currentSound == sound then playRelative(1, true) end
end
playerPrev.Activated:Connect(function() playRelative(-1) end)
playerNext.Activated:Connect(function() playRelative(1) end)
playerPause.Activated:Connect(function()
    if not currentSound then return end
    if currentSound.IsPlaying then currentSound:Pause() else currentSound:Resume() end
end)
local draggingSeek = false
local function seekAt(input)
    local sound = currentSound
    local width = playerSeek.AbsoluteSize.X
    if not sound or sound.TimeLength <= 0 or width <= 0 then return end
    local progress = math.clamp((input.Position.X - playerSeek.AbsolutePosition.X) / width, 0, 0.999)
    pcall(function() sound.TimePosition = progress * sound.TimeLength end)
end
playerSeek.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        draggingSeek = true
        seekAt(input)
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if draggingSeek and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        seekAt(input)
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then draggingSeek = false end
end)
local function clockText(value)
    local seconds = math.max(0, math.floor(tonumber(value) or 0))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end
task.spawn(function()
    while IslandGui.Parent do
        if currentSound and playerExpanded then
            local position, duration = currentSound.TimePosition, currentSound.TimeLength
            playerElapsed.Text = clockText(position)
            playerDuration.Text = clockText(duration)
            playerFill.Size = UDim2.fromScale(duration > 0 and math.clamp(position / duration, 0, 1) or 0, 1)
            playerPause.Text = currentSound.IsPlaying and "Ⅱ" or "▶"
        end
        task.wait(0.15)
    end
end)
songStatus:GetPropertyChangedSignal("Text"):Connect(function()
    local loading=songStatus.Text:sub(1,#"正在获取：")=="正在获取：" or songStatus.Text:sub(1,#"正在加载：")=="正在加载："
    AnsnState:SetMusicLoading(loading)
    playerFoot.Text = songStatus.Text
    if musicStatus then musicStatus:Set("音乐状态", songStatus.Text) end
end)

refreshBrowseUI = function()
    if not browsePicker then return end
    local values = {}
    for i, track in ipairs(browseTracks) do values[i] = tostring(i) .. ". " .. trackLabel(track) end
    browsePicker:Refresh(values)
    selectedBrowseIndex = nil
end

refreshQueueUI = function()
    if audioFast.schedule then audioFast.schedule() end
    if not queuePicker then return end
    local values = {}
    for i, track in ipairs(playQueue) do values[i] = tostring(i) .. ". " .. trackLabel(track) end
    queuePicker:Refresh(values)
    if selectedQueueIndex and values[selectedQueueIndex] then queuePicker:Set(values[selectedQueueIndex], true) end
end

local function showSongs(tracks)
    browseTracks = tracks
    refreshBrowseUI()
end

local function loadFavoritePage(page, reselect)
    if not kugouSession then songStatus.Text = "请先登录酷狗音乐。" return end
    favoritesGeneration += 1
    local generation = favoritesGeneration
    local session = kugouSession
    songStatus.Text = "正在加载我喜欢…"
    local okList, result, listId, globalId = pcall(function()
        local id, gid
        if not reselect and favoriteListId then
            id, gid = favoriteListId, favoriteGlobalId
        else
            id, gid = getFavoriteId()
        end
        local fallbackState = "无全局ID"
        if type(gid) == "string" and gid ~= "" then
            local okAlternative, alternative = pcall(callKugou, "/pubsongs/v2/get_other_list_file_nofilt", "GET", {
                area_code = 1, begin_idx = (page - 1) * favoritePageSize,
                plat = 1, type = 1, mode = 1, personal_switch = 1,
                extend_fields = "abtags,hot_cmt,popularization",
                pagesize = favoritePageSize, global_collection_id = gid,
            }, nil, nil)
            if okAlternative and tonumber(alternative.status) == 1 and type(alternative.data) == "table" then
                return alternative.data, id, gid
            end
            if okAlternative and type(alternative) == "table" then
                local altCode = tonumber(alternative.error_code or alternative.errcode or alternative.err_code)
                fallbackState = altCode and ("代码" .. altCode) or "无有效数据"
            else
                fallbackState = "请求失败"
            end
        end
        local okPrimary, response = pcall(callKugou, "/v4/get_list_all_file_v3", "POST", {}, {
            listid = id, userid = session.userid, type = 0, page = page,
            pagesize = favoritePageSize, area_code = 1, allplatform = 1,
            show_cover = 1, token = session.token,
        }, "cloudlist.service.kugou.com")
        if okPrimary and tonumber(response.status) == 1 and type(response.data) == "table" then
            return response.data, id, gid
        end
        if not okPrimary then error("songs_network:" .. fallbackState, 0) end
        local status = tonumber(response.status) or -1
        local code = tonumber(response.error_code or response.errcode or response.err_code) or 0
        local msg = tostring(response.error_msg or response.error or response.msg or "")
        local verification = msg:find("验证", 1, true) and 1 or 0
        error(string.format("songs_code:%d:%d:%d:", status, code, verification) .. fallbackState, 0)
    end)
    if generation ~= favoritesGeneration or session ~= kugouSession then return end
    if not okList or type(result) ~= "table" then
        local reason = tostring(result)
        local status, code, verify, alternative = reason:match("songs_code:(%-?%d+):(%-?%d+):(%d+):(.+)")
        if status then
            songStatus.Text = "列表读取失败：代码 " .. code .. "；备用接口：" .. alternative
        elseif reason:find("favorites not found", 1, true) then
            songStatus.Text = "未找到我喜欢，请确认歌单已同步云端。"
        elseif reason:find("playlist unavailable", 1, true) then
            songStatus.Text = "无法读取账号歌单，请尝试重新登录。"
        elseif reason:find("songs_network", 1, true) then
            local alternative = reason:match("songs_network:(.+)") or "请求失败"
            songStatus.Text = "列表请求失败；备用接口：" .. alternative
        else
            songStatus.Text = "读取失败，请检查网络后重试。"
        end
        return
    end
    local changedList = favoriteListId ~= listId or favoriteGlobalId ~= globalId
    favoriteListId = listId
    favoriteGlobalId = globalId
    favoritePage = page
    browseSource = "favorites"
    if changedList then
        favoriteIndex = {}
        favoriteComplete = false
    end
    local tracks = result.info or result.songs or result.list or result.lists
    if type(tracks) ~= "table" then
        songStatus.Text = "无法识别酷狗返回的歌曲列表。"
        return
    end
    local total = tonumber(result.count or result.total)
    favoriteHasNext = total and page * favoritePageSize < total or (not total and #tracks >= favoritePageSize)
    for _, track in ipairs(tracks) do if type(track) == "table" then indexFavorite(favoriteIndex, track) end end
    showSongs(tracks)
    refreshFavoriteHeart()
    if changedList or not favoriteComplete then scanFavorites() end
    songStatus.Text = #tracks == 0 and "我喜欢中暂无歌曲。" or ("我喜欢第 " .. page .. " 页 · 请在 UI 选择歌曲")
end

local searchGeneration = 0
local function searchSongs(keyword)
    keyword = type(keyword) == "string" and keyword:match("^%s*(.-)%s*$") or ""
    if keyword == "" then songStatus.Text = "请输入歌名或歌手。" return end
    if #keyword > 160 then songStatus.Text = "搜索内容太长。" return end
    if not kugouSession then songStatus.Text = "请先登录酷狗概念版。" return end
    searchGeneration += 1
    favoritesGeneration += 1
    local generation, session = searchGeneration, kugouSession
    ensureFavoriteLookup()
    songStatus.Text = "正在搜索…"
    local ok, response = pcall(callKugou, "/v2/search/song", "GET", {
        keyword = keyword, page = 1, pagesize = 30, platform = "AndroidFilter",
        iscorrection = 1, privilegefilter = 0, area_code = 1, dopicfull = 1, clientver = 201,
    }, nil, "complexsearch.kugou.com")
    if generation ~= searchGeneration or session ~= kugouSession then return end
    local rows = ok and type(response) == "table" and type(response.data) == "table" and response.data.lists
    if not ok or type(response) ~= "table" or tonumber(response.status) ~= 1 or type(rows) ~= "table" then
        songStatus.Text = "搜索失败，请检查网络或登录状态。"
        return
    end
    local tracks = {}
    for _, item in ipairs(rows) do
        if type(item) == "table" and type(item.FileHash) == "string" and #item.FileHash == 32 then
            table.insert(tracks, {
                hash = item.FileHash, name = item.FileName or item.SongName or "未知歌曲",
                singername = item.SingerName, album_id = item.AlbumID,
                mixsongid = item.MixSongID, cover = item.AlbumImage or item.Image,
            })
        end
    end
    browseSource = "search"
    showSongs(tracks)
    songStatus.Text = #tracks == 0 and "没有找到歌曲。" or ("搜索到 " .. #tracks .. " 首，请在结果中选择。")
end

local function openFavorites()
    if not kugouSession then loginStatus:Set("登录状态", "请先扫码登录。") return end
    searchGeneration += 1
    MusicTab:Select()
    task.spawn(loadFavoritePage, 1, true)
end

local function appendQueue(track)
    if type(track) ~= "table" then return nil end
    local keys = trackIdentityKeys(track)
    for i, item in ipairs(playQueue) do
        local existing = trackIdentityKeys(item)
        for _, key in ipairs(keys) do
            for _, other in ipairs(existing) do if key == other then return i end end
        end
    end
    if #playQueue >= 250 then return nil end
    table.insert(playQueue, track)
    selectedQueueIndex = #playQueue
    refreshQueueUI()
    return #playQueue
end

local librarySection = MusicTab:AddSection({ Title = "歌曲搜索与选择", Icon = "search" })
musicStatus = librarySection:AddParagraph({ Title = "音乐状态", Content = songStatus.Text })
searchBox = librarySection:AddTextbox({ Title = "搜索歌曲", Placeholder = "歌名或歌手", Finished = false })
librarySection:AddButton({ Title = "搜索", Description = "搜索酷狗概念版歌曲（前 30 首）", Callback = function() task.spawn(searchSongs, searchBox:Get()) end })
librarySection:AddButton({ Title = "读取我喜欢", Description = "读取当前账号的我喜欢", Callback = openFavorites })
librarySection:AddButton({ Title = "我喜欢上一页", Callback = function() if favoritePage > 1 then task.spawn(loadFavoritePage, favoritePage - 1, false) end end })
librarySection:AddButton({ Title = "我喜欢下一页", Callback = function() if favoriteHasNext then task.spawn(loadFavoritePage, favoritePage + 1, false) end end })
browsePicker = librarySection:AddDropdown({
    Title = "选一首歌", Description = "先选择，再播放或加入队列", Values = {}, Search = true,
    Callback = function(value) selectedBrowseIndex = type(value) == "string" and tonumber(value:match("^(%d+)%.")) or nil end,
})
librarySection:AddButton({ Title = "播放选择的歌曲", Callback = function()
    local track = selectedBrowseIndex and browseTracks[selectedBrowseIndex]
    if not track then songStatus.Text = "请先在选一首歌中选择歌曲。" return end
    local index = appendQueue(track)
    if not index then songStatus.Text = "播放队列已满。" return end
    task.spawn(playTrack, playQueue[index], trackLabel(playQueue[index]), playQueue, index)
end })
librarySection:AddButton({ Title = "将选中歌曲加入队列", Callback = function()
    local track = selectedBrowseIndex and browseTracks[selectedBrowseIndex]
    if not track then songStatus.Text = "请先选择歌曲。" return end
    local index = appendQueue(track)
    songStatus.Text = index and "已在播放队列中。" or "播放队列已满。"
end })
librarySection:AddButton({ Title = "本页歌曲加入队列", Description = "追加当前结果，不覆盖已有队列", Callback = function()
    for _, track in ipairs(browseTracks) do appendQueue(track) end
    refreshQueueUI()
    songStatus.Text = "当前结果已加入队列（上限 250 首）。"
end })

local queueSection = MusicTab:AddSection({ Title = "播放队列", Icon = "list-music" })
webActions.modePicker = queueSection:AddDropdown({ Title = "播放模式", Values = {"顺序播放", "列表循环", "单曲循环", "随机播放"}, Default = "顺序播放",
    Callback = function(value) playMode = value;if audioFast.schedule then audioFast.schedule() end end })
queuePicker = queueSection:AddDropdown({ Title = "队列歌曲", Values = {}, Search = true,
    Callback = function(value) selectedQueueIndex = type(value) == "string" and tonumber(value:match("^(%d+)%.")) or nil end })
queueSection:AddButton({ Title = "播放队列选中歌曲", Callback = function()
    local index = selectedQueueIndex
    if not index or not playQueue[index] then songStatus.Text = "请先选择队列歌曲。" return end
    local track = playQueue[index]
    task.spawn(playTrack, track, trackLabel(track), playQueue, index)
end })
local function moveQueue(delta)
    local index = selectedQueueIndex
    local target = index and index + delta
    if not index or not target or not playQueue[index] or not playQueue[target] then return end
    playQueue[index], playQueue[target] = playQueue[target], playQueue[index]
    selectedQueueIndex = target
    currentTrackIndex = queuePosition(currentTrack)
    refreshQueueUI()
    songStatus.Text = "播放顺序已调整（仅本次运行）。"
end
queueSection:AddButton({ Title = "选中歌曲上移", Callback = function() moveQueue(-1) end })
queueSection:AddButton({ Title = "选中歌曲下移", Callback = function() moveQueue(1) end })
queueSection:AddButton({ Title = "移出队列", Callback = function()
    local index = selectedQueueIndex
    if not index or not playQueue[index] then return end
    table.remove(playQueue, index)
    selectedQueueIndex = #playQueue > 0 and math.min(index, #playQueue) or nil
    currentTrackIndex = queuePosition(currentTrack)
    refreshQueueUI()
    songStatus.Text = "已移出队列，酷狗收藏不会改变。"
end })
queueSection:AddButton({ Title = "清空播放队列", Description = "不删除酷狗收藏", Callback = function()
    table.clear(playQueue)
    selectedQueueIndex = nil
    currentTrackIndex = nil
    refreshQueueUI()
    songStatus.Text = "队列已清空。"
end })
queueSection:AddButton({ Title = "打开岛播放器", Description = "播放中可重新展开播放器；即使隐藏音乐图标也可使用", Callback = function()
    if lyricsActive then playerExpanded = true; SyncWidth() else songStatus.Text = "请先播放歌曲。" end
end })
queueSection:AddButton({ Title = "停止播放", Callback = function() stopAudio() songStatus.Text = "已停止播放。" end })
refreshBrowseUI()
refreshQueueUI()

webActions.heart = function()
    local track, session = currentTrack, kugouSession
    if not track or not session or favoriteBusy then return end
    local state = favoriteState(track)
    if state == nil then
        if favoriteScanRunning or favoriteLookupPending then
            songStatus.Text = "正在核实收藏状态，请稍后再试。"
        else
            songStatus.Text = "无法确认收藏状态，请点读取我喜欢重试。"
            ensureFavoriteLookup()
        end
        return
    end
    favoriteBusy = true
    songStatus.Text = state and "正在取消收藏…" or "正在收藏…"
    task.spawn(function()
        local ok, response = pcall(function()
            local listId = favoriteListId or getFavoriteId()
            if not listId then error("missing list") end
            favoriteListId = listId
            if state then
                local found = favoriteEntry(track)
                local fileid = found and tonumber(found.fileid or found.file_id)
                if not fileid or fileid <= 0 then error("missing fileid") end
                return callKugou("/v4/delete_songs", "POST", {}, {
                    listid = listId, userid = session.userid, data = {{fileid = fileid}},
                    type = 0, token = session.token, list_ver = 0,
                }, "cloudlist.service.kugou.com")
            end
            return callKugou("/cloudlist.service/v6/add_song", "POST", {
                last_time = os.time(), last_area = "gztx", userid = session.userid, token = session.token,
            }, {
                userid = session.userid, token = session.token, listid = listId, list_ver = 0,
                type = 0, slow_upload = 1, scene = "false;null", data = {{
                    number = 1, name = trackLabel(track), hash = tostring(track.hash or track.FileHash or ""),
                    size = 0, sort = 0, timelen = 0, bitrate = 0,
                    album_id = tonumber(track.album_id or track.AlbumID) or 0,
                    mixsongid = tonumber(track.mixsongid or track.MixSongID or track.album_audio_id) or 0,
                }},
            }, nil)
        end)
        favoriteBusy = false
        if session ~= kugouSession then return end
        favoriteIndexGeneration += 1
        favoriteComplete = false
        favoriteIndex = {}
        refreshFavoriteHeart()
        local code
        if ok and type(response) == "table" then
            for _, field in ipairs({"error_code", "errcode", "err_code"}) do
                local value = tonumber(response[field])
                if value and value ~= 0 then code = value break end
            end
        end
        if ok and type(response) == "table" and tonumber(response.status) == 1 and (not code or code == 0) then
            songStatus.Text = "收藏操作已提交，正在刷新收藏状态。"
        else
            songStatus.Text = "收藏操作未确认，请刷新我喜欢检查。" .. (code and code ~= 0 and (" 代码 " .. code) or "")
        end
        if favoriteListId then scanFavorites() end
    end)
end
playerHeart.Activated:Connect(webActions.heart)

local SESSION_FILE = "AnsnKugouLiteSession.json"
local rememberLogin = false
local rememberToggle

local function storageAvailable()
    return type(writefile) == "function" and type(readfile) == "function"
        and type(isfile) == "function" and type(delfile) == "function"
end

local function removeSavedSession()
    if not storageAvailable() then return false end
    local ok, removed = pcall(function()
        if isfile(SESSION_FILE) then delfile(SESSION_FILE) end
        return not isfile(SESSION_FILE)
    end)
    return ok and removed
end

local function saveSession()
    if not rememberLogin or not kugouSession or not storageAvailable() then return false end
    local ok, saved = pcall(function()
        local payload = {
            version = 1,
            token = kugouSession.token,
            userid = kugouSession.userid,
            dfid = kugouSession.dfid,
            deviceId = deviceId,
        }
        writefile(SESSION_FILE, HttpService:JSONEncode(payload))
        return isfile(SESSION_FILE)
    end)
    return ok and saved
end

if storageAvailable() then
    local ok, data = pcall(function()
        if not isfile(SESSION_FILE) then return nil end
        return HttpService:JSONDecode(readfile(SESSION_FILE))
    end)
    if ok and type(data) == "table" and data.version == 1
        and type(data.token) == "string" and #data.token > 0 and #data.token <= 2048
        and (type(data.userid) == "number" or type(data.userid) == "string")
        and type(data.deviceId) == "string" and #data.deviceId == 32
        and not data.deviceId:find("[^a-fA-F0-9]") then
        deviceId = data.deviceId
        kugouSession = {
            token = data.token, userid = data.userid,
            dfid = type(data.dfid) == "string" and data.dfid or nil,
        }
        rememberLogin = true
        loginStatus:Set("登录状态", "已从本地恢复登录状态，尚未验证是否过期。")
        task.spawn(webActions.refreshVip)
    end
end

rememberToggle = MusicSection:AddToggle({
    Title = "记住概念版登录",
    Description = "明文保存在本地环境本地；其他脚本或应用可能读取",
    Style = "Switch",
    Default = rememberLogin,
    Callback = function(enabled)
        if enabled and not storageAvailable() then
            rememberLogin = false
            if rememberToggle then rememberToggle:Set(false, true) end
            loginStatus:Set("登录状态", "本地环境缺少本地存储功能，无法保存登录。")
            return
        end
        if enabled then
            rememberLogin = true
            if kugouSession then
                if saveSession() then
                    loginStatus:Set("登录状态", "已保存到本地环境本地。请勿分享登录文件。")
                else
                    rememberLogin = false
                    if rememberToggle then rememberToggle:Set(false, true) end
                    local deleted = removeSavedSession()
                    loginStatus:Set("登录状态", deleted and "保存失败，请检查本地环境文件权限。" or "保存失败；请手动检查并删除本地登录文件。")
                end
            else
                loginStatus:Set("登录状态", "下次扫码成功后将保存到本地环境本地。")
            end
        else
            rememberLogin = false
            if storageAvailable() and not removeSavedSession() then
                loginStatus:Set("登录状态", "无法删除本地登录文件，请手动删除。")
            else
                loginStatus:Set("登录状态", kugouSession and "已删除本地文件，本次登录仍有效。" or "未登录。")
            end
        end
    end,
})

webActions.login = function()
        loginGeneration += 1
        local generation = loginGeneration
        if not IslandGui.Enabled then
            local option = AnsnState.Options and AnsnState.Options.island
            if option and option.Set then option:Set(true) else IslandGui.Enabled = true end
        end
        updateDialogTheme()
        AnsnState.IslandQRActive=true
        overlay.Visible = true
        SyncWidth()
        clearQr()
        qrMessage.Text = "正在生成二维码…"
        loginStatus:Set("登录状态", "正在获取登录二维码…")
        local okCreate, data = pcall(signedRequest, "/v2/qrcode", {
            appid = 1001, type = 1, plat = 4, srcappid = 2919,
            qrcode_txt = "https://h5.kugou.com/apps/loginQRCode/html/index.html?appid=3116&",
        })
        if generation ~= loginGeneration then return end
        if not okCreate or type(data.qrcode) ~= "string" or data.qrcode == "" then
            qrMessage.Text = "二维码获取失败，请检查网络后重试。"
            loginStatus:Set("登录状态", "二维码获取失败。")
            return
        end
        local key = data.qrcode
        local url = "https://h5.kugou.com/apps/loginQRCode/html/index.html?qrcode=" .. HttpService:UrlEncode(key)
        local okQr = pcall(renderQr, url)
        if not okQr then
            qrMessage.Text = "二维码生成失败，请重试。"
            loginStatus:Set("登录状态", "二维码生成失败。")
            return
        end
        qrMessage.Text = "请用酷狗概念版扫码并确认。请勿将二维码发给他人。"
        loginStatus:Set("登录状态", "等待扫码和确认…")
        local started = os.clock()
        local failures = 0
        while generation == loginGeneration and os.clock() - started < 120 do
            task.wait(2.5)
            if generation ~= loginGeneration then return end
            local okPoll, state = pcall(signedRequest, "/v2/get_userinfo_qrcode", {
                plat = 4, srcappid = 2919, qrcode = key,
            })
            if generation ~= loginGeneration then return end
            if not okPoll then
                failures += 1
                if failures >= 3 then
                    qrMessage.Text = "状态查询失败，请关闭后重试。"
                    loginStatus:Set("登录状态", "无法确认登录状态。")
                    return
                end
            else
                failures = 0
                local status = tonumber(state.status)
                if status == 0 then
                    qrMessage.Text = "二维码已过期，请关闭后重新生成。"
                    loginStatus:Set("登录状态", "二维码已过期。")
                    return
                elseif status == 2 then
                    qrMessage.Text = "已扫描，请在酷狗音乐中确认登录。"
                    loginStatus:Set("登录状态", "已扫码，等待确认…")
                elseif status == 4 then
                    if type(state.token) ~= "string" or state.token == "" or not state.userid then
                        qrMessage.Text = "已确认，但未能取得有效登录状态。"
                        loginStatus:Set("登录状态", "登录响应不完整，请重试。")
                        return
                    end
                    stopAudio()
                    favoritesGeneration += 1
                    searchGeneration += 1
                    favoriteIndexGeneration += 1
                    favoriteScanRunning = false
                    favoriteLookupPending = false
                    favoriteIndex = {}
                    favoriteComplete = false
                    table.clear(playQueue)
                    selectedQueueIndex = nil
                    refreshQueueUI()
                    favoriteListId = nil
                    favoriteGlobalId = nil
                    kugouSession = {
                        token = state.token,
                        userid = state.userid,
                        dfid = type(state.dfid) == "string" and state.dfid ~= "" and state.dfid or nil,
                    }
                    endQr()
                    task.spawn(webActions.refreshVip)
                    if rememberLogin then
                        if saveSession() then
                            loginStatus:Set("登录状态", "已登录并保存到本地环境本地。")
                        else
                            rememberLogin = false
                            if rememberToggle then rememberToggle:Set(false, true) end
                            local deleted = removeSavedSession()
                            loginStatus:Set("登录状态", deleted and "登录成功，但本地保存失败。" or "本地保存失败，请手动检查并删除登录文件。")
                        end
                    else
                        loginStatus:Set("登录状态", "已登录；未开启记住登录，本次运行结束后清除。")
                    end
                    IslandNotify("", true, nil, "酷狗音乐", "扫码登录成功")
                    openFavorites()
                    return
                end
            end
        end
        if generation == loginGeneration then
            qrMessage.Text = "二维码已超时，请关闭后重新生成。"
            loginStatus:Set("登录状态", "二维码已超时。")
        end
end
MusicSection:AddButton({ Title = "扫码登录酷狗音乐", Description = "使用酷狗音乐扫描二维码并确认", Callback = webActions.login })

MusicSection:AddButton({
    Title = "选择我喜欢的歌曲",
    Description = "在音乐页面读取我喜欢",
    Callback = openFavorites,
})

webActions.logout = function()
        favoritesGeneration += 1
        stopAudio()
        favoriteListId = nil
        favoriteGlobalId = nil
        favoritePage = 1
        favoriteHasNext = false
        searchGeneration += 1
        favoriteIndexGeneration += 1
        favoriteScanRunning = false
        favoriteLookupPending = false
        favoriteIndex = {}
        favoriteComplete = false
        table.clear(playQueue)
        browseTracks = {}
        selectedBrowseIndex = nil
        selectedQueueIndex = nil
        refreshBrowseUI()
        refreshQueueUI()
        kugouSession = nil
        webActions.vipGeneration+=1
        webActions.vipStatus="未登录"
        rememberLogin = false
        if rememberToggle then rememberToggle:Set(false, true) end
        local deleted = storageAvailable() and removeSavedSession()
        endQr()
        if deleted then
            loginStatus:Set("登录状态", "已清除本脚本和本地文件中的登录状态。")
        else
            loginStatus:Set("登录状态", "已清除内存；请检查本地登录文件是否已删除。")
        end
end
MusicSection:AddButton({ Title = "退出当前登录", Description = "只清除本脚本内的登录状态", Callback = webActions.logout })

MusicSection.Body.Parent.Parent.Visible = false
librarySection.Body.Parent.Parent.Visible = false
queueSection.Body.Parent.Parent.Visible = false

do
local function createHtmlMusicUI()
    local html = [=[
<html><style>
.nav { background:#26354d; color:#ffffff; font-size:13px; border-radius:7px; }
</style><body style="background:rgba(17,24,39,0.52);padding:10px;border-radius:10px;">
<h1 style="color:#f3f7ff;font-size:20px;">Ansn  /  酷狗概念版</h1>
<div style="display:flex;gap:4px;">
<button class="nav" onclick="ansn(&quot;navPersonal&quot;)" style="width:23%;height:34px;">个人中心</button>
<button class="nav" onclick="ansn(&quot;navSearch&quot;)" style="width:23%;height:34px;">搜索</button>
<button class="nav" onclick="ansn(&quot;navLibrary&quot;)" style="width:23%;height:34px;">乐库</button>
<button class="nav" onclick="ansn(&quot;queue&quot;)" style="width:23%;height:34px;">队列</button>
</div>
<div id="personalPanel" style="background:rgba(27,42,64,0.68);padding:8px;border-radius:8px;">
<p style="color:#f1f6ff;font-size:16px;">个人中心</p>
<p id="account" style="color:#9cb2d0;font-size:13px;">未登录</p>
<p id="vipStatus" style="color:#d2c18f;font-size:12px;">会员：未登录</p>
<div style="display:flex;gap:4px;">
<button onclick="ansn(&quot;refreshVip&quot;)" style="width:100%;height:32px;background:#30415d;color:#ffffff;font-size:12px;border-radius:7px;">刷新会员</button>
</div>
<p id="cacheStatus" style="color:#9cb2d0;font-size:11px;">本地缓存：最多 40 首，单首不超过 20 MB。</p>
<p id="loginMessage" style="color:#9cb2d0;font-size:12px;">未登录。</p>
<div style="display:flex;gap:4px;">
<button id="login" onclick="ansn(&quot;login&quot;)" style="width:23%;height:32px;background:#287cf0;color:#ffffff;font-size:13px;border-radius:7px;">扫码</button>
<button onclick="ansn(&quot;logout&quot;)" style="width:23%;height:32px;background:#34435c;color:#ffffff;font-size:13px;border-radius:7px;">退出</button>
<button onclick="ansn(&quot;favorites&quot;)" style="width:23%;height:32px;background:#34435c;color:#ffffff;font-size:13px;border-radius:7px;">我喜欢</button>
<button onclick="ansn(&quot;playlists&quot;)" style="width:23%;height:32px;background:#34435c;color:#ffffff;font-size:13px;border-radius:7px;">我的歌单</button>
</div>
<button id="remember" onclick="ansn(&quot;remember&quot;)" style="height:32px;background:#26354d;color:#ffffff;font-size:13px;border-radius:7px;">记住登录：关</button>
<p style="color:#a9bad1;font-size:12px;">记住登录会明文保存，其他脚本或应用可能读取。</p>
</div>
<div id="searchPanel" style="background:rgba(27,42,64,0.68);padding:8px;border-radius:8px;">
<p style="color:#f1f6ff;font-size:16px;">搜索歌曲</p>
<div style="display:flex;gap:5px;">
<input id="search" placeholder="输入歌名或歌手" style="width:72%;height:34px;background:#26334a;color:#ffffff;font-size:14px;border-radius:7px;" />
<button onclick="ansn(&quot;search&quot;)" style="width:24%;height:34px;background:#287cf0;color:#ffffff;font-size:14px;border-radius:7px;">搜索</button>
</div></div>
<div id="libraryPanel" style="background:rgba(27,42,64,0.68);padding:8px;border-radius:8px;">
<p style="color:#f1f6ff;font-size:16px;">乐库</p>
<p style="color:#9cb2d0;font-size:12px;">探索酷狗每日推荐和排行榜</p>
<div style="display:flex;gap:5px;">
<button onclick="ansn(&quot;recommend&quot;)" style="width:48%;height:34px;background:#287cf0;color:#ffffff;font-size:13px;border-radius:7px;">每日推荐</button>
<button onclick="ansn(&quot;ranks&quot;)" style="width:48%;height:34px;background:#34435c;color:#ffffff;font-size:13px;border-radius:7px;">排行榜</button>
</div></div>
<div id="browsePanel" style="background:rgba(27,42,64,0.68);padding:8px;border-radius:8px;">
<div style="display:flex;gap:5px;">
<p id="listTitle" style="width:58%;height:30px;color:#dbeafe;font-size:14px;">歌曲列表</p>
<button onclick="ansn(&quot;prevPage&quot;)" style="width:19%;height:30px;background:#26354d;color:#ffffff;font-size:13px;border-radius:7px;">上一页</button>
<button onclick="ansn(&quot;nextPage&quot;)" style="width:19%;height:30px;background:#26354d;color:#ffffff;font-size:13px;border-radius:7px;">下一页</button>
</div>
<list id="list" style="height:160px;background:#172338;border-radius:8px;"></list>
<div style="display:flex;gap:5px;">
<button onclick="ansn(&quot;addAll&quot;)" style="width:31%;height:32px;background:#26354d;color:#ffffff;font-size:13px;border-radius:7px;">本页入队</button>
<button onclick="ansn(&quot;clear&quot;)" style="width:31%;height:32px;background:#26354d;color:#ffffff;font-size:13px;border-radius:7px;">清空队列</button>
<button onclick="ansn(&quot;stop&quot;)" style="width:34%;height:32px;background:#26354d;color:#ffffff;font-size:13px;border-radius:7px;">停止播放</button>
</div></div>
<p id="status" style="color:#a9bad1;font-size:13px;">请选择歌曲。</p>
<p id="now" style="color:#f3f7ff;font-size:15px;">尚未播放</p>
<p id="lyric" style="color:#a9bad1;font-size:13px;">歌词显示在灵动岛</p>
<div style="display:flex;gap:5px;">
<button onclick="ansn(&quot;lyricMinus&quot;)" style="width:24%;height:30px;background:#26354d;color:#ffffff;font-size:13px;border-radius:7px;">歌词 -0.1s</button>
<p id="offset" style="width:45%;height:30px;color:#a9bad1;font-size:13px;">歌词偏移 0 秒</p>
<button onclick="ansn(&quot;lyricPlus&quot;)" style="width:24%;height:30px;background:#26354d;color:#ffffff;font-size:13px;border-radius:7px;">歌词 +0.1s</button>
</div>
<div style="display:flex;gap:4px;">
<button onclick="ansn(&quot;prev&quot;)" style="width:16%;height:36px;background:#26354d;color:#ffffff;font-size:18px;border-radius:7px;">◀◀</button>
<button id="pause" onclick="ansn(&quot;pause&quot;)" style="width:16%;height:36px;background:#287cf0;color:#ffffff;font-size:18px;border-radius:7px;">▶</button>
<button onclick="ansn(&quot;next&quot;)" style="width:16%;height:36px;background:#26354d;color:#ffffff;font-size:18px;border-radius:7px;">▶▶</button>
<button id="heart" onclick="ansn(&quot;heart&quot;)" style="width:16%;height:36px;background:#26354d;color:#ffffff;font-size:18px;border-radius:7px;">♡</button>
<button id="mode" onclick="ansn(&quot;mode&quot;)" style="width:29%;height:36px;background:#26354d;color:#ffffff;font-size:13px;border-radius:7px;">顺序播放</button>
</div>
</body></html>
]=]
    local htmlSection = MusicTab:AddSection({ Title = "酷狗概念版", Icon = "music", Side = "Full" })
    local screen = htmlSection.Body
    local scroll = screen
    local ids = {}
    local action
    local jsEngine = (function()
local JS = {}
local Undefined = {}
local null = {}

local function lex(src)
    local tokens, pos, length = {}, 1, #src
    local keywords = {var=true, let=true, const=true, ["function"]=true, ["return"]=true, ["if"]=true, ["else"]=true, ["while"]=true, ["for"]=true, ["of"]=true, ["switch"]=true, ["case"]=true, ["default"]=true, ["try"]=true, ["catch"]=true, ["finally"]=true, ["throw"]=true, ["break"]=true, ["continue"]=true, ["typeof"]=true, ["true"]=true, ["false"]=true, ["null"]=true, ["undefined"]=true}
    local function push(kind, value, at) table.insert(tokens, {kind=kind, value=value, pos=at}) end
    while pos <= length do
        local start = pos
        local c, pair = src:sub(pos,pos), src:sub(pos,pos+1)
        if c:match("%s") then pos += 1
        elseif pair == "//" then
            pos += 2
            while pos <= length and src:sub(pos,pos) ~= "\n" do pos += 1 end
        elseif pair == "/*" then
            local finish = src:find("*/", pos+2, true)
            if not finish then error("未结束的注释，位置 "..start, 0) end
            pos = finish+2
        elseif c == '"' or c == "'" then
            local quote, out, closed = c, {}, false
            pos += 1
            while pos <= length do
                local ch = src:sub(pos,pos)
                if ch == quote then pos += 1 closed = true break end
                if ch == "\n" or ch == "\r" then error("字符串不能直接换行，位置 "..start,0) end
                if ch == "\\" then
                    pos += 1
                    local e = src:sub(pos,pos)
                    if e == "" then break end
                    local escapes = {n="\n",r="\r",t="\t",b="\b",f="\f",["\\"]="\\",["'"]="'",['"']='"'}
                    if e == "u" then
                        local hex = src:sub(pos+1,pos+4)
                        if #hex ~= 4 or hex:find("[^%x]") then error("无效 Unicode 转义，位置 "..pos,0) end
                        table.insert(out, utf8.char(tonumber(hex,16)))
                        pos += 4
                    else table.insert(out, escapes[e] or e) end
                else table.insert(out,ch) end
                pos += 1
            end
            if not closed then error("未结束的字符串，位置 "..start,0) end
            push("string",table.concat(out),start)
        elseif c == "`" then
            local out, closed = {}, false
            pos += 1
            while pos <= length do
                local ch=src:sub(pos,pos)
                if ch == "`" then closed=true pos+=1 break end
                if ch == "\\" then
                    pos+=1
                    local e=src:sub(pos,pos)
                    if e == "" then break end
                    local map={n="\n",r="\r",t="\t",['`']='`',['\\']='\\'}
                    table.insert(out,map[e] or e)
                else table.insert(out,ch) end
                pos+=1
            end
            if not closed then error("未结束的模板字符串，位置 "..start,0) end
            push("template",table.concat(out),start)
        elseif c:match("%d") or (c == "." and src:sub(pos+1,pos+1):match("%d")) then
            local rest = src:sub(pos)
            local value = rest:match("^%d+%.?%d*[eE][%+%-]?%d+") or rest:match("^%.%d+[eE][%+%-]?%d+") or rest:match("^%d+%.?%d*") or rest:match("^%.%d+")
            if not value or not tonumber(value) then error("无效数字，位置 "..pos,0) end
            push("number",tonumber(value),pos)
            pos += #value
        elseif c:match("[%a_$]") then
            local word = src:sub(pos):match("^[%a_$][%w_$]*")
            push(keywords[word] and "keyword" or "identifier",word,pos)
            pos += #word
        else
            local triple = src:sub(pos,pos+2)
            if triple == "===" or triple == "!==" then push("operator",triple,pos) pos += 3
            elseif pair == "=>" or pair == "==" or pair == "!=" or pair == "<=" or pair == ">=" or pair == "&&" or pair == "||" or pair == "++" or pair == "--" or pair == "+=" or pair == "-=" then
                push("operator",pair,pos) pos += 2
            elseif c:match("[+%-%*/%%=<>!%.,;%(%){}%[%]:?]") then
                push("symbol",c,pos) pos += 1
            else error("不支持的字符 "..c.."，位置 "..pos,0) end
        end
    end
    push("eof","<eof>",length+1)
    return tokens
end

local function parse(src)
    local tokens, cursor = lex(src), 1
    local expr, statement, block
    local function peek() return tokens[cursor] end
    local function check(value) return peek().value == value end
    local function take() local t = peek() cursor += 1 return t end
    local function accept(value) if check(value) then take() return true end return false end
    local function expect(value)
        if not accept(value) then error("需要 "..value.."，位置 "..peek().pos,0) end
    end
    local function name()
        local t = take()
        if t.kind ~= "identifier" then error("需要标识符，位置 "..t.pos,0) end
        return t.value
    end
    local function params()
        expect("(")
        local out = {}
        if not check(")") then repeat table.insert(out,name()) until not accept(",") end
        expect(")")
        return out
    end
    local function prefix()
        local t = take()
        if t.kind == "number" or t.kind == "string" then return {kind="literal", value=t.value} end
        if t.kind == "template" then
            local parts, cursor, content = {}, 1, t.value
            while true do
                local a,b = content:find("${",cursor,true)
                if not a then table.insert(parts,{literal=content:sub(cursor)}) break end
                table.insert(parts,{literal=content:sub(cursor,a-1)})
                local depth, i, quote, escaped = 1, b+1, nil, false
                while i <= #content and depth > 0 do
                    local ch=content:sub(i,i)
                    if escaped then escaped=false
                    elseif ch == "\\" then escaped=true
                    elseif quote then if ch==quote then quote=nil end
                    elseif ch == '"' or ch == "'" then quote=ch
                    elseif ch == "{" then depth+=1
                    elseif ch == "}" then depth-=1 end
                    i+=1
                end
                if depth~=0 then error("模板表达式未结束",0) end
                local expression=content:sub(b+1,i-2)
                local parsed=parse("return "..expression..";")
                table.insert(parts,{expression=parsed[1].value})
                cursor=i
            end
            return {kind="template",parts=parts}
        end
        if t.value == "true" then return {kind="literal", value=true} end
        if t.value == "false" then return {kind="literal", value=false} end
        if t.value == "null" then return {kind="literal", value=null} end
        if t.value == "undefined" then return {kind="literal", value=Undefined} end
        if t.kind == "identifier" then
            if accept("=>") then
                local body=check("{") and block() or {{kind="return",value=expr(1)}}
                return {kind="function",params={t.value},body=body}
            end
            return {kind="identifier", name=t.value}
        end
        if t.value == "(" then
            local saved = cursor
            local args, possible = {}, true
            if not check(")") then
                while true do
                    if peek().kind ~= "identifier" then possible=false break end
                    table.insert(args,take().value)
                    if not accept(",") then break end
                end
            end
            if possible and accept(")") and accept("=>") then
                local body=check("{") and block() or {{kind="return",value=expr(1)}}
                return {kind="function",params=args,body=body}
            end
            cursor=saved
            local e=expr(1) expect(")") return e
        end
        if t.value == "!" or t.value == "-" or t.value == "+" or t.value == "typeof" then return {kind="unary",op=t.value,value=expr(9)} end
        if t.value == "++" or t.value == "--" then return {kind="update",op=t.value,target=expr(9),prefix=true} end
        if t.value == "function" then
            local optionalName = peek().kind == "identifier" and name() or nil
            return {kind="function", name=optionalName, params=params(), body=block()}
        end
        if t.value == "[" then
            local values = {}
            if not check("]") then repeat table.insert(values,expr(1)) until not accept(",") end
            expect("]")
            return {kind="array", values=values}
        end
        if t.value == "{" then
            local values = {}
            if not check("}") then
                repeat
                    local key = take()
                    if key.kind ~= "identifier" and key.kind ~= "string" and key.kind ~= "number" then error("无效对象键，位置 "..key.pos,0) end
                    expect(":")
                    table.insert(values,{key=tostring(key.value),value=expr(1)})
                until not accept(",")
            end
            expect("}")
            return {kind="object", values=values}
        end
        error("不支持的表达式，位置 "..t.pos,0)
    end
    local precedence = {["="]=1,["+="]=1,["-="]=1,["||"]=3,["&&"]=4,["=="]=5,["!="]=5,["==="]=5,["!=="]=5,["<"]=6,[">"]=6,["<="]=6,[">="]=6,["+"]=7,["-"]=7,["*"]=8,["/"]=8,["%"]=8}
    expr = function(minimum)
        local left = prefix()
        while true do
            if accept(".") then
                left = {kind="member",object=left,key={kind="literal",value=name()}}
            elseif accept("[") then
                local key = expr(1) expect("]")
                left = {kind="member",object=left,key=key}
            elseif accept("(") then
                local args = {}
                if not check(")") then repeat table.insert(args,expr(1)) until not accept(",") end
                expect(")")
                left = {kind="call",callee=left,args=args}
            elseif check("++") or check("--") then
                left = {kind="update",op=take().value,target=left}
            elseif check("?") and minimum <= 2 then
                take()
                local yes = expr(1)
                expect(":")
                left = {kind="conditional",cond=left,yes=yes,no=expr(2)}
            else
                local op = peek().value
                local priority = precedence[op]
                if not priority or priority < minimum then break end
                take()
                local assignment = priority == 1
                left = {kind=assignment and "assign" or "binary",op=op,left=left,right=expr(priority+(assignment and 0 or 1))}
            end
        end
        return left
    end
    block = function()
        expect("{")
        local body = {}
        while not check("}") and peek().kind ~= "eof" do table.insert(body,statement()) end
        expect("}")
        return body
    end
    statement = function()
        if accept(";") then return {kind="empty"} end
        if check("{") then return {kind="block",body=block()} end
        if check("var") or check("let") or check("const") then
            local mode = take().value
            local declarations = {}
            repeat
                local id = name()
                local value = accept("=") and expr(1) or nil
                if mode == "const" and not value then error("const 需要初始化",0) end
                table.insert(declarations,{name=id,value=value})
            until not accept(",")
            accept(";")
            return {kind="declare",mode=mode,values=declarations}
        end
        if accept("return") then
            local value = not check(";") and not check("}") and peek().kind ~= "eof" and expr(1) or nil
            accept(";")
            return {kind="return",value=value}
        end
        if accept("if") then
            expect("(") local cond = expr(1) expect(")")
            local yes = statement()
            local no = accept("else") and statement() or nil
            return {kind="if",cond=cond,yes=yes,no=no}
        end
        if accept("while") then
            expect("(") local cond = expr(1) expect(")")
            return {kind="while",cond=cond,body=statement()}
        end
        if accept("for") then
            expect("(")
            if (check("let") or check("var") or check("const")) and tokens[cursor+1] and tokens[cursor+1].kind=="identifier" and tokens[cursor+2] and tokens[cursor+2].value=="of" then
                local mode=take().value
                local id=name()
                expect("of")
                local iterable=expr(1)
                expect(")")
                return {kind="forof",mode=mode,name=id,iterable=iterable,body=statement()}
            end
            local init
            if accept(";") then init = nil
            elseif check("var") or check("let") or check("const") then
                init = statement()
            else
                init = {kind="expression",value=expr(1)}
                expect(";")
            end
            local cond = not check(";") and expr(1) or nil
            expect(";")
            local update = not check(")") and expr(1) or nil
            expect(")")
            return {kind="for",init=init,cond=cond,update=update,body=statement()}
        end
        if accept("switch") then
            expect("(") local value=expr(1) expect(")") expect("{")
            local cases={}
            while not check("}") and peek().kind~="eof" do
                local match
                if accept("case") then match=expr(1) expect(":")
                elseif accept("default") then expect(":")
                else error("需要 case 或 default，位置 "..peek().pos,0) end
                local body={}
                while not check("case") and not check("default") and not check("}") and peek().kind~="eof" do table.insert(body,statement()) end
                table.insert(cases,{match=match,body=body})
            end
            expect("}")
            return {kind="switch",value=value,cases=cases}
        end
        if accept("try") then
            local body=block()
            local catchName,catchBody,finallyBody
            if accept("catch") then expect("(") catchName=name() expect(")") catchBody=block() end
            if accept("finally") then finallyBody=block() end
            if not catchBody and not finallyBody then error("try 缺少 catch 或 finally",0) end
            return {kind="try",body=body,catchName=catchName,catchBody=catchBody,finallyBody=finallyBody}
        end
        if accept("throw") then
            local value=expr(1)
            accept(";")
            return {kind="throw",value=value}
        end
        if accept("break") then accept(";") return {kind="break"} end
        if accept("continue") then accept(";") return {kind="continue"} end
        if accept("function") then
            local id = name()
            return {kind="functionDecl",name=id,params=params(),body=block()}
        end
        local value = expr(1)
        accept(";")
        return {kind="expression",value=value}
    end
    local body = {}
    while peek().kind ~= "eof" do table.insert(body,statement()) end
    return body
end

local function truthy(v)
    return v ~= false and v ~= null and v ~= Undefined and v ~= nil and v ~= 0 and v ~= "" and not (type(v) == "number" and v ~= v)
end
local function toString(v)
    if v == Undefined or v == nil then return "undefined" end
    if v == null then return "null" end
    if v == true then return "true" end
    if v == false then return "false" end
    return tostring(v)
end
local function number(v)
    if v == null then return 0 end
    if v == true then return 1 end
    if v == false then return 0 end
    if v == Undefined or v == nil then return 0/0 end
    if type(v) == "string" and v:match("^%s*$") then return 0 end
    return tonumber(v) or 0/0
end
local function environment(parent,isFunction)
    local env={values={},constants={},parent=parent}
    env.varScope=(not parent or isFunction) and env or parent.varScope
    return env
end
local function lookup(env,key)
    while env do
        local value = rawget(env.values,key)
        if value ~= nil then return value end
        env = env.parent
    end
    return Undefined
end
local function setName(env,key,value)
    local top = env
    while env do
        if rawget(env.values,key) ~= nil then
            if env.constants[key] then error("不能修改 const："..key,0) end
            env.values[key]=value
            return
        end
        top,env=env,env.parent
    end
    top.values[key]=value
end

local function execute(source, supplied, limit, context)
    local tree = parse(source)
    local root = context or environment(nil)
    local function stringify(value, seen)
        if value == Undefined then return nil end
        if value == null then return "null" end
        if type(value) == "boolean" then return value and "true" or "false" end
        if type(value) == "number" then return (value ~= value or value == math.huge or value == -math.huge) and "null" or tostring(value) end
        if type(value) == "string" then
            local escaped = value:gsub('[%z\1-\31\\"]', function(c)
                local named = {['"']='\\"', ['\\']='\\\\', ['\n']='\\n', ['\r']='\\r', ['\t']='\\t', ['\b']='\\b', ['\f']='\\f'}
                return named[c] or string.format("\\u%04x", string.byte(c))
            end)
            return '"'..escaped..'"'
        end
        if type(value) ~= "table" or value.jsfunction then return nil end
        if seen[value] then error("无法序列化循环引用",0) end
        seen[value]=true
        local parts={}
        if rawget(value,"__ansn_array") then
            for i=0, math.max(0,(tonumber(value.length) or 0))-1 do
                local item=value[i]
                if item==nil then item=Undefined end
                table.insert(parts,stringify(item,seen) or "null")
            end
            seen[value]=nil
            return "["..table.concat(parts,",").."]"
        end
        for key,item in pairs(value) do
            if type(key)=="string" then
                local encoded=stringify(item,seen)
                if encoded then table.insert(parts,(stringify(key,seen) or '""')..":"..encoded) end
            end
        end
        seen[value]=nil
        return "{"..table.concat(parts,",").."}"
    end
    if not root.values.JSON then root.values.JSON={stringify=function(value) return stringify(value,{}) or Undefined end} end
    if not root.values.Math then
        root.values.Math={
            PI=math.pi,
            abs=function(x) return math.abs(number(x)) end,
            floor=function(x) return math.floor(number(x)) end,
            ceil=function(x) return math.ceil(number(x)) end,
            round=function(x) return math.floor(number(x)+0.5) end,
            max=function(...) local x=-math.huge for i=1,select("#",...) do local n=number(select(i,...)) if n~=n then return n end x=math.max(x,n) end return x end,
            min=function(...) local x=math.huge for i=1,select("#",...) do local n=number(select(i,...)) if n~=n then return n end x=math.min(x,n) end return x end,
            pow=function(x,y) return number(x)^number(y) end,
        }
    end
    for k,v in pairs(supplied or {}) do root.values[k]=v end
    local remaining = math.clamp(tonumber(limit) or 50000, 100, 1000000)
    local evaluate, runStatement, runBlock, invoke
    local function step()
        remaining -= 1
        if remaining <= 0 then error("JavaScript 运行步数超限",0) end
    end
    local function getMember(target,key)
        if type(target) == "string" and key == "length" then
            local count=0
            local ok=pcall(function() for _, code in utf8.codes(target) do count += code > 0xFFFF and 2 or 1 end end)
            return ok and count or #target
        end
        if target == null or target == Undefined or type(target) ~= "table" then error("无法读取属性",0) end
        if rawget(target,"__ansn_array") and (key=="map" or key=="filter" or key=="forEach" or key=="some" or key=="every") then
            return function(callback)
                if type(callback)~="function" and not (type(callback)=="table" and callback.jsfunction) then error("数组回调不是函数",0) end
                local count=tonumber(target.length) or 0
                local result={length=key=="map" and count or 0,__ansn_array=true}
                for i=0,count-1 do
                    step()
                    if rawget(target,i)~=nil then
                        local value=target[i]
                        local answer=invoke(callback,{value,i,target})
                        if key=="map" then result[i]=answer
                        elseif key=="filter" and truthy(answer) then result[result.length]=value result.length+=1
                        elseif key=="some" and truthy(answer) then return true
                        elseif key=="every" and not truthy(answer) then return false end
                    end
                end
                if key=="forEach" then return Undefined end
                if key=="some" then return false end
                if key=="every" then return true end
                return result
            end
        end
        if rawget(target,"__ansn_array") and key == "push" then
            return function(...)
                for _, item in ipairs({...}) do
                    local n=tonumber(target.length) or 0
                    target[n]=item
                    target.length=n+1
                end
                return target.length
            end
        end
        if rawget(target,"__ansn_array") and key == "pop" then
            return function()
                local n=tonumber(target.length) or 0
                if n<=0 then return Undefined end
                local item=target[n-1]
                target[n-1]=nil
                target.length=n-1
                return item == nil and Undefined or item
            end
        end
        local value = target[key]
        return value == nil and Undefined or value
    end
    local function setTarget(target,env,value)
        if target.kind == "identifier" then setName(env,target.name,value)
        elseif target.kind == "member" then
            local obj,key = evaluate(target.object,env),evaluate(target.key,env)
            if type(obj) ~= "table" or obj == null or obj == Undefined then error("无法写入属性",0) end
            obj[key] = value
        else error("无效赋值目标",0) end
        return value
    end
    local function makeFunction(node,env)
        local fn={jsfunction=true,node=node,closure=env}
        if node.kind == "function" and node.name then
            local localEnv=environment(env)
            localEnv.values[node.name]=fn
            fn.closure=localEnv
        end
        return fn
    end
    evaluate = function(node,env)
        step()
        local k = node.kind
        if k == "literal" then return node.value end
        if k == "identifier" then return lookup(env,node.name) end
        if k == "template" then
            local out={}
            for _,part in ipairs(node.parts) do table.insert(out,part.literal or toString(evaluate(part.expression,env))) end
            return table.concat(out)
        end
        if k == "function" then return makeFunction(node,env) end
        if k == "object" then
            local obj={}
            for _,item in ipairs(node.values) do obj[item.key]=evaluate(item.value,env) end
            return obj
        end
        if k == "array" then
            local obj={length=#node.values,__ansn_array=true}
            for i,item in ipairs(node.values) do obj[i-1]=evaluate(item,env) end
            return obj
        end
        if k == "member" then return getMember(evaluate(node.object,env),evaluate(node.key,env)) end
        if k == "conditional" then
            if truthy(evaluate(node.cond,env)) then return evaluate(node.yes,env) end
            return evaluate(node.no,env)
        end
        if k == "unary" then
            local v=evaluate(node.value,env)
            if node.op == "typeof" then
                if v == Undefined then return "undefined" end
                if v == null then return "object" end
                if type(v) == "table" and v.jsfunction then return "function" end
                local t=type(v)
                if t == "table" then return "object" end
                return t
            end
            if node.op == "!" then return not truthy(v) end
            if node.op == "-" then return -number(v) end
            return number(v)
        end
        if k == "assign" then
            local right = evaluate(node.right,env)
            if node.op ~= "=" then
                local left = evaluate(node.left,env)
                if node.op == "+=" then right = (type(left)=="string" or type(right)=="string") and (toString(left)..toString(right)) or (number(left)+number(right))
                else right=number(left)-number(right) end
            end
            return setTarget(node.left,env,right)
        end
        if k == "update" then
            local old=number(evaluate(node.target,env))
            local newValue=old+(node.op=="++" and 1 or -1)
            setTarget(node.target,env,newValue)
            return node.prefix and newValue or old
        end
        if k == "binary" then
            local a=evaluate(node.left,env)
            if node.op == "&&" then if truthy(a) then return evaluate(node.right,env) else return a end end
            if node.op == "||" then if truthy(a) then return a else return evaluate(node.right,env) end end
            local b=evaluate(node.right,env)
            local op=node.op
            if op == "+" then return (type(a)=="string" or type(b)=="string") and (toString(a)..toString(b)) or (number(a)+number(b)) end
            if op == "-" then return number(a)-number(b) end
            if op == "*" then return number(a)*number(b) end
            if op == "/" then return number(a)/number(b) end
            if op == "%" then
                local x,y=number(a),number(b)
                if y==0 or x==math.huge or x==-math.huge then return 0/0 end
                if y==math.huge or y==-math.huge then return x end
                return math.fmod(x,y)
            end
            if op == "===" then return a==b end
            if op == "!==" then return a~=b end
            if op == "==" or op == "!=" then
                local same = a==b or ((a==null or a==Undefined) and (b==null or b==Undefined))
                if not same and ((type(a)=="number" and type(b)=="string") or (type(a)=="string" and type(b)=="number") or type(a)=="boolean" or type(b)=="boolean") then same=number(a)==number(b) end
                if op == "!=" then return not same end
                return same
            end
            if type(a) ~= "string" or type(b) ~= "string" then a,b=number(a),number(b) end
            if op == "<" then return a<b end
            if op == ">" then return a>b end
            if op == "<=" then return a<=b end
            if op == ">=" then return a>=b end
        end
        if k == "call" then
            local fn = evaluate(node.callee,env)
            local args = {}
            for i,arg in ipairs(node.args) do args[i]=evaluate(arg,env) end
            return invoke(fn,args)
        end
        error("不支持表达式 "..tostring(k),0)
    end
    invoke = function(fn,args)
        if type(fn) == "function" then local result=fn(table.unpack(args)) return result == nil and Undefined or result end
        if type(fn) ~= "table" or not fn.jsfunction then error("目标不是函数",0) end
        local child=environment(fn.closure,true)
        for i,key in ipairs(fn.node.params) do child.values[key]=args[i] == nil and Undefined or args[i] end
        local returned,value=runBlock(fn.node.body,child)
        if returned == "break" or returned == "continue" then error("循环控制不能跨越函数",0) end
        if returned then return value end
        return Undefined
    end
    runBlock = function(body,env)
        for _,node in ipairs(body) do
            if node.kind == "functionDecl" then env.values[node.name]=makeFunction(node,env) end
        end
        for _,node in ipairs(body) do
            local returned,value=runStatement(node,env)
            if returned then return returned,value end
        end
        return false,Undefined
    end
    runStatement = function(node,env)
        step()
        local k=node.kind
        if k == "empty" then return false end
        if k == "block" then return runBlock(node.body,environment(env)) end
        if k == "declare" then
            for _,item in ipairs(node.values) do
                local value = Undefined
                if item.value then value=evaluate(item.value,env) end
                local target=node.mode == "var" and env.varScope or env
                if node.mode~="var" or item.value or rawget(target.values,item.name)==nil then target.values[item.name]=value end
                if node.mode == "const" then target.constants[item.name]=true end
            end
            return false
        end
        if k == "expression" then evaluate(node.value,env) return false end
        if k == "return" then
            if node.value then return true,evaluate(node.value,env) end
            return true,Undefined
        end
        if k == "functionDecl" then env.values[node.name]=makeFunction(node,env) return false end
        if k == "if" then
            if truthy(evaluate(node.cond,env)) then return runStatement(node.yes,env) end
            if node.no then return runStatement(node.no,env) end
            return false
        end
        if k == "break" or k == "continue" then return k end
        if k == "while" then
            while truthy(evaluate(node.cond,env)) do
                step()
                local flow,value=runStatement(node.body,env)
                if flow == "break" then break end
                if flow and flow ~= "continue" then return flow,value end
            end
            return false
        end
        if k == "throw" then error({__ansnThrown=true,value=evaluate(node.value,env)},0) end
        if k == "try" then
            local ok,flow,value=pcall(runBlock,node.body,environment(env))
            if not ok and tostring(flow):find("JavaScript 运行步数超限",1,true) then error(flow,0) end
            if not ok and node.catchBody then
                local catchEnv=environment(env)
                local thrown = tostring(flow)
                if type(flow)=="table" and flow.__ansnThrown then thrown=flow.value end
                catchEnv.values[node.catchName]=thrown
                ok,flow,value=pcall(runBlock,node.catchBody,catchEnv)
            end
            if node.finallyBody then
                local finalOk,finalFlow,finalValue=pcall(runBlock,node.finallyBody,environment(env))
                if not finalOk then error(finalFlow,0) end
                if finalFlow then return finalFlow,finalValue end
            end
            if not ok then error(flow,0) end
            return flow,value
        end
        if k == "switch" then
            local input=evaluate(node.value,env)
            local chosen,default
            for i,case in ipairs(node.cases) do
                if case.match and evaluate(case.match,env)==input then chosen=i break end
                if not case.match then default=i end
            end
            chosen=chosen or default
            if chosen then
                local switchEnv=environment(env)
                for i=chosen,#node.cases do
                    local flow,value=runBlock(node.cases[i].body,switchEnv)
                    if flow=="break" then return false end
                    if flow then return flow,value end
                end
            end
            return false
        end
        if k == "forof" then
            local value=evaluate(node.iterable,env)
            local items={}
            if type(value)=="table" and rawget(value,"__ansn_array") then
                for i=0,(tonumber(value.length) or 0)-1 do items[#items+1]=value[i]==nil and Undefined or value[i] end
            elseif type(value)=="string" then
                for _,code in utf8.codes(value) do table.insert(items,utf8.char(code)) end
            else error("for...of 的值不可迭代",0) end
            for _,item in ipairs(items) do
                step()
                local iteration=environment(env)
                iteration.values[node.name]=item
                if node.mode=="const" then iteration.constants[node.name]=true end
                local flow,result=runStatement(node.body,iteration)
                if flow=="break" then break end
                if flow and flow~="continue" then return flow,result end
            end
            return false
        end
        if k == "for" then
            local loopEnv=environment(env)
            if node.init then runStatement(node.init,loopEnv) end
            while not node.cond or truthy(evaluate(node.cond,loopEnv)) do
                step()
                local flow,value=runStatement(node.body,loopEnv)
                if flow == "break" then break end
                if flow and flow ~= "continue" then return flow,value end
                if node.update then evaluate(node.update,loopEnv) end
            end
            return false
        end
        error("不支持语句 "..tostring(k),0)
    end
    local returned,value=runBlock(tree,root)
    if returned == "break" or returned == "continue" then error("循环外不允许 "..returned,0) end
    if returned then return value,root.values end
    return Undefined,root.values
end

JS.parse = parse
JS.execute = execute
JS.newContext = function(globals)
    local env=environment(nil)
    for k,v in pairs(globals or {}) do env.values[k]=v end
    return env
end
JS.undefined = Undefined
JS.null = null
return JS
    end)()
    local currentView = "results"
    local queuePage = 1
    local queuePageSize = 20
    local function decode(s)
        local named={lt="<",gt=">",quot='"',apos="'",nbsp=utf8.char(160),amp="&"}
        return (s:gsub("&(#?[xX]?[%w]+);", function(entity)
            if named[entity] then return named[entity] end
            local hex=entity:match("^#[xX](%x+)$")
            local dec=entity:match("^#(%d+)$")
            local num=hex and tonumber(hex,16) or (dec and tonumber(dec))
            if num and num>0 and num<=0x10FFFF and not (num>=0xD800 and num<=0xDFFF) then
                local ok,value=pcall(utf8.char,num)
                if ok then return value end
            end
            return "&"..entity..";"
        end))
    end
    local function escape(s)
        return tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"):gsub("'", "&#39;")
    end
    local function attrs(raw)
        local result, i, n = {}, 1, #raw
        while i<=n do
            local a,b,key=raw:find("([%w_:%-]+)",i)
            if not a then break end
            i=b+1
            while i<=n and raw:sub(i,i):match("%s") do i+=1 end
            local value=""
            if raw:sub(i,i)=="=" then
                i+=1
                while i<=n and raw:sub(i,i):match("%s") do i+=1 end
                local q=raw:sub(i,i)
                if q=='"' or q=="'" then
                    local finish=raw:find(q,i+1,true)
                    if not finish then break end
                    value=raw:sub(i+1,finish-1)
                    i=finish+1
                else
                    local finish=i
                    while finish<=n and not raw:sub(finish,finish):match("[%s/>]") do finish+=1 end
                    value=raw:sub(i,finish-1)
                    i=finish
                end
            end
            result[key:lower()]=decode(value)
        end
        return result
    end
    local function styles(raw)
        local result={}
        for key,value in (raw or ""):gmatch("([%w%-]+)%s*:%s*([^;]+)") do
            key=key:lower()
            if key=="background-color" then key="background" end
            result[key]=value:match("^%s*(.-)%s*$")
        end
        return result
    end
    local cssRules, initialScripts = {}, {}
    html = html:gsub("<script%s*[^>]*>(.-)</script%s*>",function(code)
        table.insert(initialScripts,code)
        return ""
    end)
    local function mediaMatches(query)
        local camera=workspace.CurrentCamera
        local width=camera and camera.ViewportSize.X or 0
        local height=camera and camera.ViewportSize.Y or 0
        for rule,value in query:gmatch("%(%s*([%w%-]+)%s*:%s*(%d+)px%s*%)") do
            value=tonumber(value)
            if rule=="min-width" and width<value then return false end
            if rule=="max-width" and width>value then return false end
            if rule=="min-height" and height<value then return false end
            if rule=="max-height" and height>value then return false end
        end
        return true
    end
    local function parseSheet(block)
        block=block:gsub("/%*.-%*/","")
        local i=1
        while i<=#block do
            local open=block:find("{",i,true)
            if not open then break end
            local selector=block:sub(i,open-1):match("^%s*(.-)%s*$")
            local depth,j=1,open+1
            while j<=#block and depth>0 do
                local c=block:sub(j,j)
                if c=="{" then depth+=1 elseif c=="}" then depth-=1 end
                j+=1
            end
            if depth~=0 then break end
            local body=block:sub(open+1,j-2)
            if selector:sub(1,6)=="@media" then
                if mediaMatches(selector:sub(7)) then parseSheet(body) end
            elseif selector:sub(1,1)~="@" then
                local declarations=styles(body)
                for item in selector:gmatch("[^,]+") do
                    item=item:match("^%s*(.-)%s*$")
                    local score=0
                    for part in item:gmatch("%S+") do
                        local _,ids=part:gsub("#","")
                        local _,classes=part:gsub("[%.:]","")
                        score+=ids*100+classes*10
                        if part:match("^[%a][%w_%-]*") then score+=1 end
                    end
                    table.insert(cssRules,{selector=item,declarations=declarations,priority=score})
                end
            end
            i=j
        end
    end
    html=html:gsub("<style%s*[^>]*>(.-)</style%s*>",function(block) parseSheet(block) return "" end)
    local function simpleMatches(selector,tag,a)
        if selector==":root" then return tag=="html" end
        if selector:find(":hover",1,true) then
            if not a.__hover then return false end
            selector=selector:gsub(":hover","")
        end
        local initial=selector:match("^[%a][%w_%-]*")
        local pos=1
        if initial then
            if tag~=initial:lower() then return false end
            pos=#initial+1
        elseif selector:sub(1,1)=="*" then pos=2 end
        local hasPart=initial~=nil or pos==2
        while pos<=#selector do
            local prefix=selector:sub(pos,pos)
            if prefix~="#" and prefix~="." then return false end
            local ident=selector:sub(pos+1):match("^[%w_%-]+")
            if not ident then return false end
            if prefix=="#" then
                if a.id~=ident then return false end
            else
                local found=false
                for class in tostring(a.class or ""):gmatch("%S+") do if class==ident then found=true break end end
                if not found then return false end
            end
            hasPart=true
            pos+=#ident+1
        end
        return hasPart
    end
    local function selectorMatches(selector,tag,a,ancestors)
        selector=selector:gsub("%s*>%s*"," > ")
        local parts={}
        for part in selector:gmatch("%S+") do table.insert(parts,part) end
        if #parts==0 or not simpleMatches(parts[#parts],tag,a) then return false end
        local at,i=#ancestors,#parts-1
        while i>=1 do
            local direct=parts[i]==">"
            if direct then i-=1 end
            if i<1 then return false end
            local found=false
            while at>=1 do
                local item=ancestors[at]
                at-=1
                if item.attrs and simpleMatches(parts[i],item.tag,item.attrs) then found=true break end
                if direct then break end
            end
            if not found then return false end
            i-=1
        end
        return true
    end
    local function computedStyles(tag,a,ancestors)
        local result,priority={},{}
        local inherited=ancestors[#ancestors] and ancestors[#ancestors].css or nil
        if inherited then
            for k,v in pairs(inherited) do
                if k=="color" or k=="font-size" or k=="font-weight" or k=="text-align" or k:sub(1,2)=="--" then result[k]=v end
            end
        end
        local function apply(declarations,base)
            for key,value in pairs(declarations) do
                local important=value:match("!%s*important%s*$")~=nil
                local actual=value:gsub("%s*!%s*important%s*$","")
                local score=base+(important and 100000 or 0)
                if not priority[key] or score>=priority[key] then result[key],priority[key]=actual,score end
            end
        end
        for _,rule in ipairs(cssRules) do if selectorMatches(rule.selector,tag,a,ancestors) then apply(rule.declarations,rule.priority) end end
        apply(styles(a.style),1000)
        for key,value in pairs(result) do
            if key:sub(1,2)~="--" then
                local resolved=value:gsub("var%(%s*(%-%-[%w%-]+)%s*,%s*([^%(%)]+)%s*%)",function(variable,fallback) return result[variable] or fallback:match("^%s*(.-)%s*$") end)
                result[key]=resolved:gsub("var%(%s*(%-%-[%w%-]+)%s*%)",function(variable) return result[variable] or "" end)
            end
        end
        return result
    end
    local function color(value,fallback)
        local hex=type(value)=="string" and value:match("^#(%x%x%x%x%x%x)$")
        if hex then return Color3.fromRGB(tonumber(hex:sub(1,2),16),tonumber(hex:sub(3,4),16),tonumber(hex:sub(5,6),16)) end
        local short=type(value)=="string" and value:match("^#(%x%x%x)$")
        if short then return Color3.fromRGB(tonumber(short:sub(1,1)..short:sub(1,1),16),tonumber(short:sub(2,2)..short:sub(2,2),16),tonumber(short:sub(3,3)..short:sub(3,3),16)) end
        local r,g,b
        if type(value)=="string" then r,g,b=value:match("^rgba?%(%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)") end
        if r and g and b then return Color3.fromRGB(math.clamp(tonumber(r),0,255),math.clamp(tonumber(g),0,255),math.clamp(tonumber(b),0,255)) end
        local names={red={255,0,0},white={255,255,255},black={0,0,0},blue={0,0,255},green={0,128,0}}
        local v=names[value]
        if v then return Color3.fromRGB(v[1],v[2],v[3]) end
        return fallback
    end
    local function pixels(value,fallback)
        return (type(value)=="string" and tonumber(value:match("^%s*(%d+)%s*px%s*$"))) or fallback
    end
    local function backgroundOpacity(value)
        if type(value)~="string" or value:lower()=="transparent" then return 1 end
        local alpha=tonumber(value:match("^rgba%(%s*%d+%s*,%s*%d+%s*,%s*%d+%s*,%s*([%d%.]+)%s*%)$"))
        return alpha and (1-math.clamp(alpha,0,1)) or 0
    end
    local records = setmetatable({}, {__mode="k"})
    local listeners = setmetatable({}, {__mode="k"})
    local proxyTargets = setmetatable({}, {__mode="k"})
    local nextNodeOrder = 0
    local hasHover = false
    for _,rule in ipairs(cssRules) do if rule.selector:find(":hover",1,true) then hasHover=true break end end
    local jsContext = jsEngine.newContext({})
    local runJavaScript, domProxy
    local function textObject(target)
        return target and (target:IsA("TextLabel") or target:IsA("TextButton") or target:IsA("TextBox"))
    end
    local function applyTextStyle(object,tag,s)
        if not textObject(object) then return end
        object.TextColor3=color(s.color,Color3.fromRGB(240,245,255))
        if s.background then
            object.BackgroundColor3=color(s.background,Color3.fromRGB(25,35,53))
            object.BackgroundTransparency=0
            local alpha=tonumber(s.background:match("^rgba%(%s*%d+%s*,%s*%d+%s*,%s*%d+%s*,%s*([%d%.]+)%s*%)$"))
            if alpha then object.BackgroundTransparency=1-math.clamp(alpha,0,1) end
            if s.background=="transparent" then object.BackgroundTransparency=1 end
        else
            object.BackgroundTransparency=1
        end
        if s.display then object.Visible=s.display~="none" end
        object.TextSize=math.clamp(pixels(s["font-size"],14),10,72)
        local bold=s["font-weight"]=="bold" or (tonumber(s["font-weight"]) or 0)>=600
        if s["font-weight"]==nil then bold=tag=="h1" or tag=="h2" or tag=="button" end
        object.Font=bold and Enum.Font.BuilderSansBold or Enum.Font.BuilderSans
        local align=s["text-align"]
        if align=="center" then object.TextXAlignment=Enum.TextXAlignment.Center
        elseif align=="right" or align=="end" then object.TextXAlignment=Enum.TextXAlignment.Right
        elseif align=="left" or align=="start" then object.TextXAlignment=Enum.TextXAlignment.Left
        else object.TextXAlignment=(tag=="button" or tag=="select") and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left end
        local record=records[object]
    end
    local function updateClass(target,class,enable)
        local record=records[target]
        if not record or type(class)~="string" or class=="" or class:find("%s") then return end
        local out,seen={},false
        for existing in tostring(record.attrs.class or ""):gmatch("%S+") do
            if existing==class then seen=true if enable then table.insert(out,existing) end else table.insert(out,existing) end
        end
        if enable and not seen then table.insert(out,class) end
        record.attrs.class=table.concat(out," ")
        record.css=computedStyles(record.tag,record.attrs,record.ancestors)
        applyTextStyle(target,record.tag,record.css)
        target.Visible=record.attrs.hidden==nil and record.css.display~="none"
    end
    domProxy = function(target)
        if not target then return jsEngine.null end
        local classes={
            add=function(class) updateClass(target,tostring(class),true) end,
            remove=function(class) updateClass(target,tostring(class),false) end,
            contains=function(class)
                local record=records[target]
                for c in tostring(record and record.attrs.class or ""):gmatch("%S+") do if c==tostring(class) then return true end end
                return false
            end,
        }
        local proxy=setmetatable({}, {
            __index=function(_,key)
                if (key=="textContent" or key=="innerText" or key=="value") and textObject(target) then return target.Text end
                if key=="classList" then return classes end
                if key=="id" then local r=records[target] return r and (r.attrs.id or "") or "" end
                if key=="appendChild" then return function(child)
                    local node=proxyTargets[child]
                    if not node then error("appendChild 需要元素",0) end
                    local parentRecord,record=records[target],records[node]
                    if not record then error("元素不存在",0) end
                    local ancestors={}
                    if parentRecord then
                        ancestors=table.clone(parentRecord.ancestors)
                        table.insert(ancestors,{tag=parentRecord.tag,attrs=parentRecord.attrs,css=parentRecord.css})
                    end
                    record.ancestors=ancestors
                    record.css=computedStyles(record.tag,record.attrs,ancestors)
                    applyTextStyle(node,record.tag,record.css)
                    node.Parent=target
                    return child
                end end
                if key=="className" then local r=records[target] return r and (r.attrs.class or "") or "" end
                if key=="addEventListener" then return function(event,fn)
                    if event~="click" or (type(fn)~="function" and not (type(fn)=="table" and fn.jsfunction)) then return end
                    listeners[target]=listeners[target] or {}
                    table.insert(listeners[target],fn)
                end end
            end,
            __newindex=function(_,key,value)
                if (key=="textContent" or key=="innerText" or key=="value") and textObject(target) then target.Text=tostring(value)
                elseif key=="id" then
                    local r=records[target]
                    if r then
                        if r.attrs.id and ids[r.attrs.id]==target then ids[r.attrs.id]=nil end
                        r.attrs.id=tostring(value)
                        ids[r.attrs.id]=target
                    end
                elseif key=="className" then
                    local r=records[target]
                    if r then r.attrs.class=tostring(value) r.css=computedStyles(r.tag,r.attrs,r.ancestors) applyTextStyle(target,r.tag,r.css) target.Visible=r.attrs.hidden==nil and r.css.display~="none" end
                end
            end,
        })
        proxyTargets[proxy]=target
        return proxy
    end
    local function queryAll(selector)
        local matches={}
        selector=tostring(selector)
        for object,record in pairs(records) do
            if object.Parent and selectorMatches(selector,record.tag,record.attrs,record.ancestors) then table.insert(matches,object) end
        end
        table.sort(matches,function(a,b) return records[a].order<records[b].order end)
        local result={__ansn_array=true,length=#matches}
        for i,object in ipairs(matches) do result[i-1]=domProxy(object) end
        return result
    end
    local function createElement(tag)
        tag=tostring(tag):lower()
        local containers={div=true,section=true,article=true,form=true,ul=true,ol=true,li=true}
        local isContainer=containers[tag]==true
        local class=isContainer and "Frame" or (tag=="button" and "TextButton" or (tag=="input" and "TextBox" or "TextLabel"))
        local object=Instance.new(class)
        object.Size=UDim2.new(1,0,0,0)
        object.AutomaticSize=Enum.AutomaticSize.Y
        object.BackgroundTransparency=1
        object.BorderSizePixel=0
        object.ZIndex=2
        nextNodeOrder+=1
        object.LayoutOrder=nextNodeOrder
        local a={}
        local css=computedStyles(tag,a,{})
        records[object]={tag=tag,attrs=a,css=css,ancestors={},order=nextNodeOrder}
        if isContainer then
            local layout=Instance.new("UIListLayout")
            layout.SortOrder=Enum.SortOrder.LayoutOrder
            layout.Parent=object
        else
            object.Text=""
            object.TextWrapped=true
            object.TextYAlignment=Enum.TextYAlignment.Center
            applyTextStyle(object,tag,css)
        end
        if tag=="button" then
            object.Activated:Connect(function()
                for _,fn in ipairs(listeners[object] or {}) do
                    runJavaScript("__ansn_callback(__ansn_event);",{__ansn_callback=fn,__ansn_event={type="click",target=domProxy(object)}})
                end
            end)
        end
        return domProxy(object)
    end
    local document = {
        createElement=createElement,
        getElementById=function(id) return domProxy(ids[tostring(id)]) end,
        querySelector=function(selector) return queryAll(selector)[0] or jsEngine.null end,
        querySelectorAll=function(selector) return queryAll(selector) end,
    }
    runJavaScript = function(code,extra)
        local globals={document=document,ansn=function(command) if type(command)=="string" and action then action(command) end end}
        for key,value in pairs(extra or {}) do globals[key]=value end
        local ok,message=pcall(jsEngine.execute,code,globals,20000,jsContext)
        if not ok then songStatus.Text="JavaScript 执行失败："..tostring(message):sub(1,120) end
        return ok
    end
    local function findTag(source,start)
        local first=source:find("<",start,true)
        if not first then return nil end
        local quote,at=nil,first+1
        while at<=#source do
            local ch=source:sub(at,at)
            if quote then if ch==quote then quote=nil end
            elseif ch=='"' or ch=="'" then quote=ch
            elseif ch==">" then return first,at end
            at+=1
        end
        return nil
    end
    local function render(source,parent)
        local stack={{tag="root",object=parent,attrs={},css={}}}
        local order,position=0,1
        local containers={html=true,body=true,div=true,list=true,section=true,header=true,footer=true,main=true,article=true,nav=true,aside=true,form=true,ul=true,ol=true,li=true,table=true,thead=true,tbody=true,tr=true,td=true,th=true}
        local texts={p=true,h1=true,h2=true,h3=true,h4=true,h5=true,h6=true,span=true,button=true,input=true,textarea=true,a=true,select=true,img=true,video=true}
        local void={input=true,img=true,br=true,hr=true,meta=true,link=true}
        local inline={span=true,strong=true,b=true,i=true,em=true,u=true,small=true}
        while true do
            local first,last=findTag(source,position)
            if not first then break end
            local top=stack[#stack]
            local content=decode(source:sub(position,first-1))
            if top.option then
                if content:match("%S") then top.option.text..=content:gsub("%s+"," "):match("^%s*(.-)%s*$") end
            elseif top.text and content~="" then
                local text=content:gsub("%s+"," ")
                if top.object.Text=="" then text=text:gsub("^%s+","") end
                top.object.Text..=text
            elseif top.attrs and top.tag~="root" and content:match("%S") then
                local label=Instance.new("TextLabel")
                label.Text=content:gsub("%s+"," "):match("^%s*(.-)%s*$")
                label.Size=UDim2.new(1,0,0,0)
                label.AutomaticSize=Enum.AutomaticSize.Y
                label.BackgroundTransparency=1
                label.BorderSizePixel=0
                label.TextWrapped=true
                label.TextTruncate=Enum.TextTruncate.AtEnd
                label.TextYAlignment=Enum.TextYAlignment.Center
                label.ZIndex=2
                applyTextStyle(label,"p",top.css or {})
                order+=1
                label.LayoutOrder=order
                label.Parent=top.object
            end
            local rawTag=source:sub(first+1,last-1)
            local closing,tag,raw=rawTag:match("^%s*(/?)%s*([%w]+)(.-)$")
            if tag then
                tag=tag:lower()
                if tag=="br" and closing~="/" then
                    if top.text then top.object.Text..="\n" end
                elseif inline[tag] and top.text and closing~="/" then
                    table.insert(stack,{tag=tag,object=top.object,text=true,inline=true,attrs=attrs(raw),css=top.css})
                elseif inline[tag] and closing=="/" and #stack>1 and stack[#stack].tag==tag and stack[#stack].inline then
                    table.remove(stack)
                elseif tag=="option" then
                    if closing=="/" then
                        if #stack>1 and stack[#stack].tag=="option" then
                            local current=table.remove(stack).option
                            if current and current.owner then
                                table.insert(current.owner.options,current.text)
                                if #current.owner.options==1 then current.owner.button.Text=current.text end
                            end
                        end
                    elseif top.selectState then
                        table.insert(stack,{tag="option",option={owner=top.selectState,text=""}})
                    end
                elseif containers[tag] or texts[tag] then
                    if closing=="/" then
                        if #stack>1 and stack[#stack].tag==tag then
                            local finished=table.remove(stack)
                            if finished.text and not finished.inline then finished.object.Text=finished.object.Text:match("^%s*(.-)%s*$") end
                        end
                    else
                        local a=attrs(raw)
                        local s=computedStyles(tag,a,stack)
                        local container=containers[tag] == true
                        local class=container and (tag=="list" and "ScrollingFrame" or "Frame")
                            or ((tag=="button" or tag=="a" or tag=="select") and "TextButton"
                            or ((tag=="input" or tag=="textarea") and "TextBox" or (tag=="img" and "ImageLabel" or (tag=="video" and "VideoFrame" or "TextLabel"))))
                        local object=Instance.new(class)
                        -- CSS backdrop-filter has no real background blur in this renderer.
                        -- Keep the element and its normal color/transparency without taking screenshots.
                        local childHost=object
                        local width=type(s.width)=="string" and tonumber(s.width:match("^(%d+)%%$")) or 100
                        local widthPx=pixels(s.width,nil)
                        local height=pixels(s.height,tag=="video" and 120 or 0)
                        object.Size=widthPx and UDim2.new(0,widthPx,0,height) or UDim2.new(math.clamp(width/100,0,1),0,0,height)
                        if height==0 then object.AutomaticSize=Enum.AutomaticSize.Y end
                        object.BackgroundTransparency=backgroundOpacity(s.background)
                        object.BackgroundColor3=color(s.background,Color3.fromRGB(25,35,53))
                        object.BorderSizePixel=0
                        object.ZIndex=2
                        if s.display=="none" or a.hidden~=nil then object.Visible=false end
                        local radius=math.clamp(pixels(s["border-radius"],0),0,40)
                        if radius>0 then round(object,UDim.new(0,radius)) end
                        local padding=math.clamp(pixels(s.padding,0),0,40)
                        if padding>0 then
                            local pad=Instance.new("UIPadding")
                            pad.PaddingTop,pad.PaddingBottom=UDim.new(0,padding),UDim.new(0,padding)
                            pad.PaddingLeft,pad.PaddingRight=UDim.new(0,padding),UDim.new(0,padding)
                            pad.Parent=childHost
                        end
                        if container then
                            local layout=Instance.new(s.display=="grid" and "UIGridLayout" or "UIListLayout")
                            layout.SortOrder=Enum.SortOrder.LayoutOrder
                            if s.display=="grid" then
                                local cols=tonumber(tostring(s["grid-template-columns"] or ""):match("repeat%(%s*(%d+)")) or 1
                                layout.CellSize=UDim2.new(1/math.max(cols,1),-4,0,40)
                                layout.CellPadding=UDim2.fromOffset(4,4)
                            else
                                layout.FillDirection=(tag=="tr" or (s.display=="flex" and s["flex-direction"]~="column")) and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
                                layout.Padding=UDim.new(0,math.clamp(pixels(s.gap,5),0,20))
                            end
                            layout.Parent=childHost
                            if tag=="list" then object.CanvasSize=UDim2.fromOffset(0,0) object.AutomaticCanvasSize=Enum.AutomaticSize.Y object.ScrollBarThickness=4 end
                        elseif tag=="img" then
                            object.Name=a.alt or "HTMLImage"
                            object.Image=a.src or ""
                            object.BackgroundTransparency=1
                        elseif tag=="video" then
                            object.Video=a.src or ""
                            object.Looped=a.loop~=nil
                            object.Playing=a.autoplay~=nil
                        else
                            object.Text=a.value or ""
                            applyTextStyle(object,tag,s)
                            object.TextWrapped=height==0
                            object.TextTruncate=Enum.TextTruncate.AtEnd
                            object.TextYAlignment=Enum.TextYAlignment.Center
                            if tag=="input" or tag=="textarea" then
                                object.PlaceholderText=a.placeholder or ""
                                object.PlaceholderColor3=Color3.fromRGB(165,180,201)
                                object.ClearTextOnFocus=false
                                if tag=="textarea" then object.MultiLine=true end
                            end
                        end
                        order+=1
                        object.LayoutOrder=order
                        local margin=math.clamp(pixels(s.margin,0),0,100)
                        if margin>0 then
                            local wrap=Instance.new("Frame")
                            wrap.Name="CSSMargin"
                            wrap.Size=widthPx and UDim2.new(0,widthPx,0,0) or UDim2.new(math.clamp(width/100,0,1),0,0,0)
                            wrap.AutomaticSize=Enum.AutomaticSize.Y
                            wrap.BackgroundTransparency=1
                            wrap.BorderSizePixel=0
                            wrap.LayoutOrder=order
                            local pad=Instance.new("UIPadding")
                            pad.PaddingTop,pad.PaddingBottom=UDim.new(0,margin),UDim.new(0,margin)
                            pad.PaddingLeft,pad.PaddingRight=UDim.new(0,margin),UDim.new(0,margin)
                            pad.Parent=wrap
                            wrap.Parent=top.object
                            object.Size=UDim2.new(1,0,0,height)
                            object.Parent=wrap
                        else object.Parent=top.object end
                        nextNodeOrder+=1
                        records[object]={tag=tag,attrs=a,css=s,ancestors=table.clone(stack),order=nextNodeOrder}
                        if a.id then ids[a.id]=object end
                        if textObject(object) and hasHover then
                            local function updateHover(value)
                                a.__hover=value
                                local record=records[object]
                                record.css=computedStyles(record.tag,record.attrs,record.ancestors)
                                applyTextStyle(object,record.tag,record.css)
                                object.Visible=record.attrs.hidden==nil and record.css.display~="none"
                            end
                            object.MouseEnter:Connect(function() updateHover(true) end)
                            object.MouseLeave:Connect(function() updateHover(false) end)
                        end
                        local selectState
                        if tag=="select" then selectState={button=object,options={},index=1} end
                        if tag=="button" or tag=="a" or tag=="select" then
                            object.Activated:Connect(function()
                                if selectState and #selectState.options>0 then
                                    selectState.index=selectState.index%#selectState.options+1
                                    object.Text=selectState.options[selectState.index]
                                end
                                if a.onclick then runJavaScript(a.onclick) end
                                for _,fn in ipairs(listeners[object] or {}) do
                                    runJavaScript("__ansn_callback(__ansn_event);",{__ansn_callback=fn,__ansn_event={type="click",target=domProxy(object)}})
                                end
                            end)
                        end
                        if not void[tag] and not raw:match("/%s*$") then
                            table.insert(stack,{tag=tag,object=childHost,text=not container and tag~="img" and tag~="video" and tag~="select",attrs=a,css=s,selectState=selectState})
                        end
                    end
                end
            end
            position=last+1
        end
    end
    local function row(index, track, inQueue)
        local name = escape(trackLabel(track))
        if inQueue then
            return '<div style="display:flex;gap:3px;">' ..
                '<button onclick="ansn(&quot;qplay:'..index..'&quot;)" style="width:62%;height:34px;background:#21314a;color:#ffffff;font-size:13px;border-radius:5px;">'..index..'. '..name..'</button>' ..
                '<button onclick="ansn(&quot;up:'..index..'&quot;)" style="width:11%;height:34px;background:#30415d;color:#ffffff;font-size:14px;">↑</button>' ..
                '<button onclick="ansn(&quot;down:'..index..'&quot;)" style="width:11%;height:34px;background:#30415d;color:#ffffff;font-size:14px;">↓</button>' ..
                '<button onclick="ansn(&quot;remove:'..index..'&quot;)" style="width:11%;height:34px;background:#51334a;color:#ffffff;font-size:14px;">×</button></div>'
        end
        return '<div style="display:flex;gap:4px;">' ..
            '<button onclick="ansn(&quot;play:'..index..'&quot;)" style="width:76%;height:34px;background:#21314a;color:#ffffff;font-size:13px;border-radius:5px;">'..index..'. '..name..'</button>' ..
            '<button onclick="ansn(&quot;add:'..index..'&quot;)" style="width:20%;height:34px;background:#30415d;color:#ffffff;font-size:14px;border-radius:5px;">＋ 队列</button></div>'
    end
    local lists, ranks = {}, {}
    local catalogGeneration = 0
    local activePlaylist, playlistPage, playlistHasNext = nil, 1, false
    local currentRank, rankPage, rankHasNext = nil, 1, false
    local function redraw()
        local list = ids.list
        if not list then return end
        for _, child in ipairs(list:GetChildren()) do if not child:IsA("UIListLayout") then child:Destroy() end end
        list.CanvasPosition = Vector2.new(0,0)
        local source = currentView == "queue" and playQueue or (currentView == "playlists" and lists or (currentView == "ranks" and ranks or browseTracks))
        local first, last = 1, #source
        if currentView == "queue" then
            local maxPage = math.max(1, math.ceil(#source / queuePageSize))
            queuePage = math.clamp(queuePage, 1, maxPage)
            first, last = (queuePage-1)*queuePageSize+1, math.min(queuePage*queuePageSize, #source)
            ids.listTitle.Text = "队列 "..#source.." 首 · 第 "..queuePage.."/"..maxPage.." 页"
        elseif currentView == "playlists" then ids.listTitle.Text = "我的歌单 · "..#source.." 个"
        elseif currentView == "ranks" then ids.listTitle.Text = "排行榜 · "..#source.." 个"
        elseif browseSource == "favorites" then ids.listTitle.Text = "我喜欢 · 第 "..favoritePage.." 页"
        elseif browseSource == "playlist" then ids.listTitle.Text = "歌单 · 第 "..playlistPage.." 页"
        elseif browseSource == "rank" then ids.listTitle.Text = "排行榜 · 第 "..rankPage.." 页"
        elseif browseSource == "recommend" then ids.listTitle.Text = "每日推荐 · "..#source.." 首"
        else ids.listTitle.Text = "搜索结果 · "..#source.." 首" end
        local fragments = {}
        for i = first, last do
            local item = source[i]
            if type(item) == "table" then
                if currentView == "playlists" or currentView == "ranks" then
                    local title = currentView == "playlists" and (item.name or item.listname or item.list_name or "未命名歌单") or (item.rankname or "排行榜")
                    local cmd = currentView == "playlists" and "playlist:" or "rank:"
                    table.insert(fragments, '<button onclick="ansn(&quot;'..cmd..i..'&quot;)" style="height:34px;background:#21314a;color:#ffffff;font-size:13px;border-radius:5px;">'..escape(title)..'  ›</button>')
                else table.insert(fragments, row(i, item, currentView == "queue")) end
            end
        end
        if #fragments == 0 then table.insert(fragments, '<p style="color:#9cb2d0;font-size:13px;">暂无内容，请登录并选择功能。</p>') end
        render(table.concat(fragments), list)
    end
    local oldBrowse, oldQueue = refreshBrowseUI, refreshQueueUI
    local pending = false
    local function scheduleRedraw()
        if pending or not screen.Visible then return end
        pending = true
        task.defer(function() pending = false if screen.Parent and screen.Visible then redraw() end end)
    end
    refreshBrowseUI = function() oldBrowse() scheduleRedraw() end
    refreshQueueUI = function() oldQueue() scheduleRedraw() end
    render(html, scroll)
    for _,code in ipairs(initialScripts) do runJavaScript(code) end
    local function setView(name)
        ids.personalPanel.Visible = name == "personal"
        ids.searchPanel.Visible = name == "search"
        ids.libraryPanel.Visible = name == "library"
        ids.browsePanel.Visible = true
    end
    local function loadPlaylists()
        if not kugouSession then songStatus.Text = "请先扫码登录酷狗概念版。" return end
        catalogGeneration += 1
        searchGeneration += 1
        favoritesGeneration += 1
        local generation, session = catalogGeneration, kugouSession
        songStatus.Text = "正在加载我的歌单…"
        local ok, response = pcall(callKugou, "/v7/get_all_list", "POST", {plat=1}, {
            userid=session.userid, token=session.token, total_ver=979, type=2, page=1, pagesize=100,
        }, "cloudlist.service.kugou.com")
        if generation ~= catalogGeneration or session ~= kugouSession then return end
        local data = ok and type(response) == "table" and response.data
        local rows = type(data) == "table" and (data.info or data.list or data.lists)
        if not ok or tonumber(response.status) ~= 1 or type(rows) ~= "table" then songStatus.Text = "歌单读取失败，请检查登录状态或网络。" return end
        lists = {}
        for _, item in ipairs(rows) do if type(item) == "table" then table.insert(lists, item) end end
        currentView = "playlists"
        songStatus.Text = #lists == 0 and "账号暂无可读取的歌单。" or ("已读取 "..#lists.." 个歌单。")
        redraw()
    end
    local function loadPlaylist(entry, page)
        if not kugouSession or type(entry) ~= "table" then songStatus.Text = "请先登录或选择歌单。" return end
        local id = entry.listid or entry.list_id or entry.list_create_listid
        local gid = entry.global_collection_id or entry.globalCollectionId
        if not id and not gid then songStatus.Text = "该歌单没有可用的标识。" return end
        catalogGeneration += 1
        searchGeneration += 1
        favoritesGeneration += 1
        local generation, session = catalogGeneration, kugouSession
        songStatus.Text = "正在加载歌单…"
        local ok, result = pcall(function()
            if (type(gid) == "string" or type(gid) == "number") and tostring(gid) ~= "" then
                local alternateOk, r = pcall(callKugou, "/pubsongs/v2/get_other_list_file_nofilt", "GET", {
                    area_code=1, begin_idx=(page-1)*50, plat=1, type=1, mode=1, personal_switch=1,
                    extend_fields="abtags,hot_cmt,popularization", pagesize=50, global_collection_id=gid,
                }, nil, nil)
                if alternateOk and tonumber(r.status) == 1 and type(r.data) == "table" then return r.data end
            end
            if not id then error("missing list id") end
            local r = callKugou("/v4/get_list_all_file_v3", "POST", {}, {
                listid=id, userid=session.userid, type=0, page=page, pagesize=50,
                area_code=1, allplatform=1, show_cover=1, token=session.token,
            }, "cloudlist.service.kugou.com")
            if tonumber(r.status) ~= 1 or type(r.data) ~= "table" then error("list unavailable") end
            return r.data
        end)
        if generation ~= catalogGeneration or session ~= kugouSession then return end
        local rows = ok and (result.info or result.songs or result.list or result.lists)
        if type(rows) ~= "table" then songStatus.Text = "歌单歌曲读取失败，请稍后重试。" return end
        activePlaylist, playlistPage = entry, page
        local total = tonumber(result.count or result.total)
        playlistHasNext = total and page*50 < total or (not total and #rows >= 50)
        browseSource = "playlist"
        currentView = "results"
        showSongs(rows)
        songStatus.Text = #rows == 0 and "这个歌单暂时没有歌曲。" or ("歌单第 "..page.." 页 · "..#rows.." 首")
        redraw()
    end
    local function loadRecommend()
        if not kugouSession then songStatus.Text = "请先扫码登录酷狗概念版。" return end
        catalogGeneration += 1
        searchGeneration += 1
        favoritesGeneration += 1
        local generation, session = catalogGeneration, kugouSession
        songStatus.Text = "正在加载每日推荐…"
        local ok, response = pcall(callKugou, "/everyday_song_recommend", "POST", {}, {
            platform="android", userid=session.userid,
        }, "everydayrec.service.kugou.com")
        if generation ~= catalogGeneration or session ~= kugouSession then return end
        local rows = ok and type(response) == "table" and type(response.data) == "table" and response.data.song_list
        if not ok or tonumber(response.status) ~= 1 or type(rows) ~= "table" then songStatus.Text = "每日推荐读取失败，可能需要重新登录。" return end
        local tracks = {}
        for _, item in ipairs(rows) do if type(item) == "table" and type(item.hash or item.hash_128) == "string" then
            item.hash = item.hash or item.hash_128
            table.insert(tracks, item)
        end end
        browseSource = "recommend"
        currentView = "results"
        showSongs(tracks)
        songStatus.Text = #tracks == 0 and "暂未获得推荐歌曲。" or ("每日推荐 · "..#tracks.." 首")
        redraw()
    end
    local function loadRanks()
        if not kugouSession then songStatus.Text = "请先扫码登录酷狗概念版。" return end
        catalogGeneration += 1
        searchGeneration += 1
        favoritesGeneration += 1
        local generation, session = catalogGeneration, kugouSession
        songStatus.Text = "正在加载排行榜…"
        local ok, response = pcall(callKugou, "/ocean/v6/rank/list", "GET", {plat=2, withsong=1, parentid=0}, nil, nil)
        if generation ~= catalogGeneration or session ~= kugouSession then return end
        local rows = ok and type(response) == "table" and type(response.data) == "table" and response.data.info
        if not ok or tonumber(response.status) ~= 1 or type(rows) ~= "table" then songStatus.Text = "排行榜读取失败。" return end
        ranks = {}
        for _, item in ipairs(rows) do if type(item) == "table" and item.id then table.insert(ranks, item) end end
        currentView = "ranks"
        songStatus.Text = #ranks == 0 and "暂无可用排行榜。" or ("已读取 "..#ranks.." 个排行榜。")
        redraw()
    end
    local function loadRank(entry, page)
        if not kugouSession or type(entry) ~= "table" or not entry.id then songStatus.Text = "请先登录并选择排行榜。" return end
        catalogGeneration += 1
        searchGeneration += 1
        favoritesGeneration += 1
        local generation, session = catalogGeneration, kugouSession
        songStatus.Text = "正在加载榜单歌曲…"
        local ok, response = pcall(callKugou, "/openapi/kmr/v2/rank/audio", "POST", {}, {
            show_portrait_mv=1, show_type_total=1, filter_original_remarks=1, area_code=1,
            pagesize=30, rank_cid=0, type=1, page=page, rank_id=entry.id,
        }, nil)
        if generation ~= catalogGeneration or session ~= kugouSession then return end
        local data = ok and type(response) == "table" and response.data
        local rows = type(data) == "table" and data.songlist
        if not ok or tonumber(response.status) ~= 1 or type(rows) ~= "table" then songStatus.Text = "榜单歌曲读取失败。" return end
        local tracks = {}
        for _, item in ipairs(rows) do
            if type(item) == "table" then
                local audio = type(item.audio_info) == "table" and item.audio_info or {}
                local hash = item.hash or audio.hash_128 or audio.hash
                if type(hash) == "string" and #hash == 32 then
                    local album = type(item.album_info) == "table" and item.album_info or {}
                    table.insert(tracks, { hash=hash, name=item.songname or "未知歌曲", singername=item.author_name,
                        album_id=item.album_id, mixsongid=item.album_audio_id, cover=album.sizable_cover })
                end
            end
        end
        currentRank, rankPage = entry, page
        local total = tonumber(data.total)
        rankHasNext = total and page*30 < total or (not total and #rows >= 30)
        browseSource = "rank"
        currentView = "results"
        showSongs(tracks)
        songStatus.Text = #tracks == 0 and "榜单暂无可用歌曲。" or (tostring(entry.rankname or "排行榜").." · 第 "..page.." 页 · "..#tracks.." 首")
        redraw()
    end

    action = function(command)
        local op, arg = command:match("^([^:]+):?(%d*)$")
        local index = tonumber(arg)
        if op == "navPersonal" then
            catalogGeneration += 1
            searchGeneration += 1
            favoritesGeneration += 1
            setView("personal")
            currentView = "playlists"
            redraw()
        elseif op == "navSearch" then
            catalogGeneration += 1
            searchGeneration += 1
            favoritesGeneration += 1
            setView("search")
            currentView = "results"
            redraw()
        elseif op == "navLibrary" then
            catalogGeneration += 1
            searchGeneration += 1
            favoritesGeneration += 1
            setView("library")
            currentView = "results"
            redraw()
        elseif op == "playlists" then task.spawn(loadPlaylists)
        elseif op == "playlist" then if index and lists[index] then task.spawn(loadPlaylist, lists[index], 1) end
        elseif op == "recommend" then task.spawn(loadRecommend)
        elseif op == "ranks" then task.spawn(loadRanks)
        elseif op == "rank" then if index and ranks[index] then task.spawn(loadRank, ranks[index], 1) end
        elseif op == "refreshVip" then task.spawn(webActions.refreshVip)
        elseif op == "login" then
            task.spawn(webActions.login)
        elseif op == "logout" then
            catalogGeneration += 1
            lists, ranks = {}, {}
            activePlaylist, currentRank = nil, nil
            webActions.logout()
            redraw()
            songStatus.Text = "已退出当前登录。"
        elseif op == "remember" then
            if rememberToggle then rememberToggle:Set(not rememberLogin) end
        elseif op == "lyricMinus" or op == "lyricPlus" then
            local delta = op == "lyricPlus" and 0.1 or -0.1
            webActions.lyricSlider:Set(math.clamp(lyricOffset + delta, -5, 5))
        elseif op == "addAll" then
            if currentView ~= "results" then songStatus.Text = "请先打开歌曲列表。" return end
            for _, track in ipairs(browseTracks) do appendQueue(track) end
            songStatus.Text = "当前结果已加入队列（上限 250 首）。"
        elseif op == "clear" then
            table.clear(playQueue)
            selectedQueueIndex = nil
            currentTrackIndex = nil
            refreshQueueUI()
            songStatus.Text = "队列已清空，酷狗收藏不会改变。"
        elseif op == "stop" then
            stopAudio()
            songStatus.Text = "已停止播放。"
        elseif op == "search" then
            catalogGeneration += 1
            currentView = "results"
            if not kugouSession then songStatus.Text = "请先扫码登录酷狗概念版。" return end
            task.spawn(searchSongs, ids.search.Text)
        elseif op == "favorites" then
            catalogGeneration += 1
            currentView = "results"
            if not kugouSession then songStatus.Text = "请先扫码登录酷狗概念版。" return end
            openFavorites()
        elseif op == "results" then currentView = "results" redraw()
        elseif op == "queue" then
            catalogGeneration += 1
            searchGeneration += 1
            favoritesGeneration += 1
            setView("queue") currentView = "queue" queuePage = 1 redraw()
        elseif op == "prevPage" or op == "nextPage" then
            local delta = op == "prevPage" and -1 or 1
            if currentView == "queue" then queuePage += delta redraw()
            elseif currentView == "results" and browseSource == "favorites" and ((delta < 0 and favoritePage > 1) or (delta > 0 and favoriteHasNext)) then task.spawn(loadFavoritePage, favoritePage + delta, false)
            elseif currentView == "results" and browseSource == "playlist" and activePlaylist and ((delta < 0 and playlistPage > 1) or (delta > 0 and playlistHasNext)) then task.spawn(loadPlaylist, activePlaylist, playlistPage + delta)
            elseif currentView == "results" and browseSource == "rank" and currentRank and ((delta < 0 and rankPage > 1) or (delta > 0 and rankHasNext)) then task.spawn(loadRank, currentRank, rankPage + delta) end
        elseif op == "play" or op == "add" then
            local track = index and browseTracks[index]
            if not track then return end
            local q = appendQueue(track)
            if not q then songStatus.Text = "播放队列已满。" return end
            if op == "play" then task.spawn(playTrack, playQueue[q], trackLabel(playQueue[q]), playQueue, q)
            else songStatus.Text = "歌曲已在播放队列中。" end
        elseif op == "qplay" then
            local track = index and playQueue[index]
            if track then task.spawn(playTrack, track, trackLabel(track), playQueue, index) end
        elseif op == "up" or op == "down" then
            if index and playQueue[index] then selectedQueueIndex = index moveQueue(op == "up" and -1 or 1) end
        elseif op == "remove" then
            if index and playQueue[index] then
                table.remove(playQueue, index)
                selectedQueueIndex = #playQueue > 0 and math.min(index, #playQueue) or nil
                currentTrackIndex = queuePosition(currentTrack)
                refreshQueueUI()
                songStatus.Text = "已移出队列，不影响酷狗收藏。"
            end
        elseif op == "prev" then playRelative(-1)
        elseif op == "next" then playRelative(1)
        elseif op == "pause" then if currentSound then if currentSound.IsPlaying then currentSound:Pause() else currentSound:Resume() end end
        elseif op == "heart" then webActions.heart()
        elseif op == "mode" then
            local modes = {"顺序播放", "列表循环", "单曲循环", "随机播放"}
            local indexMode = table.find(modes, playMode) or 1
            playMode = modes[indexMode % #modes + 1]
            if audioFast.schedule then audioFast.schedule() end
            if webActions.modePicker then webActions.modePicker:Set(playMode, true) end
        end
    end
    ids.search.FocusLost:Connect(function(enterPressed) if enterPressed then action("search") end end)
    setView("personal")
    currentView = "playlists"
    redraw()
    task.spawn(function()
        while IslandGui.Parent and screen.Parent do
            if screen.Visible then
                ids.account.Text = kugouSession and ("酷狗 ID："..tostring(kugouSession.userid)) or "未登录 · 请使用酷狗概念版扫码"
                if ids.vipStatus then ids.vipStatus.Text="会员："..tostring(webActions.vipStatus or "未知") end
                if ids.cacheStatus then ids.cacheStatus.Text=audioFast.cacheNotice end
                ids.loginMessage.Text = webActions.loginMessage or ""
                ids.remember.Text = rememberLogin and "记住登录：开" or "记住登录：关"
                ids.offset.Text = string.format("歌词偏移 %.1f 秒", lyricOffset)
                ids.status.Text = songStatus.Text
                ids.now.Text = currentTrack and ("正在播放 · " .. trackLabel(currentTrack)) or "尚未播放"
                ids.lyric.Text = LyricLabel.Text ~= "" and LyricLabel.Text or "歌词显示在灵动岛"
                ids.pause.Text = currentSound and currentSound.IsPlaying and "Ⅱ" or "▶"
                local state = currentTrack and favoriteState(currentTrack)
                ids.heart.Text = state == true and "♥" or (state == false and "♡" or "?")
                ids.heart.TextColor3 = state == true and Color3.fromRGB(255,83,112) or Color3.new(1,1,1)
                ids.mode.Text = playMode
            end
            task.wait(0.25)
        end
    end)
end
createHtmlMusicUI()
end

end
setupMusic()

-- HUD editor: changes GUI positions and uniform scale only; it does not alter game graphics.
AnsnState.HudEditor = (function()
    local editor={active=false,targets={}}
    local islandNeedsSync=false
    local islandScale=Instance.new("UIScale");islandScale.Name="HudUserScale";islandScale.Scale=1;islandScale.Parent=Island
    local keyScale
    if keybindList and keybindList.Gui then
        keyScale=Instance.new("UIScale");keyScale.Name="HudUserScale";keyScale.Scale=1;keyScale.Parent=keybindList.Gui
    end
    local function viewport()
        local v=viewportSize();return Vector2.new(math.max(1,v.X),math.max(1,v.Y))
    end
    local function safeNumber(n)
        n=tonumber(n);if not n or n~=n or n==math.huge or n==-math.huge then return nil end;return n
    end
    -- AbsolutePosition and InputObject.Position use the Core UI safe-inset
    -- coordinate system, which is not necessarily the ScreenGui's origin.
    local function parentRect(object)
        local parent=object and object.Parent
        if parent and parent:IsA("GuiBase2d") then
            local p,s=parent.AbsolutePosition,parent.AbsoluteSize
            if s.X>0 and s.Y>0 then return p,s end
        end
        return Vector2.new(0,0),viewport()
    end
    function editor:Register(id,title,object,scale,screen,onScale)
        if not object or not scale then return end
        local _,v=parentRect(object);local p=object.Position
        local data={id=id,title=title,object=object,scale=scale,screen=screen,onScale=onScale,defaultPosition=p,defaultScale=scale.Scale}
        data.posFlag="hud_"..id.."_position";data.scaleFlag="hud_"..id.."_scale"
        AnsnState.Flags[data.posFlag]={x=p.X.Scale+p.X.Offset/v.X,y=p.Y.Scale+p.Y.Offset/v.Y}
        AnsnState.Flags[data.scaleFlag]=scale.Scale
        AnsnState.Options[data.posFlag]={Set=function(_,position)
            if type(position)~="table" then return end
            local x,y=safeNumber(position.x),safeNumber(position.y)
            if not x or not y then return end
            x,y=math.clamp(x,0,1),math.clamp(y,0,1)
            object.Position=UDim2.fromScale(x,y);AnsnState.Flags[data.posFlag]={x=x,y=y}
        end}
        AnsnState.Options[data.scaleFlag]={Set=function(_,amount)
            amount=safeNumber(amount);if not amount then return end
            amount=math.clamp(amount,.5,2.5);scale.Scale=amount;AnsnState.Flags[data.scaleFlag]=amount
            if onScale then onScale(amount) end
        end}
        object:GetPropertyChangedSignal("Position"):Connect(function()
            if AnsnState._hudTemporaryPosition then return end
            local _,v=parentRect(object);local p=object.Position
            AnsnState.Flags[data.posFlag]={x=math.clamp(p.X.Scale+p.X.Offset/v.X,0,1),y=math.clamp(p.Y.Scale+p.Y.Offset/v.Y,0,1)}
        end)
        table.insert(self.targets,data)
    end
    editor:Register("island","灵动岛",Island,islandScale,IslandGui,function(value)
        islandSoftEdge:SetScale(value)
        -- Keep the island base size stable while dragging. Recomputing its
        -- content/layout on every mouse movement makes scaling lag behind.
        if AnsnState.HudEditing then islandNeedsSync=true
        elseif SyncWidth then SyncWidth() end
    end)
    if keyScale then editor:Register("keybinds","快捷键列表",keybindList.Gui,keyScale,keybindList.Gui.Parent,nil) end
    local function make(class,props,parent)
        local object=Instance.new(class);for key,value in pairs(props) do object[key]=value end
        if parent then object.Parent=parent end;return object
    end
    local function rounded(object,n)
        return make("UICorner",{CornerRadius=UDim.new(0,n)},object)
    end
    local function label(parent,text,props)
        local settings={BackgroundTransparency=1,Text=text,Font=Enum.Font.BuilderSansMedium,TextColor3=Color3.fromRGB(235,237,241),TextSize=12,TextXAlignment=Enum.TextXAlignment.Left,BorderSizePixel=0}
        for k,v in pairs(props or {}) do settings[k]=v end
        return make("TextLabel",settings,parent)
    end
    function editor:Begin()
        if self.active then return end
        if AnsnState.IslandQRActive then IslandNotify("",true,nil,"编辑 UI","请先关闭扫码登录。") return end
        cancelBinding()
        self.active=true;AnsnState.HudEditing=true
        -- Settle any in-flight jelly motion before capturing editor geometry.
        if SyncWidth then pcall(SyncWidth) end
        Window:Toggle(false)
        local parent
        if type(gethui)=="function" then pcall(function() parent=gethui() end) end
        if not parent then parent=LocalPlayer:WaitForChild("PlayerGui") end
        for _,name in ipairs({"AnsnHudEditor","AnsnHudDim"}) do local old=parent:FindFirstChild(name);if old then old:Destroy() end end
        local priorOrder=IslandGui.DisplayOrder;IslandGui.DisplayOrder=2147483645
        local dim=make("ScreenGui",{Name="AnsnHudDim",ResetOnSpawn=false,IgnoreGuiInset=true,DisplayOrder=2147483638,ZIndexBehavior=Enum.ZIndexBehavior.Sibling},parent)
        make("Frame",{Name="GrayOverlay",Size=UDim2.fromScale(1,1),BackgroundColor3=Color3.fromRGB(87,89,93),BackgroundTransparency=.47,BorderSizePixel=0,Active=false},dim)
        local gui=make("ScreenGui",{Name="AnsnHudEditor",ResetOnSpawn=false,IgnoreGuiInset=true,DisplayOrder=2147483647,ZIndexBehavior=Enum.ZIndexBehavior.Sibling},parent)
        local layer=make("Frame",{Size=UDim2.fromScale(1,1),BackgroundTransparency=1,BorderSizePixel=0,Active=false},gui)
        local vp=viewport()
        local theme=AnsnState.Theme
        local panel=make("Frame",{Name="EditToolbar",AnchorPoint=Vector2.new(.5,1),Position=UDim2.new(.5,0,1,-10),Size=UDim2.fromOffset(math.min(510,math.max(220,vp.X-20)),148),BackgroundColor3=theme.Window,BackgroundTransparency=.03,BorderSizePixel=0,ZIndex=80},layer)
        rounded(panel,12)
        local toolScale=make("UIScale",{Scale=math.min(1,math.max(.55,(vp.Y-20)/160))},panel)
        local title=label(panel,"编辑 UI",{Name="EditTitle",Position=UDim2.fromOffset(14,10),Size=UDim2.new(1,-104,0,24),Font=Enum.Font.BuilderSansBold,TextColor3=theme.Text,TextSize=15,TextTruncate=Enum.TextTruncate.AtEnd,ZIndex=81})
        local done=make("TextButton",{Name="EditDone",AnchorPoint=Vector2.new(1,0),Position=UDim2.new(1,-11,0,9),Size=UDim2.fromOffset(70,29),BackgroundColor3=theme.Accent,BorderSizePixel=0,Text="完成",Font=Enum.Font.BuilderSansBold,TextColor3=theme.OnAccent,TextSize=13,ZIndex=83},panel);rounded(done,7)
        local notice=label(panel,"拖动卡片移动 · 按住四角拖动缩放",{Name="EditHint",Position=UDim2.fromOffset(14,39),Size=UDim2.new(1,-28,0,19),TextSize=11,TextColor3=theme.Sub,ZIndex=81})
        local function field(name,placeholder,x)
            local box=make("TextBox",{Name=name,Position=UDim2.new(x,10,0,64),Size=UDim2.new(.25,-14,0,32),BackgroundColor3=theme.Element,BorderSizePixel=0,Text="",PlaceholderText=placeholder,ClearTextOnFocus=false,Font=Enum.Font.BuilderSansMedium,TextSize=12,TextColor3=theme.Text,PlaceholderColor3=theme.Sub,ZIndex=82},panel)
            rounded(box,6);return box
        end
        local xField=field("EditX","X",0);local yField=field("EditY","Y",.25);local scaleField=field("EditScale","大小 %",.5)
        local apply=make("TextButton",{Name="EditApply",Position=UDim2.new(.75,10,0,64),Size=UDim2.new(.25,-20,0,32),BackgroundColor3=theme.Element,BorderSizePixel=0,Text="应用",Font=Enum.Font.BuilderSansMedium,TextSize=12,TextColor3=theme.Text,ZIndex=82},panel);rounded(apply,6)
        local status=label(panel,"X / Y 为屏幕坐标；大小为等比例缩放。",{Name="EditStatus",Position=UDim2.fromOffset(14,105),Size=UDim2.new(1,-112,0,30),TextWrapped=true,TextColor3=theme.Sub,TextSize=11,ZIndex=81})
        local reset=make("TextButton",{Name="EditReset",AnchorPoint=Vector2.new(1,0),Position=UDim2.new(1,-11,0,105),Size=UDim2.fromOffset(84,30),BackgroundColor3=theme.Element,BorderSizePixel=0,Text="重置当前",Font=Enum.Font.BuilderSansMedium,TextSize=12,TextColor3=theme.Text,AutoButtonColor=false,ZIndex=83},panel);rounded(reset,7)
        local connections,views={},{}
        local selected,drag,updating=nil,nil,false
        local function connect(signal,fn) local c=signal:Connect(fn);table.insert(connections,c);return c end
        local function usable(t)
            return t.object and t.object.Parent and t.object.Visible and (not t.screen or t.screen.Enabled)
        end
        local function refreshFields()
            if not selected then title.Text="编辑 UI · 没有可见组件";xField.Text="";yField.Text="";scaleField.Text="";return end
            local p=selected.object.AbsolutePosition
            local origin=parentRect(selected.object)
            title.Text="编辑 UI · "..selected.title
            xField.Text=tostring(math.floor(p.X-origin.X+.5));yField.Text=tostring(math.floor(p.Y-origin.Y+.5));scaleField.Text=tostring(math.floor(selected.scale.Scale*100+.5))
        end
        local function selectTarget(t)
            selected=t
            for target,view in pairs(views) do
                local color=target==t and Color3.fromRGB(255,255,255) or Color3.fromRGB(178,187,201)
                for _,c in ipairs(view.corners) do
                    for _,part in ipairs(c.parts) do part.BackgroundColor3=color end
                end
            end
            refreshFields()
        end
        local function scaledSize(t,scale)
            local size=t.object.AbsoluteSize;local current=math.max(.01,t.scale.Scale)
            return math.max(1,size.X/current*scale),math.max(1,size.Y/current*scale)
        end
        local function applyPosition(t,left,top,w,h)
            local origin,v=parentRect(t.object);w=w or t.object.AbsoluteSize.X;h=h or t.object.AbsoluteSize.Y
            left=math.clamp(left,origin.X,origin.X+math.max(0,v.X-w));top=math.clamp(top,origin.Y,origin.Y+math.max(0,v.Y-h))
            local anchor=t.object.AnchorPoint
            local px=(left-origin.X+w*anchor.X)/v.X;local py=(top-origin.Y+h*anchor.Y)/v.Y
            AnsnState.Options[t.posFlag]:Set({x=px,y=py})
            return left,top
        end
        local function setScale(t,amount,baseW,baseH)
            local w,h=baseW,baseH
            if not w or not h then w,h=scaledSize(t,1) end
            local _,v=parentRect(t.object)
            local maxScale=math.max(.5,math.min(2.5,v.X/w,v.Y/h))
            amount=math.clamp(amount,.5,maxScale)
            if math.abs(t.scale.Scale-amount)>.00001 then AnsnState.Options[t.scaleFlag]:Set(amount) end
            return w*amount,h*amount
        end
        local function start(t,kind,input,cornerX,cornerY)
            if input.UserInputType~=Enum.UserInputType.Touch and input.UserInputType~=Enum.UserInputType.MouseButton1 then return end
            selectTarget(t)
            local p,s=t.object.AbsolutePosition,t.object.AbsoluteSize
            local pending=views[t] and views[t].pending
            if pending and os.clock()<pending.expires then p=Vector2.new(pending.left,pending.top);s=Vector2.new(pending.w,pending.h) end
            local state={target=t,kind=kind,input=input,start=Vector2.new(input.Position.X,input.Position.Y),last=Vector2.new(input.Position.X,input.Position.Y),left=p.X,top=p.Y,w=s.X,h=s.Y,scale=t.scale.Scale,cornerX=cornerX,cornerY=cornerY}
            drag=state
            if kind=="resize" then status.Text="按住圆角拖动，按比例缩放。" end
        end
        local function updateDrag(state,position)
            local dx,dy=position.X-state.start.X,position.Y-state.start.Y
            local w,h,left,top=state.w,state.h
            if state.kind=="move" then
                left,top=applyPosition(state.target,state.left+dx,state.top+dy,w,h)
            else
                local horizontal=(state.cornerX==0 and -dx or dx)/math.max(1,state.w)
                local vertical=(state.cornerY==0 and -dy or dy)/math.max(1,state.h)
                -- Pick the initial dominant direction once. Switching directions
                -- mid-drag could otherwise jump abruptly when their signs differ.
                if not state.resizeAxis and (dx~=0 or dy~=0) then state.resizeAxis=math.abs(horizontal)>=math.abs(vertical) and "x" or "y" end
                local delta=state.resizeAxis=="y" and vertical or horizontal
                w,h=setScale(state.target,state.scale*math.max(.01,1+delta),state.w/state.scale,state.h/state.scale)
                left=state.cornerX==0 and (state.left+state.w-w) or state.left
                top=state.cornerY==0 and (state.top+state.h-h) or state.top
                left,top=applyPosition(state.target,left,top,w,h)
            end
            -- Layout AbsolutePosition can be one frame behind the pointer. Use
            -- the requested rectangle until Roblox has settled its layout.
            local view=views[state.target]
            if view then view.pending={left=left,top=top,w=w,h=h,expires=os.clock()+.2} end
        end
        for _,target in ipairs(self.targets) do
            local box=make("Frame",{Name="EditBox_"..target.id,BackgroundTransparency=1,BorderSizePixel=0,Visible=false,ZIndex=10},layer)
            -- A transparent hit area, not a full rectangle outline. Only the
            -- four short rounded corner marks are drawn inside it.
            local move=make("TextButton",{Name="Move_"..target.id,Size=UDim2.fromScale(1,1),BackgroundTransparency=1,BorderSizePixel=0,Text="",AutoButtonColor=false,Active=true,ZIndex=11},box)
            views[target]={box=box,corners={},handles={}}
            connect(move.InputBegan,function(input) start(target,"move",input) end)
            for _,corner in ipairs({{0,0,"TL"},{1,0,"TR"},{0,1,"BL"},{1,1,"BR"}}) do
                local cx,cy,suffix=corner[1],corner[2],corner[3]
                local color=Color3.fromRGB(178,187,201)
                local mark=make("Frame",{Name="CornerMark_"..suffix,BackgroundTransparency=1,BorderSizePixel=0,ZIndex=12},box)
                -- Rounded line segments avoid the thick crescent artefact that
                -- clipped, stroked circles produced on some Roblox clients.
                local parts={}
                for n=1,8 do
                    local part=make("Frame",{Name=n<=6 and ("ArcSegment_"..n) or (n==7 and "Horizontal" or "Vertical"),AnchorPoint=Vector2.new(.5,.5),BackgroundColor3=color,BorderSizePixel=0,ZIndex=12},mark)
                    rounded(part,2);table.insert(parts,part)
                end
                table.insert(views[target].corners,{x=cx,y=cy,mark=mark,parts=parts})
                -- Invisible touch/mouse hit area; only the rounded corner is visible.
                local handle=make("TextButton",{Name="Resize_"..target.id.."_"..suffix,AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale(cx,cy),Size=UDim2.fromOffset(30,30),BackgroundTransparency=1,BorderSizePixel=0,Text="",AutoButtonColor=false,Active=true,Visible=false,ZIndex=13},layer)
                local entry={object=handle,x=cx,y=cy};table.insert(views[target].handles,entry)
                connect(handle.InputBegan,function(input) start(target,"resize",input,cx,cy) end)
            end
            if not selected and usable(target) then selected=target end
        end
        if selected then selectTarget(selected) else refreshFields() end
        connect(UserInputService.InputChanged,function(input)
            local state=drag;if not state then return end
            local touch=state.input.UserInputType==Enum.UserInputType.Touch
            if (touch and input~=state.input) or (not touch and input.UserInputType~=Enum.UserInputType.MouseMovement) then return end
            state.last=Vector2.new(input.Position.X,input.Position.Y);updateDrag(state,state.last)
        end)
        connect(UserInputService.InputEnded,function(input)
            local state=drag;if not state then return end
            local touch=state.input.UserInputType==Enum.UserInputType.Touch
            if (touch and input==state.input) or (not touch and input.UserInputType==Enum.UserInputType.MouseButton1) then
                drag=nil;updating=true;status.Text="X / Y 为屏幕坐标；大小为等比例缩放。"
            end
        end)
        connect(apply.Activated,function()
            if not selected then status.Text="请先选择一个可见组件。" return end
            local x,y,percent=safeNumber(xField.Text),safeNumber(yField.Text),safeNumber(scaleField.Text)
            if not x or not y or not percent or percent<=0 then status.Text="请输入有效的 X、Y 和正数大小。" return end
            views[selected].pending=nil
            local w,h=setScale(selected,percent/100)
            local origin=parentRect(selected.object);applyPosition(selected,origin.X+x,origin.Y+y,w,h)
            status.Text="已应用；位置会限制在屏幕内。";updating=true
        end)
        connect(reset.Activated,function()
            if not selected then status.Text="请先选择一个可见组件。" return end
            drag=nil
            local t=selected;views[t].pending=nil
            local _,v=parentRect(t.object);local p=t.defaultPosition
            AnsnState.Options[t.scaleFlag]:Set(t.defaultScale)
            AnsnState.Options[t.posFlag]:Set({x=p.X.Scale+p.X.Offset/v.X,y=p.Y.Scale+p.Y.Offset/v.Y})
            status.Text="已重置当前组件的位置和大小；完成后保存。"
            updating=true
        end)
        connect(RunService.RenderStepped,function()
            if not gui.Parent then return end
            for target,view in pairs(views) do
                local show=usable(target);view.box.Visible=show
                if show then
                    local p,s=target.object.AbsolutePosition,target.object.AbsoluteSize
                    local pending=view.pending
                    if pending then
                        local settled=math.abs(p.X-pending.left)<1 and math.abs(p.Y-pending.top)<1 and math.abs(s.X-pending.w)<1 and math.abs(s.Y-pending.h)<1
                        if settled or os.clock()>pending.expires then view.pending=nil
                        else p=Vector2.new(pending.left,pending.top);s=Vector2.new(pending.w,pending.h) end
                    end
                    local origin=layer.AbsolutePosition
                    local v=layer.AbsoluteSize
                    if v.X<=0 or v.Y<=0 then v=viewport() end
                    local gap=9
                    local x,y=p.X-origin.X-gap,p.Y-origin.Y-gap
                    local width,height=s.X+2*gap,s.Y+2*gap
                    local cache=view.geometry
                    if not cache or cache.x~=x or cache.y~=y or cache.w~=width or cache.h~=height or cache.vx~=v.X or cache.vy~=v.Y then
                    view.geometry={x=x,y=y,w=width,h=height,vx=v.X,vy=v.Y}
                    view.box.Position=UDim2.fromOffset(x,y);view.box.Size=UDim2.fromOffset(width,height)
                    local leg=math.min(22,width/2,height/2)
                    local thickness=2.5
                    -- Moving the card only moves the parent; recalculate line
                    -- geometry only when the mark's size actually changes.
                    if not cache or cache.w~=width or cache.h~=height then
                        for _,c in ipairs(view.corners) do
                            c.mark.Position=UDim2.fromOffset(c.x==0 and 0 or width-leg,c.y==0 and 0 or height-leg)
                            c.mark.Size=UDim2.fromOffset(leg,leg)
                            if c.leg~=leg then
                                c.leg=leg
                                local edge=thickness/2
                                local radius=math.min(8,math.max(.5,(leg-thickness)/2))
                                local centerX=c.x==0 and edge+radius or leg-edge-radius
                                local centerY=c.y==0 and edge+radius or leg-edge-radius
                                local angle=c.y==0 and (c.x==0 and math.pi or -math.pi/2) or (c.x==0 and math.pi/2 or 0)
                                local function segment(part,x1,y1,x2,y2)
                                    local dx,dy=x2-x1,y2-y1
                                    part.Position=UDim2.fromOffset((x1+x2)/2,(y1+y2)/2)
                                    part.Size=UDim2.fromOffset(math.sqrt(dx*dx+dy*dy)+thickness*.25,thickness)
                                    part.Rotation=math.deg(math.atan2(dy,dx))
                                end
                                for n=1,6 do
                                    local a1=angle+(n-1)*math.pi/12
                                    local a2=angle+n*math.pi/12
                                    segment(c.parts[n],centerX+radius*math.cos(a1),centerY+radius*math.sin(a1),centerX+radius*math.cos(a2),centerY+radius*math.sin(a2))
                                end
                                local horizontalY=c.y==0 and edge or leg-edge
                                local verticalX=c.x==0 and edge or leg-edge
                                segment(c.parts[7],c.x==0 and centerX or edge,horizontalY,c.x==0 and leg-edge or centerX,horizontalY)
                                segment(c.parts[8],verticalX,c.y==0 and centerY or edge,verticalX,c.y==0 and leg-edge or centerY)
                            end
                        end
                    end
                    -- Large transparent targets remain behind the visible marks.
                    local left=math.clamp(x,10,math.max(10,v.X-10))
                    local right=math.clamp(x+width,10,math.max(10,v.X-10))
                    local top=math.clamp(y,10,math.max(10,v.Y-10))
                    local bottom=math.clamp(y+height,10,math.max(10,v.Y-10))
                    -- Opposite touch targets must not overlap on a short island.
                    local hitW=math.max(1,math.min(42,right-left))
                    local hitH=math.max(1,math.min(42,bottom-top))
                    for _,handle in ipairs(view.handles) do
                        local hx=handle.x==0 and left or right
                        local hy=handle.y==0 and top or bottom
                        handle.object.Position=UDim2.fromOffset(hx,hy)
                        handle.object.Size=UDim2.fromOffset(hitW,hitH)
                    end
                    end
                    for _,handle in ipairs(view.handles) do if not handle.object.Visible then handle.object.Visible=true end end
                else for _,handle in ipairs(view.handles) do if handle.object.Visible then handle.object.Visible=false end end end
            end
            if updating then updating=false;refreshFields() end
        end)
        local closed=false
        local function stop(alreadyDestroying)
            if closed then return end;closed=true;drag=nil
            if islandNeedsSync and SyncWidth then pcall(SyncWidth);islandNeedsSync=false end
            self.active=false;AnsnState.HudEditing=false
            for _,connection in ipairs(connections) do connection:Disconnect() end
            if dim.Parent then dim:Destroy() end
            if not alreadyDestroying and gui.Parent then gui:Destroy() end
            if IslandGui.Parent then IslandGui.DisplayOrder=priorOrder end
            if type(AnsnState.FlushAutoSave)=="function" then
                if not AnsnState:FlushAutoSave() then IslandNotify("",true,nil,"编辑 UI","保存失败，请检查本地文件权限。") end
            else IslandNotify("",true,nil,"编辑 UI","本地自动保存不可用，本次调整仍然生效。") end
        end
        self.Stop=function() stop(false) end
        -- Activated passes an InputObject: never pass it as the destroying flag.
        connect(done.Activated,function() stop(false) end)
        connect(UserInputService.InputBegan,function(input)
            if input.UserInputType==Enum.UserInputType.Keyboard and input.KeyCode==Enum.KeyCode.Escape and not UserInputService:GetFocusedTextBox() then stop(false) end
        end)
        connect(gui.Destroying,function() stop(true) end)
        if Window.Gui then connect(Window.Gui.Destroying,function() stop() end) end
        refreshFields()
    end
    return editor
end)()


local Look = Settings:AddSection({ Title = "Appearance", Icon = "palette" })
Look:AddButton({Title="编辑 UI",Description="调整灵动岛和快捷键列表的位置与大小",Callback=function() AnsnState.HudEditor:Begin() end})

Look:AddToggle({
    Title = "连接侧栏",
    Description = "开：连接；关：分开",
    Flag = "panels_connected",
    Default = false,
    Callback = function(value) Window:SetPanelsConnected(value) end,
})

Look:AddToggle({
    Title = "侧栏跟随延迟",
    Description = "分离状态拖动时，侧栏轻微延迟跟随",
    Flag = "rail_delay_enabled",
    Default = true,
    Callback = function(value) Window:SetRailDelayEnabled(value) end,
})

Look:AddDropdown({
    Title = "Theme",
    Flag = "theme",
    Values = AnsnThemes.Order,
    Default = "曜夜",
    Callback = function(name) AnsnThemes:Apply(name) end,
})

Look:AddToggle({
    Title = "动态背景",
    Description = "界面内的流动渐变；不改变游戏画质",
    Flag = "dynamic_background",
    Style = "Switch",
    Default = true,
    Callback = function(value) Window:SetDynamicBackground(value) end,
})

Look:AddToggle({
    Title = "Dynamic Island",
    Description = "Show / hide the top center HUD",
    Flag = "island",
    Style = "Switch",
    Default = true,
    Callback = function(v) IslandGui.Enabled=v end,
})
Look:AddButton({Title="灵动岛详细设置",Description="调整岛的回弹、动画、通知和外观",Callback=function() Window:OpenIslandSettings() end})
Look:AddButton({Title="界面动画设置",Description="调整主界面和弹窗动画",Callback=function() Window:OpenInterfaceSettings() end})

if keybindList then
    keybindListToggle = Look:AddToggle({
        Title = "Keybind List",
        Description = "独立按键列表；在编辑 UI 中调整位置",
        Flag = "keybind_list_visible",
        Style = "Switch",
        Default = true,
        Callback = function(value)
            local current = AnsnState.KeybindList
            if current and not current._dead then current:SetVisible(value) end
        end,
    })
end

Look:AddToggle({
    Title = "界面透明",
    Description = "调整界面透明度；不是背景模糊",
    Flag = "glass",
    Style = "Switch",
    Default = true,
    Callback = function(v) AnsnState:SetGlass(v) end,
})
if nativeGlass.supported then
    Look:AddToggle({
        Title = "原生毛玻璃（实验）",
        Description = "切换原生和玻璃材质方案；是否显示须实测",
        Flag = "native_glass_experimental",
        Style = "Switch",
        Default = false,
        Callback = function(v)
            useNativeGlass = v and true or false
            AnsnState:SetGlass(AnsnState:GetGlass())
        end,
    })
end
Look:AddParagraph({
    Title = "毛玻璃状态",
    Content = nativeGlass.supported
        and "实验开关仅尝试原生效果；成功创建不代表画面一定模糊。"
        or "没有可用的原生背景模糊；界面透明不等于毛玻璃。",
})

menuControl = Look:AddKeybind({
    Title = "Menu Key",
    Default = menuBindingKey,
    MenuKey = true,
    IslandSelect = function() openBindingKeyboard("menu") end,
})

Configs:AddSection({ Title = "配置管理", Icon = "folder" }):AddConfigManager()
AnsnState:StartAutoSave(Window.Gui)

ApplyTheme()
task.wait(0.1)
SyncWidth()

-- 启动完成；灵动岛保留原有通知和播放器行为。
