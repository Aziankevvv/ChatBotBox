-- Tekkit SMP 1.12.2 / CC:Tweaked 1.89.2 / Plethora 1.2.3
-- Install on an OWNER-ONLY computer, never on a public bank terminal.
local args={...}
local OWNERS={"Aziankevvv"}
local CONFIG="/casino_reception_config"
local DB="/casino_reception_visitors"
local INTERVAL=0.5
local REARM=1
local function readData(path,default)
    if not fs.exists(path) and fs.exists(path..".bak") then fs.move(path..".bak",path) end
    if not fs.exists(path) then return default end
    local f=assert(fs.open(path,"r"));local raw=f.readAll();f.close()
    local t=textutils.unserialize(raw)
    if type(t)~="table" then error("Invalid saved data: "..path..". Restore a backup.",0) end
    return t
end
local function writeData(path,value)
    local f=assert(fs.open(path..".tmp","w"));f.write(textutils.serialize(value));f.close()
    if fs.exists(path..".bak") then fs.delete(path..".bak") end
    if fs.exists(path) then fs.move(path,path..".bak") end
    fs.move(path..".tmp",path)
end
local function validName(name)
    return type(name)=="string" and #name>=1 and #name<=16 and not name:find("[^%w_]")
end
local function supports(name,required)
    if type(name)~="string" or not peripheral.isPresent(name) then return false end
    local ok,methods=pcall(peripheral.getMethods,name)
    if not ok or not methods then return false end
    local set={}
    for _,m in ipairs(methods) do set[m]=true end
    for _,m in ipairs(required) do if not set[m] then return false end end
    return true
end
local sensorMethods={"sense","getMetaByID"}
local boxMethods={"say","setDistance","getDistance"}
local recorderMethods={"tell"}
local function pick(label,required,used)
    local choices={}
    for _,name in ipairs(peripheral.getNames()) do
        if not (used and used[name]) and supports(name,required) then choices[#choices+1]=name end
    end
    table.sort(choices)
    if #choices==0 then error("No available device for "..label..". Check peripherals.",0) end
    print(label)
    for i,name in ipairs(choices) do print(i..": "..name) end
    while true do
        write("Number: ");local answer=tonumber(read())
        if answer and choices[answer] then return choices[answer] end
        print("Invalid choice.")
    end
end
local function numberPrompt(label,default,low,high)
    while true do
        write(label.." ["..default.."]: ")
        local raw=read();local n=raw=="" and default or tonumber(raw)
        if n and n>=low and n<=high then return n end
        print("Enter "..low.." to "..high..".")
    end
end
if args[1]=="setup" then
    print("CASINO RECEPTION - SETUP")
    local c={recorders={},chatColors=true}
    print("Private notifications: Aziankevvv only")
    c.sensor=pick("Entity Sensor",sensorMethods)
    c.box=pick("Computronics Chat Box",boxMethods)
    local used={}
    for _,owner in ipairs(OWNERS) do
        local name=pick("Chat Recorder bound to "..owner,recorderMethods,used)
        used[name]=true;c.recorders[owner]=name
    end
    c.radius=numberPrompt("Warp horizontal radius",4,1,16)
    c.chatRadius=numberPrompt("Local Chat Box radius",6,2,16)
    -- .sense reports eye position relative to the sensor. Allow the floor and eye height.
    c.height=numberPrompt("Maximum vertical distance from sensor",6,2,16)
    writeData(CONFIG,c)
    print("Setup saved. Run warp_notify test, then warp_notify.")
    return
end
local cfg=readData(CONFIG,nil)
if type(cfg)~="table" or type(cfg.recorders)~="table" then
    print("Run warp_notify setup first.");return
end
-- Only Aziankevvv is ever used, even if an old config contains more recorders.
local function setChatColors(mode)
    if mode~="on" and mode~="off" then print("Usage: colors on/off");return end
    cfg.chatColors=mode=="on";writeData(CONFIG,cfg)
    print("Chat colors "..mode..". Plain text is used if formatting is rejected.")
end
if args[1]=="colors" then setChatColors(args[2]);return end
local function cprint(message,tone)
    if term and term.isColor and term.isColor() and term.setTextColor and colors then
        local previous=term.getTextColor()
        term.setTextColor(colors[tone] or colors.white)
        print(message);term.setTextColor(previous)
    else print(message) end
end
local SECTION=string.char(167)
-- Choose a readable body/name pairing without changing the saved visitors.
local STYLES={aqua={"b","6"},green={"a","b"},gold={"e","b"},soft={"7","b"}}
local function setStyle(style)
    if not STYLES[style] then print("Usage: style aqua / green / gold / soft");return end
    cfg.style=style;writeData(CONFIG,cfg)
    print("Chat style: "..style)
end
if args[1]=="style" then setStyle(args[2]);return end
local function colored(message,tone)
    -- Unapproved arrivals and private claim-access notices are red.
    -- Plethora servers may reject formatting; sendChat then delivers plain text.
    if tone=="c" then return SECTION.."c"..message..SECTION.."r" end
    local pair=STYLES[cfg.style] or STYLES.aqua
    local plain,nick=SECTION..pair[1],SECTION..pair[2]
    local prefix=""
    local body=message
    if message:sub(1,8)=="[CASINO]" then
        prefix=SECTION.."7["..SECTION.."6Casino"..SECTION.."7]"
        body=message:sub(9)
    end
    body=body:gsub("the Casino","the "..SECTION.."6Casino"..plain)
    body=body:gsub(", ([%w_]+)!",function(name)
        return ", "..nick..name..plain.."!"
    end)
    body=body:gsub("([%w_]+) has been notified",function(name)
        return nick..name..plain.." has been notified"
    end)
    body=body:gsub("Good Luck and enjoy winning!",SECTION.."eGood Luck"..SECTION.."a and enjoy winning!")
    body=body:gsub("([%w_]+) needs claim access and a Floppy Disk!",function(name)
        return nick..name..plain.." needs "..SECTION.."eclaim access"..plain.." and a "..SECTION.."eFloppy Disk"..plain.."!"
    end)
    return prefix..plain..body..SECTION.."r"
end
local call
local function sendChat(name,method,message,tone,...)
    -- Try normal Minecraft formatting, but obey server restrictions.
    -- If rejected, retry plain text to the SAME recipient only.
    if cfg.chatColors~=false then
        local ok,result=call(name,method,colored(message,tone),...)
        if ok and result~=false then return true,result end
    end
    local ok,result=call(name,method,message,...)
    return ok and result~=false,result
end
call=function(name,method,...)
    -- Never call say on a Plethora recorder; it would broadcast globally.
    if not peripheral.isPresent(name) then return false,"Missing "..name end
    return pcall(peripheral.call,name,method,...)
end
local function tell(owner,message)
    local name=cfg.recorders[owner]
    if not supports(name,recorderMethods) then return false end
    return sendChat(name,"tell",message,"c")
end
local function localChat(message,tone)
    if not supports(cfg.box,boxMethods) then return false,"Missing local Chat Box" end
    local range=math.floor(cfg.chatRadius)
    local changed,why=call(cfg.box,"setDistance",range)
    if not changed then return false,why end
    local checked,distance=call(cfg.box,"getDistance")
    if not checked or type(distance)~="number" or distance<=0 or distance>range then
        return false,"Cannot verify limited chat radius"
    end
    -- Computronics prepends brackets to its own name. Only strip our
    -- extra prefix once the actual Chat Box name is verified.
    if supports(cfg.box,{"getName","setName"}) then
        local desired=cfg.chatColors~=false and SECTION.."6Casino"..SECTION.."7"..SECTION.."o" or "Casino"
        local got,current=call(cfg.box,"getName")
        if not got or current~=desired then
            call(cfg.box,"setName",desired)
            got,current=call(cfg.box,"getName")
        end
        if not got or current~=desired then
            call(cfg.box,"setName","Casino")
            got,current=call(cfg.box,"getName")
        end
        if got and (current==desired or current=="Casino") and message:sub(1,8)=="[CASINO]" then
            message=message:sub(9):gsub("^%s+","")
        end
    end
    return sendChat(cfg.box,"say",message,tone or "e",distance)
end
if args[1]=="test" then
    print("Owner test: each online owner should receive ONLY their own private test.")
    for _,owner in ipairs(OWNERS) do
        local ok=tell(owner,"[CASINO] Private test for "..owner)
        print(owner..": "..(ok and "sent (ask owner to confirm)" or "offline / unavailable"))
    end
    print("Testing local welcome: only players around the Warp should see it.")
    local ok,err=localChat("[CASINO] Local reception test.")
    print(ok and "Local send accepted." or "Local send failed: "..tostring(err))
    return
end
local visitors=readData(DB,{})
local active={}
local approvalPending={}
local status="Waiting for sensor"
local scanCount=0
local function scan()
    scanCount=scanCount+1
    if not supports(cfg.sensor,sensorMethods) then
        status="Sensor unavailable";return
    end
    local ok,entities=call(cfg.sensor,"sense")
    if not ok or type(entities)~="table" then status="Sensor error";return end
    local seen={}
    local now=os.clock()
    for _,e in pairs(entities) do
        if type(e)=="table" and validName(e.name)
            and type(e.id)=="string" and type(e.x)=="number" and type(e.y)=="number" and type(e.z)=="number"
            and e.x*e.x+e.z*e.z<=cfg.radius*cfg.radius and math.abs(e.y)<=cfg.height then
            local old=visitors[e.id]
            -- sense() contains generic entities; food metadata is specific to players.
            local isPlayer=old~=nil
            if not isPlayer then
                local good,player=pcall(function()
                    local m=peripheral.call(cfg.sensor,"getMetaByID",e.id)
                    return m~=nil and type(m.food)=="table"
                end)
                isPlayer=good and player
            end
            if isPlayer then
                seen[e.id]=true
                if old==nil then visitors[e.id]={name=e.name,approved=false};writeData(DB,visitors)
                elseif old.name~=e.name then old.name=e.name;writeData(DB,visitors) end
                local record=visitors[e.id]
                local v=active[e.id]
                if v and v.missing and now-v.last>=REARM then v=nil;approvalPending[e.id]=nil end
                if not v then v={last=now,notified=false,greeted=false,helper=nil,nextTry=0};active[e.id]=v end
                v.last=now;v.missing=false
                if not record.approved and not v.notified then
                    for _,owner in ipairs(OWNERS) do
                        if tell(owner,"[CASINO] "..e.name.." needs claim access and a Floppy Disk!") then
                            if not v.helper then v.helper=owner end
                        end
                    end
                    v.notified=true
                end
                local due=approvalPending[e.id]
                if (due and now>=due) or (not due and not v.greeted and now>=v.nextTry) then
                    local message,tone
                    if record.approved then
                        message="[CASINO] Welcome to the Casino, "..e.name.."! Good Luck and enjoy winning!"
                        tone="a"
                    elseif v.helper then
                        message="[CASINO] Welcome to the Casino, "..e.name.."! "..v.helper.." has been notified and will help with your bank card and claim access. Please wait."
                        tone="c"
                    else
                        message="[CASINO] Welcome, "..e.name.."! No owner is available right now. Please wait for assistance."
                        tone="c"
                    end
                    local sent,err=localChat(message,tone)
                    v.greeted=sent
                    v.nextTry=now+3
                    if due and approvalPending[e.id]==due then approvalPending[e.id]=not sent and (now+3) or nil end
                    if not sent then status="Chat Box failed: "..tostring(err) end
                end
            end
        end
    end
    for id,v in pairs(active) do
        if not seen[id] then
            v.missing=true
            if now-v.last>=REARM then active[id]=nil;approvalPending[id]=nil end
        end
    end
    local n=0 for _ in pairs(seen) do n=n+1 end
    status="Sensor OK | "..n.." guest(s) at warp"
    for id,v in pairs(active) do if seen[id] and not v.greeted then status=status.." | Welcome pending";break end end
end
local function find(name)
    if not validName(name) then return nil end
    local result
    for id,r in pairs(visitors) do
        if r.name:lower()==name:lower() then
            if result then return nil,"Ambiguous name" end
            result=id
        end
    end
    return result
end
local function setApproved(name,approved)
    local id,err=find(name)
    if not id then print(err or "Player not detected yet. Ask them to visit the warp.");return end
    local wasApproved=visitors[id].approved
    visitors[id].approved=approved;writeData(DB,visitors)
    if approved and not wasApproved and active[id] then
        approvalPending[id]=os.clock()+1
    elseif not approved then approvalPending[id]=nil end
    cprint(visitors[id].name..(approved and ": registered (card AND claim rights confirmed)." or ": registration removed."),approved and "lime" or "orange")
end
local function help()
    print("approve <player>  confirm card AND claim rights")
    print("revoke <player>   remove registration")
    print("list              show registered and pending guests")
    print("status            show receiver status")
    print("colors on/off     enable or disable chat formatting")
    print("style aqua/green/gold/soft  change chat palette")
    print("help / quit")
end
local function admin()
    help()
    while true do
        write("Reception> ");local raw=read()
        local cmd,name=raw:match("^%s*(%S+)%s*(%S*)%s*$")
        cmd=cmd and cmd:lower()
        if cmd=="approve" then setApproved(name,true)
        elseif cmd=="revoke" then setApproved(name,false)
        elseif cmd=="list" then
            local rows={}
            for _,r in pairs(visitors) do rows[#rows+1]=r.name..(r.approved and " [READY]" or " [PENDING]") end
            table.sort(rows)
            for _,row in ipairs(rows) do cprint(row,row:find("%[READY%]") and "lime" or "red") end
            if #rows==0 then print("No guests yet.") end
        elseif cmd=="status" then cprint(status.." | Scans: "..scanCount,status:find("Sensor OK",1,true) and "lime" or "red")
        elseif cmd=="colors" then setChatColors(name)
        elseif cmd=="style" then setStyle(name)
        elseif cmd=="help" then help()
        elseif cmd=="quit" then return
        elseif raw~="" then print("Unknown command. Type help.") end
    end
end
local function watch()
    while true do scan();sleep(INTERVAL) end
end
if args[1]=="approve" or args[1]=="revoke" then
    setApproved(args[2],args[1]=="approve");return
end
cprint("CASINO RECEPTION - ACTIVE (Aziankevvv only)","yellow")
print("Do not allow guests to access this computer.")
parallel.waitForAny(watch,admin)
