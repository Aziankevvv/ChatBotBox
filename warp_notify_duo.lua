-- Tekkit SMP 1.12.2 / CC:Tweaked 1.89.2 / Plethora 1.2.3
-- Install on an OWNER-ONLY computer, never on a public bank terminal.
local args={...}
local OWNERS={"Aziankevvv","Teleprompt"}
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
    local previous=readData(CONFIG,{})
    local c={recorders={},chatColors=previous.chatColors~=false,
        templates=previous.templates,style=previous.style}
    print("Private notifications: Aziankevvv and Teleprompt")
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
    print("Setup saved. Run warp_notify_duo test, then warp_notify_duo.")
    return
end
local cfg=readData(CONFIG,nil)
if type(cfg)~="table" or type(cfg.recorders)~="table" then
    print("Run warp_notify_duo setup first.");return
end
-- Keep the existing settings, styles and approvals. Assign only missing
-- owner recorders, so upgrading the solo installation does not require
-- repeating sensor, Chat Box, radius or template setup.
if args[1]=="owners" then
    local used={}
    local selected={}
    local rebind=args[2]=="rebind"
    for _,owner in ipairs(OWNERS) do
        local name=cfg.recorders[owner]
        if rebind or not supports(name,recorderMethods) or used[name] then
            name=pick("Chat Recorder bound to "..owner,recorderMethods,used)
        else
            print(owner..": retaining "..name)
        end
        used[name]=true;selected[owner]=name
    end
    for _,owner in ipairs(OWNERS) do cfg.recorders[owner]=selected[owner] end
    writeData(CONFIG,cfg)
    print("Both private recorders configured. Run warp_notify_duo test, then warp_notify_duo.")
    return
end
-- Each owner must have a different personally bound Chat Recorder.
-- Other recorders in an older config are ignored, never used to broadcast.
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
-- Editable templates are stored in the same persistent config as the palette.
local FIELDS={
    {"pending","First welcome (owner reached)"},
    {"approved","Approved welcome"},
    {"offline","First welcome (owner unavailable)"},
    {"alert","Private owner alert"},
    {"prefix","Local Chat Box name"},
}
local function defaultTemplate(key)
    local pair=STYLES[cfg.style] or STYLES.aqua
    local body,nick="&"..pair[1],"&"..pair[2]
    local defaults={
        pending="&a&lWelcome&r&a to the &6&lCasino&a, &b&l{player}&a! &b&l{owners}&c received your request. An owner will be with you shortly to help with your &nbank card and claim access&r&c. Please wait.",
        approved=body.."Welcome to the &6Casino"..body..", "..nick.."{player}"..body.."! &eGood Luck&a and enjoy winning!",
        offline="&cWelcome, {player}! No owner is available right now. Please wait for assistance.",
        alert="&c[CASINO] {player} needs claim access and a Floppy Disk!",
        prefix="&6Casino",
    }
    return defaults[key]
end
local function template(key)
    return type(cfg.templates)=="table" and cfg.templates[key] or defaultTemplate(key)
end
local function compile(raw,player,owner,owners)
    raw=raw:gsub("{player}",function() return player or "Player" end)
        :gsub("{owners}",function() return owners or owner or OWNERS[1] end)
        :gsub("{owner}",function() return owner or OWNERS[1] end)
    local plain,styled={},{}
    local i=1
    while i<=#raw do
        local c=raw:sub(i,i)
        local nextCode=raw:sub(i+1,i+1):lower()
        if c=="&" and nextCode=="&" then
            plain[#plain+1]="&";styled[#styled+1]="&";i=i+2
        elseif c=="&" and #nextCode==1 and nextCode:match("^[0-9a-fklmnor]$") then
            styled[#styled+1]=SECTION..nextCode;i=i+2
        else
            plain[#plain+1]=c;styled[#styled+1]=c;i=i+1
        end
    end
    return table.concat(plain),table.concat(styled)..SECTION.."r"
end
local function setTemplate(key,value)
    if type(cfg.templates)~="table" then cfg.templates={} end
    if value==":default" then cfg.templates[key]=nil;writeData(CONFIG,cfg);return true end
    if #value>400 or value:find("[^ -~]") then return false,"Use printable ASCII and & formatting codes (max 400 characters)." end
    if key=="prefix" and (value:find("{player}",1,true) or value:find("{owner}",1,true) or value:find("{owners}",1,true)) then
        return false,"The Chat Box name is fixed, without player placeholders."
    end
    local plain=compile(value,string.rep("W",16),OWNERS[1],table.concat(OWNERS," and "))
    local limit=key=="alert" and 100 or key=="prefix" and 24 or 240
    if plain:match("^%s*$") or #plain>limit then return false,"Visible text must contain 1-"..limit.." characters, including names." end
    if key=="prefix" and (plain:find("[",1,true) or plain:find("]",1,true)) then
        return false,"Do not type brackets; the Chat Box adds them automatically."
    end
    cfg.templates[key]=value;writeData(CONFIG,cfg);return true
end
local PREVIEW_COLORS={
    ["0"]="black",["1"]="blue",["2"]="green",["3"]="cyan",["4"]="red",["5"]="purple",
    ["6"]="orange",["7"]="lightGray",["8"]="gray",["9"]="blue",a="lime",b="cyan",
    c="red",d="magenta",e="yellow",f="white",r="white",
}
local function preview(key)
    local plain,styled=compile(template(key),"Aziankevvv",OWNERS[1],table.concat(OWNERS," and "))
    if not (term and term.isColor and term.isColor() and term.setTextColor and colors) then print(plain);return end
    local previous=term.getTextColor()
    if key=="prefix" then write("[") end
    local i=1
    while i<=#styled do
        local c=styled:sub(i,i)
        if c==SECTION and i<#styled then
            local tone=PREVIEW_COLORS[styled:sub(i+1,i+1)]
            if tone then term.setTextColor(colors[tone]) end
            i=i+2
        else
            local j=styled:find(SECTION,i,true) or (#styled+1)
            write(styled:sub(i,j-1));i=j
        end
    end
    if key=="prefix" then write("]") end
    term.setTextColor(previous);print("")
    print("(Computer preview: chat formatting depends on the server.)")
end
local function editor()
    while true do
        cprint("CASINO CHAT EDITOR","yellow")
        for i,field in ipairs(FIELDS) do print(i..". "..field[2]) end
        print("6. Preview all   7. Color / format codes")
        print("0. Back")
        write("Select: ");local answer=read()
        if answer=="0" or answer=="quit" then return end
        if answer=="6" then
            for _,field in ipairs(FIELDS) do print(field[2]..":");preview(field[1]) end
        elseif answer=="7" then
            print("&0 black &1 dark blue &2 dark green")
            print("&3 dark aqua &4 dark red &5 purple")
            print("&6 gold &7 gray &8 dark gray")
            print("&9 blue &a green &b aqua &c red")
            print("&d pink &e yellow &f white")
            print("&l bold &o italic &n underline")
            print("&m strike &k obfuscated &r reset")
            print("&& literal ampersand")
            print("{player} visitor; {owner} first reached owner")
            print("{owners} all reached owners (First welcome)")
        else
            local field=FIELDS[tonumber(answer) or 0]
            if field then
                local key=field[1]
                print(field[2])
                print("Current template:")
                print(template(key))
                preview(key)
                print("Enter new text, Enter to keep, :default to reset.")
                if key=="alert" then print("Private alert: 100 visible characters maximum.") end
                write("> ");local value=read()
                if value~="" then
                    local okay,why=setTemplate(key,value)
                    if okay then cprint("Saved.","lime");preview(key)
                    else cprint(why,"red") end
                end
            end
        end
    end
end
if args[1]=="editor" then editor();return end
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
local function sendChat(name,method,message,tone,formatted,...)
    -- Try normal Minecraft formatting, but obey server restrictions.
    -- If rejected, retry plain text to the SAME recipient only.
    if cfg.chatColors~=false then
        local ok,result=call(name,method,formatted or colored(message,tone),...)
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
local function tell(owner,message,formatted)
    local name=cfg.recorders[owner]
    if not supports(name,recorderMethods) then return false end
    for _,other in ipairs(OWNERS) do
        if other~=owner and cfg.recorders[other]==name then return false end
    end
    return sendChat(name,"tell",message,"c",formatted)
end
local function localChat(message,tone,formatted)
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
        local plainName,styledName=compile(template("prefix"))
        -- Reset formatting at the end so the two generated brackets match.
        local desired=cfg.chatColors~=false and styledName..SECTION.."7"..SECTION.."o" or plainName
        local got,current=call(cfg.box,"getName")
        if not got or current~=desired then
            call(cfg.box,"setName",desired)
            got,current=call(cfg.box,"getName")
        end
        if not got or current~=desired then
            call(cfg.box,"setName",plainName)
            got,current=call(cfg.box,"getName")
        end
        if got and (current==desired or current==plainName) and message:sub(1,8)=="[CASINO]" then
            message=message:sub(9):gsub("^%s+","")
        end
    end
    return sendChat(cfg.box,"say",message,tone or "e",formatted,distance)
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
                if not v then v={last=now,notified=false,greeted=false,helper=nil,helpers={},nextTry=0};active[e.id]=v end
                v.last=now;v.missing=false
                if not record.approved and not v.notified then
                    for _,owner in ipairs(OWNERS) do
                        local alert,formatted=compile(template("alert"),e.name,owner)
                        if tell(owner,alert,formatted) then
                            v.helpers[#v.helpers+1]=owner
                            if not v.helper then v.helper=owner end
                        end
                    end
                    v.notified=true
                end
                local due=approvalPending[e.id]
                if (due and now>=due) or (not due and not v.greeted and now>=v.nextTry) then
                    local key=record.approved and "approved" or v.helper and "pending" or "offline"
                    -- Keep {owner} compatible with old custom templates.
                    -- {owners} names only recorders whose private tell succeeded.
                    local reached=#v.helpers>0 and table.concat(v.helpers," and ") or "No owner"
                    local message,formatted=compile(template(key),e.name,v.helper or OWNERS[1],reached)
                    local sent,err=localChat("[CASINO] "..message,record.approved and "e" or "c",formatted)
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
    print("style aqua/green/gold/soft  change preset palette")
    print("editor             customize all chat messages")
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
        elseif cmd=="editor" then editor()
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
if type(cfg.recorders[OWNERS[1]])~="string" or type(cfg.recorders[OWNERS[2]])~="string"
    or cfg.recorders[OWNERS[1]]==cfg.recorders[OWNERS[2]] then
    print("Configure two distinct, owner-bound Chat Recorders: warp_notify_duo owners")
    return
end
cprint("CASINO RECEPTION - ACTIVE (Aziankevvv + Teleprompt)","yellow")
print("Do not allow guests to access this computer.")
parallel.waitForAny(watch,admin)
