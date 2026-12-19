--[[
 ROBOT SCAVENGER  v2.0  —  GameClient (LocalScript, StarterPlayer > StarterPlayerScripts)
 Menu with a real pause, HUD, and the first-person mechanical gauntlets.
]]
local Players=game:GetService('Players')
local RS=game:GetService('ReplicatedStorage')
local UIS=game:GetService('UserInputService')
local TweenService=game:GetService('TweenService')
local RunService=game:GetService('RunService')
local PromptService=game:GetService('ProximityPromptService')
local CAS=game:GetService('ContextActionService')

local player=Players.LocalPlayer
local rem=RS:WaitForChild('Remotes')
local GetState=rem:WaitForChild('GetState'); local Action=rem:WaitForChild('Action'); local StateChanged=rem:WaitForChild('StateChanged')
local Notify=rem:WaitForChild('Notify'); local Attack=rem:WaitForChild('Attack'); local OpenGarage=rem:WaitForChild('OpenGarage'); local OpenStation=rem:WaitForChild('OpenStation')
local SetPaused=rem:WaitForChild('SetPaused',8) -- nil only if an old server script is still installed
local DriveBike=rem:WaitForChild('DriveBike',8)

-- Third-person camera keeps the mouse usable for on-screen controls and interaction prompts.
player.CameraMode=Enum.CameraMode.Classic
player.CameraMinZoomDistance=7
player.CameraMaxZoomDistance=18

local V3,CF,RGB,ANG=Vector3.new,CFrame.new,Color3.fromRGB,CFrame.Angles
local PI=math.pi

------------------------------------------------------------------------------------------
-- THEME (shared by every piece of UI so it all feels like one game)
------------------------------------------------------------------------------------------
local T={
 bg=RGB(19,21,20), panel=RGB(29,32,29), card=RGB(42,45,40), cardHover=RGB(52,55,48), line=RGB(82,78,65),
 text=RGB(226,224,211), sub=RGB(164,161,145), accent=RGB(177,148,91), accentDark=RGB(112,91,56), good=RGB(133,163,112), warn=RGB(194,151,77), bad=RGB(166,91,76),
}
local FONT,FONTB,FONTH=Enum.Font.Gotham,Enum.Font.GothamBold,Enum.Font.GothamBlack
local itemColors={Scrap=RGB(150,152,146),Bolts=RGB(190,190,180),Copper=RGB(200,118,70),Rubber=RGB(70,70,74),Battery=RGB(90,190,100),Steel=RGB(150,168,180),Silicon=RGB(120,200,210),
 ['Heat Alloy']=RGB(230,120,50),['Power Cell']=RGB(100,200,230),Titanium=RGB(190,204,220),['Cryo Circuit']=RGB(120,226,255),Processor=RGB(190,110,236),['Plasma Core']=RGB(255,90,48),['Rare Processor']=RGB(255,196,80)}

local state=nil; local selected='Overview'; local busy=false
local setMenuOpen
local setSprinting
local applySprint

local function make(class,props,parent)
 local o=Instance.new(class); for k,v in pairs(props or {}) do o[k]=v end; o.Parent=parent; return o
end
local function corner(parent,r) return make('UICorner',{CornerRadius=UDim.new(0,r or 8)},parent) end
local function stroke(parent,color,th,tr) return make('UIStroke',{Color=color or T.line,Thickness=th or 1,Transparency=tr or 0,ApplyStrokeMode=Enum.ApplyStrokeMode.Border},parent) end
local function tween(o,t,props,style) local tw=TweenService:Create(o,TweenInfo.new(t,style or Enum.EasingStyle.Quad,Enum.EasingDirection.Out),props); tw:Play(); return tw end
local function hover(btn,normal,over)
 btn.MouseEnter:Connect(function() tween(btn,.1,{BackgroundColor3=over}) end)
 btn.MouseLeave:Connect(function() tween(btn,.12,{BackgroundColor3=normal}) end)
end

local gui=make('ScreenGui',{Name='RobotScavengerUI',ResetOnSpawn=false,IgnoreGuiInset=true,DisplayOrder=50,ZIndexBehavior=Enum.ZIndexBehavior.Sibling},player:WaitForChild('PlayerGui'))

------------------------------------------------------------------------------------------
-- HUD
------------------------------------------------------------------------------------------
local hud=make('Frame',{Name='HUD',BackgroundTransparency=1,Size=UDim2.fromScale(1,1)},gui)
local dot=make('Frame',{AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale(.5,.5),Size=UDim2.fromOffset(4,4),BackgroundColor3=Color3.new(1,1,1),BackgroundTransparency=.1,BorderSizePixel=0},hud); corner(dot,2)
local ring=make('Frame',{AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale(.5,.5),Size=UDim2.fromOffset(22,22),BackgroundTransparency=1},hud); corner(ring,11); stroke(ring,Color3.new(1,1,1),1.5,.55)
local strip=make('Frame',{AnchorPoint=Vector2.new(0,1),Position=UDim2.new(0,20,1,-20),Size=UDim2.fromOffset(270,62),BackgroundColor3=T.bg,BackgroundTransparency=.25},hud); corner(strip,10); stroke(strip,T.line,1,.3)
local stripTitle=make('TextLabel',{BackgroundTransparency=1,Position=UDim2.fromOffset(14,8),Size=UDim2.new(1,-28,0,18),Text='BASE LV 1  ·  SCRAPLING',TextColor3=T.accent,Font=FONTB,TextSize=13,TextXAlignment=Enum.TextXAlignment.Left},strip)
local xpBack=make('Frame',{Position=UDim2.fromOffset(14,32),Size=UDim2.new(1,-28,0,8),BackgroundColor3=RGB(10,13,16),BorderSizePixel=0},strip); corner(xpBack,4)
local xpFill=make('Frame',{Size=UDim2.fromScale(0,1),BackgroundColor3=T.accent,BorderSizePixel=0},xpBack); corner(xpFill,4)
local xpText=make('TextLabel',{BackgroundTransparency=1,Position=UDim2.fromOffset(14,42),Size=UDim2.new(1,-28,0,14),Text='0 XP',TextColor3=T.sub,Font=FONT,TextSize=11,TextXAlignment=Enum.TextXAlignment.Left},strip)
local hint=make('TextLabel',{AnchorPoint=Vector2.new(.5,1),Position=UDim2.new(.5,0,1,-18),Size=UDim2.fromOffset(520,20),BackgroundTransparency=1,Text='B  WORKSHOP      E  INTERACT      CLICK  STRIKE',TextColor3=Color3.new(1,1,1),TextTransparency=.35,TextStrokeTransparency=.7,Font=FONTB,TextSize=12},hud)
local tutorialPanel=make('Frame',{Name='FirstObjective',AnchorPoint=Vector2.new(.5,0),Position=UDim2.new(.5,0,0,22),Size=UDim2.new(0,math.min(620,workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.X-32 or 620),0,62),BackgroundColor3=T.bg,BackgroundTransparency=.12,ZIndex=8},hud); corner(tutorialPanel,10); stroke(tutorialPanel,T.good,1.5,.1)
local tutorialText=make('TextLabel',{BackgroundTransparency=1,Position=UDim2.fromOffset(16,7),Size=UDim2.new(1,-32,1,-14),Text='FIRST JOB  •  Find the GREEN FREE STARTER HEAD CONVEYOR plate on your plot. Walk onto it and press E.',TextColor3=T.text,Font=FONTB,TextSize=14,TextWrapped=true,TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Center,ZIndex=9},tutorialPanel)
local toast=make('TextLabel',{Name='Toast',AnchorPoint=Vector2.new(.5,0),Position=UDim2.new(.5,0,0,-60),Size=UDim2.fromOffset(460,44),BackgroundColor3=T.bg,BackgroundTransparency=.1,TextColor3=T.text,Font=FONTB,TextSize=15,Text='',TextWrapped=true,Visible=false,ZIndex=20},gui)
corner(toast,10); stroke(toast,T.accent,1.2,.35)
local openButton=make('TextButton',{Name='OpenMenu',AnchorPoint=Vector2.new(1,0),Position=UDim2.new(1,-22,0,22),Size=UDim2.fromOffset(160,42),BackgroundColor3=T.panel,Text='B   WORKSHOP',TextColor3=T.text,Font=FONTB,TextSize=14,AutoButtonColor=false},gui)
corner(openButton,10); stroke(openButton,T.accent,1.2,.4); hover(openButton,T.panel,T.cardHover)

local toastToken=0
local function toastMsg(s)
 toastToken+=1; local my=toastToken
 toast.Text=tostring(s); toast.Visible=true; toast.Position=UDim2.new(.5,0,0,-60)
 tween(toast,.25,{Position=UDim2.new(.5,0,0,24)},Enum.EasingStyle.Back)
 task.delay(2.8,function() if toastToken==my then tween(toast,.25,{Position=UDim2.new(.5,0,0,-60)}); task.delay(.3,function() if toastToken==my then toast.Visible=false end end) end end)
end

------------------------------------------------------------------------------------------
-- MENU
------------------------------------------------------------------------------------------
-- Full-screen blocker. Modal=true is what releases the mouse in first person, and the blocker
-- also stops clicks from reaching anything in the world.
local modalBlocker=make('TextButton',{Name='ModalInputBlocker',Size=UDim2.fromScale(1,1),BackgroundColor3=Color3.new(0,0,0),BackgroundTransparency=.45,Text='',AutoButtonColor=false,Visible=false,Active=true,Selectable=false,Modal=true,ZIndex=2},gui)
local panel=make('Frame',{Name='MainPanel',AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale(.5,.5),Size=UDim2.fromScale(.8,.78),BackgroundColor3=T.panel,Visible=false,Active=true,ZIndex=3},gui)
corner(panel,14); stroke(panel,T.line,1.5)
make('UISizeConstraint',{MaxSize=Vector2.new(1040,660),MinSize=Vector2.new(560,380)},panel)
local panelScale=make('UIScale',{Scale=1},panel)
local header=make('Frame',{Size=UDim2.new(1,0,0,68),BackgroundColor3=RGB(28,36,42),ZIndex=3},panel); corner(header,14)
make('Frame',{Position=UDim2.new(0,0,1,-14),Size=UDim2.new(1,0,0,14),BackgroundColor3=RGB(28,36,42),BorderSizePixel=0,ZIndex=3},header)
make('Frame',{Position=UDim2.new(0,0,1,0),Size=UDim2.new(1,0,0,2),BackgroundColor3=T.accent,BorderSizePixel=0,BackgroundTransparency=.55,ZIndex=3},header)
make('TextLabel',{BackgroundTransparency=1,Position=UDim2.fromOffset(24,10),Size=UDim2.new(.6,0,0,28),Text='ROBOT SCAVENGER',TextColor3=T.accent,Font=FONTH,TextSize=22,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=4},header)
make('TextLabel',{BackgroundTransparency=1,Position=UDim2.fromOffset(24,39),Size=UDim2.new(.6,0,0,18),Text='CITY OPERATIONS  ·  Salvage  ·  Build  ·  Survive  ·  Manufacture',TextColor3=T.sub,Font=FONT,TextSize=12,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=4},header)
local pausedTag=make('TextLabel',{AnchorPoint=Vector2.new(1,.5),Position=UDim2.new(1,-74,.5,0),Size=UDim2.fromOffset(104,26),BackgroundColor3=RGB(60,48,18),Text='GAME PAUSED',TextColor3=T.warn,Font=FONTB,TextSize=12,ZIndex=4},header); corner(pausedTag,13)
local closeBtn=make('TextButton',{AnchorPoint=Vector2.new(1,.5),Position=UDim2.new(1,-16,.5,0),Size=UDim2.fromOffset(42,38),BackgroundColor3=RGB(78,44,48),Text='×',TextColor3=Color3.new(1,1,1),Font=FONTB,TextSize=26,AutoButtonColor=false,ZIndex=4},header)
corner(closeBtn,9); hover(closeBtn,RGB(78,44,48),RGB(122,56,62))
local nav=make('Frame',{Position=UDim2.fromOffset(14,84),Size=UDim2.new(0,184,1,-98),BackgroundColor3=T.bg,ZIndex=3},panel); corner(nav,10)
make('UIListLayout',{Padding=UDim.new(0,5),SortOrder=Enum.SortOrder.LayoutOrder},nav); make('UIPadding',{PaddingTop=UDim.new(0,8),PaddingLeft=UDim.new(0,8),PaddingRight=UDim.new(0,8)},nav)
local body=make('ScrollingFrame',{Position=UDim2.fromOffset(210,84),Size=UDim2.new(1,-224,1,-98),BackgroundColor3=T.bg,BorderSizePixel=0,ScrollBarThickness=5,ScrollBarImageColor3=T.accentDark,CanvasSize=UDim2.new(0,0,0,0),AutomaticCanvasSize=Enum.AutomaticSize.Y,ZIndex=3},panel)
corner(body,10); make('UIPadding',{PaddingTop=UDim.new(0,14),PaddingBottom=UDim.new(0,14),PaddingLeft=UDim.new(0,14),PaddingRight=UDim.new(0,14)},body)
make('UIListLayout',{Padding=UDim.new(0,10),SortOrder=Enum.SortOrder.LayoutOrder},body)

local tabs={'Overview','Expedition','Robots','Base','More','Admin'}
local tabLabels={Overview='HOME',Expedition='EXPLORE',Robots='YOUR ROBOT',Base='FACTORY',More='MORE',Admin='ADMIN'}
local tabButtons={}
local order=0
local function nextOrder() order+=1; return order end
local function clearBody() order=0; for _,v in ipairs(body:GetChildren()) do if v:IsA('GuiObject') then v:Destroy() end end end
local function heading(text)
 local f=make('Frame',{BackgroundTransparency=1,Size=UDim2.new(1,0,0,30),LayoutOrder=nextOrder(),ZIndex=4},body)
 make('Frame',{Size=UDim2.fromOffset(4,22),Position=UDim2.fromOffset(0,4),BackgroundColor3=T.accent,BorderSizePixel=0,ZIndex=4},f)
 make('TextLabel',{BackgroundTransparency=1,Position=UDim2.fromOffset(14,0),Size=UDim2.new(1,-14,1,0),Text=text,TextColor3=T.text,Font=FONTH,TextSize=18,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=4},f)
end
local function para(text,color,height)
 return make('TextLabel',{BackgroundTransparency=1,Size=UDim2.new(1,0,0,height or 40),Text=text,TextColor3=color or T.sub,Font=FONT,TextSize=14,TextWrapped=true,TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Top,LayoutOrder=nextOrder(),ZIndex=4},body)
end
local function card(title,desc,buttonText,callback,accent,disabled)
 local f=make('Frame',{Size=UDim2.new(1,0,0,92),BackgroundColor3=T.card,LayoutOrder=nextOrder(),ZIndex=4},body); corner(f,10)
 make('Frame',{Size=UDim2.new(0,4,1,-20),Position=UDim2.fromOffset(0,10),BackgroundColor3=accent or T.accent,BorderSizePixel=0,ZIndex=4},f)
 make('TextLabel',{BackgroundTransparency=1,Position=UDim2.fromOffset(18,10),Size=UDim2.new(1,-190,0,22),Text=title,TextColor3=accent or T.accent,Font=FONTB,TextSize=16,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=5},f)
 make('TextLabel',{BackgroundTransparency=1,Position=UDim2.fromOffset(18,34),Size=UDim2.new(1,-190,0,50),Text=desc,TextColor3=T.sub,Font=FONT,TextSize=12,TextWrapped=true,TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Top,ZIndex=5},f)
 if buttonText then
  local base=disabled and RGB(44,56,62) or T.accentDark
  local b=make('TextButton',{AnchorPoint=Vector2.new(1,.5),Position=UDim2.new(1,-14,.5,0),Size=UDim2.fromOffset(130,42),BackgroundColor3=base,Text=buttonText,TextColor3=disabled and T.sub or Color3.new(1,1,1),Font=FONTB,TextSize=13,AutoButtonColor=false,ZIndex=5},f)
  corner(b,9); if not disabled then hover(b,base,T.accent); b.MouseButton1Click:Connect(callback) end
 end
 return f
end
local function fmtCost(c) local a={}; for k,v in pairs(c or {}) do table.insert(a,k..' ×'..v) end; table.sort(a); return table.concat(a,'   ·   ') end
local function refresh() end

local function act(name,arg,after)
 if busy then return end; busy=true
 local ok,res=pcall(function() return Action:InvokeServer(name,arg) end)
 busy=false
 toastMsg(ok and res and res.message or 'Could not contact the server')
 local okS,s=pcall(function() return GetState:InvokeServer() end); if okS and s then state=s; if tabButtons.Admin then tabButtons.Admin.Visible=state.isOwner==true end end
 if after then after(ok and res) end
 refresh()
end
local function teleportTo(x,z)
 local ch=player.Character; local root=ch and ch:FindFirstChild('HumanoidRootPart')
 if root then root.CFrame=CF(x,6,z) end
 setMenuOpen(false)
end

refresh=function()
 if not state then return end
 clearBody()
 if selected~='Overview' and selected~='Expedition' and selected~='Robots' and selected~='Base' and selected~='More' and selected~='Admin' then
  card('BACK TO MORE','Return to the short main menu.','BACK',function() selected='More'; refresh() end,T.sub)
 end
 if selected=='Overview' then
  heading('YOUR SCRAPYARD')
  para('BASE LEVEL '..tostring(state.baseLevel or 1)..'   ·   '..tostring(state.xp or 0)..' XP',T.text,22)
  if state.brainType=='Unassigned' then
   para('YOUR ROBOT IS NOT BUILT YET. Claim the free green starter head plate outside your factory, then choose its brain. That creates your first companion.',T.good,56)
  else
   para('Your Scrapling is active. Scavenge for parts, extract safely and bring materials home to expand your factory.',nil,46)
  end
  local plotPositions={{0,-520},{495,-160},{305,420},{-305,420},{-495,-160}}
  local myPlot=plotPositions[tonumber(player:GetAttribute('FactoryPlot')) or 1] or plotPositions[1]
  card('Return to your factory','Go back to your protected plot to unload, build machines and work on your companion.','FACTORY',function() teleportTo(myPlot[1],myPlot[2]) end,T.accent)
  card('Start a salvage expedition','Deploy into the open world, recover materials and extract before you are destroyed.','DEPLOY',function() act('DeployExpedition',nil,function() setMenuOpen(false) end) end,RGB(210,148,76))
  card('Visit the ScrapDome','The central community arena is the place for robot fight nights and PvP matches.','ARENA',function() teleportTo(0,8) end,T.accent)
 elseif selected=='Expedition' then
  heading('EXPEDITION OPERATIONS')
  if state.inExpedition then
   para('DEPLOYED • Your carried salvage is at risk. Search for components, avoid hostile machines and return before you are destroyed.',RGB(232,166,82),46)
   para('CURRENT LOAD  ·  '..tostring(state.carriedUnits or 0)..' / '..tostring(state.carryCapacity or 10)..' units',T.accent,28)
   card('Extract to your factory','Secure everything in your backpack and return to your personal warehouse.','EXTRACT',function() act('ExtractLoot') end,T.good)
  else
   para('Your factory is protected. The extraction world is not. Deploy, search the city and industrial sites, then extract before you are destroyed.',nil,54)
   card('Deploy into Earth outskirts','Search abandoned farms, wrecks and low-risk industrial sites for Scrap, Bolts, Copper, Rubber and Batteries.','DEPLOY',function() act('DeployExpedition',nil,function() setMenuOpen(false) end) end,T.accent)
  end
  para('DEATH RULE  ·  If you are destroyed while deployed, all unextracted backpack materials are lost. Warehouse storage and your robot collection are safe.',T.sub,50)
 elseif selected=='Inventory' then
  heading('BACKPACK & SALVAGE')
  para('Carrying '..tostring(state.carriedUnits or 0)..' / '..tostring(state.carryCapacity or 30)..' units • extract at the return point to secure your load.',T.accent,30)
  card('Upgrade backpack','Mk '..tostring(state.packLevel or 1)..' • each upgrade adds 8 carrying spaces.','UPGRADE',function() act('UpgradePack') end,T.good,(state.packLevel or 1)>=5)
  card('Unload load','Deposit your collected salvage and free your backpack.','UNLOAD',function() act('DepositLoad') end,T.accent,state.inExpedition==true)
  local grid=make('Frame',{BackgroundTransparency=1,Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,LayoutOrder=nextOrder(),ZIndex=4},body)
  make('UIGridLayout',{CellSize=UDim2.new(.333,-8,0,60),CellPadding=UDim2.fromOffset(8,8),SortOrder=Enum.SortOrder.Name},grid)
  local keys={}; for k,v in pairs(state.carriedMaterials or {}) do if v>0 then table.insert(keys,k) end end; table.sort(keys)
  for _,k in ipairs(keys) do
   local tile=make('Frame',{Name=k,BackgroundColor3=T.card,ZIndex=4},grid); corner(tile,9)
   make('Frame',{Position=UDim2.fromOffset(10,14),Size=UDim2.fromOffset(32,32),BackgroundColor3=itemColors[k] or T.sub,ZIndex=5},tile); corner(tile:FindFirstChildOfClass('Frame'),8)
   make('TextLabel',{BackgroundTransparency=1,Position=UDim2.fromOffset(52,9),Size=UDim2.new(1,-58,0,20),Text=k,TextColor3=T.sub,Font=FONT,TextSize=12,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=5},tile)
   make('TextLabel',{BackgroundTransparency=1,Position=UDim2.fromOffset(52,28),Size=UDim2.new(1,-58,0,24),Text=tostring((state.carriedMaterials or {})[k] or 0),TextColor3=T.text,Font=FONTB,TextSize=18,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=5},tile)
  end
  local stored={}; for k,v in pairs(state.materials or {}) do if v>0 then table.insert(stored,k..' ×'..tostring(v)) end end; table.sort(stored)
  para('DEPOT STORAGE  ·  '..(#stored>0 and table.concat(stored,'   •   ') or 'Empty'),T.sub,54)
  if state.unlimitedSupplies then para('UNLIMITED SUPPLIES ENABLED  ·  crafting, upgrades and transport purchases do not consume depot stock.',T.good,34) end
 elseif selected=='Robots' then
  if state.brainType=='Unassigned' then
   heading('YOUR ROBOT IS NOT BUILT')
   para('Your companion is deliberately waiting in the factory incubator without a head. Claim the free green starter head line outside your factory and choose a brain to bring Scrapling online.',T.good,72)
  else
   heading('ROBOT UPGRADE CRADLE')
   para('Your active robot is laid out on the service cradle. The upgrade machine installs stronger systems and armour.',nil,38)
  local active=state.robots[state.activeRobot] or {level=1,power=8}; local training=state.training or {}
  para('CURRENT BUILD  ·  Mk '..tostring(active.level or 1)..'   •   Attack power '..tostring(active.power or 8),T.accent,26)
  para('TRAINING STATS  ·  Strength '..tostring(training.Strength or 0)..'   •   Stamina '..tostring(training.Stamina or 0)..'   •   Agility '..tostring(training.Agility or 0),T.sub,34)
  card('Upgrade '..tostring(state.activeRobot),'Increase power and Mk level. Cost scales with each upgrade.','UPGRADE',function() act('UpgradeRobot') end,T.good,((state.robots[state.activeRobot] or {}).level or 1)>=5)
  heading('YOUR ROBOT COLLECTION')
  local names={}; for n in pairs(state.robots or {}) do table.insert(names,n) end; table.sort(names)
  for _,name in ipairs(names) do local r=state.robots[name]
   card(name,'Power '..r.power..'   ·   Tier '..r.level,name==state.activeRobot and 'Equipped' or 'Equip',function() act('EquipRobot',name) end,T.accent,name==state.activeRobot)
  end
  end
 elseif selected=='Crafting' then
  heading('CONVEYOR ASSEMBLY LINE')
  para('Choose a robot blueprint. The depot must contain its parts; the conveyor consumes them and assembles the robot before it joins your collection.',nil,48)
  if state.assemblyBusy then para('LINE ACTIVE  ·  '..state.assemblyBusy..' is being built.',T.good,26) end
  local names={}; for n in pairs(state.recipes or {}) do table.insert(names,n) end; table.sort(names,function(a,b) return state.recipes[a].power<state.recipes[b].power end)
  for _,name in ipairs(names) do local r=state.recipes[name]
   local samurai=(name=='Ronin Samurai' or name=='Shogun Sentinel')
   card(name,r.desc..'  ·  Base level '..r.level..'\nParts: '..fmtCost(r.cost),state.assemblyBusy==name and 'BUILDING' or 'ASSEMBLE',function() act('CraftRobot',name) end,samurai and RGB(226,84,92) or T.accent)
  end
 elseif selected=='Base' then
  heading('YOUR PERSONAL FACTORY')
  para('Build on the factory floor, not in this menu. Walk to the glowing purchase plates and press E. Each plate is labelled. Your first Head Conveyor is FREE.',nil,58)
  heading('YOUR FIRST JOB')
  para('1  Claim the FREE STARTER HEAD CONVEYOR.\n2  Choose your robot brain.\n3  Deploy into the city and search for Scrap, Bolts, Copper and Batteries.\n4  Extract safely and return to your factory.\n5  Use the floor plates to buy your next machines.',T.accent,100)
  heading('WHAT TO SCAVENGE')
  para('Scrap + Bolts: roadside wrecks and workshops\nCopper + Batteries: garages, vehicles and electrical cabinets\nSteel: industrial yards and warehouses\nProcessors + Silicon: offices, labs and electronics rooms',T.text,88)
  para('Physical floor plates handle factory purchases and upgrades. Use the menu for inventory and robot information.',T.sub,48)
 elseif selected=='HeadLine' then
  heading('CHOOSE YOUR ROBOT BRAIN')
  para('Your first head defines how your companion reads the battlefield. Choose a combat personality; you can replace it later.',nil,54)
  card('STRATEGIC','Reads enemy movement and improves counter-strike timing.','SELECT',function() act('ChooseBrain','Strategic') end,T.accent)
  card('AGGRESSIVE','Presses opponents and favours heavy combinations.','SELECT',function() act('ChooseBrain','Aggressive') end,T.warn)
  card('GUARDIAN','Prioritises blocking and protecting its owner.','SELECT',function() act('ChooseBrain','Guardian') end,T.good)
 elseif selected=='Vehicles' then
  heading('SCRAPYARD GARAGE')
  para('Start with a pushbike to cross the city and outer regions quicker. Reach Industrial yard level to unlock the motorbike. While seated: W/S accelerate or reverse, A/D steer. Pushbike adds 40 storage; motorbike adds 100.',nil,56)
  para('Owned transport: '..tostring(state.transport or 'On foot'),T.text,24)
  if (state.transport or 'None')~='None' then
   card('Your '..state.transport,'Your bike is ready. Spawn it beside your character, walk up and press E to ride.','Spawn Bike',function() act('SpawnBike',nil,function() setMenuOpen(false) end) end)
   card('Store your bike','Remove your currently spawned bike. You keep ownership.','Despawn',function() act('DespawnBike') end,T.sub)
  end
  if (state.transport or 'None')=='None' then card('Pushbike','A simple, reliable bike.  Cost: 25 Scrap + 12 Bolts.','Buy',function() act('BuyBike') end)
  elseif state.transport=='Pushbike' then card('Motorbike','Unlocked at Industrial yard level.  Cost: 40 Steel + 20 Rubber + 10 Batteries.','Upgrade',function() act('BuyMotorbike') end,T.warn)
  else para('Motorbike owned  ·  use the garage prompt to mount it.',T.good,30) end
 elseif selected=='Refinery' then
  heading('SCRAP REFINERY')
  para('Feed ten units of scrap into the sorting line. The separator recovers usable steel, bolts and copper from mixed wreckage.',nil,44)
  card('Run sorting cycle','Input: 10 Scrap   ·   Output: 5 Steel + 5 Bolts + 3 Copper','Process Scrap',function() act('RefineScrap') end,RGB(224,155,65))
 elseif selected=='Research' then
  heading('RESEARCH & DEVELOPMENT')
  para('Spend processors and copper to develop new manufacturing knowledge and earn research XP.',nil,30)
  card('Research robot systems','Cost: 3 Processors + 10 Copper','Research',function() act('Research') end,RGB(170,130,236))
 elseif selected=='Training' then
  heading('ROBOT TRAINING GYM')
  para('Choose an exercise. Your companion will keep training automatically until you press STOP. Training improvements are saved with your robot.',nil,46)
  local tr=state.training or {Strength=0,Stamina=0,Agility=0}
  para('STRENGTH  '..tostring(tr.Strength or 0)..' / 100     STAMINA  '..tostring(tr.Stamina or 0)..' / 100     AGILITY  '..tostring(tr.Agility or 0)..' / 100',T.accent,30)
  local active=state.trainingMode
  local function trainButton(title,mode,desc,color)
   card(title,desc,active==mode and 'STOP' or 'START',function() act(active==mode and 'StopTraining' or 'StartTraining',active==mode and nil or mode) end,color)
  end
  trainButton('Punch bag','Punch bag','Continuous punching practice • builds strength and damage.',RGB(210,82,82))
  trainButton('Weight training','Weight training','Automatic lifting reps • builds strength and stamina.',RGB(120,160,210))
  trainButton('Agility treadmill','Agility treadmill','Continuous footwork drills • builds agility and stamina.',RGB(90,190,150))
  if active then para('CURRENTLY TRAINING: '..string.upper(active)..'  ·  press STOP to finish.',T.good,28) else para('GYM IDLE  ·  select an exercise to begin.',T.sub,24) end
 elseif selected=='League' then
  heading('ROBOT FIGHT LEAGUE')
  local rank=math.clamp(tonumber(state.leagueRank) or 1,1,5)
  local names={'Rookie Scrapper','Desert Challenger','Cryo Enforcer','Inferno Champion','Grand Shogun'}
  para('Wins: '..tostring(state.leagueWins or 0)..'    Current rank: '..rank..' / 5',T.accent,28)
  para('Challenge the next AI opponent, defeat it in combat, and earn promotion. Opponents become tougher as you climb.',nil,42)
  for i,name in ipairs(names) do
   local status=i<rank and 'DEFEATED' or (i==rank and 'NEXT CHALLENGE' or 'LOCKED')
   card('RANK '..i..'  ·  '..name,status,i==rank and 'CHALLENGE' or nil,i==rank and function() act('ChallengeLeague') end,nil,i>rank)
  end
  if rank>=5 then para('TOP RANK REACHED  ·  GRAND SHOGUN',T.good,28) end
 elseif selected=='Biomes' then
  heading('REGIONAL THREAT & RESOURCES')
  local regions={{'Earthlands','Easy  ·  Level 1  ·  Ashigaru Scrappers','Scrap, bolts, copper, rubber, batteries',RGB(112,190,96)},{'Sandlands','Moderate  ·  Level 2  ·  Desert Ronin','Silicon, heat alloy, power cells',RGB(238,184,92)},
   {'Snowlands','Hard  ·  Level 3  ·  Yuki Guardians','Titanium, cryo circuits, processors',RGB(130,214,240)},{'Firelands','Extreme  ·  Level 4  ·  Oni Shoguns','Plasma cores, rare processors, heat alloy',RGB(255,120,70)}}
  for _,v in ipairs(regions) do card(v[1],v[2]..'\n'..v[3],nil,nil,v[4]) end
 elseif selected=='More' then
  heading('MORE WORKSHOP TOOLS')
  para('The main menu stays simple. Open one of these only when you need it.',nil,38)
  card('Backpack & materials','See what you are carrying and what is stored at your factory.','OPEN',function() selected='Inventory'; refresh() end,T.accent)
  card('Robot assembly','Build additional robot models once you have the parts and an Assembly Line.','OPEN',function() selected='Crafting'; refresh() end,T.accent)
  card('Training gym','Improve your robot’s strength, stamina and agility.','OPEN',function() selected='Training'; refresh() end,T.good)
  card('Fight league','Challenge AI robots and climb the ranks.','OPEN',function() selected='League'; refresh() end,T.warn)
  card('Garage & vehicles','Buy, spawn and store your transport.','OPEN',function() selected='Vehicles'; refresh() end,T.accent)
  card('Regions & resources','See the four world regions and what each contains.','OPEN',function() selected='Biomes'; refresh() end,T.accent)
  card('Refinery','Process scrap into useful factory materials.','OPEN',function() selected='Refinery'; refresh() end,T.accent)
  card('Research lab','Spend processors and copper to unlock technology.','OPEN',function() selected='Research'; refresh() end,T.accent)
 elseif selected=='Admin' then
  heading('OWNER / ADMIN TOOLS')
  if state.isOwner then
   para('Testing controls are private to the experience owner and affect only your character. They reset when you leave.',T.sub,42)
   card('TITAN SAMURAI • OWNER ONLY',state.titanActive and 'Your avatar-based Titan is deployed at double scale with god-tier combat power.' or 'Deploy a double-scale samurai mech built from your Roblox avatar. Owner-only.',state.titanActive and 'RECALL TITAN' or 'SUMMON TITAN',function() act('AdminTitan',not state.titanActive) end,RGB(224,174,70))
   card('Unlimited resources',state.unlimitedSupplies and 'ENABLED • crafting, robot builds, upgrades, vehicles and refinery input are free.' or 'DISABLED • normal material costs apply.',state.unlimitedSupplies and 'TURN OFF' or 'TURN ON',function() act('SetTestResources',not state.unlimitedSupplies) end,state.unlimitedSupplies and T.good or T.accent)
   para('MOVEMENT & COMBAT',T.text,28)
   card('Movement speed','Current: '..tostring(state.adminSpeed or 1)..'× normal speed.','1.5×',function() act('AdminSetSpeed',1.5) end,T.accent)
   card('Fast movement','Set walking speed to 2.5× normal.','2.5×',function() act('AdminSetSpeed',2.5) end,T.accent)
   card('Extreme movement','Set walking speed to 4× normal.','4×',function() act('AdminSetSpeed',4) end,T.warn)
   card('Normal movement','Restore standard walking speed.','RESET SPEED',function() act('AdminSetSpeed',1) end,T.sub)
   card('Combat strength','Current: '..tostring(state.adminStrength or 1)..'× player punch damage.','2×',function() act('AdminSetStrength',2) end,T.accent)
   card('Heavy punches','Set player punch damage to 4×.','4×',function() act('AdminSetStrength',4) end,T.warn)
   card('One-hit testing','Set player punch damage to 8×.','8×',function() act('AdminSetStrength',8) end,T.warn)
   card('Normal strength','Restore normal punch damage.','RESET',function() act('AdminSetStrength',1) end,T.sub)
   card('Flight',state.adminFly and 'ENABLED • WASD steer, Space rises and Left Ctrl descends.' or 'Disabled • fly freely around the map.','FLY ON / OFF',function() act('AdminSetFly',not state.adminFly) end,state.adminFly and T.good or T.accent)
   card('Invisibility',state.adminInvisible and 'ENABLED • your character is hidden from other players.' or 'Disabled • toggle to hide or reveal your character.','HIDE / SHOW',function() act('AdminSetInvisible',not state.adminInvisible) end,state.adminInvisible and T.good or T.accent)
   card('Reset all admin powers','Return resources, movement, strength, flight and visibility to normal.','RESET ALL',function() act('AdminReset') end,T.sub)
   para('Admin powers do not change other players or permanently change your saved character.',T.sub,38)
  else
   para('Admin tools are restricted to the experience owner.',T.sub,30)
  end
 end
end

local function selectTab(name)
 selected=name
 for n,btn in pairs(tabButtons) do
  local on=(n==name); btn.BackgroundColor3=on and T.accentDark or T.card; btn.TextColor3=on and Color3.new(1,1,1) or T.sub
  local bar=btn:FindFirstChild('Bar'); if bar then bar.Visible=on end
 end
 refresh()
end
for i,t in ipairs(tabs) do
 local b=make('TextButton',{Name=t,LayoutOrder=i,Size=UDim2.new(1,0,0,38),BackgroundColor3=T.card,Text='   '..(tabLabels[t] or string.upper(t)),TextColor3=T.sub,Font=FONTB,TextSize=12,TextXAlignment=Enum.TextXAlignment.Left,AutoButtonColor=false,ZIndex=4},nav)
 corner(b,8); make('Frame',{Name='Bar',Size=UDim2.new(0,4,1,-12),Position=UDim2.fromOffset(0,6),BackgroundColor3=T.accent,BorderSizePixel=0,Visible=false,ZIndex=5},b)
 tabButtons[t]=b
 if t=='Admin' then b.Visible=(state~=nil and state.isOwner==true) end
 b.MouseEnter:Connect(function() if selected~=t then tween(b,.1,{BackgroundColor3=T.cardHover}) end end)
 b.MouseLeave:Connect(function() if selected~=t then tween(b,.12,{BackgroundColor3=T.card}) end end)
 b.MouseButton1Click:Connect(function() selectTab(t) end)
end

------------------------------------------------------------------------------------------
-- PAUSE CONTROLLER
-- Opening a menu really stops the game for you:
--  * camera is frozen (Scriptable) so the mouse cannot turn the view
--  * movement controls are disabled and movement keys are swallowed
--  * your character is anchored (locally and by the server), shielded, and enemies ignore you
--  * proximity prompts and clicks cannot reach the world
-- Every restore step is wrapped so one failure can never leave you stuck.
------------------------------------------------------------------------------------------
local paused=false
local saved={}
local function getControls()
 -- Never WaitForChild here: enterPause runs before the menu is shown, so an
 -- unbounded wait can make the B key appear to do nothing on slower clients.
 local scripts=player:FindFirstChild('PlayerScripts')
 local module=scripts and scripts:FindFirstChild('PlayerModule')
 if not module then return nil end
 local ok,result=pcall(function() return require(module):GetControls() end)
 return ok and result or nil
end
local function sinkInput()
 local function sink() return Enum.ContextActionResult.Sink end
 CAS:BindActionAtPriority('RobotScavenger_PauseSink',sink,false,Enum.ContextActionPriority.High.Value+100,
  Enum.KeyCode.W,Enum.KeyCode.A,Enum.KeyCode.S,Enum.KeyCode.D,Enum.KeyCode.Up,Enum.KeyCode.Down,Enum.KeyCode.Left,Enum.KeyCode.Right,
  Enum.KeyCode.Space,Enum.KeyCode.LeftShift,Enum.KeyCode.Thumbstick1,Enum.KeyCode.ButtonA)
end
local function enterPause()
 if paused then return end; paused=true
 local cam=workspace.CurrentCamera
 if cam then
  saved.camType=cam.CameraType; saved.camSubject=cam.CameraSubject; saved.camCF=cam.CFrame; saved.camFocus=cam.Focus
  cam.CameraType=Enum.CameraType.Scriptable; cam.CFrame=saved.camCF
 end
 -- Explicitly release the mouse for menu buttons; the camera stays frozen.
 pcall(function() UIS.MouseBehavior=Enum.MouseBehavior.Default; UIS.MouseIconEnabled=true end)
 saved.controls=getControls(); if saved.controls then pcall(function() saved.controls:Disable() end) end
 pcall(sinkInput)
 saved.prompts=PromptService.Enabled; PromptService.Enabled=false
 local ch=player.Character; saved.root=ch and ch:FindFirstChild('HumanoidRootPart')
 if saved.root then pcall(function() saved.root.AssemblyLinearVelocity=V3(0,0,0); saved.root.AssemblyAngularVelocity=V3(0,0,0); saved.root.Anchored=true end) end
 if SetPaused then SetPaused:FireServer(true) end
 RunService:BindToRenderStep('RobotScavenger_PauseFreeze',Enum.RenderPriority.Camera.Value+20,function()
  local c=workspace.CurrentCamera
  if c and saved.camCF then c.CameraType=Enum.CameraType.Scriptable; c.CFrame=saved.camCF; if saved.camFocus then c.Focus=saved.camFocus end end
 end)
end
local function exitPause()
 if not paused then return end; paused=false
 pcall(function() RunService:UnbindFromRenderStep('RobotScavenger_PauseFreeze') end)
 pcall(function() CAS:UnbindAction('RobotScavenger_PauseSink') end)
 pcall(function() PromptService.Enabled=(saved.prompts~=false) end)
 pcall(function()
  local cam=workspace.CurrentCamera
  if cam then
   cam.CameraType=Enum.CameraType.Custom
   local ch=player.Character; local hum=ch and ch:FindFirstChildOfClass('Humanoid')
   if hum then cam.CameraSubject=hum elseif saved.camSubject and saved.camSubject.Parent then cam.CameraSubject=saved.camSubject end
  end
 end)
 pcall(function() local ch=player.Character; local root=ch and ch:FindFirstChild('HumanoidRootPart'); if root then root.Anchored=false end end)
 if saved.controls then pcall(function() saved.controls:Enable() end) end
 if SetPaused then SetPaused:FireServer(false) end
 -- Keep the pointer available after closing menus; the camera only turns when the player deliberately drags it.
  pcall(function() UIS.MouseBehavior=Enum.MouseBehavior.Default; UIS.MouseIconEnabled=true end)
 saved={}
end

local menuOpen=false
setMenuOpen=function(open)
 if open==menuOpen then return end
 menuOpen=open
 if open then setSprinting(false) end
 if open then
  enterPause()
  panel.Visible=true; modalBlocker.Visible=true; openButton.Visible=false; hud.Visible=false
  panelScale.Scale=.94; tween(panelScale,.18,{Scale=1},Enum.EasingStyle.Back)
 else
  panel.Visible=false; modalBlocker.Visible=false; openButton.Visible=true; hud.Visible=true
  exitPause()
 end
end
local function show()
 setMenuOpen(true)
 if not state then local ok,res=pcall(function() return GetState:InvokeServer() end); if ok then state=res end end
 if tabButtons.Admin then tabButtons.Admin.Visible=(state~=nil and state.isOwner==true) end
 selectTab(selected)
end
local function toggle() if menuOpen then setMenuOpen(false) else show() end end
local driveThrottle,driveSteer=0,0
local function drivingSeat() local ch=player.Character; local hum=ch and ch:FindFirstChildOfClass('Humanoid'); local seat=hum and hum.SeatPart; return seat and seat.Name=='DriveSeat' end
local function sendDrive() if DriveBike then DriveBike:FireServer(driveThrottle,driveSteer) end end
task.spawn(function()
 while true do
  task.wait(.08)
  if drivingSeat() and not menuOpen then
   driveThrottle=(UIS:IsKeyDown(Enum.KeyCode.W) or UIS:IsKeyDown(Enum.KeyCode.Up)) and 1 or ((UIS:IsKeyDown(Enum.KeyCode.S) or UIS:IsKeyDown(Enum.KeyCode.Down)) and -1 or 0)
   driveSteer=(UIS:IsKeyDown(Enum.KeyCode.A) or UIS:IsKeyDown(Enum.KeyCode.Left)) and -1 or ((UIS:IsKeyDown(Enum.KeyCode.D) or UIS:IsKeyDown(Enum.KeyCode.Right)) and 1 or 0)
   sendDrive()
  elseif driveThrottle~=0 or driveSteer~=0 then driveThrottle=0; driveSteer=0; sendDrive() end
 end
end)
UIS.InputBegan:Connect(function(input,processed)
 if menuOpen or not drivingSeat() then return end
 local k=input.KeyCode
 if k==Enum.KeyCode.W or k==Enum.KeyCode.Up then driveThrottle=1 elseif k==Enum.KeyCode.S or k==Enum.KeyCode.Down then driveThrottle=-1 elseif k==Enum.KeyCode.A or k==Enum.KeyCode.Left then driveSteer=-1 elseif k==Enum.KeyCode.D or k==Enum.KeyCode.Right then driveSteer=1 else return end
 sendDrive()
end)
UIS.InputEnded:Connect(function(input)
 local k=input.KeyCode; local changed=false
 if k==Enum.KeyCode.W or k==Enum.KeyCode.Up or k==Enum.KeyCode.S or k==Enum.KeyCode.Down then driveThrottle=0; changed=true end
 if k==Enum.KeyCode.A or k==Enum.KeyCode.Left or k==Enum.KeyCode.D or k==Enum.KeyCode.Right then driveSteer=0; changed=true end
 if changed then sendDrive() end
end)
openButton.MouseButton1Click:Connect(toggle); closeBtn.MouseButton1Click:Connect(function() setMenuOpen(false) end)
if SetPaused then SetPaused.OnClientEvent:Connect(function(on) if on==false and menuOpen then setMenuOpen(false) end end) end
player.CharacterAdded:Connect(function() if menuOpen then setMenuOpen(false) end end)

UIS.InputBegan:Connect(function(input,processed)
 if input.KeyCode==Enum.KeyCode.Escape and menuOpen then setMenuOpen(false); return end
 if processed then return end
 if input.KeyCode==Enum.KeyCode.B then toggle() end
end)
StateChanged.OnClientEvent:Connect(function(s) state=s; if tabButtons.Admin then tabButtons.Admin.Visible=state.isOwner==true end; if applySprint then applySprint() end; if menuOpen then refresh() end end)
OpenGarage.OnClientEvent:Connect(function() selected='Vehicles'; show() end)
OpenStation.OnClientEvent:Connect(function(tab) if tab=='HeadLine' then selected='HeadLine'; show() elseif tabButtons[tab] then selected=tab; show() end end)
Notify.OnClientEvent:Connect(toastMsg)

------------------------------------------------------------------------------------------
-- HUD UPDATE + ARM THEME
------------------------------------------------------------------------------------------
local armThemes={
 default={armor=RGB(86,104,116),trim=RGB(160,176,184),glow=RGB(64,200,230)},
 samurai={armor=RGB(150,34,42),trim=RGB(222,170,70),glow=RGB(255,204,110)},
 earth={armor=RGB(84,120,78),trim=RGB(232,184,64),glow=RGB(120,255,150)},
 sand={armor=RGB(190,146,90),trim=RGB(240,200,120),glow=RGB(255,176,70)},
 snow={armor=RGB(190,208,222),trim=RGB(120,200,232),glow=RGB(130,230,255)},
 fire={armor=RGB(58,50,50),trim=RGB(255,110,48),glow=RGB(255,100,40)},
}
local robotTheme={['Ronin Samurai']='samurai',['Shogun Sentinel']='samurai',['Earth Defender']='earth',['Sand Striker']='sand',['Snow Guardian']='snow',['Fire Destroyer']='fire'}
local applyArmTheme
local lastRobot=nil
local function updateHud()
 if not state then return end
 local level=tonumber(state.baseLevel) or 1
 local robot=tostring(state.activeRobot or 'SCRAPLING')
 local xp=tonumber(state.xp) or 0
 stripTitle.Text='BASE LV '..level..'  ·  '..(robot=='Unbuilt' and 'HEAD NOT INSTALLED' or string.upper(robot))
 xpFill.Size=UDim2.fromScale((xp%100)/100,1); xpText.Text=tostring(xp)..' XP'
 if robot~=lastRobot then lastRobot=robot; if applyArmTheme then applyArmTheme(robotTheme[robot] or 'default') end end
 if tutorialText then
  local brain=tostring(state.brainType or 'Unassigned')
  if state.inExpedition then
   tutorialText.Text='CURRENT OBJECTIVE  •  LOOT THE CITY, THEN OPEN B > EXPEDITION AND EXTRACT. Your carried salvage is at risk.'
  elseif brain=='Unassigned' then
   tutorialText.Text='FIRST JOB  •  Walk out through the front of your factory. Find the bright GREEN FREE STARTER HEAD plate and press E. Your robot is waiting for its first head.'
  else
   tutorialText.Text='NEXT JOB  •  Press B, choose EXPEDITION, then DEPLOY. Search for Scrap, Bolts, Copper and Batteries. Extract before returning to build.'
  end
 end
end
StateChanged.OnClientEvent:Connect(updateHud)

------------------------------------------------------------------------------------------
-- FIRST-PERSON MECHANICAL GAUNTLETS
-- Layered armour forearm, hydraulic pistons, glowing conduits, a palm reactor and fully
-- articulated fingers (three phalanges each plus a two-piece thumb) that curl into a fist.
------------------------------------------------------------------------------------------
local camera=workspace.CurrentCamera
local arms={}      -- static parts: {part,offset,side,role}
local hands={}     -- per side: fingers with chained segments
local dark=RGB(34,40,46); local steelC=RGB(120,132,140)
local roleColor={dark=dark,steel=steelC}
local function newPart(size,shape,role,transparent)
 local p=Instance.new('Part'); p.Size=size; p.Anchored=true; p.CanCollide=false; p.CanQuery=false; p.CanTouch=false; p.CastShadow=false; p.Massless=true
 p.Material=(role=='glow') and Enum.Material.Neon or Enum.Material.Metal; p.TopSurface=Enum.SurfaceType.Smooth; p.BottomSurface=Enum.SurfaceType.Smooth
 if shape then p.Shape=shape end
 p.Transparency=1; p.Parent=camera; return p
end
local function colorFor(role,theme) return theme[role] or roleColor[role] or dark end
local currentTheme=armThemes.default
local function addStatic(side,role,size,offset,cyl)
 local p=newPart(size,cyl and Enum.PartType.Cylinder or nil,role); p.Color=colorFor(role,currentTheme)
 table.insert(arms,{part=p,offset=offset,side=side,role=role,cyl=cyl}); return p
end
local function buildArms()
 for _,a in ipairs(arms) do if a.part then a.part:Destroy() end end
 for _,h in pairs(hands) do for _,f in ipairs(h) do for _,p in ipairs(f.parts) do p.part:Destroy() end end end
 arms={}; hands={}
 for _,side in ipairs({-1,1}) do
  local Z90=ANG(0,PI/2,0) -- orient an X-axis cylinder along Z
  -- sleeve and forearm armour
  addStatic(side,'dark',V3(1.1,.44,.44),CF(0,0,.55)*Z90,true)
  addStatic(side,'armor',V3(.5,.14,.95),CF(0,.22,.42))
  addStatic(side,'armor',V3(.1,.3,.8),CF(side*.27,.0,.44)); addStatic(side,'armor',V3(.1,.3,.8),CF(-side*.27,.0,.44))
  addStatic(side,'trim',V3(.14,.07,.8),CF(0,.31,.42))
  addStatic(side,'armor',V3(.46,.1,.3),CF(0,.18,-.02),false)
  addStatic(side,'glow',V3(.78,.05,.05),CF(-.14,.27,.5)*Z90,true); addStatic(side,'glow',V3(.78,.05,.05),CF(.14,.27,.5)*Z90,true)
  addStatic(side,'steel',V3(.55,.07,.07),CF(-side*.24,.13,.05)*Z90,true); addStatic(side,'dark',V3(.34,.13,.13),CF(-side*.24,.13,.34)*Z90,true)
  -- cuff
  addStatic(side,'dark',V3(.22,.6,.6),CF(0,0,-.06)*Z90,true); addStatic(side,'glow',V3(.05,.64,.64),CF(0,0,-.2)*Z90,true)
  -- palm
  addStatic(side,'dark',V3(.56,.18,.5),CF(0,-.02,-.42)); addStatic(side,'armor',V3(.48,.07,.4),CF(0,.1,-.4))
  addStatic(side,'glow',V3(.06,.17,.17),CF(0,.14,-.42)*ANG(0,0,PI/2),true); addStatic(side,'trim',V3(.54,.1,.1),CF(0,.06,-.67))
  -- fingers
  local fingers={}
  local lens={{.2,.17,.14},{.24,.2,.16},{.25,.21,.17},{.21,.17,.14}}
  for f=1,4 do
   local fp={base=CF((f-2.5)*.135,-.03,-.7),lens=lens[f],parts={},joints={},curlScale=(f==1) and .95 or 1+(f-2)*.03}
   for seg=1,3 do
    local p=newPart(V3(lens[f][seg],.095,.095),Enum.PartType.Cylinder,'armor'); p.Color=(seg==2) and colorFor('trim',currentTheme) or colorFor('steel',currentTheme)
    table.insert(fp.parts,{part=p,role=(seg==2) and 'trim' or 'steel',len=lens[f][seg]})
    local j=newPart(V3(.115,.115,.115),Enum.PartType.Ball,'dark'); j.Color=dark; table.insert(fp.parts,{part=j,role='dark',joint=true,seg=seg})
   end
   table.insert(fingers,fp)
  end
  -- thumb: two phalanges angled in towards the palm
  local th={base=CF(-side*.3,-.05,-.4)*ANG(0,side*.75,0)*ANG(.15,0,0),lens={.22,.18},parts={},thumb=true,curlScale=.9}
  for seg=1,2 do
   local p=newPart(V3(th.lens[seg],.115,.115),Enum.PartType.Cylinder,'steel'); p.Color=colorFor('steel',currentTheme); table.insert(th.parts,{part=p,role='steel',len=th.lens[seg]})
   local j=newPart(V3(.13,.13,.13),Enum.PartType.Ball,'dark'); j.Color=dark; table.insert(th.parts,{part=j,role='dark',joint=true,seg=seg})
  end
  table.insert(fingers,th)
  hands[side]=fingers
 end
end
applyArmTheme=function(name)
 currentTheme=armThemes[name] or armThemes.default
 for _,a in ipairs(arms) do a.part.Color=colorFor(a.role,currentTheme) end
 for _,h in pairs(hands) do for _,f in ipairs(h) do for _,p in ipairs(f.parts) do if p.role~='dark' then p.part.Color=colorFor(p.role,currentTheme) end end end end
end
buildArms()

local actionUntil=0; local actionKind='idle'; local actionLen=.32; local combo=0; local nextHand=1
-- Sprint: hold Shift on PC or hold the on-screen button on touch devices.
local sprinting=false
local WALK_SPEED=16
local SPRINT_SPEED=25
local sprintButton=make('TextButton',{Name='SprintButton',AnchorPoint=Vector2.new(1,1),Position=UDim2.new(1,-28,1,-118),Size=UDim2.fromOffset(124,54),BackgroundColor3=T.accentDark,Text='SPRINT',TextColor3=T.text,Font=FONTB,TextSize=15,AutoButtonColor=false,Visible=UIS.TouchEnabled},hud)
corner(sprintButton,12); stroke(sprintButton,T.accent,1.5,.15)
applySprint=function()
 local ch=player.Character; local hum=ch and ch:FindFirstChildOfClass('Humanoid')
 local base=WALK_SPEED*(state and tonumber(state.adminSpeed) or 1)
 if hum then hum.WalkSpeed=sprinting and base*(SPRINT_SPEED/WALK_SPEED) or base end
 sprintButton.Text=sprinting and 'SPRINTING' or 'SPRINT'
 sprintButton.BackgroundColor3=sprinting and T.good or T.accentDark
end
setSprinting=function(on) sprinting=(on==true) and not menuOpen; applySprint() end
player.CharacterAdded:Connect(function(ch)
 sprinting=false; local hum=ch:WaitForChild('Humanoid',8)
 if hum then hum.WalkSpeed=WALK_SPEED end
 task.defer(applySprint)
end)
UIS.InputBegan:Connect(function(input,processed)
 if (input.KeyCode==Enum.KeyCode.LeftShift or input.KeyCode==Enum.KeyCode.RightShift) and not processed and not menuOpen then setSprinting(true) end
end)
UIS.InputEnded:Connect(function(input)
 if input.KeyCode==Enum.KeyCode.LeftShift or input.KeyCode==Enum.KeyCode.RightShift then setSprinting(false) end
end)
sprintButton.MouseButton1Down:Connect(function() if not menuOpen then setSprinting(true) end end)
sprintButton.MouseButton1Up:Connect(function() setSprinting(false) end)
sprintButton.MouseLeave:Connect(function() if UIS.TouchEnabled then setSprinting(false) end end)

-- Owner flight controller: WASD steers, Space rises, Left Ctrl descends.
local flightVelocity,flightGyro,flightRoot,flightHumanoid
local function stopFlight()
 if flightVelocity then flightVelocity:Destroy(); flightVelocity=nil end
 if flightGyro then flightGyro:Destroy(); flightGyro=nil end
 if flightHumanoid and flightHumanoid.Parent then flightHumanoid.AutoRotate=true end
 flightRoot=nil; flightHumanoid=nil
end
local function updateFlight()
 local enabled=state and state.isOwner and state.adminFly and not menuOpen
 local ch=player.Character; local root=ch and ch:FindFirstChild('HumanoidRootPart'); local hum=ch and ch:FindFirstChildOfClass('Humanoid')
 if not enabled or not root or not hum then stopFlight(); return end
 if flightRoot~=root then
  stopFlight(); flightRoot=root; flightHumanoid=hum
  flightVelocity=Instance.new('BodyVelocity'); flightVelocity.Name='RSAdminFlightVelocity'; flightVelocity.MaxForce=V3(1e6,1e6,1e6); flightVelocity.P=25000; flightVelocity.Velocity=V3(0,0,0); flightVelocity.Parent=root
  flightGyro=Instance.new('BodyGyro'); flightGyro.Name='RSAdminFlightGyro'; flightGyro.MaxTorque=V3(1e6,1e6,1e6); flightGyro.P=18000; flightGyro.D=900; flightGyro.Parent=root
  hum.AutoRotate=false
 end
 local cam=workspace.CurrentCamera; if not cam then return end
 local direction=V3(0,0,0)
 if UIS:IsKeyDown(Enum.KeyCode.W) then direction+=cam.CFrame.LookVector end
 if UIS:IsKeyDown(Enum.KeyCode.S) then direction-=cam.CFrame.LookVector end
 if UIS:IsKeyDown(Enum.KeyCode.D) then direction+=cam.CFrame.RightVector end
 if UIS:IsKeyDown(Enum.KeyCode.A) then direction-=cam.CFrame.RightVector end
 if UIS:IsKeyDown(Enum.KeyCode.Space) then direction+=V3(0,1,0) end
 if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then direction-=V3(0,1,0) end
 if direction.Magnitude>0 then direction=direction.Unit end
 flightVelocity.Velocity=direction*65; flightGyro.CFrame=cam.CFrame
end
RunService:BindToRenderStep('RSAdminFlight',Enum.RenderPriority.Character.Value+1,updateFlight)
player.CharacterAdded:Connect(function() stopFlight() end)

local function animate(kind) actionKind=kind; actionLen=(kind=='grab') and .5 or .34; actionUntil=os.clock()+actionLen end
PromptService.PromptTriggered:Connect(function(prompt) if prompt.ActionText=='Collect' or prompt.ActionText=='Recover' or prompt.ActionText=='Search' then animate('grab') end end)
UIS.InputBegan:Connect(function(input,processed)
 if processed or menuOpen then return end
 if input.UserInputType==Enum.UserInputType.MouseButton1 then combo=(combo%3)+1; nextHand=3-nextHand; Attack:FireServer(combo); animate(nextHand==1 and 'left' or 'right') end
end)

local walkBlend=0; local sway=V3(0,0,0); local lastLook=nil; local lastVisible=nil
local function smooth(x) return x*x*(3-2*x) end
RunService:BindToRenderStep('RobotScavengerHands',Enum.RenderPriority.Camera.Value+1,function(dt)
 camera=workspace.CurrentCamera; if not camera then return end
 if arms[1] and arms[1].part.Parent~=camera then buildArms(); applyArmTheme(robotTheme[lastRobot or '']  or 'default') end
 local ch=player.Character; local head=ch and ch:FindFirstChild('Head'); local hrp=ch and ch:FindFirstChild('HumanoidRootPart')
 local firstPerson=head and (camera.CFrame.Position-head.Position).Magnitude<2.5
 local visible=(firstPerson and not menuOpen) and true or false
 if visible~=lastVisible then
  lastVisible=visible
  for _,a in ipairs(arms) do a.part.Transparency=visible and 0 or 1 end
  for _,h in pairs(hands) do for _,f in ipairs(h) do for _,p in ipairs(f.parts) do p.part.Transparency=visible and 0 or 1 end end end
 end
 if not visible then return end
 local t=os.clock()
 -- movement bob and camera-turn sway
 local speed=0; if hrp then local v=hrp.AssemblyLinearVelocity; speed=V3(v.X,0,v.Z).Magnitude end
 walkBlend+=(math.clamp(speed/16,0,1.3)-walkBlend)*math.clamp(dt*8,0,1)
 local look=camera.CFrame.LookVector; local swayTarget=V3(0,0,0)
 if lastLook then local d=look-lastLook; local r=camera.CFrame.RightVector; swayTarget=V3(-d:Dot(r)*1.4,-d.Y*1.2,0) end
 lastLook=look; sway=sway:Lerp(swayTarget,math.clamp(dt*9,0,1))
 local ws=t*9
 local bob=V3(math.cos(ws*.5)*.025*walkBlend,-math.abs(math.sin(ws*.5))*.04*walkBlend,0)
 local breathe=V3(0,math.sin(t*1.6)*.008,0)
 local remaining=0; local active=os.clock()<actionUntil
 local p=0; if active then remaining=math.clamp((actionUntil-os.clock())/actionLen,0,1); p=1-remaining end
 local env=math.sin(p*PI)
 local base=camera.CFrame
 for _,side in ipairs({-1,1}) do
  local mine=(actionKind=='left' and side<0) or (actionKind=='right' and side>0)
  local punch=(active and mine) and env or 0
  local grab=(active and actionKind=='grab') and env or 0
  local counter=(active and (actionKind=='left' or actionKind=='right') and not mine) and env or 0
  local idle=CF(side*.64+sway.X*.5+bob.X*side,-.66+sway.Y*.4+bob.Y+breathe.Y,-1.05)
  local pos=idle*CF(-side*.22*punch,.1*punch,-.95*punch-.28*grab+.05*counter)
  local rot=ANG(-.14-.35*punch-.18*grab+.1*counter,-side*.14*punch,side*.16+side*.05*walkBlend*math.sin(ws*.5))
  local handCF=base*pos*rot
  for _,a in ipairs(arms) do if a.side==side then a.part.CFrame=handCF*a.offset end end
  local curlBase=.35+walkBlend*.05
  local curl=math.clamp(curlBase+punch*1.1+grab*.9,0,1.55)
  for _,f in ipairs(hands[side]) do
   local c=curl*f.curlScale
   local T0=handCF*f.base
   if f.thumb then c=c*.7 end
   local cur=T0; local segIndex=0
   for i=1,#f.parts,2 do
    segIndex+=1
    local seg=f.parts[i]; local joint=f.parts[i+1]
    cur=cur*ANG(-c*(segIndex==1 and .7 or 1.0),0,0)
    joint.part.CFrame=cur
    seg.part.CFrame=cur*CF(0,0,-seg.len/2)*ANG(0,PI/2,0)
    cur=cur*CF(0,0,-seg.len)
   end
  end
 end
end)

------------------------------------------------------------------------------------------
-- BOOT
------------------------------------------------------------------------------------------
selectTab('Overview')
task.spawn(function()
 for i=1,15 do
  local ok,res=pcall(function() return GetState:InvokeServer() end)
  if ok and res then state=res; if tabButtons.Admin then tabButtons.Admin.Visible=state.isOwner==true end; updateHud(); if menuOpen then refresh() end; break end
  task.wait(1)
 end
end)
task.delay(12,function() tween(hint,1.5,{TextTransparency=1,TextStrokeTransparency=1}) end)
