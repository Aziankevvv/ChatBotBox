-- Tekkit SMP 1.12.2 / CC:Tweaked 1.89.2 / Plethora 1.2.3
-- Install on an OWNER-ONLY computer, never on a public bank terminal.
local args={...}
local ALL_OWNERS={"Aziankevvv","xgrs","Telepromt"}
local OWNERS={"Aziankevvv"}
local ownerNames={}
local CONFIG="/casino_reception_config"
local DB="/casino_reception_visitors"
local INTERVAL=0.75
local REARM=12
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
    local c={recorders={},allOwners=args[2]=="all"}
    if c.allOwners then OWNERS=ALL_OWNERS end
    print(c.allOwners and "Three-owner setup" or "Solo test: Aziankevvv only")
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
if cfg.allOwners==true then OWNERS=ALL_OWNERS end
for _,name in ipairs(OWNERS) do ownerNames[name:lower()]=true end
local function call(name,method,...)
    -- Never call say on a Plethora recorder; it would broadcast globally.
    if not peripheral.isPresent(name) then return false,"Missing "..name end
    return pcall(peripheral.call,name,method,...)
end
local function tell(owner,message)
    local name=cfg.recorders[owner]
    if not supports(name,recorderMethods) then return false end
    local ok,result=call(name,"tell",message)
    return ok and result~=false
end
local function localChat(message)
    if not supports(cfg.box,boxMethods) then return false,"Missing local Chat Box" end
    local range=math.floor(cfg.chatRadius)
    local changed,why=call(cfg.box,"setDistance",range)
    if not changed then return false,why end
    local checked,distance=call(cfg.box,"getDistance")
    if not checked or type(distance)~="number" or distance<=0 or distance>range then
        return false,"Cannot verify limited chat radius"
    end
    local ok,result=call(cfg.box,"say",message,distance)
    return ok and result~=false,result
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
        if type(e)=="table" and validName(e.name) and not ownerNames[e.name:lower()]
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
                if not v then v={last=now,notified=false,greeted=false,helper=nil,nextTry=0};active[e.id]=v end
                v.last=now
                if not record.approved and not v.notified then
                    for _,owner in ipairs(OWNERS) do
                        if tell(owner,"[CASINO] Spieler "..e.name.." braucht Claim-Rechte und eine Floppy Disk!") then
                            if not v.helper then v.helper=owner end
                        end
                    end
                    v.notified=true
                end
                if not v.greeted and now>=v.nextTry then
                    local message
                    if record.approved then
                        message="[CASINO] Willkommen im Casino, "..e.name.."! Viel Spass beim Gewinnen!"
                    elseif v.helper then
                        message="[CASINO] Willkommen im Casino, "..e.name.."! "..v.helper.." wurde informiert und hilft dir mit deiner Bankkarte und den Casino-Rechten. Bitte warte kurz."
                    else
                        message="[CASINO] Willkommen, "..e.name.."! Derzeit ist kein Owner erreichbar. Bitte warte auf Hilfe."
                    end
                    local sent,err=localChat(message)
                    v.greeted=sent
                    v.nextTry=now+3
                    if not sent then status="Chat Box failed: "..tostring(err) end
                end
            end
        end
    end
    for id,v in pairs(active) do if not seen[id] and now-v.last>=REARM then active[id]=nil end end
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
    visitors[id].approved=approved;writeData(DB,visitors)
    print(visitors[id].name..(approved and ": registered (card AND claim rights confirmed)." or ": registration removed."))
end
local function help()
    print("approve <player>  confirm card AND claim rights")
    print("revoke <player>   remove registration")
    print("list              show registered and pending guests")
    print("status            show receiver status")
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
            for _,row in ipairs(rows) do print(row) end
            if #rows==0 then print("No guests yet.") end
        elseif cmd=="status" then print(status.." | Scans: "..scanCount)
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
print("CASINO RECEPTION - ACTIVE (private owner terminal)")
print("Do not allow guests to access this computer.")
parallel.waitForAny(watch,admin)
