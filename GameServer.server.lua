--[[
 ROBOT SCAVENGER  v2.0  —  GameServer (Script, ServerScriptService)
 World generator, robots, enemies, companions, vehicles, saving and the pause system.
 Replace your old GameServer script with this one. Keep ONE server script.
]]
local Players=game:GetService('Players')
local RS=game:GetService('ReplicatedStorage')
local DSS=game:GetService('DataStoreService')
local TweenService=game:GetService('TweenService')
local Debris=game:GetService('Debris')
local Lighting=game:GetService('Lighting')
local World=workspace
local Terrain=workspace.Terrain
local STORE
pcall(function() STORE=DSS:GetDataStore('RobotScavenger_Rebuild_01') end) -- same store as before: progress is kept
-- Owner-only resource testing; this switch is session-only and never saved.
-- Explicit account fallback ensures the creator can access tools even if Roblox group-owner lookup fails.
local OWNER_USER_ID
local OWNER_USERNAME='F4R_R4N'
local function isExperienceOwner(plr)
 return plr~=nil and ((OWNER_USER_ID~=nil and plr.UserId==OWNER_USER_ID) or string.lower(plr.Name)==string.lower(OWNER_USERNAME))
end
if game.CreatorType==Enum.CreatorType.User then OWNER_USER_ID=game.CreatorId
elseif game.CreatorType==Enum.CreatorType.Group then
 local ok,info=pcall(function() return game:GetService('GroupService'):GetGroupInfoAsync(game.CreatorId) end)
 if ok and info and info.Owner then OWNER_USER_ID=tonumber(info.Owner.Id or info.Owner.UserId) end
end

-- Hold spawning until the world exists so nobody falls into an unfinished map.
Players.CharacterAutoLoads=false

------------------------------------------------------------------------------------------
-- SHORT HELPERS
------------------------------------------------------------------------------------------
local V3,CF,RGB,ANG=Vector3.new,CFrame.new,Color3.fromRGB,CFrame.Angles
local PI,RAD=math.pi,math.rad
local MAT=Enum.Material
local rng=Random.new(20261218) -- fixed seed: the city is identical every server start
local function RI(a,b) return rng:NextInteger(a,b) end
local function RF(a,b) return a+(b-a)*rng:NextNumber() end
local function pick(t) return t[rng:NextInteger(1,#t)] end

local BUILDING=true   -- true while the world is generated (lets us yield now and then)
local built=0
local function folder(parent,name)
 local f=parent:FindFirstChild(name) or Instance.new('Folder'); f.Name=name; f.Parent=parent; return f
end
local function part(parent,name,size,cf,color,material,anchored)
 if typeof(cf)=='Vector3' then cf=CF(cf) end
 local p=Instance.new('Part'); p.Name=name; p.Size=size; p.CFrame=cf; p.Color=color
 p.Material=material or MAT.Metal; p.Anchored=anchored~=false
 p.TopSurface=Enum.SurfaceType.Smooth; p.BottomSurface=Enum.SurfaceType.Smooth
 p.Parent=parent
 if BUILDING then built+=1; if built%400==0 then task.wait() end end
 return p
end
local function deco(parent,name,size,cf,color,material) -- no collision, no shadow
 local p=part(parent,name,size,cf,color,material); p.CanCollide=false; p.CastShadow=false; return p
end
local function cylX(parent,name,len,dia,cf,color,mat)  -- axis along local X
 local p=part(parent,name,V3(len,dia,dia),cf,color,mat); p.Shape=Enum.PartType.Cylinder; return p
end
local function cylY(parent,name,h,dia,cf,color,mat)    -- upright cylinder
 local p=part(parent,name,V3(h,dia,dia),cf*ANG(0,0,PI/2),color,mat); p.Shape=Enum.PartType.Cylinder; return p
end
local function cylZ(parent,name,len,dia,cf,color,mat)  -- axis along local Z
 local p=part(parent,name,V3(len,dia,dia),cf*ANG(0,PI/2,0),color,mat); p.Shape=Enum.PartType.Cylinder; return p
end
local function ball(parent,name,dia,cf,color,mat)
 local p=part(parent,name,V3(dia,dia,dia),cf,color,mat); p.Shape=Enum.PartType.Ball; return p
end
local function glow(p,color,brightness,range)
 local l=Instance.new('PointLight'); l.Color=color; l.Brightness=brightness or 1; l.Range=range or 20; l.Shadows=false; l.Parent=p; return l
end
local function label(parent,face,text,color,font)
 local sg=Instance.new('SurfaceGui'); sg.Face=face; sg.SizingMode=Enum.SurfaceGuiSizingMode.PixelsPerStud; sg.PixelsPerStud=40; sg.LightInfluence=0; sg.Parent=parent
 local t=Instance.new('TextLabel'); t.Size=UDim2.fromScale(1,1); t.BackgroundTransparency=1; t.Text=text; t.TextColor3=color
 t.Font=font or Enum.Font.GothamBold; t.TextScaled=true; t.Parent=sg
 local pad=Instance.new('UIPadding'); pad.PaddingTop=UDim.new(.12,0); pad.PaddingBottom=UDim.new(.12,0); pad.PaddingLeft=UDim.new(.04,0); pad.PaddingRight=UDim.new(.04,0); pad.Parent=t
 return t
end

-- One unified palette so every asset in the game belongs to the same world.
local PAL={
 steel=RGB(74,84,92), darkSteel=RGB(40,46,51), lightSteel=RGB(150,162,170), rust=RGB(118,84,62), hazard=RGB(232,178,44),
 cyan=RGB(103,151,151), crimson=RGB(132,66,58), gold=RGB(178,145,86), ink=RGB(24,28,32), bone=RGB(214,206,190),
 concrete=RGB(142,140,132), road=RGB(54,56,59), brick=RGB(136,84,68), glass=RGB(34,54,66),
}

------------------------------------------------------------------------------------------
-- REMOTES
------------------------------------------------------------------------------------------
local rem=folder(RS,'Remotes')
local function remote(class,name) local r=rem:FindFirstChild(name) or Instance.new(class); r.Name=name; r.Parent=rem; return r end
local GetState=remote('RemoteFunction','GetState'); local Action=remote('RemoteFunction','Action')
local StateChanged=remote('RemoteEvent','StateChanged'); local Notify=remote('RemoteEvent','Notify'); local Attack=remote('RemoteEvent','Attack')
local OpenGarage=remote('RemoteEvent','OpenGarage'); local OpenStation=remote('RemoteEvent','OpenStation')
local SetPaused=remote('RemoteEvent','SetPaused') -- NEW: menu pause (client -> server), forced close (server -> client)
local DriveBike=remote('RemoteEvent','DriveBike')

-- Wipe the previous generated world (and the default baseplate, which would fight with the new ground).
local old=World:FindFirstChild('RobotScavengerWorld'); if old then old:Destroy() end
do local bp=World:FindFirstChild('Baseplate'); if bp and bp:IsA('BasePart') then bp:Destroy() end end
local map=folder(World,'RobotScavengerWorld')
local lootFolder=folder(map,'Loot'); local enemyFolder=folder(map,'Enemies'); local baseFolder=folder(map,'PlayerBases')
local companionFolder=folder(map,'Companions'); local vehicleFolder=folder(map,'PlayerVehicles'); local cityFolder=folder(map,'CityDistricts')
local propFolder=folder(map,'Props'); local biomeFolder=folder(map,'Regions')

local playerData={}
local carryCapacity
local send
local pack

------------------------------------------------------------------------------------------
-- LIGHTING / ATMOSPHERE  (warm late-afternoon, readable and cinematic)
------------------------------------------------------------------------------------------
do
 for _,c in ipairs(Lighting:GetChildren()) do if string.sub(c.Name,1,3)=='RS_' then c:Destroy() end end
 Lighting.ClockTime=16.9; Lighting.Brightness=2.0; Lighting.GeographicLatitude=38
 Lighting.Ambient=RGB(96,100,112); Lighting.OutdoorAmbient=RGB(126,128,140)
 Lighting.ColorShift_Top=RGB(255,222,184); Lighting.ColorShift_Bottom=RGB(0,0,0)
 Lighting.EnvironmentDiffuseScale=.55; Lighting.EnvironmentSpecularScale=.45; Lighting.ExposureCompensation=.1
 Lighting.FogStart=900; Lighting.FogEnd=4200; Lighting.FogColor=RGB(196,184,176)
 local atm=Instance.new('Atmosphere'); atm.Name='RS_Atmosphere'; atm.Density=.3; atm.Offset=.22; atm.Color=RGB(206,192,182); atm.Decay=RGB(124,108,120); atm.Glare=.3; atm.Haze=1.3; atm.Parent=Lighting
 local bloom=Instance.new('BloomEffect'); bloom.Name='RS_Bloom'; bloom.Intensity=.12; bloom.Size=18; bloom.Threshold=1.2; bloom.Parent=Lighting
 local cc=Instance.new('ColorCorrectionEffect'); cc.Name='RS_Color'; cc.Saturation=-.08; cc.Contrast=.06; cc.Brightness=0; cc.TintColor=RGB(255,247,238); cc.Parent=Lighting
 local rays=Instance.new('SunRaysEffect'); rays.Name='RS_Rays'; rays.Intensity=.1; rays.Spread=.8; rays.Parent=Lighting
end

------------------------------------------------------------------------------------------
-- WORLD DATA
------------------------------------------------------------------------------------------
local biomeInfo={
 Earth={key='earth',center=V3(0,0,-1000),radius=360,level=1,materials={'Scrap','Bolts','Copper','Rubber','Battery'},desc='Overgrown outskirts and abandoned farms'},
 Sand ={key='sand', center=V3(1000,0,0), radius=360,level=2,materials={'Scrap','Copper','Silicon','Heat Alloy','Power Cell'},desc='Dunes, wrecks and buried facilities'},
 Snow ={key='snow', center=V3(0,0,1000), radius=360,level=3,materials={'Steel','Titanium','Cryo Circuit','Processor','Battery'},desc='Frozen research district and power plants'},
 Fire ={key='fire', center=V3(-1000,0,0),radius=360,level=4,materials={'Steel','Heat Alloy','Plasma Core','Rare Processor','Titanium'},desc='Volcanic foundries and molten industrial ruins'}
}
local biomeNames={'Earth','Sand','Snow','Fire'}
local biomeTerrain={
 Earth={base=MAT.Grass,alt=MAT.LeafyGrass,patch=MAT.Mud},
 Sand ={base=MAT.Sand,alt=MAT.Sandstone,patch=MAT.Salt},
 Snow ={base=MAT.Snow,alt=MAT.Glacier,patch=MAT.Ice},
 Fire ={base=MAT.Basalt,alt=MAT.Slate,patch=MAT.CrackedLava},
}
local palettes={
 Earth={ground=RGB(112,126,96),accent=RGB(128,164,104),metal=RGB(92,100,88)},
 Sand ={ground=RGB(158,142,116),accent=RGB(204,164,100),metal=RGB(104,94,78)},
 Snow ={ground=RGB(164,176,186),accent=RGB(132,190,214),metal=RGB(100,112,122)},
 Fire ={ground=RGB(104,88,82),accent=RGB(206,112,76),metal=RGB(100,86,80)},
}
-- Facilities face the city. frontDir is the world direction the entrance looks along.
local facilitySpecs={
 Earth={name='Earth Farm Depot',    center=V3(0,0,-1120),  size=V3(110,48,85), yaw=0,       color=RGB(96,110,80),  sign='FARM DEPOT'},
 Sand ={name='Sand Buried Refinery',center=V3(1120,0,0),   size=V3(120,62,90), yaw=-PI/2,   color=RGB(146,106,70), sign='BURIED REFINERY'},
 Snow ={name='Snow Research Station',center=V3(0,0,1120),  size=V3(125,72,95), yaw=PI,      color=RGB(112,142,160),sign='CRYO RESEARCH'},
 Fire ={name='Fire Foundry',        center=V3(-1120,0,0),  size=V3(135,85,105),yaw=PI/2,    color=RGB(96,62,54),   sign='THE FOUNDRY'},
}

local LOT=.6        -- sidewalk / lot slab height above the road surface
local FH=12         -- storey height
local ROADS={-300,-180,-60,60,180,300}
local BLOCKS={-240,-120,0,120,240}

local rayParams=RaycastParams.new(); rayParams.FilterType=Enum.RaycastFilterType.Include; rayParams.FilterDescendantsInstances={Terrain}
local function groundY(x,z)
 local r=workspace:Raycast(V3(x,400,z),V3(0,-800,0),rayParams)
 return r and r.Position.Y or 0
end

------------------------------------------------------------------------------------------
-- TERRAIN: one continuous voxel ground. No stacked slabs, so nothing can z-fight or jitter.
------------------------------------------------------------------------------------------
local function farFromFacilities(x,z,margin)
 for _,f in pairs(facilitySpecs) do if (V3(x,0,z)-f.center).Magnitude<(margin or 150) then return false end end
 return true
end
local function awayFromRoads(x,z) return math.abs(x)>75 and math.abs(z)>75 end

local function buildTerrain()
 pcall(function()
  local colors={[MAT.Grass]=RGB(92,126,72),[MAT.LeafyGrass]=RGB(72,114,60),[MAT.Sand]=RGB(208,176,116),[MAT.Sandstone]=RGB(190,140,90),[MAT.Salt]=RGB(226,220,206),
   [MAT.Snow]=RGB(228,236,242),[MAT.Glacier]=RGB(176,214,232),[MAT.Ice]=RGB(150,200,226),[MAT.Basalt]=RGB(52,46,48),[MAT.Slate]=RGB(74,78,86),
   [MAT.CrackedLava]=RGB(255,92,34),[MAT.Rock]=RGB(112,108,102),[MAT.Ground]=RGB(112,96,76),[MAT.Mud]=RGB(86,68,54),[MAT.Asphalt]=RGB(58,60,63),
   [MAT.Pavement]=RGB(152,150,142),[MAT.Concrete]=RGB(142,140,132)}
  for mat,col in pairs(colors) do Terrain:SetMaterialColor(mat,col) end
 end)
 pcall(function() Terrain.Decoration=true end)
 -- Base ground: top surface exactly y=0, tiled so no single call is enormous.
 local tile=575
 for ix=0,3 do for iz=0,3 do
  Terrain:FillBlock(CF(-862.5+ix*tile,-8,-862.5+iz*tile),V3(tile,16,tile),MAT.Grass)
 end end
 -- Biome ground: a soft ring of dirt first, then the biome surface on top, then patches.
 for _,name in ipairs(biomeNames) do
  local b=biomeInfo[name]; local tt=biomeTerrain[name]; local c=b.center
  Terrain:FillCylinder(CF(c.X,-4,c.Z),8,402,MAT.Ground)
  Terrain:FillCylinder(CF(c.X,-4,c.Z),8,372,tt.base)
  for i=1,26 do -- flush patches (no height: cannot fight with anything)
   local a=rng:NextNumber()*PI*2; local r=math.sqrt(rng:NextNumber())*320
   local px,pz=c.X+math.cos(a)*r,c.Z+math.sin(a)*r
   if awayFromRoads(px,pz) and farFromFacilities(px,pz,130) then
    local kind=(i%3==0) and tt.patch or tt.alt
    Terrain:FillCylinder(CF(px,-4,pz),8,RF(18,58),kind)
   end
  end
  task.wait()
 end
 -- City: one asphalt plate. Roads are simply the gaps between the raised block slabs.
 Terrain:FillBlock(CF(0,-4,0),V3(644,8,644),MAT.Asphalt)
 -- Access roads from the city to each facility, paved plazas in front of them.
 for _,name in ipairs(biomeNames) do
  local f=facilitySpecs[name]; local dir=V3(math.sin(f.yaw),0,math.cos(f.yaw)) -- direction the entrance looks along
  local depth=f.size.Z
  local dist=f.center.Magnitude-depth/2           -- distance from origin to the facility front
  local len=dist-322
  local outward=V3(-dir.X,0,-dir.Z)                -- from the city out towards the facility
  local mc=outward*(322+len/2)
  local sx,sz=(math.abs(outward.X)>.5) and len or 40,(math.abs(outward.Z)>.5) and len or 40
  Terrain:FillBlock(CF(mc.X,-4,mc.Z),V3(sx,8,sz),MAT.Asphalt)
  local apron=outward*(dist+16)
  local ax,az=(math.abs(outward.X)>.5) and 40 or (f.size.X+36),(math.abs(outward.Z)>.5) and 40 or (f.size.X+36)
  Terrain:FillBlock(CF(apron.X,-4,apron.Z),V3(ax,8,az),MAT.Pavement)
 end
 -- Parks: leafy grass blocks on the four avenues with a paved promenade through each.
 for _,bx in ipairs(BLOCKS) do for _,bz in ipairs(BLOCKS) do
  if (bx==0)~=(bz==0) then
   Terrain:FillBlock(CF(bx,-4,bz),V3(90,8,90),MAT.LeafyGrass)
   local alongZ=(bx==0)
   Terrain:FillBlock(CF(bx,-4,bz),V3(alongZ and 14 or 90,8,alongZ and 90 or 14),MAT.Pavement)
   if math.abs(bx)+math.abs(bz)==120 then Terrain:FillCylinder(CF(bx,-4,bz),8,24,MAT.Pavement) end
  end
 end end
 -- Rolling hills inside the outer biome bands (never on roads or around facilities).
 for _,name in ipairs(biomeNames) do
  local b=biomeInfo[name]; local tt=biomeTerrain[name]; local c=b.center
  local count=(name=='Sand') and 26 or 16
  for i=1,count do
   local a=rng:NextNumber()*PI*2; local r=RF(120,340)
   local hx,hz=c.X+math.cos(a)*r,c.Z+math.sin(a)*r
   if awayFromRoads(hx,hz) and farFromFacilities(hx,hz,170) then
    local rad=(name=='Sand') and RF(26,64) or RF(18,44)
    local mat=(name=='Sand' and tt.base) or ((i%4==0) and MAT.Rock or tt.base)
    Terrain:FillBall(V3(hx,-rad*.62,hz),rad,mat)
    if name=='Snow' and i%2==0 then Terrain:FillBall(V3(hx,-rad*.5,hz),rad*.7,MAT.Snow) end
   end
  end
  task.wait()
 end
 -- The wilds between the regions: gentle hills and rocky outcrops so the map has shape everywhere.
 for i=1,70 do
  local sx=(rng:NextNumber()<.5) and -1 or 1; local sz=(rng:NextNumber()<.5) and -1 or 1
  local hx,hz=sx*RF(400,1040),sz*RF(400,1040)
  local rad=RF(24,70)
  Terrain:FillBall(V3(hx,-rad*.6,hz),rad,(i%5==0) and MAT.Rock or ((i%2==0) and MAT.LeafyGrass or MAT.Grass))
  if i%10==0 then task.wait() end
 end
 -- Distant mountain ring that frames the world.
 local ring=1500
 for i=0,43 do
  local t=i/44; local side=math.floor(t*4); local u=(t*4)%1
  local px,pz
  if side==0 then px,pz=-ring+u*2*ring,-ring elseif side==1 then px,pz=ring,-ring+u*2*ring elseif side==2 then px,pz=ring-u*2*ring,ring else px,pz=-ring,ring-u*2*ring end
  local rad=RF(95,150)
  Terrain:FillBall(V3(px,-rad*.35,pz),rad,(i%3==0) and MAT.Slate or MAT.Rock)
  Terrain:FillBall(V3(px,rad*.15,pz),rad*.62,(i%2==0) and MAT.Snow or MAT.Rock)
  if i%5==0 then task.wait() end
 end
end

local okTerrain=pcall(buildTerrain)
if not okTerrain then
 warn('Terrain generation failed; using a plain fallback ground.')
 part(map,'FallbackGround',V3(2300,12,2300),CF(0,-6,0),RGB(92,110,76),MAT.Grass)
end
-- Safety net far below the surface (never visible, never touched while terrain exists).
local safety=part(map,'SafetyFloor',V3(2400,4,2400),CF(0,-40,0),RGB(40,40,40),MAT.Concrete); safety.Transparency=1
-- Invisible world walls.
for _,w in ipairs({{V3(0,150,-1160),V3(2400,300,8)},{V3(0,150,1160),V3(2400,300,8)},{V3(-1160,150,0),V3(8,300,2400)},{V3(1160,150,0),V3(8,300,2400)}}) do
 local wall=part(map,'WorldBoundary',w[2],CF(w[1]),RGB(0,0,0),MAT.SmoothPlastic); wall.Transparency=1; wall.CastShadow=false
end
------------------------------------------------------------------------------------------
-- PROP LIBRARY  (everything shares PAL colours and real-world-ish proportions)
------------------------------------------------------------------------------------------
local Prop={}
local lampCounter=0

function Prop.streetLight(parent,cf,signal)
 local pole=cylY(parent,'LampPole',20,.8,cf*CF(0,10.4,0),PAL.darkSteel,MAT.Metal)
 cylY(parent,'LampBase',.8,1.9,cf*CF(0,.4,0),PAL.steel,MAT.Metal)
 part(parent,'LampArm',V3(6.4,.4,.4),cf*CF(3,20.4,0),PAL.darkSteel,MAT.Metal)
 part(parent,'LampHead',V3(3.2,.5,1.5),cf*CF(5.6,20.1,0),PAL.darkSteel,MAT.Metal)
 local lamp=part(parent,'LampGlow',V3(2.6,.16,1.1),cf*CF(5.6,19.78,0),RGB(255,226,170),MAT.SmoothPlastic); lamp.CanCollide=false
 lampCounter+=1; if lampCounter%3==1 then glow(lamp,RGB(255,214,160),.9,34) end
 if signal then
  part(parent,'SignalArm',V3(.35,.35,9),cf*CF(1.6,16.2,4.5),PAL.darkSteel,MAT.Metal)
  local box=part(parent,'SignalBox',V3(1.1,3.2,1.1),cf*CF(1.6,15.4,8.6),PAL.ink,MAT.Metal)
  deco(parent,'SignalRed',V3(.7,.7,.15),cf*CF(1.6,16.4,8.04),RGB(120,30,30),MAT.SmoothPlastic)
  deco(parent,'SignalAmber',V3(.7,.7,.15),cf*CF(1.6,15.4,8.04),RGB(120,90,20),MAT.SmoothPlastic)
  deco(parent,'SignalGreen',V3(.7,.7,.15),cf*CF(1.6,14.4,8.04),RGB(60,220,120),MAT.SmoothPlastic)
 end
 return pole
end

function Prop.tree(parent,pos,s,kind)
 s=s or 1; kind=kind or 'oak'; local x,y,z=pos.X,pos.Y,pos.Z
 if kind=='oak' then
  local th=7*s
  cylY(parent,'TreeTrunk',th,1.5*s,CF(x,y+th/2,z),RGB(88,66,46),MAT.Wood)
  local greens={RGB(70,110,56),RGB(84,126,62),RGB(62,100,52),RGB(96,134,64)}
  local top=y+th
  for i,o in ipairs({{0,3.5,0,10},{3,1.8,1.5,7.5},{-2.8,2.2,-1.8,7},{1.2,5.6,-1,6}}) do
   local b=ball(parent,'TreeCanopy',o[4]*s,CF(x+o[1]*s,top+o[2]*s,z+o[3]*s),greens[(i%#greens)+1],MAT.Grass); b.CanCollide=false
  end
 elseif kind=='pine' or kind=='snowpine' then
  local th=5*s
  cylY(parent,'PineTrunk',th,1.3*s,CF(x,y+th/2,z),RGB(74,56,42),MAT.Wood)
  local snowy=(kind=='snowpine'); local g=snowy and RGB(52,92,76) or RGB(46,90,56)
  for i=0,4 do
   local d=(9-i*1.7)*s; local c=cylY(parent,'PineTier',1.8*s,d,CF(x,y+th+i*2.3*s,z),(snowy and i%2==1) and RGB(236,242,246) or g,(snowy and i%2==1) and MAT.Snow or MAT.Grass)
   c.CanCollide=false
  end
 elseif kind=='dead' then
  cylY(parent,'DeadTrunk',9*s,1.4*s,CF(x,y+4.5*s,z),RGB(84,70,60),MAT.Wood)
  local b1=cylX(parent,'DeadBranch',5*s,.7*s,CF(x+2*s,y+7*s,z)*ANG(0,0,RAD(35)),RGB(84,70,60),MAT.Wood); b1.CanCollide=false
  local b2=cylX(parent,'DeadBranch',4*s,.6*s,CF(x-1.6*s,y+6*s,z+.4*s)*ANG(0,RAD(20),RAD(-40)),RGB(84,70,60),MAT.Wood); b2.CanCollide=false
 elseif kind=='cactus' then
  local c=RGB(86,132,84)
  cylY(parent,'Cactus',9*s,2.2*s,CF(x,y+4.5*s,z),c,MAT.Grass)
  local a=cylY(parent,'CactusArm',3.5*s,1.4*s,CF(x+2.2*s,y+5.2*s,z),c,MAT.Grass); a.CanCollide=false
  local a2=cylX(parent,'CactusArmJoin',2.4*s,1.4*s,CF(x+1.1*s,y+3.5*s,z),c,MAT.Grass); a2.CanCollide=false
  local b=cylY(parent,'CactusArm',3*s,1.3*s,CF(x-2*s,y+6.2*s,z),c,MAT.Grass); b.CanCollide=false
  local b2=cylX(parent,'CactusArmJoin',2.2*s,1.3*s,CF(x-1*s,y+4.6*s,z),c,MAT.Grass); b2.CanCollide=false
 end
end

function Prop.bench(parent,cf)
 part(parent,'BenchSeat',V3(5.6,.3,1.7),cf*CF(0,1.7,0),RGB(112,82,54),MAT.Wood)
 part(parent,'BenchBack',V3(5.6,1.4,.3),cf*CF(0,2.9,-.8)*ANG(RAD(-10),0,0),RGB(112,82,54),MAT.Wood)
 for _,sx in ipairs({-2.4,2.4}) do part(parent,'BenchLeg',V3(.3,1.7,1.6),cf*CF(sx,.85,0),PAL.darkSteel,MAT.Metal) end
end
function Prop.hydrant(parent,pos)
 cylY(parent,'Hydrant',2.6,1.1,CF(pos.X,pos.Y+1.3,pos.Z),RGB(176,40,36),MAT.Metal)
 ball(parent,'HydrantCap',1.3,CF(pos.X,pos.Y+2.7,pos.Z),RGB(176,40,36),MAT.Metal)
 local n=cylX(parent,'HydrantNozzle',2,.6,CF(pos.X,pos.Y+1.7,pos.Z),RGB(210,196,170),MAT.Metal); n.CanCollide=false
end
function Prop.bollard(parent,pos)
 cylY(parent,'Bollard',2.4,.8,CF(pos.X,pos.Y+1.2,pos.Z),PAL.darkSteel,MAT.Metal)
 deco(parent,'BollardBand',V3(.82,.3,.82),CF(pos.X,pos.Y+2,pos.Z),PAL.hazard,MAT.SmoothPlastic)
end
function Prop.barrel(parent,pos,color)
 local b=cylY(parent,'Barrel',3.2,2.1,CF(pos.X,pos.Y+1.6,pos.Z),color or RGB(168,62,38),MAT.Metal)
 for _,h in ipairs({.8,2.4}) do local r=cylY(parent,'BarrelRing',.2,2.18,CF(pos.X,pos.Y+h,pos.Z),PAL.darkSteel,MAT.Metal); r.CanCollide=false end
 return b
end
function Prop.crate(parent,cf,size)
 size=size or 4
 part(parent,'Crate',V3(size,size,size),cf*CF(0,size/2,0),RGB(110,82,52),MAT.Wood)
 for _,o in ipairs({-1,1}) do part(parent,'CrateBrace',V3(.35,size+.3,size+.3),cf*CF(o*(size/2-.2),size/2,0),PAL.darkSteel,MAT.Metal) end
end
function Prop.planter(parent,cf)
 part(parent,'Planter',V3(5,1.6,5),cf*CF(0,.8,0),PAL.concrete,MAT.Concrete)
 local sh=ball(parent,'Shrub',4.4,cf*CF(0,2.2,0),RGB(66,108,56),MAT.Grass); sh.CanCollide=false
end
function Prop.busStop(parent,cf)
 part(parent,'ShelterRoof',V3(10,.4,4.4),cf*CF(0,8,0),PAL.darkSteel,MAT.Metal)
 for _,sx in ipairs({-4.8,4.8}) do part(parent,'ShelterPost',V3(.5,8,.6),cf*CF(sx,4,-1.9),PAL.darkSteel,MAT.Metal) end
 local back=part(parent,'ShelterBack',V3(9.6,5.6,.2),cf*CF(0,4.8,-2),PAL.glass,MAT.Glass); back.Transparency=.55
 part(parent,'ShelterBench',V3(6,.3,1.5),cf*CF(0,1.8,-1.2),RGB(112,82,54),MAT.Wood)
 local sg=part(parent,'StopSign',V3(2.4,1.6,.2),cf*CF(5.8,6.6,0),PAL.cyan,MAT.SmoothPlastic)
 cylY(parent,'StopSignPost',7.4,.35,cf*CF(5.8,3.7,0),PAL.darkSteel,MAT.Metal)
 label(sg,Enum.NormalId.Back,'BUS',RGB(20,30,36)); label(sg,Enum.NormalId.Front,'BUS',RGB(20,30,36))
end
function Prop.container(parent,cf,color)
 color=color or pick({RGB(168,66,50),RGB(48,94,128),RGB(196,150,52),RGB(70,110,78),RGB(120,120,118)})
 part(parent,'ShippingContainer',V3(24,8.6,8),cf*CF(0,4.3,0),color,MAT.CorrodedMetal)
 for i=-2,2 do deco(parent,'ContainerRib',V3(.5,8.2,8.3),cf*CF(i*4.6,4.3,0),PAL.darkSteel,MAT.Metal) end
 deco(parent,'ContainerDoor',V3(.4,8,7.4),cf*CF(12.05,4.3,0),PAL.darkSteel,MAT.Metal)
end
function Prop.billboard(parent,cf,text,color)
 cylY(parent,'BoardPost',10,1,cf*CF(-8,5,0),PAL.darkSteel,MAT.Metal); cylY(parent,'BoardPost',10,1,cf*CF(8,5,0),PAL.darkSteel,MAT.Metal)
 local board=part(parent,'Billboard',V3(22,8,.8),cf*CF(0,13,0),PAL.ink,MAT.Metal)
 label(board,Enum.NormalId.Back,text,color or PAL.cyan,Enum.Font.GothamBlack); label(board,Enum.NormalId.Front,text,color or PAL.cyan,Enum.Font.GothamBlack)
 local tube=deco(parent,'BillboardNeon',V3(22.6,.3,1),cf*CF(0,17.3,0),color or PAL.cyan,MAT.SmoothPlastic)
 glow(tube,color or PAL.cyan,.8,26)
end
function Prop.scrapPile(parent,pos,scale)
 scale=scale or 1; local palette={RGB(96,98,92),RGB(118,86,62),RGB(76,84,90),RGB(130,112,80),RGB(88,70,60)}
 for i=1,RI(7,10) do
  local s=RF(3,7)*scale
  part(parent,'ScrapChunk',V3(s,RF(1.5,4)*scale,s*RF(.6,1.2)),CF(pos.X+RF(-5,5)*scale,pos.Y+RF(.8,3.2)*scale,pos.Z+RF(-5,5)*scale)*ANG(RAD(RF(-14,14)),RAD(RF(0,360)),RAD(RF(-14,14))),pick(palette),MAT.CorrodedMetal)
 end
 local t=cylX(parent,'OldTyre',1.6*scale,4*scale,CF(pos.X+RF(-3,3),pos.Y+2*scale,pos.Z+RF(-3,3))*ANG(RAD(RF(-30,30)),RAD(RF(0,360)),RAD(90)),RGB(28,29,30),MAT.Rubber); t.CanCollide=false
end

-- Cars: used both as decoration and (wrecks) as searchable containers.
local carColors={RGB(150,48,44),RGB(52,86,120),RGB(190,160,70),RGB(80,96,84),RGB(170,170,164),RGB(60,64,70)}
local function buildCar(m,cf,color,wreck)
 local function C(name,size,x,y,z,col,mat) return part(m,name,size,cf*CF(x,y,z),col,mat) end
 local body=C('CarBody',V3(14.4,2,6.4),0,2.4,0,color,wreck and MAT.CorrodedMetal or MAT.Metal)
 if not wreck then C('Hood',V3(4.6,.5,6),4.8,3.65,0,color,MAT.Metal) end
 C('Trunk',V3(3.4,.5,6),-5.2,3.65,0,color,wreck and MAT.CorrodedMetal or MAT.Metal)
 local cab=C('CabinGlass',V3(6.4,2.2,5.6),-.4,4.5,0,PAL.glass,MAT.Glass); cab.Transparency=.4
 C('CabinRoof',V3(6.8,.4,6),-.4,5.8,0,color,wreck and MAT.CorrodedMetal or MAT.Metal)
 for _,p in ipairs({{2.7,-2.7},{2.7,2.7},{-3.5,-2.7},{-3.5,2.7}}) do C('CabinPillar',V3(.5,2.4,.5),p[1],4.6,p[2],PAL.ink,MAT.Metal).CanCollide=false end
 C('FrontBumper',V3(.7,.8,6.8),7.4,1.8,0,PAL.darkSteel,MAT.Metal); C('RearBumper',V3(.7,.8,6.8),-7.4,1.8,0,PAL.darkSteel,MAT.Metal)
 for _,z in ipairs({-2,2}) do
  deco(m,'Headlight',V3(.3,.7,1.2),cf*CF(7.2,2.9,z),wreck and RGB(90,88,80) or RGB(255,236,190),wreck and MAT.Glass or MAT.SmoothPlastic)
  deco(m,'Taillight',V3(.3,.6,1.1),cf*CF(-7.2,3,z),RGB(170,34,34),MAT.SmoothPlastic)
 end
 for _,p in ipairs({{4.6,-3.3},{4.6,3.3},{-4.6,-3.3},{-4.6,3.3}}) do
  local d=wreck and 2.5 or 3
  local w=cylZ(m,'Wheel',1.3,d,cf*CF(p[1],d/2,p[2]),PAL.ink,MAT.Rubber); w.CanCollide=false
  local r=cylZ(m,'Hubcap',1.36,d*.5,cf*CF(p[1],d/2,p[2]),PAL.lightSteel,MAT.Metal); r.CanCollide=false
 end
 return body
end
function Prop.car(parent,cf,color,wreck)
 local m=Instance.new('Model'); m.Name=wreck and 'WreckedCar' or 'ParkedCar'; m.Parent=parent
 buildCar(m,cf,color or pick(carColors),wreck); return m
end

------------------------------------------------------------------------------------------
-- SEARCHABLE CONTAINERS (bins, wrecks, lockers, crates). Each player can strip each one once.
------------------------------------------------------------------------------------------
local function searchable(parent,labelText,cf,kind)
 if typeof(cf)=='Vector3' then cf=CF(cf) end
 local m=Instance.new('Model'); m.Name=labelText; m.Parent=parent; m:SetAttribute('Kind',kind)
 local function C(name,size,x,y,z,col,mat) return part(m,name,size,cf*CF(x,y,z),col,mat) end
 local body; local animate
 if kind=='Bin' then
  local col=pick({RGB(54,94,74),RGB(56,78,110),RGB(96,76,60)})
  body=C('DumpsterBody',V3(6,3.6,3.2),0,2.4,0,col,MAT.Metal)
  for i=-1,1 do deco(m,'DumpsterRib',V3(.3,3.2,.2),cf*CF(i*2,2.4,1.7),PAL.darkSteel,MAT.Metal) end
  for _,p in ipairs({{-2.5,-1.2},{2.5,-1.2},{-2.5,1.2},{2.5,1.2}}) do local w=cylX(m,'DumpsterWheel',.5,1.2,cf*CF(p[1],.6,p[2]),PAL.ink,MAT.Rubber); w.CanCollide=false end
  C('DumpsterRim',V3(6.3,.3,3.5),0,4.35,0,PAL.darkSteel,MAT.Metal)
  local hinge=cf*CF(0,4.5,-1.75)
  local lid=part(m,'DumpsterLid',V3(6.2,.3,3.6),hinge*CF(0,.15,1.8),col,MAT.Metal); lid.CanCollide=false
  local handle=part(m,'LidHandle',V3(2.6,.25,.3),hinge*CF(0,.45,3.5),PAL.lightSteel,MAT.Metal); handle.CanCollide=false
  animate=function()
   local open=hinge*ANG(RAD(-105),0,0)
   TweenService:Create(lid,TweenInfo.new(.4,Enum.EasingStyle.Quad),{CFrame=open*CF(0,.15,1.8)}):Play()
   TweenService:Create(handle,TweenInfo.new(.4,Enum.EasingStyle.Quad),{CFrame=open*CF(0,.45,3.5)}):Play()
  end
 elseif kind=='Car' then
  body=buildCar(m,cf,pick({RGB(96,70,58),RGB(70,74,72),RGB(88,82,60),RGB(100,64,52)}),true)
 elseif kind=='Locker' then
  body=C('LockerCabinet',V3(5.2,8,3),0,4,0,RGB(76,92,102),MAT.Metal)
  local hingeL=cf*CF(-2.4,4,1.55)
  local doorL=part(m,'LockerDoorL',V3(2.3,7.4,.2),hingeL*CF(1.15,0,0),RGB(100,114,118),MAT.DiamondPlate); doorL.CanCollide=false
  deco(m,'LockerDoorR',V3(2.3,7.4,.2),cf*CF(1.25,4,1.6),RGB(100,114,118),MAT.DiamondPlate)
  for _,y in ipairs({6.2,6.7,7.2}) do deco(m,'LockerVent',V3(1.6,.14,.1),cf*CF(-1.2,y,1.72),PAL.ink,MAT.Metal) end
  deco(m,'LockerHandle',V3(.2,1.4,.3),cf*CF(-.2,4,1.82),PAL.gold,MAT.Metal)
  animate=function() TweenService:Create(doorL,TweenInfo.new(.4,Enum.EasingStyle.Quad),{CFrame=hingeL*ANG(0,RAD(-110),0)*CF(1.15,0,0)}):Play() end
 else
  body=C('WoodenCrate',V3(6,3.6,6),0,1.8,0,RGB(108,80,50),MAT.Wood)
  for _,x in ipairs({-2.6,0,2.6}) do deco(m,'CrateBand',V3(.4,3.9,6.3),cf*CF(x,1.8,0),PAL.darkSteel,MAT.Metal) end
  local lid=part(m,'CrateLid',V3(6.2,.4,6.2),cf*CF(0,3.8,0),RGB(124,92,58),MAT.Wood); lid.CanCollide=false
  animate=function() TweenService:Create(lid,TweenInfo.new(.4,Enum.EasingStyle.Quad),{CFrame=cf*CF(2,4.6,0)*ANG(0,0,RAD(-35))}):Play() end
 end
 local pp=Instance.new('ProximityPrompt'); pp.ActionText='Search'; pp.ObjectText=labelText; pp.HoldDuration=1.1; pp.MaxActivationDistance=10; pp.RequiresLineOfSight=false; pp.Parent=body
 local searchedBy={}; local animated=false
 pp.Triggered:Connect(function(plr)
  local d=playerData[plr]; if not d then return end
  if searchedBy[plr.UserId] then Notify:FireClient(plr,'You have already stripped this '..string.lower(labelText)..'.'); return end
  searchedBy[plr.UserId]=true
  if animate and not animated then animated=true; animate() end
  local possible={'Scrap','Bolts','Copper','Rubber','Battery','Steel','Silicon','Processor'}
  local n=math.random(2,4); local found={}
  for i=1,n do local item=possible[math.random(1,#possible)]; local amount=math.random(1,kind=='Car' and 5 or 3); d.materials[item]=(d.materials[item] or 0)+amount; table.insert(found,amount..' '..item) end
  d.xp+=5; Notify:FireClient(plr,'Searched '..labelText..': '..table.concat(found,', ')); send(plr)
 end)
 return m
end
------------------------------------------------------------------------------------------
-- BUILDING GENERATOR
-- Local frame: origin = footprint centre on the ground, +Z = front (entrance), +Y up.
-- Walls never overlap, floors have real stairwell openings, doors fit their openings.
------------------------------------------------------------------------------------------
local Build={}

local function furnish(m,frame,kind,k,fh,X,Z)
 local function P(name,size,x,y,z,col,mat) return part(m,name,size,frame*CF(x,y,z),col,mat) end
 local fy=k*fh+.3
 local bx0,bx1=-X+9,X-9; local mid=(bx0+bx1)/2
 if kind=='Residential' then
  P('BedFrame',V3(6.4,1,10.5),bx0+3.5,fy+.5,-Z+6.2,RGB(70,56,46),MAT.Wood)
  P('Mattress',V3(5.8,.8,9.6),bx0+3.5,fy+1.4,-Z+6.2,RGB(168,160,146),MAT.Fabric)
  P('Headboard',V3(6.4,3,.45),bx0+3.5,fy+2.1,-Z+1,RGB(70,56,46),MAT.Wood)
  P('Wardrobe',V3(5,8,2.8),bx1-2.5,fy+4,-Z+2,RGB(92,70,52),MAT.Wood)
  P('KitchenCounter',V3(8,3,2.8),bx1-4,fy+1.5,Z-13,RGB(82,86,86),MAT.Metal)
  P('StoveTop',V3(3,.25,2.2),bx1-4,fy+3.1,Z-13,PAL.ink,MAT.Metal)
 elseif kind=='Office' or kind=='Civic' then
  for i=0,1 do
   local x=bx0+4+i*10
   P('Desk',V3(7,.4,3.2),x,fy+2.8,-Z+8,RGB(96,78,58),MAT.Wood)
   P('DeskBody',V3(6.6,2.6,2.8),x,fy+1.3,-Z+8,RGB(74,66,58),MAT.Wood)
   deco(m,'Monitor',V3(2.4,1.6,.2),frame*CF(x,fy+4.2,-Z+8.4),PAL.ink,MAT.Metal)
   deco(m,'MonitorScreen',V3(2.1,1.3,.1),frame*CF(x,fy+4.2,-Z+8.28),PAL.cyan,MAT.SmoothPlastic)
   P('OfficeChair',V3(1.8,2.2,1.8),x,fy+1.1,-Z+11,PAL.ink,MAT.Fabric)
  end
  for i=0,2 do P('FilingCabinet',V3(3,6,2.4),bx1-1.6-i*3.2,fy+3,-Z+1.4,RGB(88,100,106),MAT.Metal) end
  P('ReceptionDesk',V3(10,3.4,3),mid,fy+1.7,Z-13,RGB(86,70,56),MAT.Wood)
  P('ReceptionTop',V3(10.4,.4,3.4),mid,fy+3.6,Z-13,PAL.lightSteel,MAT.Metal)
 elseif kind=='Hotel' then
  -- Guest-room layout: bed, luggage area, wardrobe, desk and private wash area.
  P('HotelBedBase',V3(7,.8,9),bx0+4,fy+.7,-Z+7,RGB(86,66,52),MAT.Wood)
  P('HotelMattress',V3(6.6,.7,8.6),bx0+4,fy+1.45,-Z+7,RGB(224,220,208),MAT.Fabric)
  P('HotelHeadboard',V3(7,4,.5),bx0+4,fy+2.5,-Z+2.5,RGB(92,70,56),MAT.Wood)
  P('HotelWardrobe',V3(5,9,3),bx1-2.5,fy+4.5,-Z+2,RGB(92,70,54),MAT.Wood)
  P('HotelDesk',V3(6,2.8,2.8),mid+2,fy+1.4,Z-10,RGB(100,78,58),MAT.Wood)
  P('HotelLuggageBench',V3(4,1.8,2),bx0+4,fy+.9,Z-8,RGB(78,62,52),MAT.Fabric)
  P('HotelBathroomVanity',V3(5,3,2.4),bx1-3,fy+1.5,Z-12,RGB(206,210,204),MAT.Metal)
  P('HotelMirror',V3(3,.1,3),bx1-3,fy+4,Z-13.2,PAL.glass,MAT.Glass)
 elseif kind=='Bank' then
  -- Public banking hall with teller windows and a secure rear vault.
  P('BankCounter',V3(20,3.4,3),mid,fy+1.7,Z-9,RGB(92,78,60),MAT.Wood)
  for i=0,2 do
   local x=mid-6+i*6
   P('TellerScreen',V3(4,.18,2.2),x,fy+4.5,Z-9, PAL.glass,MAT.Glass)
   P('TellerTerminal',V3(2.4,1.6,1.4),x,fy+3.5,Z-7.7,PAL.ink,MAT.Metal)
   P('QueuePost',V3(.35,3,.35),x,fy+1.5,Z-2,PAL.gold,MAT.Metal)
  end
  P('BankVaultFrame',V3(10,10,1.2),mid,fy+5,-Z+2,PAL.darkSteel,MAT.Metal)
  P('BankVaultDoor',V3(8,8,.8),mid,fy+4.5,-Z+2.8,RGB(92,104,110),MAT.Metal)
  cylY(m,'VaultWheel',.5,3,frame*CF(mid,fy+4.5,-Z+2.25),PAL.lightSteel,MAT.Metal)
  P('BankWaitingBench',V3(8,1.8,2),mid,fy+.9,Z+1,RGB(76,82,84),MAT.Fabric)
 elseif kind=='Cafe' then
  -- Cafe/restaurant layout with dining tables, chairs and a working service area.
  for i=0,2 do
   local x=bx0+3+i*6
   P('CafeTable',V3(4.5,2.8,4.5),x,fy+1.4,-Z+8,RGB(112,78,52),MAT.Wood)
   for _,o in ipairs({{-3,0},{3,0},{0,-3},{0,3}}) do
    P('CafeChair',V3(1.6,2,1.6),x+o[1],fy+1,-Z+8+o[2],RGB(74,58,46),MAT.Wood)
   end
  end
  P('CafeServiceCounter',V3(13,3.2,3.2),mid,fy+1.6,Z-11,RGB(92,64,48),MAT.Wood)
  P('CafeEspressoMachine',V3(3.4,2.4,2),mid-3,fy+4,Z-11, PAL.lightSteel,MAT.Metal)
  P('CafeKitchenRange',V3(5,2.8,3),bx1-3,fy+1.4,-Z+3,PAL.darkSteel,MAT.Metal)
  P('CafeMenuBoard',V3(9,4,.25),mid,fy+7,Z-13,RGB(34,40,38),MAT.Slate)
 elseif kind=='Arcade' then
  -- Distinct arcade floor: cabinet rows, racing games, prize counter and seating.
  for i=0,3 do
   local x=bx0+5+i*7
   P('ArcadeCabinet',V3(3.8,6.8,3.2),x,fy+3.4,-Z+7,RGB(38,34,54),MAT.Metal)
   deco(m,'ArcadeScreen',V3(2.7,2.6,.18),frame*CF(x,fy+5.1,-Z+5.34),pick({RGB(255,70,190),PAL.cyan,RGB(255,190,70)}),MAT.SmoothPlastic)
   P('ArcadeControlDeck',V3(3.4,.5,1.2),x,fy+3.1,-Z+5,RGB(70,62,82),MAT.Metal)
   for j=1,2 do ball(m,'ArcadeButton',.28,frame*CF(x-.45+j*.65,fy+3.42,-Z+4.7),PAL.gold,MAT.SmoothPlastic) end
  end
  for i=0,2 do
   local x=bx0+5+i*8
   P('RacingArcade',V3(5,5.8,7),x,fy+2.9,Z-15,RGB(42,54,68),MAT.Metal)
   deco(m,'RacingScreen',V3(3.6,2.2,.2),frame*CF(x,fy+5,Z-18.55),PAL.cyan,MAT.SmoothPlastic)
   P('RacingSeat',V3(3.2,2,3.2),x,fy+1,Z-11,RGB(110,36,48),MAT.Fabric)
  end
  P('PrizeCounter',V3(12,3.2,3.2),mid,fy+1.6,Z-4,RGB(76,54,92),MAT.Metal)
  deco(m,'PrizeDisplay',V3(11,3,.5),frame*CF(mid,fy+4,Z-4),RGB(255,110,210),MAT.SmoothPlastic)
  P('ArcadeSofa',V3(8,2,3),mid,fy+1,Z+1,RGB(70,62,88),MAT.Fabric)
 elseif kind=='Hospital' then
  -- Clinical ward: reception, beds, privacy screens, monitors and medical cabinets.
  P('NursesStation',V3(13,3.2,3.6),mid,fy+1.6,Z-12,RGB(224,230,226),MAT.Metal)
  P('NursesStationTop',V3(13.4,.35,3.9),mid,fy+3.35,Z-12,RGB(90,150,150),MAT.SmoothPlastic)
  for i=0,2 do
   local x=bx0+6+i*8
   P('HospitalBedFrame',V3(4.8,1,8),x,fy+.8,-Z+9,RGB(150,164,166),MAT.Metal)
   P('HospitalMattress',V3(4.5,.55,7.6),x,fy+1.55,-Z+9,RGB(226,232,226),MAT.Fabric)
   P('HospitalPillow',V3(3.4,.45,1.4),x,fy+2,-Z+6.2,RGB(245,246,240),MAT.Fabric)
   P('BedsideCabinet',V3(2.2,3,2.2),x+3.3,fy+1.5,-Z+7,RGB(210,218,214),MAT.Metal)
   P('MedicalPrivacyScreen',V3(.18,6,8),x-3.1,fy+3,-Z+9,RGB(150,190,184),MAT.Fabric).Transparency=.18
   deco(m,'PatientMonitor',V3(2.4,2,.25),frame*CF(x,fy+5.1,-Z+4.6),PAL.cyan,MAT.SmoothPlastic)
  end
  for i=0,3 do
   P('MedicalCabinet',V3(3.2,7,2),bx1-2,fy+3.5,-Z+2+i*5,RGB(218,226,220),MAT.Metal)
   deco(m,'MedicalCabinetCross',V3(.9,2.4,.12),frame*CF(bx1-2,fy+4,-Z+.9+i*5),RGB(190,48,54),MAT.SmoothPlastic)
  end
  P('TriageDesk',V3(8,3,3),mid,fy+1.5,Z-2,RGB(224,230,226),MAT.Metal)
 elseif kind=='Shop' then
  for i=0,2 do
   local z=-Z+5+i*7
   P('ShelfFrame',V3(14,7,1.2),mid,fy+3.5,z,RGB(78,84,86),MAT.Metal)
   for sh=0,2 do
    for g=0,4 do deco(m,'Goods',V3(2,1.6,1.0),frame*CF(mid-5.6+g*2.8,fy+1.2+sh*2.3,z+.5),pick({RGB(196,72,56),RGB(220,176,60),RGB(70,140,180),RGB(110,170,90)}),MAT.SmoothPlastic) end
   end
  end
  P('ServiceCounter',V3(12,3.2,3.2),mid,fy+1.6,Z-11,RGB(70,74,74),MAT.Metal)
  deco(m,'Register',V3(1.8,1.2,1.6),frame*CF(mid+3,fy+3.8,Z-11),PAL.ink,MAT.Metal)
 elseif kind=='Workshop' then
  P('Workbench',V3(10,3.2,3.4),bx0+6,fy+1.6,-Z+2.2,RGB(96,80,60),MAT.Wood)
  P('ToolWall',V3(9,5,.4),bx0+6,fy+5.5,-Z+.4,PAL.darkSteel,MAT.Metal)
  P('CarLiftPad',V3(9,.8,14),mid+2,fy+.4,2,PAL.hazard,MAT.DiamondPlate)
  for _,o in ipairs({{-4,-6},{4,-6},{-4,6},{4,6}}) do P('CarLiftPost',V3(.8,10,.8),mid+2+o[1],fy+5,2+o[2],PAL.steel,MAT.Metal).CanCollide=false end
  for i=0,2 do cylY(m,'TyreStack',1.8,4,frame*CF(bx1-2,fy+.9+i*1.85,Z-14),PAL.ink,MAT.Rubber) end
 else -- Industrial / facility
  for i=0,2 do
   P('StorageRack',V3(16,9,2.4),mid,fy+4.5,-Z+4+i*8,RGB(70,80,92),MAT.Metal)
   for g=0,3 do deco(m,'RackCrate',V3(3.4,2.6,1.8),frame*CF(mid-6+g*4,fy+2.4+(i%2)*3.4,-Z+4+i*8),RGB(120,90,58),MAT.Wood) end
  end
  P('FloorConsole',V3(4,3.6,2),mid,fy+1.8,Z-12,PAL.darkSteel,MAT.Metal)
  deco(m,'ConsoleScreen',V3(3.2,1.6,.15),frame*CF(mid,fy+3.6,Z-12.95),PAL.cyan,MAT.SmoothPlastic)
 end
end

function Build.building(parent,frame,s)
 local m=Instance.new('Model'); m.Name=s.name; m.Parent=parent; m:SetAttribute('DistrictType',s.kind)
 local w,d,floors=s.w,s.d,s.floors
 local fh=s.fh or FH; local H=floors*fh
 local access=math.min(s.access or 1,floors,3)
 local T=2; local DW=s.doorW or 10; local DH=s.doorH or 9.5
 local wall=s.wall; local trim=s.trim or PAL.darkSteel; local wmat=s.wmat or MAT.Concrete
 local function P(name,size,x,y,z,col,mat) return part(m,name,size,frame*CF(x,y,z),col,mat) end
 local function D(name,size,x,y,z,col,mat) local p=P(name,size,x,y,z,col,mat); p.CanCollide=false; p.CastShadow=false; return p end
 local X,Z=w/2-T,d/2-T
 -- shell
 P('RearWall',V3(w-2*T,H,T),0,H/2,-d/2+T/2,wall,wmat)
 P('WestWall',V3(T,H,d),-w/2+T/2,H/2,0,wall,wmat)
 P('EastWall',V3(T,H,d),w/2-T/2,H/2,0,wall,wmat)
 local segW=(w-2*T-DW)/2
 P('FrontWallL',V3(segW,H,T),-(DW/2+segW/2),H/2,d/2-T/2,wall,wmat)
 P('FrontWallR',V3(segW,H,T),(DW/2+segW/2),H/2,d/2-T/2,wall,wmat)
 P('DoorHeader',V3(DW,H-DH,T),0,DH+(H-DH)/2,d/2-T/2,wall,wmat)
 -- ground floor + threshold
 P('FloorSlab',V3(w-2*T,.3,d-2*T),0,.15,0,s.floorColor or RGB(96,92,84),MAT.Concrete)
 P('Threshold',V3(DW,.3,T),0,.15,d/2-T/2,PAL.darkSteel,MAT.Metal)
 -- door leaf, hinged on its left edge, swings inward
 local leafW=DW-.2
 local hinge=frame*CF(-DW/2+.1,(DH-.2)/2+.3,d/2-T/2)
 local closed=hinge*CF(leafW/2,0,0)
 local door=part(m,'EntryDoor',V3(leafW,DH-.3,.6),closed,s.doorColor or RGB(86,62,44),MAT.Wood)
 local hOut=deco(m,'DoorHandle',V3(.3,1.1,.3),closed*CF(leafW/2-1.2,-.4,.5),PAL.gold,MAT.Metal)
 local hIn=deco(m,'DoorHandleInner',V3(.3,1.1,.3),closed*CF(leafW/2-1.2,-.4,-.5),PAL.gold,MAT.Metal)
 local pp=Instance.new('ProximityPrompt'); pp.ActionText='Open'; pp.ObjectText=s.name; pp.HoldDuration=.2; pp.MaxActivationDistance=12; pp.Parent=door
 local opened=false
 pp.Triggered:Connect(function()
  opened=not opened; pp.ActionText=opened and 'Close' or 'Open'
  local target=opened and (hinge*ANG(0,RAD(88),0)*CF(leafW/2,0,0)) or closed
  door.CanCollide=not opened
  local ti=TweenInfo.new(.38,Enum.EasingStyle.Quad,Enum.EasingDirection.Out)
  TweenService:Create(door,ti,{CFrame=target}):Play()
  TweenService:Create(hOut,ti,{CFrame=target*CF(leafW/2-1.2,-.4,.5)}):Play()
  TweenService:Create(hIn,ti,{CFrame=target*CF(leafW/2-1.2,-.4,-.5)}):Play()
 end)
 -- entrance lamp
 local lamp=D('EntranceLamp',V3(2.4,.4,.8),0,DH+.55,d/2+.5,RGB(255,226,170),MAT.SmoothPlastic); glow(lamp,RGB(255,214,160),.8,24)
 -- stairs & floors -----------------------------------------------------------------------
 local steps=math.ceil(fh/1.05); local rise=fh/steps; local run=2.0; local stairLen=steps*run; local sw=6.4
 local function slab(y,x0,x1,z0,z1,name)
  if x1-x0<.1 or z1-z0<.1 then return end
  P(name or 'FloorSlab',V3(x1-x0,.6,z1-z0),(x0+x1)/2,y,(z0+z1)/2,s.floorColor or RGB(100,96,88),MAT.Concrete)
 end
 local canStairs=(Z-2-stairLen>-Z+.5)
 if not canStairs then access=1 end
 local zsFront=Z-2; local zsBack=-Z+2
 for k=1,access-1 do
  local y=k*fh
  local west=((k-1)%2==0)
  if west then
   local hx1=-X+sw+.2; local hz0=zsFront-stairLen; local hz1=zsFront
   slab(y,hx1,X,-Z,Z); slab(y,-X,hx1,-Z,hz0); slab(y,-X,hx1,hz1,Z)
  else
   local hx0=X-sw-.2; local hz0=zsBack; local hz1=zsBack+stairLen
   slab(y,-X,hx0,-Z,Z); slab(y,hx0,X,-Z,hz0); slab(y,hx0,X,hz1,Z)
  end
 end
 for k=0,access-2 do
  local west=(k%2==0); local base=k*fh+.3
  for i=1,steps do
   local h=i*rise
   if west then P('StairStep',V3(sw,h,run),-X+sw/2,base+h/2,zsFront-(i-.5)*run,RGB(112,106,96),MAT.Concrete)
   else P('StairStep',V3(sw,h,run),X-sw/2,base+h/2,zsBack+(i-.5)*run,RGB(112,106,96),MAT.Concrete) end
  end
 end
 if access<floors then slab(access*fh,-X,X,-Z,Z,'CeilingSlab') end
 -- rooms: furniture, lamps, lockers
 for k=0,access-1 do
  furnish(m,frame,s.kind,k,fh,X,Z)
  local lp=D('CeilingLamp',V3(6,.3,1.6),0,k*fh+fh-1.2,0,RGB(255,240,210),MAT.SmoothPlastic); glow(lp,RGB(255,236,200),.7,30)
  searchable(m,s.kind..' storage locker',frame*CF(DW/2+4.8,k*fh+.3,Z-1.7)*ANG(0,PI,0),'Locker')
  searchable(m,s.kind..' interior supply crate',frame*CF(-X+5,k*fh+.3,Z-5)*ANG(0,RAD(90),0),'Crate')
  searchable(m,s.kind..' workshop toolbox',frame*CF(X-5,k*fh+.3,-Z+5)*ANG(0,RAD(-90),0),'Crate')
 end
 -- windows, bands, pilasters ----------------------------------------------------------------
 local bw=s.bay or 9.5; local ww,wh=s.winW or 5.4,5.6
 local nF=math.max(1,math.floor((w-4)/bw)); local nS=math.max(1,math.floor((d-4)/bw))
 local function pane(x,y,z,sx,sz,lit)
  local p=part(m,'Window',V3(sx,wh,sz),frame*CF(x,y,z),lit and RGB(255,214,150) or PAL.glass,lit and MAT.SmoothPlastic or MAT.Glass)
  p.CanCollide=false; p.CastShadow=false; if not lit then p.Transparency=.25 end
 end
 for k=0,floors-1 do
  local y=k*fh+6.6
  for i=0,nF-1 do
   local x=(i-(nF-1)/2)*bw
   if not(k==0 and math.abs(x)<DW/2+ww/2+.8) then pane(x,y,d/2+.2,ww,.3,rng:NextNumber()<(s.lit or .15)) end
   pane(x,y,-d/2-.2,ww,.3,rng:NextNumber()<(s.lit or .15))
  end
  for i=0,nS-1 do
   local z=(i-(nS-1)/2)*bw
   pane(w/2+.2,y,z,.3,ww,rng:NextNumber()<(s.lit or .15)); pane(-w/2-.2,y,z,.3,ww,rng:NextNumber()<(s.lit or .15))
  end
  if k>=1 then
   D('FloorBand',V3(w+.6,.9,.6),0,k*fh+.2,d/2+.15,trim,MAT.Concrete); D('FloorBand',V3(w+.6,.9,.6),0,k*fh+.2,-d/2-.15,trim,MAT.Concrete)
   D('FloorBand',V3(.6,.9,d-.5),w/2+.15,k*fh+.2,0,trim,MAT.Concrete); D('FloorBand',V3(.6,.9,d-.5),-w/2-.15,k*fh+.2,0,trim,MAT.Concrete)
  end
 end
 if s.pilasters then
  for i=0,nF do
   local x=(i-nF/2)*bw
   if math.abs(x)>DW/2+1 then D('Pilaster',V3(1.2,H,.6),x,H/2,d/2+.3,trim,MAT.Concrete) end
   D('Pilaster',V3(1.2,H,.6),x,H/2,-d/2-.3,trim,MAT.Concrete)
  end
 end
 -- roof
 P('RoofCap',V3(w+1.2,1,d+1.2),0,H+.5,0,s.roofColor or RGB(60,62,64),MAT.Concrete)
 local py=H+2
 P('ParapetF',V3(w+1.2,2,.8),0,py,d/2+.2,trim,MAT.Concrete); P('ParapetB',V3(w+1.2,2,.8),0,py,-d/2-.2,trim,MAT.Concrete)
 P('ParapetW',V3(.8,2,d-.4),-w/2-.2,py,0,trim,MAT.Concrete); P('ParapetE',V3(.8,2,d-.4),w/2+.2,py,0,trim,MAT.Concrete)
 local ry=H+1
 local roof=s.roof or 'ac'
 if roof=='ac' or roof=='tank' then
  for i=1,2 do
   local x=RF(-w/4,w/4); local z=RF(-d/4,d/4)
   P('RoofACUnit',V3(5,2.6,4),x,ry+1.3,z,PAL.lightSteel,MAT.Metal)
   cylY(m,'RoofFan',.3,3,frame*CF(x,ry+2.7,z),PAL.ink,MAT.Metal)
  end
  if roof=='tank' then
   for _,o in ipairs({{-1.6,-1.6},{1.6,-1.6},{-1.6,1.6},{1.6,1.6}}) do P('TankLeg',V3(.4,4,.4),w/4+o[1],ry+2,-d/4+o[2],PAL.darkSteel,MAT.Metal) end
   cylY(m,'WaterTank',5,5,frame*CF(w/4,ry+6.5,-d/4),RGB(124,96,70),MAT.Wood)
  end
 elseif roof=='antenna' then
  cylY(m,'AntennaMast',24,.8,frame*CF(0,ry+12,0),PAL.lightSteel,MAT.Metal)
  for _,yy in ipairs({10,18,24}) do cylX(m,'AntennaArm',6,.35,frame*CF(0,ry+yy,0),PAL.lightSteel,MAT.Metal).CanCollide=false end
  local beacon=ball(m,'AntennaBeacon',1.2,frame*CF(0,ry+24.4,0),RGB(255,50,50),MAT.Neon); beacon.CanCollide=false; glow(beacon,RGB(255,60,60),1,40)
  P('RoofACUnit',V3(6,2.6,4),w/4,ry+1.3,d/4,PAL.lightSteel,MAT.Metal)
 elseif roof=='crown' then
  P('CrownTier',V3(w*.62,fh*.8,d*.62),0,ry+fh*.4,0,trim,wmat)
  P('CrownCap',V3(w*.68,1,d*.68),0,ry+fh*.8+.5,0,PAL.gold,MAT.Metal)
  for _,sx in ipairs({-1,1}) do D('CrownWindow',V3(.3,fh*.5,d*.4),sx*(w*.31+.2),ry+fh*.4,0,RGB(255,214,150),MAT.SmoothPlastic) end
 elseif roof=='sign' then
  local b=part(m,'RoofSign',V3(w*.7,6,.8),frame*CF(0,ry+5,d/2-3),PAL.ink,MAT.Metal)
  label(b,Enum.NormalId.Back,s.name,s.signColor or PAL.cyan,Enum.Font.GothamBlack)
  for _,sx in ipairs({-1,1}) do P('RoofSignLeg',V3(.8,5,1.3),sx*w*.3,ry+2.5,d/2-3,PAL.darkSteel,MAT.Metal) end
 end
 -- facade sign above the entrance
 local sgW=math.min(w*.62,32)
 local sign=part(m,'BusinessSign',V3(sgW,2.4,.6),frame*CF(0,DH+1.5+.3,d/2+.5),PAL.ink,MAT.Metal)
 label(sign,Enum.NormalId.Back,s.name,s.signColor or RGB(236,214,160),Enum.Font.GothamBold)
 D('SignNeon',V3(sgW+.4,.2,.9),0,DH+.2+.3-.05,d/2+.55,s.signColor or RGB(236,214,160),MAT.SmoothPlastic)
 return m
end

------------------------------------------------------------------------------------------
-- CITY LAYOUT
------------------------------------------------------------------------------------------
local districts={
 tower={
  {name='MERIDIAN TOWER',kind='Office',wall=RGB(88,104,120),trim=RGB(44,52,60),floors=12,roof='antenna',lit=.32,pilasters=true,signColor=RGB(120,220,255)},
  {name='CROWN HOTEL',kind='Hotel',wall=RGB(160,144,120),trim=RGB(90,74,58),floors=9,roof='crown',lit=.3,pilasters=true,signColor=RGB(255,210,120)},
  {name='UNION BANK',kind='Bank',wall=RGB(176,172,160),trim=RGB(100,98,92),floors=7,roof='ac',lit=.2,pilasters=true,signColor=RGB(236,224,180)},
  {name='SIGNAL TELECOM',kind='Office',wall=RGB(72,80,92),trim=RGB(36,40,48),floors=14,roof='antenna',lit=.28,pilasters=true,signColor=RGB(255,110,110)},
 },
 mixed={
  {name='RAMEN-YA & FLATS',kind='Cafe',wall=RGB(142,86,70),trim=RGB(66,46,40),floors=4,roof='tank',lit=.3,signColor=RGB(255,140,110)},
  {name='HARDWARE & ELECTRICAL',kind='Shop',wall=RGB(94,112,114),trim=RGB(52,62,64),floors=3,roof='ac',lit=.15,signColor=RGB(130,230,230)},
  {name='RESIDENTIAL BLOCK',kind='Residential',wall=RGB(136,116,94),trim=RGB(78,64,52),floors=5,roof='tank',lit=.35,pilasters=true,signColor=RGB(236,214,160)},
  {name='MUNICIPAL SERVICES',kind='Civic',wall=RGB(124,124,112),trim=RGB(74,74,68),floors=3,roof='ac',lit=.12,pilasters=true,signColor=RGB(236,226,190)},
  {name='OFFICE ANNEX',kind='Office',wall=RGB(104,114,122),trim=RGB(58,66,72),floors=6,roof='sign',lit=.25,signColor=RGB(120,220,255)},
  {name='CITY GENERAL HOSPITAL',kind='Hospital',wall=RGB(190,202,198),trim=RGB(92,132,132),floors=5,roof='ac',lit=.32,signColor=RGB(220,70,76)},
  {name='CORNER MARKET',kind='Shop',wall=RGB(134,112,84),trim=RGB(76,62,46),floors=2,roof='ac',lit=.18,signColor=RGB(255,210,110)},
  {name='KATANA & BLADE WORKS',kind='Workshop',wall=RGB(96,60,56),trim=RGB(46,32,32),floors=2,roof='sign',lit=.2,signColor=RGB(255,90,90)},
  {name='NEON ARCADE',kind='Arcade',wall=RGB(70,66,90),trim=RGB(36,34,52),floors=3,roof='sign',lit=.4,signColor=RGB(230,110,255)},
 },
 small={
  {name='MOTOR REPAIRS',kind='Workshop',wall=RGB(94,94,86),trim=RGB(54,54,50),floors=2,roof='ac',lit=.1,signColor=RGB(255,190,70)},
  {name='ROW HOUSES',kind='Residential',wall=RGB(142,98,78),trim=RGB(80,58,48),floors=3,roof='tank',lit=.3,signColor=RGB(236,214,160)},
  {name='CORNER CAFE',kind='Cafe',wall=RGB(126,128,106),trim=RGB(70,72,58),floors=2,roof='ac',lit=.25,signColor=RGB(255,200,140)},
  {name='APARTMENTS',kind='Residential',wall=RGB(122,108,100),trim=RGB(70,60,56),floors=4,roof='tank',lit=.35,signColor=RGB(236,214,160)},
 },
}
local industrialNames={'DOCKSIDE FREIGHT','APEX FABRICATION','IRONWORKS CO.','SALVAGE & SCRAP'}

local function blockFrame(bx,bz)
 local yaw=0
 if math.abs(bx)>math.abs(bz) then yaw=(bx<0) and PI/2 or -PI/2 elseif bz>0 then yaw=PI end
 return CF(bx,LOT,bz)*ANG(0,yaw,0)
end

local function cityBlock(bx,bz)
 local bf=blockFrame(bx,bz)
 for i=1,2 do searchable(propFolder,'Alley refuse bin',bf*CF((i==1 and -1 or 1)*RF(14,30),0,43.4),'Bin') end
 -- one raised slab per block (kerb = slab edge)
 local slab=part(cityFolder,'BlockSlab',V3(160,LOT,160),CF(bx,LOT/2,bz),RGB(148,146,138),MAT.Concrete)
 local ring=math.max(math.abs(bx),math.abs(bz)); local diag=(math.abs(bx)==math.abs(bz))
 if ring==120 then -- downtown tower
  local spec=districts.tower[(((bx>0) and 1 or 0)+((bz>0) and 2 or 0))%4+1]
  local s={}; for k,v in pairs(spec) do s[k]=v end; s.w=54; s.d=54; s.access=2
  Build.building(cityFolder,bf*CF(0,0,-6),s)
  Prop.planter(propFolder,bf*CF(-36,0,38)); Prop.planter(propFolder,bf*CF(36,0,38))
  Prop.bench(propFolder,bf*CF(-14,0,40)*ANG(0,PI,0)); Prop.bench(propFolder,bf*CF(14,0,40)*ANG(0,PI,0))
  Prop.tree(propFolder,bf*V3(-38,0,-38),1,'oak'); Prop.tree(propFolder,bf*V3(38,0,-38),1,'oak')
 elseif diag then -- corners: industrial / residential rows
  if (bx>0)==(bz>0) then
   local n=industrialNames[(((bx>0) and 1 or 0)+((bz>0) and 2 or 0))%4+1]
   Build.building(cityFolder,bf*CF(0,0,-12),{name=n,kind='Industrial',w=72,d=48,floors=1,fh=22,access=1,wall=RGB(104,108,106),trim=RGB(60,62,62),wmat=MAT.Metal,roof='tank',lit=0,doorW=14,doorH=13,signColor=PAL.hazard})
   for i=0,2 do Prop.container(propFolder,bf*CF(-26+i*26,0,28)*ANG(0,(i%2==0) and 0 or PI,0)) end
   Prop.container(propFolder,bf*CF(-26,8.6,28)); Prop.barrel(propFolder,bf*V3(30,0,34),RGB(168,62,38)); Prop.barrel(propFolder,bf*V3(33,0,34),PAL.hazard)
   Prop.crate(propFolder,bf*CF(-34,0,-40),5); Prop.crate(propFolder,bf*CF(-28,0,-40),4)
  else
   for i,p in ipairs({{-21,-21},{21,-21},{-21,21},{21,21}}) do
    local base=districts.small[(i+((bx>0) and 1 or 0))%4+1]; local s={}; for k,v in pairs(base) do s[k]=v end
    s.w=34; s.d=36; s.access=2; if s.floors>3 then s.floors=3 end
    Build.building(cityFolder,bf*CF(p[1],0,p[2]),s)
   end
   Prop.hydrant(propFolder,bf*V3(0,LOT,-1)); Prop.tree(propFolder,bf*V3(0,0,0),.9,'oak')
  end
 else -- mixed-use pair
  local count=#districts.mixed; local a=districts.mixed[((bx+bz)/120%count+count)%count+1]; local b=districts.mixed[((bx*2+bz)/120%count+count+1)%count+1]
  for i,spec in ipairs({a,b}) do
   local s={}; for k,v in pairs(spec) do s[k]=v end
   s.w=38; s.d=52; s.access=2
   Build.building(cityFolder,bf*CF((i==1) and -21 or 21,0,-8),s)
  end
  Prop.busStop(propFolder,bf*CF(0,0,41)*ANG(0,PI,0))
  Prop.tree(propFolder,bf*V3(-30,0,38),.9,'oak'); Prop.tree(propFolder,bf*V3(30,0,38),.9,'oak')
  Prop.bench(propFolder,bf*CF(-14,0,34)*ANG(0,PI,0)); Prop.hydrant(propFolder,bf*V3(14,LOT,36))
 end
end

local function parkBlock(bx,bz)
 local alongZ=(bx==0); local edge=V3(bx,0,bz)
 local plaza=(math.abs(bx)+math.abs(bz)==120)
 for _,s in ipairs({-1,1}) do -- kerb stones
  part(cityFolder,'ParkKerb',V3(alongZ and 1.2 or 90,.5,alongZ and 90 or 1.2),CF(bx+(alongZ and s*44.4 or 0),.25,bz+(alongZ and 0 or s*44.4)),RGB(160,156,146),MAT.Concrete)
 end
 -- trees either side of the promenade, lamps and benches along it
 for t=-36,36,12 do
  if not(plaza and math.abs(t)<28) then
   for _,s in ipairs({-1,1}) do
    local px=alongZ and (bx+s*16) or (bx+t); local pz=alongZ and (bz+t) or (bz+s*16)
    Prop.tree(propFolder,V3(px,0,pz),RF(.9,1.25),'oak')
    if t%24==0 then Prop.bench(propFolder,CF(alongZ and (bx+s*9) or (bx+t),0,alongZ and (bz+t) or (bz+s*9))*ANG(0,alongZ and (s>0 and -PI/2 or PI/2) or (s>0 and PI or 0),0)) end
   end
  end
 end
 for t=-30,30,30 do Prop.streetLight(propFolder,CF(alongZ and bx+8 or bx+t,0,alongZ and bz+t or bz+8)*ANG(0,alongZ and PI or -PI/2,0)) end
 if plaza then -- fountain
  cylY(propFolder,'FountainBasin',1.6,18,CF(bx,.8,bz),RGB(150,148,140),MAT.Concrete)
  local water=cylY(propFolder,'FountainWater',.3,16,CF(bx,1.5,bz),RGB(70,150,190),MAT.Glass); water.Transparency=.35; water.CanCollide=false
  cylY(propFolder,'FountainColumn',6,3,CF(bx,4,bz),RGB(168,164,154),MAT.Concrete)
  cylY(propFolder,'FountainBowl',.8,8,CF(bx,7,bz),RGB(168,164,154),MAT.Concrete)
 end
end

local function streetMarkings()
 local yel,wht=RGB(236,196,70),RGB(232,230,220)
 local function line(name,size,cf,col) deco(cityFolder,name,size,cf,col,MAT.SmoothPlastic) end
 local H=.15
 for i=1,#ROADS do
  local r=ROADS[i]
  for j=1,#ROADS-1 do
   local a,b=ROADS[j]+15,ROADS[j+1]-15; local mid=(a+b)/2; local len=b-a
   -- N-S road at x=r between intersections
   line('RoadCentre',V3(.4,H,len-30),CF(r-.4,H/2,mid),yel); line('RoadCentre',V3(.4,H,len-30),CF(r+.4,H/2,mid),yel)
   for t=a+14,b-14,10 do line('LaneDash',V3(.35,H,5),CF(r-7.5,H/2,t),wht); line('LaneDash',V3(.35,H,5),CF(r+7.5,H/2,t),wht) end
   -- E-W road at z=r
   line('RoadCentre',V3(len-30,H,.4),CF(mid,H/2,r-.4),yel); line('RoadCentre',V3(len-30,H,.4),CF(mid,H/2,r+.4),yel)
   for t=a+14,b-14,10 do line('LaneDash',V3(5,H,.35),CF(t,H/2,r-7.5),wht); line('LaneDash',V3(5,H,.35),CF(t,H/2,r+7.5),wht) end
  end
 end
 -- crosswalks and stop lines on interior intersections
 for _,x in ipairs({-180,-60,60,180}) do for _,z in ipairs({-180,-60,60,180}) do
  for _,s in ipairs({-1,1}) do
   for t=-12,12,4.8 do
    line('Crosswalk',V3(2.2,H,7),CF(x+t,H/2,z+s*20),wht); line('Crosswalk',V3(7,H,2.2),CF(x+s*20,H/2,z+t),wht)
   end
  end
 end end
end

local function cityProps()
 -- street lights (with traffic signals on interior corners) at every block corner
 for _,bx in ipairs(BLOCKS) do for _,bz in ipairs(BLOCKS) do
  for _,sx in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
   local px,pz=bx+sx*43.5,bz+sz*43.5
   local interior=math.abs(px)<260 and math.abs(pz)<260
   -- arm points towards the road along x, signal across the other axis
   local yaw=(sx>0) and 0 or PI
   Prop.streetLight(propFolder,CF(px,LOT,pz)*ANG(0,yaw,0),interior and ((sx*sz)>0))
  end end
 end end
 -- roadside cars: first 18 are lootable wrecks, the rest are decoration
 local spots={}
 for i=1,#ROADS do for j=1,#ROADS-1 do
  local r=ROADS[i]; local mid=(ROADS[j]+ROADS[j+1])/2
  table.insert(spots,{x=r+((j%2==0) and 11 or -11),z=mid+RF(-12,12),alongZ=true})
  table.insert(spots,{x=mid+RF(-12,12),z=r+((j%2==0) and -11 or 11),alongZ=false})
 end end
 local wrecks=0
 for i,sp in ipairs(spots) do
  if i%2==0 then
   local roadY=groundY(sp.x,sp.z)+.04
    local cf=CF(sp.x,roadY,sp.z)*ANG(0,sp.alongZ and PI/2 or 0,0)*ANG(0,RAD(RF(-6,6)),0)
   -- Keep the central scrapyard approach clear of parked cars and wrecks.
   if V3(sp.x,0,sp.z).Magnitude>155 then
    if wrecks<18 then wrecks+=1; searchable(propFolder,'Abandoned car',cf,'Car') else Prop.car(propFolder,cf,nil,i%4==0) end
   end
  end
 end
 for _,bx in ipairs(BLOCKS) do for _,bz in ipairs(BLOCKS) do
  if (bx==0)~=(bz==0) then
   local alongZ=(bx==0); local side=(RI(0,1)==0) and -1 or 1; local along=RF(-26,26)
   local px=alongZ and (bx+side*29) or (bx+along); local pz=alongZ and (bz+along) or (bz+side*29)
   Prop.billboard(propFolder,CF(px,0,pz)*ANG(0,alongZ and PI/2 or 0,0),pick({'RAMEN-YA','NEON ARCADE','SIGNAL TELECOM','CROWN HOTEL','SCRAP & SAVE','KATANA WORKS'}),pick({PAL.cyan,RGB(255,110,150),PAL.gold,RGB(130,255,160)}))
  end
 end end
end

------------------------------------------------------------------------------------------
-- BUILD THE CITY
------------------------------------------------------------------------------------------
for _,bx in ipairs(BLOCKS) do for _,bz in ipairs(BLOCKS) do
 if bx==0 and bz==0 then -- hub handled below
 elseif bx==0 or bz==0 then parkBlock(bx,bz)
 else cityBlock(bx,bz) end
end end
streetMarkings()
cityProps()
-- Outer urban belt: six additional mixed-use blocks extend the city beyond its original 5x5 core.
for _,bx in ipairs({-440,440}) do
 for _,bz in ipairs({-220,0,220}) do
  cityBlock(bx,bz)
  for _,sx in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
   Prop.streetLight(propFolder,CF(bx+sx*76,LOT,bz+sz*76)*ANG(0,sx>0 and 0 or PI,0),true)
  end end
 end
end
------------------------------------------------------------------------------------------
-- CENTRAL SCRAPYARD HUB  (block 0,0)
------------------------------------------------------------------------------------------
local yard=Instance.new('Model'); yard.Name='CentralStarterScrapyard'; yard.Parent=map
part(yard,'YardSlab',V3(210,LOT,210),CF(0,LOT/2,0),RGB(104,100,92),MAT.Concrete)
local Y0=LOT -- yard surface height

-- chain-link fence with four gates
for _,side in ipairs({{0,-96,false},{0,96,false},{-96,0,true},{96,0,true}}) do
 for _,seg in ipairs({-1,1}) do
  local c=seg*54; local len=84
  local px=side[3] and side[1] or c; local pz=side[3] and c or side[2]
  local sx=side[3] and .3 or len; local sz=side[3] and len or .3
  if side[3] then px=side[1] else pz=side[2] end
  part(yard,'FenceRailTop',V3(sx,.4,sz),CF(px,Y0+8,pz),PAL.steel,MAT.Metal)
  part(yard,'FenceRailLow',V3(sx,.4,sz),CF(px,Y0+.6,pz),PAL.steel,MAT.Metal)
  local mesh=part(yard,'FenceMesh',V3(side[3] and .12 or len,7,side[3] and len or .12),CF(px,Y0+4.3,pz),RGB(120,128,132),MAT.DiamondPlate); mesh.Transparency=.62; mesh.CanCollide=true
  for t=-len/2,len/2,8.5 do
   local qx=side[3] and px or px+t; local qz=side[3] and pz+t or pz
   part(yard,'FencePost',V3(.7,8.6,.7),CF(qx,Y0+4.3,qz),PAL.darkSteel,MAT.Metal)
  end
 end
 -- gate posts with hazard caps
 for _,g in ipairs({-1,1}) do
  local gx=side[3] and side[1] or g*10; local gz=side[3] and g*10 or side[2]
  part(yard,'GatePost',V3(1.4,10,1.4),CF(gx,Y0+5,gz),PAL.darkSteel,MAT.Metal)
  deco(yard,'GateStripe',V3(1.8,1.2,1.8),CF(gx,Y0+9,gz),PAL.hazard,MAT.SmoothPlastic)
 end
end

local function station(name,pos,color,tab)
 local m=Instance.new('Model'); m.Name=name; m.Parent=yard
 local x,z=pos.X,pos.Z; local function C(n,size,dx,y,dz,col,mat) return part(m,n,size,CF(x+dx,Y0+y,z+dz),col,mat) end
 C('PadPlate',V3(26,.25,16),0,.125,0,RGB(60,66,70),MAT.DiamondPlate)
 C('IndustrialBench',V3(22,3,10),0,1.75,1,PAL.darkSteel,MAT.Metal)
 C('BenchTop',V3(22.4,.6,10.4),0,3.55,1,PAL.lightSteel,MAT.DiamondPlate)
 for _,lx in ipairs({-9.5,9.5}) do C('BenchLeg',V3(1,1.6,1),lx,.8,5.4,PAL.darkSteel,MAT.Metal) end
 local screen=C('ControlTerminal',V3(6.4,5,.8),0,6.7,-4.6,color,MAT.Metal)
 local g=C('DisplayGlass',V3(5.6,3.8,.12),0,6.8,-5.06,RGB(24,60,70),MAT.Glass); g.CanCollide=false; g.Transparency=.15
 local scr=C('DisplayGlow',V3(5.2,3.4,.1),0,6.8,-5.2,color,MAT.SmoothPlastic); scr.CanCollide=false; scr.Transparency=.55
 C('TerminalStand',V3(1.4,2.6,1.2),0,3.9+0,-4.6,PAL.darkSteel,MAT.Metal)
 glow(screen,color,1.4,20)
 for i,bx in ipairs({-7,7}) do
  C('RobotArmBase',V3(2.4,1,2.4),bx,4.1,-1.6,PAL.darkSteel,MAT.Metal)
  C('RobotArmLower',V3(1,4.6,1),bx,6.6,-1.6,PAL.lightSteel,MAT.Metal)
  local jt=ball(m,'RobotArmJoint',1.8,CF(x+bx,Y0+9,z-1.6),color,MAT.Metal); jt.CanCollide=false
  local up=C('RobotArmUpper',V3(1,4,1),bx+(i==1 and 1.4 or -1.4),10.6,-2.4,PAL.lightSteel,MAT.Metal); up.CFrame=CF(x+bx+(i==1 and 1.4 or -1.4),Y0+10.6,z-2.4)*ANG(RAD(18),0,RAD(i==1 and -26 or 26))
  C('RobotGripper',V3(1.8,.9,1.8),bx+(i==1 and 2.6 or -2.6),12.3,-3.2,color,MAT.Metal)
 end
 local pp=Instance.new('ProximityPrompt'); pp.ActionText='Access'; pp.ObjectText=name; pp.HoldDuration=.15; pp.MaxActivationDistance=16; pp.RequiresLineOfSight=false; pp.Parent=screen
 pp.Triggered:Connect(function(plr) OpenStation:FireClient(plr,tab) end)
end
-- Shared central terminals removed; production stations belong to each player's plot.

-- CentralRobotWorks removed: the ScrapDome now owns the city-centre landmark.

-- BASE GYM: interactive robot training room and fight league board.
do
 local gym=Instance.new('Model'); gym.Name='RobotTrainingGym'; gym.Parent=yard
 local function G(n,size,x,y,z,col,mat) return part(gym,n,size,CF(x-140,Y0+y,z-49),col,mat) end
 G('GymFloor',V3(42,.5,34),0,.25,-61,RGB(48,54,60),MAT.DiamondPlate)
 G('GymBackWall',V3(42,12,1),0,6,-78,RGB(62,70,76),MAT.Metal)
 G('GymLeftWall',V3(1,12,34),-21,6,-61,RGB(62,70,76),MAT.Metal)
 G('GymRightWall',V3(1,12,34),21,6,-61,RGB(62,70,76),MAT.Metal)
 G('GymRoofBeam',V3(42,1,1),0,12,-61,PAL.hazard,MAT.Metal)
 G('GymRoof',V3(42,.8,34),0,12.5,-61,RGB(42,48,54),MAT.Metal)
 G('GymEntrancePostL',V3(1.2,12,1.2),-20,6,-44, PAL.steel,MAT.Metal); G('GymEntrancePostR',V3(1.2,12,1.2),20,6,-44,PAL.steel,MAT.Metal)
 G('GymSign',V3(18,3,.4),0,9.5,-77.3,RGB(35,48,56),MAT.Metal)
 label(gym:FindFirstChild('GymSign'),Enum.NormalId.Back,'ROBOT TRAINING GYM',PAL.cyan,Enum.Font.GothamBlack)
 local sign=G('GymSignGlow',V3(16,2,.15),0,9.5,-77.55,PAL.cyan,MAT.SmoothPlastic); sign.CanCollide=false
 G('PunchBagChain',V3(.25,3,.25),-11,10,-58,PAL.lightSteel,MAT.Metal)
 G('PunchBag',V3(2.8,6,2.8),-11,6.5,-58,RGB(150,42,48),MAT.Fabric)
 G('PunchBagBase',V3(5,.25,5),-11,.5,-58,RGB(82,86,90),MAT.Rubber)
 G('WeightBenchBase',V3(9,1,2.5),0,2,-57,RGB(62,74,82),MAT.Metal)
 G('WeightBenchPad',V3(8,.8,3),0,2.9,-57,RGB(38,76,104),MAT.Fabric)
 G('WeightRack',V3(1,7,1),5,3.5,-57,PAL.lightSteel,MAT.Metal)
 G('WeightBar',V3(13,.35,.35),5,6.8,-57,PAL.lightSteel,MAT.Metal)
 for _,x in ipairs({-1,0,1}) do G('WeightPlate',V3(.65,3,3),5+x*5,6.8,-57,RGB(32,38,44),MAT.Metal) end
 G('TreadmillDeck',V3(8,.7,13),12,1,-62,RGB(48,54,60),MAT.Metal)
 G('TreadmillBelt',V3(7,.15,11),12,1.45,-62,RGB(18,22,26),MAT.Rubber)
 G('TreadmillConsole',V3(7,5,.6),12,4,-55,PAL.darkSteel,MAT.Metal)
 for _,spec in ipairs({{'Punch bag',-11,-58},{'Weight training',0,-57},{'Agility treadmill',12,-62}}) do
  local anchor=G(spec[1]..'PromptAnchor',V3(2,2,2),spec[2],2,spec[3],PAL.cyan,MAT.SmoothPlastic); anchor.Transparency=1; anchor.CanCollide=false
  local prompt=Instance.new('ProximityPrompt'); prompt.ActionText='Train'; prompt.ObjectText=spec[1]; prompt.HoldDuration=.15; prompt.MaxActivationDistance=12; prompt.RequiresLineOfSight=false; prompt.Parent=anchor
  prompt.Triggered:Connect(function(plr) OpenStation:FireClient(plr,'Training') end)
 end
 local board=G('LeagueBoard',V3(12,8,.7),0,5,-75,RGB(35,48,56),MAT.Metal)
 label(board,Enum.NormalId.Back,'ROBOT FIGHT LEAGUE',PAL.gold,Enum.Font.GothamBlack)
 local pp=Instance.new('ProximityPrompt'); pp.ActionText='View ranks'; pp.ObjectText='Robot Fight League'; pp.HoldDuration=.15; pp.MaxActivationDistance=14; pp.RequiresLineOfSight=false; pp.Parent=board
 pp.Triggered:Connect(function(plr) OpenStation:FireClient(plr,'League') end)
end

-- garage
local garage=Instance.new('Model'); garage.Name='ScrapyardGarage'; garage.Parent=yard
do
 local gx,gz=140,-110
 part(garage,'GarageFloor',V3(34,.3,22),CF(gx,Y0+.15,gz),RGB(70,70,66),MAT.Concrete)
 part(garage,'GarageBack',V3(35,16,1.6),CF(gx,Y0+8,gz-11),PAL.steel,MAT.CorrodedMetal)
 part(garage,'GarageLeft',V3(1.6,16,22),CF(gx-17.2,Y0+8,gz),PAL.steel,MAT.CorrodedMetal)
 part(garage,'GarageRight',V3(1.6,16,22),CF(gx+17.2,Y0+8,gz),PAL.steel,MAT.CorrodedMetal)
 part(garage,'GarageRoof',V3(37,1.2,24),CF(gx,Y0+16.6,gz),PAL.darkSteel,MAT.Metal)
 part(garage,'GarageLintel',V3(35,3,1.6),CF(gx,Y0+14.5,gz+11),PAL.steel,MAT.CorrodedMetal)
 for _,sx in ipairs({-1,1}) do deco(garage,'GarageHazard',V3(1.7,13,.3),CF(gx+sx*16.2,Y0+6.5,gz+11.2),PAL.hazard,MAT.SmoothPlastic) end
 local sign=part(garage,'GarageSign',V3(22,3.2,.6),CF(gx,Y0+14.6,gz+11.9),PAL.ink,MAT.Metal)
 label(sign,Enum.NormalId.Back,'SCRAPYARD GARAGE',PAL.hazard,Enum.Font.GothamBlack)
 local neon=deco(garage,'GarageNeon',V3(22.6,.25,.9),CF(gx,Y0+12.8,gz+11.9),PAL.hazard,MAT.SmoothPlastic); glow(neon,PAL.hazard,.8,28)
 for _,x in ipairs({-12,12}) do part(garage,'ToolChest',V3(4,3.4,2),CF(gx+x,Y0+1.7,gz-9.4),RGB(168,56,44),MAT.Metal) end
 part(garage,'PartsShelf',V3(10,7,1.2),CF(gx,Y0+3.5,gz-10.2),PAL.darkSteel,MAT.Metal)
 local ll=deco(garage,'GarageLamp',V3(8,.3,1.6),CF(gx,Y0+14.6-3.2,gz),RGB(255,236,200),MAT.SmoothPlastic); glow(ll,RGB(255,232,196),.9,34)
 local bikePrompt=Instance.new('ProximityPrompt'); bikePrompt.ActionText='Browse transport'; bikePrompt.ObjectText='Scrapyard Garage'; bikePrompt.MaxActivationDistance=16; bikePrompt.RequiresLineOfSight=false; bikePrompt.Parent=sign
 bikePrompt.Triggered:Connect(function(plr) OpenGarage:FireClient(plr) end)
end
-- Paved service path linking the training gym and garage around the outside of the main works hall.
do
 local function pathRun(x1,z1,x2,z2)
  local dx,dz=x2-x1,z2-z1; local len=math.sqrt(dx*dx+dz*dz)
  if len<1 then return end
  local mx,mz=(x1+x2)/2,(z1+z2)/2; local alongX=math.abs(dx)>math.abs(dz)
  local size=alongX and V3(len,.22,7) or V3(7,.22,len)
  part(yard,'GymGaragePath',size,CF(mx,Y0+.12,mz),RGB(112,108,96),MAT.Concrete)
  for _,side in ipairs({-1,1}) do
   local curb=alongX and V3(len,.28,.45) or V3(.45,.28,len)
   local ox,oz=alongX and 0 or side*3.7,alongX and side*3.7 or 0
   part(yard,'PathEdge',curb,CF(mx+ox,Y0+.22,mz+oz),RGB(82,82,74),MAT.Concrete)
  end
 end
 pathRun(-140,-110,-140,-150); pathRun(-140,-150,140,-150); pathRun(140,-150,140,-110)
 for _,p in ipairs({V3(-62,Y0,-27),V3(62,Y0,-20)}) do
  part(yard,'PathMarkerPost',V3(.45,1.3,.45),CF(p.X,Y0+.65,p.Z),RGB(105,98,82),MAT.Metal)
  local cap=deco(yard,'PathMarkerCap',V3(.65,.18,.65),CF(p.X,Y0+1.35,p.Z),RGB(186,158,105),MAT.SmoothPlastic)
  glow(cap,RGB(186,158,105),.18,7)
 end
end
-- foreman's containers, scrap piles, central totem
-- Clean arrival court; salvage props sit in marked perimeter bays.
Prop.container(yard,CF(-82,Y0,-8),RGB(168,66,50)); Prop.container(yard,CF(82,Y0,-8),RGB(48,94,128))
Prop.scrapPile(yard,V3(-82,Y0,30),.8); Prop.scrapPile(yard,V3(82,Y0,30),.8)
do
 local core=deco(yard,'ArrivalBeaconCore',V3(5,1,5),CF(0,Y0+5.5,118),PAL.cyan,MAT.SmoothPlastic); glow(core,PAL.cyan,1.4,26)
 local sign=part(yard,'ArrivalSign',V3(24,4,.6),CF(0,Y0+9,118),PAL.darkSteel,MAT.Metal); label(sign,Enum.NormalId.Back,'SCRAPYARD  /  HOME',PAL.gold,Enum.Font.GothamBlack)

end
-- Depot kiosk
local depot=part(yard,'DepotKiosk',V3(8,7,2),CF(0,Y0+3.5,142),PAL.darkSteel,MAT.Metal)
local depotScreen=deco(yard,'DepotScreen',V3(6,4,.2),CF(0,Y0+4,140.85),PAL.cyan,MAT.SmoothPlastic); glow(depotScreen,PAL.cyan,1.1,18)
label(depotScreen,Enum.NormalId.Front,'DEPOT • UNLOAD',Color3.new(1,1,1),Enum.Font.GothamBlack)
local depotPrompt=Instance.new('ProximityPrompt'); depotPrompt.ActionText='Unload'; depotPrompt.ObjectText='Scrapyard Depot'; depotPrompt.HoldDuration=.2; depotPrompt.MaxActivationDistance=14; depotPrompt.RequiresLineOfSight=false; depotPrompt.Parent=depot
depotPrompt.Triggered:Connect(function(plr) local d=playerData[plr]; if d then if d.inExpedition then Notify:FireClient(plr,'EXTRACT FIRST • you cannot unload at the safe depot while deployed'); return end; d.materials=d.materials or {}; for k,v in pairs(d.carriedMaterials or {}) do d.materials[k]=(d.materials[k] or 0)+v end; d.carriedMaterials={}; d.carriedUnits=0; Notify:FireClient(plr,'SALVAGE STORED • depot inventory updated'); send(plr) end end)
-- spawn pads
local spawnPads={}
for i,x in ipairs({-14,0,14}) do
 local sp=Instance.new('SpawnLocation'); sp.Name='CitySpawn_'..i; sp.Size=V3(9,.4,9); sp.CFrame=CF(x,Y0+.2,158); sp.Anchored=true; sp.Neutral=true; sp.CanCollide=true
 sp.Material=MAT.DiamondPlate; sp.Color=PAL.darkSteel; sp.TopSurface=Enum.SurfaceType.Smooth; sp.Parent=map
 local ring=deco(map,'SpawnRing',V3(7,.1,7),CF(x,Y0+.5,158),PAL.cyan,MAT.SmoothPlastic); ring.Transparency=.5
 spawnPads[i]=sp
end

-- FIVE PERSONAL FACTORY PLOTS around the city edge. The central scrapyard stays a public hub.
local plotFolder=folder(map,'PlayerFactoryPlots')
local plotSpawnPads={}
local plotModels={}
local plotAssignments={}
local renderFactoryMachine
local plotDefs={
 {x=0,z=-520,accent=RGB(90,205,220),name='NORTH FACTORY'},
 {x=495,z=-160,accent=RGB(228,172,72),name='EAST FACTORY'},
 {x=305,z=420,accent=RGB(206,92,92),name='SOUTHEAST FACTORY'},
 {x=-305,z=420,accent=RGB(150,112,226),name='SOUTHWEST FACTORY'},
 {x=-495,z=-160,accent=RGB(112,194,126),name='WEST FACTORY'},
}
for i,def in ipairs(plotDefs) do
 local m=Instance.new('Model'); m.Name='FactoryPlot_'..i; m.Parent=plotFolder; plotModels[i]=m
 local x,z=def.x,def.z
 Terrain:FillBlock(CF(x,35,z),V3(150,90,142),Enum.Material.Air)
 Terrain:FillBlock(CF(x,Y0-4,z),V3(150,8,142),MAT.Concrete)
 part(m,'FactoryFoundation',V3(104,.8,96),CF(x,Y0-.4,z),RGB(52,58,58),MAT.Concrete)
 part(m,'FactoryFrontThreshold',V3(104,.7,1),CF(x,Y0+.35,z+47.5),PAL.hazard,MAT.Metal)
 for _,gateX in ipairs({-50,50}) do part(m,'FactoryGatePost',V3(1.5,7,1.5),CF(x+gateX,Y0+3.5,z+47),PAL.steel,MAT.Metal) end
 for bay=1,6 do
  local col=(bay-1)%3; local row=math.floor((bay-1)/3); local bx=x-32+col*32; local bz=z-24+row*43
  part(m,'MachineBay_'..bay,V3(27,.22,34),CF(bx,Y0+.12,bz),RGB(40,48,50),MAT.DiamondPlate)
  local trim=deco(m,'BayGlow',V3(27,.18,.35),CF(bx,Y0+.25,bz-15.7),def.accent,MAT.Neon); glow(trim,def.accent,.45,12)
  local labelPart=part(m,'BayName',V3(20,.2,.2),CF(bx,Y0+1,bz+15),PAL.ink,MAT.Metal); label(labelPart,Enum.NormalId.Top,'PRODUCTION BAY '..bay,def.accent,Enum.Font.GothamBold)
  for _,side in ipairs({-1,1}) do deco(m,'BayHazardMarking',V3(1.2,.08,29),CF(bx+side*12.2,Y0+.27,bz),PAL.hazard,MAT.SmoothPlastic) end
 end
 part(m,'WarehouseRearWall',V3(104,16,1.2),CF(x,Y0+8,z-47.4),PAL.darkSteel,MAT.Metal)
 part(m,'WarehouseSideLeft',V3(1.2,16,94),CF(x-51.4,Y0+8,z),PAL.darkSteel,MAT.Metal)
 part(m,'WarehouseSideRight',V3(1.2,16,94),CF(x+51.4,Y0+8,z),PAL.darkSteel,MAT.Metal)
 for _,cx in ipairs({-45,45}) do part(m,'RoofColumn',V3(1.5,18,1.5),CF(x+cx,Y0+9,z-44),PAL.steel,MAT.Metal) end
 part(m,'WarehouseRoofBeam',V3(104,1.5,3),CF(x,Y0+17,z-44),PAL.hazard,MAT.Metal)
 local storage=part(m,'StarterWarehouseLocker',V3(12,7,5),CF(x-42,Y0+3.5,z+10),PAL.steel,MAT.Metal); label(storage,Enum.NormalId.Front,'MATERIAL STORAGE',PAL.gold,Enum.Font.GothamBlack)
 part(m,'RobotServiceCradle',V3(16,.8,12),CF(x,Y0+.6,z+12),PAL.darkSteel,MAT.Metal)
 for _,cx in ipairs({-6,6}) do part(m,'CradlePillar',V3(1,9,1),CF(x+cx,Y0+5,z+12),PAL.steel,MAT.Metal) end
 part(m,'CradleCrossbar',V3(14,1,1),CF(x,Y0+9,z+12),PAL.gold,MAT.Metal)

 local sign=part(m,'FactorySign',V3(30,7,.8),CF(x,Y0+7,z+39),PAL.ink,MAT.Metal)
 label(sign,Enum.NormalId.Back,def.name,def.accent,Enum.Font.GothamBlack)
 local neon=deco(m,'FactorySignGlow',V3(30,.25,1),CF(x,Y0+3.1,z+39),def.accent,MAT.Neon); glow(neon,def.accent,.8,24)
 local spawn=Instance.new('SpawnLocation'); spawn.Name='FactorySpawn_'..i; spawn.Size=V3(8,.5,8); spawn.CFrame=CF(x,Y0+.6,z+20); spawn.Anchored=true; spawn.Neutral=true; spawn.CanCollide=true; spawn.Material=MAT.DiamondPlate; spawn.Color=def.accent; spawn.Parent=m
 plotSpawnPads[i]=spawn
 local pp=Instance.new('ProximityPrompt'); pp.ActionText='Manage factory'; pp.ObjectText=def.name; pp.MaxActivationDistance=14; pp.RequiresLineOfSight=false; pp.Parent=sign
 pp.Triggered:Connect(function(plr) if plotAssignments[plr]==i then OpenStation:FireClient(plr,'Base') else Notify:FireClient(plr,'This factory plot belongs to another player.') end end)
end
local function assignPlayerPlot(plr)
 if plotAssignments[plr] then return plotSpawnPads[plotAssignments[plr]] end
 for i=1,#plotDefs do
  local occupied=false; for owner,slot in pairs(plotAssignments) do if slot==i and owner.Parent then occupied=true end end
  if not occupied then plotAssignments[plr]=i; plr:SetAttribute('FactoryPlot',i); local d=playerData[plr]; if d and renderFactoryMachine then for machine,owned in pairs(d.factoryMachines or {}) do if owned then renderFactoryMachine(plr,machine) end end end; return plotSpawnPads[i] end
 end
 plr:SetAttribute('FactoryPlot',0)
 return nil
end

-- CENTRAL COMMUNITY FIGHT ARENA, just beyond the city blocks.
do
 local arena=Instance.new('Model'); arena.Name='CommunityFightArena'; arena.Parent=cityFolder
 local ax,az=0,0
 part(arena,'ArenaApron',V3(116,1,92),CF(ax,Y0-.15,az),RGB(56,60,62),MAT.Concrete)
 part(arena,'RingPlatform',V3(52,2,42),CF(ax,Y0+1,az),RGB(28,32,36),MAT.Metal)
 part(arena,'RingCanvas',V3(48,.35,38),CF(ax,Y0+2.15,az),RGB(188,180,158),MAT.Fabric)
 for _,sx in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
  local px,pz=ax+sx*24,az+sz*19
  part(arena,'RingCornerPost',V3(1.2,10,1.2),CF(px,Y0+7,pz),PAL.gold,MAT.Metal)
  for _,h in ipairs({4.5,6.2,7.9}) do
   local dx=(sx<0) and 48 or 48; local dz=(sz<0) and 38 or 38
   part(arena,'RingRopeX',V3(dx,.32,.32),CF(ax,Y0+h,pz),PAL.crimson,MAT.Neon)
   part(arena,'RingRopeZ',V3(.32,.32,dz),CF(px,Y0+h,az),PAL.crimson,MAT.Neon)
  end
 end end
 for i=-2,2 do
  part(arena,'SpectatorBench',V3(18,.8,3),CF(ax+i*20,Y0+1.2,az+53),PAL.darkSteel,MAT.Metal)
 end
 local sign=part(arena,'ArenaSign',V3(40,8,1),CF(ax,Y0+15,az-28),PAL.ink,MAT.Metal)
 label(sign,Enum.NormalId.Back,'THE SCRAPDOME  •  1V1 ROBOT ARENA',PAL.gold,Enum.Font.GothamBlack)
 local light=deco(arena,'ArenaNeon',V3(40,.35,1.2),CF(ax,Y0+10.6,az-28),PAL.cyan,MAT.Neon); glow(light,PAL.cyan,1.2,42)
 local pp=Instance.new('ProximityPrompt'); pp.ActionText='Enter fight league'; pp.ObjectText='Community ScrapDome'; pp.MaxActivationDistance=18; pp.RequiresLineOfSight=false; pp.Parent=sign
 pp.Triggered:Connect(function(plr) OpenStation:FireClient(plr,'League') end)
end

------------------------------------------------------------------------------------------
-- SHARED BASE COMPOUND: ONE copy at the hub, sized to the highest base level online.
-- (The old per-player copies sat on top of each other and flickered.)
------------------------------------------------------------------------------------------
local sharedLevel=0
local function rebuildSharedBase(level)
 -- Shared central compound is retired; upgrades are rendered on each personal plot.
 sharedLevel=level
 local obsolete=baseFolder:FindFirstChild('Compound')
 if obsolete then obsolete:Destroy() end
end

local function refreshSharedBase()
 local best=1
 for _,d in pairs(playerData) do if d.baseLevel>best then best=d.baseLevel end end
 rebuildSharedBase(best)
end

------------------------------------------------------------------------------------------
-- REGIONS: facilities, scenery and landmarks
------------------------------------------------------------------------------------------
local function facility(name)
 local f=facilitySpecs[name]; local pal=palettes[name]
 local frame=CF(f.center.X,0,f.center.Z)*ANG(0,f.yaw,0)
 local s={name=f.sign,kind='Industrial',w=f.size.X,d=f.size.Z,floors=3,fh=f.size.Y/3,access=1,wall=PAL.concrete,trim=PAL.darkSteel,wmat=MAT.Metal,
  roof='sign',doorW=16,doorH=14,signColor=pal.accent,bay=14,winW=7,lit=.1,floorColor=RGB(70,72,70),pilasters=true,doorColor=RGB(70,60,48)}
 local m=Build.building(biomeFolder,frame,s); m.Name=f.name
 -- accent light strip along the facade and loading apron props
 local fw=f.size.X
 local strip=deco(m,'FacadeStrip',V3(fw-8,.6,.6),frame*CF(0,f.size.Y*.62,f.size.Z/2+1),pal.accent,MAT.SmoothPlastic); glow(strip,pal.accent,.8,40)
 for i=-1,1,2 do
  cylY(m,'FacilityStack',f.size.Y*.9,6,frame*CF(i*fw*.3,f.size.Y+f.size.Y*.45,-f.size.Z*.2),PAL.darkSteel,MAT.Metal)
  local sm=Instance.new('ParticleEmitter'); sm.Rate=5; sm.Lifetime=NumberRange.new(7,10); sm.Speed=NumberRange.new(4,6); sm.Size=NumberSequence.new(6,18); sm.Transparency=NumberSequence.new(.45,1); sm.Color=ColorSequence.new(name=='Fire' and RGB(90,70,66) or RGB(190,190,190)); sm.EmissionDirection=Enum.NormalId.Top
  local em=part(m,'SmokeEmitter',V3(2,.2,2),frame*CF(i*fw*.3,f.size.Y*1.9+.2,-f.size.Z*.2),PAL.darkSteel,MAT.Metal); em.Transparency=1; em.CanCollide=false; sm.Parent=em
 end
 for i=1,3 do Prop.container(m,frame*CF(-fw/2+16+i*26,0,f.size.Z/2+16)*ANG(0,(i%2)*PI/2,0)) end
 for i=1,4 do Prop.barrel(m,frame*V3(fw/2-10-i*2.6,0,f.size.Z/2+10),pick({RGB(168,62,38),PAL.hazard,PAL.steel})) end
 for _,sx in ipairs({-1,1}) do Prop.streetLight(m,frame*CF(sx*18,0,f.size.Z/2+10)*ANG(0,(sx>0) and PI or 0,0)) end
 -- wrecked / hostile-region salvage right by the doors
 for i=1,3 do searchable(m,name..' depot cache '..i,frame*CF((i-2)*22,0,f.size.Z/2+26)*ANG(0,RAD(RF(-12,12)),0),(i==2) and 'Car' or 'Crate') end
end

local function nearBiomeBuilding(name,x,z)
 local c=biomeInfo[name].center
 for _,o in ipairs({{-175,-175},{175,-175},{-175,175},{175,175}}) do
  if V3(x-c.X-o[1],0,z-c.Z-o[2]).Magnitude<46 then return true end
 end
 return false
end
local function regionScenery(name)
 local b=biomeInfo[name]; local c=b.center
 local function scatter(n,minR,maxR,fn)
  for i=1,n do
   local a=rng:NextNumber()*PI*2; local r=RF(minR,maxR)
   local x,z=c.X+math.cos(a)*r,c.Z+math.sin(a)*r
   if awayFromRoads(x,z) and farFromFacilities(x,z,110) and not nearBiomeBuilding(name,x,z) then fn(x,groundY(x,z),z,i) end
  end
 end
 if name=='Earth' then
  scatter(70,60,340,function(x,y,z) Prop.tree(propFolder,V3(x,y-.3,z),RF(.9,1.6),(RI(1,6)==1) and 'dead' or 'oak') end)
  scatter(14,80,300,function(x,y,z) local cyl=cylZ(propFolder,'HayBale',4.4,4.4,CF(x,y+2.2,z)*ANG(0,RAD(RF(0,360)),0),RGB(206,176,92),MAT.Grass) end)
  scatter(7,90,300,function(x,y,z) Prop.car(propFolder,CF(x,y,z)*ANG(0,RAD(RF(0,360)),0),nil,true) end)
  scatter(6,100,300,function(x,y,z) -- fence runs
   for i=0,5 do part(propFolder,'FencePost',V3(.6,3.4,.6),CF(x+i*6,y+1.7,z),RGB(96,72,50),MAT.Wood); if i<5 then deco(propFolder,'FenceRail',V3(6,.4,.3),CF(x+i*6+3,y+2.6,z),RGB(112,84,58),MAT.Wood) end end
  end)
  for _,sx in ipairs({-1,1}) do -- silos beside the depot
   local fc=facilitySpecs.Earth.center
   cylY(propFolder,'Silo',34,14,CF(fc.X+sx*85,17,fc.Z),RGB(168,172,166),MAT.Metal); ball(propFolder,'SiloDome',14,CF(fc.X+sx*85,34,fc.Z),RGB(150,154,150),MAT.Metal)
  end
 elseif name=='Sand' then
  scatter(36,60,340,function(x,y,z) Prop.tree(propFolder,V3(x,y-.2,z),RF(.8,1.5),(RI(1,3)==1) and 'dead' or 'cactus') end)
  scatter(10,80,320,function(x,y,z) -- ruined arches
   local yaw=RAD(RF(0,360)); local cf=CF(x,y,z)*ANG(0,yaw,0); local col=RGB(190,148,100)
   part(propFolder,'RuinPillar',V3(4,16,4),cf*CF(-7,8,0),col,MAT.Sandstone); part(propFolder,'RuinPillar',V3(4,RF(8,16),4),cf*CF(7,6,0),col,MAT.Sandstone)
   part(propFolder,'RuinLintel',V3(18,3.4,4.4),cf*CF(0,16.8,0),col,MAT.Sandstone)
  end)
  scatter(8,90,320,function(x,y,z) Prop.car(propFolder,CF(x,y,z)*ANG(0,RAD(RF(0,360)),0),RGB(150,120,84),true) end)
  scatter(14,70,320,function(x,y,z) local r=RF(5,9); local rk=part(propFolder,'DesertRock',V3(r,r*.8,r*1.1),CF(x,y+r*.3,z)*ANG(RAD(RF(-10,10)),RAD(RF(0,360)),RAD(RF(-10,10))),RGB(176,136,92),MAT.Sandstone) end)
 elseif name=='Snow' then
  scatter(80,60,340,function(x,y,z) Prop.tree(propFolder,V3(x,y-.3,z),RF(1,1.7),'snowpine') end)
  scatter(18,80,330,function(x,y,z) -- ice crystals
   for k=1,3 do local h=RF(6,16); local cr=part(propFolder,'IceCrystal',V3(2.2,h,2.2),CF(x+RF(-3,3),y+h/2-.5,z+RF(-3,3))*ANG(RAD(RF(-14,14)),RAD(RF(0,90)),RAD(RF(-14,14))),RGB(150,214,240),MAT.Ice); cr.Transparency=.25 end
  end)
  scatter(7,90,320,function(x,y,z) Prop.car(propFolder,CF(x,y,z)*ANG(0,RAD(RF(0,360)),0),RGB(96,110,124),true) end)
  scatter(16,70,320,function(x,y,z) local r=RF(5,10); ball(propFolder,'SnowRock',r,CF(x,y+r*.15,z),RGB(228,236,242),MAT.Snow) end)
 else -- Fire
  scatter(40,60,340,function(x,y,z) -- obsidian spikes
   for k=1,3 do local h=RF(8,22); part(propFolder,'ObsidianSpike',V3(RF(2,4),h,RF(2,4)),CF(x+RF(-4,4),y+h/2-.5,z+RF(-4,4))*ANG(RAD(RF(-12,12)),RAD(RF(0,90)),RAD(RF(-12,12))),RGB(30,26,32),MAT.Basalt) end
  end)
  scatter(16,80,320,function(x,y,z) -- lava glow lights and flames
   local g=part(propFolder,'LavaGlow',V3(4,.4,4),CF(x,y+.3,z),RGB(255,92,34),MAT.Neon); g.CanCollide=false; g.Transparency=.35; glow(g,RGB(255,110,40),2,46)
   local fire=Instance.new('Fire'); fire.Size=10; fire.Heat=10; fire.Parent=g
  end)
  scatter(7,90,320,function(x,y,z) Prop.car(propFolder,CF(x,y,z)*ANG(0,RAD(RF(0,360)),0),RGB(60,54,52),true) end)
 end
 -- scrap piles for every region
 scatter(10,60,320,function(x,y,z) Prop.scrapPile(propFolder,V3(x,y,z),RF(.9,1.5)) end)
end

local function buildBiomeDistrict(name)
 local b=biomeInfo[name]; local pal=palettes[name]
 local places={
  {x=-175,z=-175,title=name..' Residential Block',kind='Residential'},
  {x=175,z=-175,title=name..' Workshop',kind='Industrial'},
  {x=-175,z=175,title=name..' Supply Depot',kind='Commercial'},
  {x=175,z=175,title=name..' Research Annex',kind='Industrial'},
 }
 for i,p in ipairs(places) do
  local x,z=b.center.X+p.x,b.center.Z+p.z
  local frame=CF(x,groundY(x,z),z)*ANG(0,RAD((i*37)%360),0)
  local spec={name=p.title,kind=p.kind,w=(i==2) and 52 or 42,d=(i==2) and 42 or 36,floors=(i==4) and 3 or 2,fh=10,access=1,
   wall=pal.ground,trim=PAL.darkSteel,wmat=MAT.Metal,roof='sign',doorW=10,doorH=9,signColor=pal.accent,bay=9,winW=5,lit=.16,
   floorColor=RGB(64,68,66),pilasters=true,doorColor=pal.metal}
  local building=Build.building(biomeFolder,frame,spec); building.Name=p.title
  for k=1,2 do searchable(building,p.title..' cache '..k,frame*CF((k==1) and -10 or 10,0,22),'Locker') end
  Prop.streetLight(building,frame*CF(-25,0,24),false)
  Prop.container(building,frame*CF(27,0,20))
 end
end
for _,name in ipairs(biomeNames) do facility(name); regionScenery(name); buildBiomeDistrict(name); task.wait() end

-- Centre-line dashes on the access roads
for _,name in ipairs(biomeNames) do
 local f=facilitySpecs[name]; local out=V3(-math.sin(f.yaw),0,-math.cos(f.yaw))
 local dist=f.center.Magnitude-f.size.Z/2
 for d=330,dist-10,24 do
  local p=out*d; local alongX=math.abs(out.X)>.5
  deco(cityFolder,'AccessDash',V3(alongX and 10 or .5,.15,alongX and .5 or 10),CF(p.X,.075,p.Z),RGB(236,196,70),MAT.SmoothPlastic)
 end
end

-- Regional salvage containers, placed on the ground wherever the terrain actually is.
for _,name in ipairs(biomeNames) do
 local b=biomeInfo[name]
 for i=1,7 do
  local angle=rng:NextNumber()*PI*2; local radius=RF(90,250)
  local x,z=b.center.X+math.cos(angle)*radius,b.center.Z+math.sin(angle)*radius
  if awayFromRoads(x,z) and farFromFacilities(x,z,110) then
   searchable(propFolder,name..' region salvage '..i,CF(x,groundY(x,z),z)*ANG(0,RAD(RF(0,360)),0),(i%3==0) and 'Car' or ((i%2==0) and 'Locker' or 'Bin'))
  end
 end
end

------------------------------------------------------------------------------------------
-- SALVAGE PICKUPS (assembled physical models)
------------------------------------------------------------------------------------------
local function notify(plr,msg) Notify:FireClient(plr,msg) end
local function state(plr) return playerData[plr] end
local function addLoot(biome,pos,amount)
 local info=biomeInfo[biome]; local item=info.materials[math.random(1,#info.materials)]
 local model=Instance.new('Model'); model.Name='Salvage_'..item; model.Parent=lootFolder
 local metal=RGB(150,158,160); local copper=RGB(184,104,60)
 local function piece(n,sz,off,col,mat,shape) local p=part(model,n,sz,CF(pos+off),col,mat or MAT.Metal); if shape then p.Shape=shape end; p.CanCollide=false; return p end
 if item=='Bolts' then
  for i=1,4 do local x=(i-2.5)*.7; piece('HexBoltHead',V3(.35,.65,.65),V3(x,1.1,0),metal,MAT.Metal,Enum.PartType.Cylinder).CFrame=CF(pos+V3(x,1.1,0))*ANG(0,0,PI/2); piece('BoltShaft',V3(.22,.9,.22),V3(x,.55,0),metal) end
 elseif item=='Processor' or item=='Rare Processor' or item=='Cryo Circuit' or item=='Silicon' then
  piece('CircuitBoard',V3(2.6,.25,2),V3(0,.45,0),RGB(35,89,65),MAT.SmoothPlastic)
  for x=-1,1 do for z=-1,1 do piece('Capacitor',V3(.42,.3,.42),V3(x*.75,.72,z*.55),PAL.ink) end end
  piece('CPU',V3(1,.3,1),V3(0,.85,0),item=='Rare Processor' and PAL.gold or metal,MAT.Metal)
  piece('CPUCore',V3(.55,.12,.55),V3(0,1.04,0),PAL.cyan,MAT.SmoothPlastic)
 elseif item=='Battery' or item=='Power Cell' then
  piece('BatteryCanister',V3(1.4,2.4,1.4),V3(0,1.2,0),RGB(69,91,73),MAT.Metal)
  piece('PositiveTerminal',V3(.45,.2,.45),V3(0,2.5,0),metal)
  piece('WarningBand',V3(1.55,.35,1.55),V3(0,1.2,0),PAL.hazard,MAT.Metal)
 elseif item=='Copper' then
  for i=1,3 do local c=piece('CopperCoil',V3(.35,1.5,1.5),V3(0,.4+i*.28,0),copper,MAT.Metal,Enum.PartType.Cylinder); c.CFrame=CF(pos+V3(0,.4+i*.28,0))*ANG(0,0,PI/2) end
 elseif item=='Rubber' then
  piece('RubberTyre',V3(1,2.2,2.2),V3(0,1.1,0),PAL.ink,MAT.Rubber,Enum.PartType.Cylinder)
 elseif item=='Scrap' or item=='Steel' or item=='Titanium' or item=='Heat Alloy' then
  for i=1,4 do piece('MetalOffcut',V3(math.random(7,15)/10,.35,math.random(5,12)/10),V3(math.random(-8,8)/10,.45+i*.25,math.random(-7,7)/10),item=='Heat Alloy' and RGB(158,88,57) or ((item=='Titanium') and RGB(176,190,204) or metal),MAT.CorrodedMetal) end
 elseif item=='Plasma Core' then
  piece('CoreHousing',V3(2,2,2),V3(0,1,0),PAL.darkSteel,MAT.Metal,Enum.PartType.Ball)
  piece('CoreGlass',V3(1.1,1.1,1.1),V3(0,1,0),RGB(255,100,50),MAT.Neon,Enum.PartType.Ball)
 end
 local anchor=piece('SearchPromptAnchor',V3(1,1,1),V3(0,2.6,0),Color3.new(1,1,1),MAT.SmoothPlastic); anchor.Transparency=1
 model.PrimaryPart=anchor
 anchor:SetAttribute('Item',item); anchor:SetAttribute('Amount',amount or math.random(1,3)); anchor:SetAttribute('Biome',biome)
 local pp=Instance.new('ProximityPrompt'); pp.ActionText='Recover'; pp.ObjectText=item..' • '..biome; pp.HoldDuration=.45; pp.MaxActivationDistance=9; pp.Parent=anchor
 pp.Triggered:Connect(function(plr)
  local d=state(plr); if not d then return end
  local key=anchor:GetAttribute('Item'); local amount=anchor:GetAttribute('Amount') or 1; local capacity=carryCapacity(d)
  if (d.carriedUnits or 0)+amount>capacity then notify(plr,'BACKPACK FULL • return to the depot or upgrade your pack/transport'); return end
  d.carriedMaterials=d.carriedMaterials or {}; d.carriedMaterials[key]=(d.carriedMaterials[key] or 0)+amount; d.carriedUnits=(d.carriedUnits or 0)+amount; d.xp+=2
  notify(plr,'Recovered '..tostring(amount)..' '..key..' • '..d.carriedUnits..'/'..capacity..' carried'); send(plr); model:Destroy()
 end)
 return model
end
local function randomPos(center,r) local a=math.random()*math.pi*2; local rr=math.sqrt(math.random())*r; return V3(center.X+math.cos(a)*rr,0,center.Z+math.sin(a)*rr) end
for _,name in ipairs(biomeNames) do
 local b=biomeInfo[name]; local placed=0
 while placed<10 do
  local p=randomPos(b.center,300)
  if awayFromRoads(p.X,p.Z) and farFromFacilities(p.X,p.Z,100) then placed+=1; addLoot(name,V3(p.X,groundY(p.X,p.Z),p.Z),math.random(1,3)) end
 end
end
------------------------------------------------------------------------------------------
-- ROBOT RIG: every robot (enemy or companion) is built by the same function with the same
-- proportions, so the whole cast looks like one family. Limbs swing around real pivots.
------------------------------------------------------------------------------------------
local Rig={}; Rig.__index=Rig
function Rig.new(model) return setmetatable({model=model,items={},pivots={}},Rig) end
function Rig:add(p,group,off)
 p.Anchored=true; p.CanCollide=false
 table.insert(self.items,{p=p,g=group,o=off}); return p
end
function Rig:pose(rootCF,rots)
 local tf={}
 for g,r in pairs(rots or {}) do local piv=self.pivots[g]; if piv then tf[g]=piv*r*piv:Inverse() end end
 for _,it in ipairs(self.items) do
  local t=tf[it.g]
  it.p.CFrame=t and (rootCF*t*it.o) or (rootCF*it.o)
 end
end

local STYLES={
 ['Scrapling']      ={s=.68,pri=RGB(70,118,134),sec=RGB(52,60,66),trim=PAL.gold,glow=RGB(75,220,255),head='dome',weapon='claws'},
 ['Earth Defender'] ={s=.8, pri=RGB(84,120,78),sec=RGB(50,58,52),trim=PAL.hazard,glow=RGB(120,255,150),head='visor',weapon='shield'},
 ['Sand Striker']   ={s=.78,pri=RGB(196,150,90),sec=RGB(76,60,46),trim=RGB(240,200,120),glow=RGB(255,176,70),head='visor',weapon='blades'},
 ['Snow Guardian']  ={s=.9, pri=RGB(204,220,232),sec=RGB(70,86,104),trim=RGB(120,200,232),glow=RGB(130,230,255),head='visor',weapon='shield'},
 ['Fire Destroyer'] ={s=.95,pri=RGB(58,50,50),sec=RGB(30,28,30),trim=RGB(255,110,48),glow=RGB(255,100,40),head='oni',weapon='cannon'},
 ['Ronin Samurai']  ={s=.82,pri=PAL.crimson,sec=RGB(36,38,44),trim=PAL.gold,glow=PAL.gold,head='kabuto',weapon='katana',samurai=true},
 ['Shogun Sentinel']={s=.92,pri=RGB(120,26,34),sec=RGB(30,30,36),trim=PAL.gold,glow=PAL.gold,head='crest',weapon='twin',samurai=true,banner=true},
 ['Ashigaru Scrapper']={s=1.35,pri=RGB(112,104,76),sec=RGB(54,52,44),trim=RGB(160,132,70),glow=RGB(150,255,120),head='jingasa',weapon='yari',samurai=true},
 ['Desert Ronin']   ={s=1.45,pri=RGB(152,108,66),sec=RGB(58,46,36),trim=RGB(236,190,110),glow=RGB(255,150,60),head='kabuto',weapon='katana',samurai=true,cape=true},
 ['Yuki Guardian']  ={s=1.6, pri=RGB(206,222,234),sec=RGB(60,76,96),trim=RGB(120,200,232),glow=RGB(130,230,255),head='crest',weapon='naginata',samurai=true},
 ['Oni Shogun']     ={s=1.85,pri=RGB(46,36,38),sec=RGB(24,22,24),trim=RGB(255,108,44),glow=RGB(255,90,40),head='oni',weapon='kanabo',samurai=true,banner=true},
}
local FEET=8.9 -- distance from the torso centre to the ground at scale 1
local LEAGUE_BIOMES={'Earth','Sand','Snow','Fire'}
local LEAGUE_NAMES={'Rookie Scrapper','Desert Challenger','Cryo Enforcer','Inferno Champion','Grand Shogun'}

local function buildRobot(model,styleName,solid)
 local st=STYLES[styleName] or STYLES['Scrapling']; local s=st.s
 local rig=Rig.new(model); rig.s=s; rig.style=st
 rig.pivots.Head=CF(0,2.6*s,0); rig.pivots.ArmL=CF(-2.9*s,1.7*s,0); rig.pivots.ArmR=CF(2.9*s,1.7*s,0)
 rig.pivots.LegL=CF(-1.05*s,-3.2*s,0); rig.pivots.LegR=CF(1.05*s,-3.2*s,0); rig.pivots.Cape=CF(0,2.1*s,1.5*s)
 local function A(group,name,sx,sy,sz,x,y,z,col,mat,rot,shape)
  local p=part(model,name,V3(sx*s,sy*s,sz*s),CF(),col,mat or MAT.Metal)
  if shape then p.Shape=shape end
  p.CastShadow=true
  local off=CF(x*s,y*s,z*s); if rot then off=off*rot end
  return rig:add(p,group,off)
 end
 local function Cyl(group,name,len,dia,x,y,z,col,mat,rot) -- cylinder, axis along local Z
  local p=part(model,name,V3(len*s,dia*s,dia*s),CF(),col,mat or MAT.Metal); p.Shape=Enum.PartType.Cylinder
  return rig:add(p,group,CF(x*s,y*s,z*s)*ANG(0,PI/2,0)*(rot or CF()))
 end
 local function Orb(group,name,d,x,y,z,col,mat) return A(group,name,d,d,d,x,y,z,col,mat,nil,Enum.PartType.Ball) end
 local pri,sec,trim,gl=st.pri,st.sec,st.trim,st.glow
 -- torso (root) --------------------------------------------------------------------------
 local root=part(model,'Torso',V3(4.2*s,4.6*s,2.8*s),CF(),sec,MAT.Metal); rig.root=root; rig:add(root,'Body',CF()); root.CanCollide=solid and true or false
 A('Body','ChestPlate',4.4,3.3,.5,0,.7,-1.5,pri); for i=0,2 do A('Body','Lame',4.5,.5,.55,0,-.3-i*.6,-1.5,(i%2==0) and trim or pri) end
 local core=Cyl('Body','ChestCore',.25,1.1,0,1.4,-1.82,gl,MAT.Neon); core.CanCollide=false
 A('Body','BackPlate',4.2,4,.4,0,0,1.5,pri); A('Body','Pelvis',3.6,1.3,2.4,0,-3,0,sec)
 A('Body','Belt',4.2,.5,3,0,-2.5,0,trim)
 if st.samurai then
  for _,x in ipairs({-1.4,0,1.4}) do A('Body','Kusazuri',1.2,2.3,.3,x,-4.3,-1.45,pri,nil,ANG(RAD(-8),0,0)) end
  for _,x in ipairs({-1.9,1.9}) do A('Body','KusazuriSide',.3,2.1,1.2,x,-4.2,-.2,pri) end
 end
 if st.banner then
  A('Body','BannerPole',.25,8.5,.25,1.4,3.6,2.1,trim)
  A('Body','BannerCloth',.12,5.6,2.8,1.4,4.6,3.6,pri,MAT.Fabric)
  A('Body','BannerEmblem',.14,1.6,1.6,1.4,5.2,3.6,trim,MAT.SmoothPlastic)
 end
 if st.cape then A('Cape','Cloak',4.2,6.4,.3,0,-.9,1.9,sec,MAT.Fabric,ANG(RAD(4),0,0)); A('Cape','CloakTrim',4.3,.4,.34,0,1.9,1.9,trim,MAT.Fabric) end
 -- head ----------------------------------------------------------------------------------
 A('Head','Neck',1.2,.9,1.2,0,2.7,0,sec)
 A('Head','Head',2.6,2.4,2.6,0,3.95,0,sec)
 A('Head','EyeSlit',2.1,.4,.2,0,4.1,-1.35,gl,MAT.SmoothPlastic)
 local h=st.head
 if h=='dome' then
  Orb('Head','DomeCap',3.1,0,4.2,0,pri); A('Head','Antenna',.2,1.8,.2,.8,6.2,0,trim); Orb('Head','AntennaTip',.5,.8,7.2,0,gl,MAT.SmoothPlastic)
 elseif h=='visor' then
  A('Head','Helmet',3,1.2,3,0,5.2,0,pri); A('Head','VisorBrim',3.2,.4,1,0,4.9,-1.6,trim); A('Head','HeadFinL',.3,1.8,1.8,-1.6,5.2,.4,trim); A('Head','HeadFinR',.3,1.8,1.8,1.6,5.2,.4,trim)
 else -- kabuto family
  A('Head','Kabuto',3,1.2,3,0,5.35,0,pri)
  A('Head','KabutoBrow',3.3,.4,1,0,4.9,-1.65,trim)
  A('Head','Shikoro',3.7,1.5,.5,0,3.7,1.7,pri,nil,ANG(RAD(-18),0,0))
  A('Head','FukigaeshiL',.5,1.9,1.8,-1.95,4.5,-.3,pri,nil,ANG(0,0,RAD(24))); A('Head','FukigaeshiR',.5,1.9,1.8,1.95,4.5,-.3,pri,nil,ANG(0,0,RAD(-24)))
  A('Head','Mempo',2.3,1.2,.55,0,3.35,-1.45,pri); A('Head','MempoGrille',1.4,.18,.2,0,3.2,-1.78,trim,MAT.SmoothPlastic)
  if h=='kabuto' then
   A('Head','MaedateL',.3,2.6,.5,-.6,6.5,-1,trim,nil,ANG(0,0,RAD(24))); A('Head','MaedateR',.3,2.6,.5,.6,6.5,-1,trim,nil,ANG(0,0,RAD(-24)))
  elseif h=='crest' then
   A('Head','Crescent',.4,3.8,.6,0,6.9,-.9,trim); A('Head','HornL',.45,3.2,.6,-1.5,6.5,-.6,trim,nil,ANG(0,0,RAD(38))); A('Head','HornR',.45,3.2,.6,1.5,6.5,-.6,trim,nil,ANG(0,0,RAD(-38)))
  elseif h=='oni' then
   A('Head','OniHornL',.9,3.8,.9,-1.2,6.8,-.1,PAL.bone,nil,ANG(0,0,RAD(22))); A('Head','OniHornR',.9,3.8,.9,1.2,6.8,-.1,PAL.bone,nil,ANG(0,0,RAD(-22)))
   A('Head','FangL',.35,.7,.35,-.6,2.85,-1.55,PAL.bone); A('Head','FangR',.35,.7,.35,.6,2.85,-1.55,PAL.bone)
  elseif h=='jingasa' then end
 end
 if h=='jingasa' then
  for i,dia in ipairs({6.6,5.2,3.8,2.4,1.2}) do Cyl('Head','Jingasa',.4,dia,0,4.95+(i-1)*.32,0,(i%2==0) and trim or pri,MAT.Metal,ANG(0,0,PI/2)) end
 end
 if h=='oni' and styleName=='Fire Destroyer' then A('Head','OniHornL',.9,3,.9,-1.2,6.4,-.1,trim,nil,ANG(0,0,RAD(22))); A('Head','OniHornR',.9,3,.9,1.2,6.4,-.1,trim,nil,ANG(0,0,RAD(-22))) end
 -- arms ----------------------------------------------------------------------------------
 for _,side in ipairs({-1,1}) do
  local g=(side<0) and 'ArmL' or 'ArmR'; local x=side*2.9
  Orb(g,'ShoulderJoint',1.7,x,1.7,0,trim)
  if st.samurai then
   for i,w in ipairs({3.4,3.1,2.8}) do A(g,'SodePlate',w,.5,3,side*3.2,2.4-(i-1)*.55,0,(i%2==1) and pri or trim,nil,ANG(0,0,RAD(side*-14))) end
  else A(g,'Pauldron',3,1.2,2.8,side*3.1,2.4,0,pri,nil,ANG(0,0,RAD(side*-10))) end
  A(g,'UpperArm',1.2,2.6,1.3,x,.3,0,sec)
  Orb(g,'ElbowJoint',1.3,x,-1,0,trim)
  A(g,'Forearm',1.3,2.4,1.4,x,-2.2,0,sec)
  A(g,'KoteBracer',1.6,1.9,1.7,x,-2.3,0,pri); A(g,'KoteCuff',1.7,.3,1.8,x,-1.35,0,trim)
  Orb(g,'Fist',1.5,x,-3.9,0,pri)
 end
 -- legs ----------------------------------------------------------------------------------
 for _,side in ipairs({-1,1}) do
  local g=(side<0) and 'LegL' or 'LegR'; local x=side*1.05
  A(g,'Thigh',1.5,2.6,1.6,x,-4.5,0,sec); Orb(g,'KneeJoint',1.3,x,-5.8,-.1,trim)
  A(g,'Shin',1.4,2.6,1.5,x,-7,0,sec); A(g,'ShinGuard',1.2,2.4,.35,x,-7,-.85,pri)
  A(g,'Foot',1.8,.8,3,x,-8.5,-.5,pri)
 end
 -- weapons ---------------------------------------------------------------------------------
 local w=st.weapon
 local function katana(g,side)
  local x=side*2.9
  A(g,'KatanaGrip',.5,.5,1.7,x,-3.9,.1,PAL.ink); A(g,'KatanaPommel',.62,.62,.2,x,-3.9,.95,trim)
  Cyl(g,'KatanaTsuba',.2,1.7,x,-3.9,-.8,trim)
  A(g,'KatanaBlade',.2,.55,6.4,x,-3.65,-4.1,RGB(214,230,238),MAT.Metal,ANG(RAD(9),0,0)); A(g,'KatanaEdge',.06,.1,6.2,x,-3.9,-4.1,RGB(255,255,255),MAT.SmoothPlastic,ANG(RAD(9),0,0))
 end
 if w=='katana' then katana('ArmR',1) elseif w=='twin' then katana('ArmR',1); katana('ArmL',-1)
 elseif w=='yari' then
  A('ArmR','YariPole',.35,.35,12,2.9,-3.9,-3,RGB(96,70,48),MAT.Wood); A('ArmR','YariHead',.25,.9,2.8,2.9,-3.9,-9.8,RGB(214,230,238)); A('ArmR','YariGuard',1.5,.25,.3,2.9,-3.9,-8.2,trim)
 elseif w=='naginata' then
  A('ArmR','NaginataPole',.35,.35,10,2.9,-3.9,-2.6,RGB(40,46,60),MAT.Wood); A('ArmR','NaginataBlade',.22,1.3,4,2.9,-3.7,-8.8,RGB(214,230,238),MAT.Metal,ANG(RAD(8),0,0)); A('ArmR','NaginataGuard',1.4,.25,.3,2.9,-3.9,-6.8,trim)
 elseif w=='kanabo' then
  A('ArmR','KanaboHandle',.7,.7,3,2.9,-3.9,-.6,PAL.ink); Cyl('ArmR','KanaboShaft',3.4,1.5,2.9,-3.9,-3.8,PAL.darkSteel); Cyl('ArmR','KanaboHead',3,2.8,2.9,-3.9,-6.8,PAL.darkSteel)
  for i=0,7 do local a=i/8*PI*2; Orb('ArmR','KanaboStud',.7,2.9+math.cos(a)*1.5,-3.9+math.sin(a)*1.5,-6.8,trim) end
 elseif w=='claws' then
  for _,side in ipairs({-1,1}) do for i=-1,1 do A((side<0) and 'ArmL' or 'ArmR','Claw',.22,.22,1.4,side*2.9+i*.4,-4.4,-1,PAL.lightSteel) end end
 elseif w=='shield' then
  A('ArmL','ShieldPlate',.5,4.8,3.6,-4.4,-1.8,-1,pri); A('ArmL','ShieldRim',.6,5,.4,-4.4,-1.8,-2.9,trim); A('ArmL','ShieldEmblem',.2,1.6,1.6,-4.7,-1.8,-1,gl,MAT.SmoothPlastic)
 elseif w=='blades' then
  for _,side in ipairs({-1,1}) do A((side<0) and 'ArmL' or 'ArmR','ArmBlade',.22,.7,5,side*2.9,-2.6,-3.4,RGB(230,240,244),MAT.Metal) end
 elseif w=='cannon' then
  A('ArmR','CannonBody',2,2,3.6,2.9,-2.6,-2.4,sec); Cyl('ArmR','CannonBarrel',3.2,1.2,2.9,-2.6,-5.8,PAL.darkSteel); Cyl('ArmR','CannonGlow',.3,.9,2.9,-2.6,-7.5,gl,MAT.SmoothPlastic)
 end
 return rig,root
end

local function allPaused()
 local list=Players:GetPlayers(); if #list==0 then return false end
 for _,p in ipairs(list) do if not p:GetAttribute('MenuPaused') then return false end end
 return true
end
local function turnToward(yaw,want,maxStep)
 local diff=(want-yaw+PI)%(2*PI)-PI
 return yaw+math.clamp(diff,-maxStep,maxStep)
end

------------------------------------------------------------------------------------------
-- ENEMIES: samurai war-machines, one house style per region
------------------------------------------------------------------------------------------
local enemyStats={
 Earth={hp=65, damage=7, level=1,style='Ashigaru Scrapper'},
 Sand ={hp=110,damage=12,level=2,style='Desert Ronin'},
 Snow ={hp=165,damage=17,level=3,style='Yuki Guardian'},
 Fire ={hp=240,damage=24,level=4,style='Oni Shogun'},
}
local makeEnemy
makeEnemy=function(biome,pos,leagueOwner,leagueRank)
 local st=enemyStats[biome]; local style=STYLES[st.style]; local s=style.s
 local rank=leagueRank and math.clamp(tonumber(leagueRank) or 1,1,5) or 0
 local leagueHp={1,2.1,3.8,6.8,12}; local leagueDamage={1,1.45,2.1,3.2,5}
 local hpScale=rank>0 and leagueHp[rank] or 1; local damageScale=rank>0 and leagueDamage[rank] or 1
 local speedScale=rank>0 and (1+(rank-1)*.16) or 1
 local model=Instance.new('Model'); model.Name=st.style; model.Parent=enemyFolder
 local rig,core=buildRobot(model,st.style,true)
 local hum=Instance.new('Humanoid'); hum.MaxHealth=math.floor(st.hp*hpScale); hum.Health=hum.MaxHealth
 if leagueOwner then model:SetAttribute('LeagueOwner',leagueOwner); model:SetAttribute('LeagueRank',rank); model:SetAttribute('TargetedBy',leagueOwner) end
 hum.DisplayDistanceType=Enum.HumanoidDisplayDistanceType.None; hum.HealthDisplayType=Enum.HumanoidHealthDisplayType.AlwaysOff; hum.Parent=model
 model.PrimaryPart=core
 local head=nil; for _,it in ipairs(rig.items) do if it.p.Name=='Head' then head=it.p end end
 -- overhead name + health bar
 local bb=Instance.new('BillboardGui'); bb.Size=UDim2.fromOffset(130,30); bb.StudsOffset=V3(0,3.4*s+2,0); bb.AlwaysOnTop=false; bb.MaxDistance=150; bb.Adornee=head; bb.Parent=head
 local nameL=Instance.new('TextLabel'); nameL.Size=UDim2.new(1,0,.5,0); nameL.BackgroundTransparency=1; nameL.Text=string.upper(st.style)..'  ·  LV '..st.level; nameL.TextColor3=Color3.new(1,1,1); nameL.TextStrokeTransparency=.4; nameL.Font=Enum.Font.GothamBold; nameL.TextScaled=true; nameL.Parent=bb
 local bar=Instance.new('Frame'); bar.Position=UDim2.new(.05,0,.62,0); bar.Size=UDim2.new(.9,0,.26,0); bar.BackgroundColor3=Color3.new(.08,.09,.1); bar.BorderSizePixel=0; bar.Parent=bb
 local fill=Instance.new('Frame'); fill.Size=UDim2.fromScale(1,1); fill.BackgroundColor3=style.trim; fill.BorderSizePixel=0; fill.Parent=bar
 local hl=Instance.new('Highlight'); hl.FillColor=Color3.new(1,1,1); hl.FillTransparency=.6; hl.OutlineTransparency=1; hl.Enabled=false; hl.Parent=model
 local lastHealth=st.hp
 hum.HealthChanged:Connect(function(h)
  fill.Size=UDim2.fromScale(math.clamp(h/math.max(1,hum.MaxHealth),0,1),1)
  if h<lastHealth and h>0 then hl.Enabled=true; task.delay(.1,function() hl.Enabled=false end) end
  lastHealth=h
 end)
 local prompt=Instance.new('ProximityPrompt'); prompt.ActionText='Fight'; prompt.ObjectText=st.style; prompt.HoldDuration=.25; prompt.MaxActivationDistance=13+s*2; prompt.RequiresLineOfSight=false; prompt.Parent=core
 prompt.Triggered:Connect(function(plr)
  model:SetAttribute('TargetedBy',plr.UserId)
  local d=state(plr); if not d then return end
  local robot=d.robots[d.activeRobot]; local power=(robot and robot.power or 8)+(d.xp/25)
  hum:TakeDamage(power*3)
  if hum.Health>0 then notify(plr,'Hit '..st.style..' • '..math.floor(hum.Health)..' HP remaining') end
 end)
 local cur=V3(pos.X,groundY(pos.X,pos.Z),pos.Z); local home=V3(pos.X,0,pos.Z)
 local yaw=math.random()*PI*2; local phase=0; local atk=nil; local lastHit=0; local lastClock=os.clock()
 local reach=7*s; local speed=(6.2+s*1.2)*speedScale
 rig:pose(CF(cur.X,cur.Y+FEET*s,cur.Z)*ANG(0,yaw,0),{})
 hum.Died:Connect(function()
  local uid=model:GetAttribute('TargetedBy'); local winner=uid and Players:GetPlayerByUserId(uid)
  if winner then local data=state(winner); if data then
   if model:GetAttribute('LeagueOwner')==winner.UserId and model:GetAttribute('TargetedBy')==winner.UserId then
    data.leagueWins=(data.leagueWins or 0)+1; data.leagueRank=math.min(5,(data.leagueRank or 1)+1)
    notify(winner,data.leagueRank>=5 and 'LEAGUE VICTORY • Grand Shogun defeated. Elite rematch unlocked.' or 'LEAGUE VICTORY • promoted to '..LEAGUE_NAMES[data.leagueRank])
   end
   local mat=biomeInfo[biome].materials[math.random(1,#biomeInfo[biome].materials)]
   data.xp+=st.level*18; data.materials[mat]=(data.materials[mat] or 0)+math.random(2,5)
   notify(winner,'Destroyed '..st.style..' • +'..(st.level*18)..' XP and '..mat); send(winner)
  end end
  if math.random()<.5 then addLoot(biome,V3(cur.X+4,groundY(cur.X+4,cur.Z),cur.Z),math.random(1,3)) end
  prompt.Enabled=false; core.CanCollide=false
  task.spawn(function() -- collapse
   for i=1,12 do
    local t=i/12
    rig:pose(CF(cur.X,cur.Y+FEET*s-t*FEET*s*.78,cur.Z)*ANG(0,yaw,0)*ANG(-t*1.45,0,0),{ArmL=ANG(-t*1.2,0,0),ArmR=ANG(t*1.4,0,0),LegL=ANG(t*.4,0,0),LegR=ANG(-t*.3,0,0)})
    task.wait(.05)
   end
  end)
  Debris:AddItem(model,3)
  task.delay(75,function() makeEnemy(biome,home) end)
 end)
 task.spawn(function()
  while model.Parent and hum.Health>0 do
   local dt=math.clamp(os.clock()-lastClock,.03,.4); lastClock=os.clock()
   if allPaused() then task.wait(.2) else
    local tp,tr,tph; local td=95; local nearest=1e9
    for _,plr in ipairs(Players:GetPlayers()) do
     local ch=plr.Character; local root=ch and ch:FindFirstChild('HumanoidRootPart'); local ph=ch and ch:FindFirstChildOfClass('Humanoid')
     if root and ph and ph.Health>0 then
      local dd=V3(root.Position.X-cur.X,0,root.Position.Z-cur.Z).Magnitude
      if dd<nearest then nearest=dd end
      if not plr:GetAttribute('MenuPaused') and dd<td then tp,tr,tph,td=plr,root,ph,dd end
     end
    end
    local moving=false
    if atk then
     atk.t+=dt
     if not atk.hit and atk.t>=.5 then atk.hit=true; if tph and tph.Parent and td<reach*1.7 then local owner=tp and state(tp); local stamina=owner and owner.training and owner.training.Stamina or 0; tph:TakeDamage(math.max(1,st.damage*damageScale*(1-math.min(.45,stamina*.004))) ) end end
     if atk.t>=.95 then atk=nil end
    elseif tr and td<88 then
     local dir=V3(tr.Position.X-cur.X,0,tr.Position.Z-cur.Z)
     yaw=turnToward(yaw,math.atan2(-dir.X,-dir.Z),6*dt)
     if td>reach then
      local step=math.min(speed*dt,dir.Magnitude); local np=cur+dir.Unit*step
      cur=V3(np.X,groundY(np.X,np.Z),np.Z); moving=true
     elseif os.clock()-lastHit>1.3 then atk={t=0,hit=false}; lastHit=os.clock() end
    elseif (cur-home).Magnitude>12 then
     local dir=V3(home.X-cur.X,0,home.Z-cur.Z); yaw=turnToward(yaw,math.atan2(-dir.X,-dir.Z),4*dt)
     local np=cur+dir.Unit*math.min(speed*.7*dt,dir.Magnitude); cur=V3(np.X,groundY(np.X,np.Z),np.Z); moving=true
    end
    if nearest<260 then
     if moving then phase+=dt*speed*.55 end
     local sw=moving and math.sin(phase)*.6 or 0
     local rots={LegL=ANG(sw,0,0),LegR=ANG(-sw,0,0),ArmL=ANG(-sw*.7,0,0),ArmR=ANG(sw*.5,0,0),Cape=ANG(moving and .14+math.sin(phase*2)*.05 or .02,0,0)}
     if atk then local p=atk.t; local a=(p<.5) and (-.2+(p/.5)*2.9) or (2.7-((p-.5)/.45)*2.6); rots.ArmR=ANG(a,0,0); rots.ArmL=ANG(a*.4,0,0) end
     local bob=moving and math.abs(math.sin(phase))*.35*s or math.sin(os.clock()*2)*.12*s
     rig:pose(CF(cur.X,cur.Y+FEET*s+bob,cur.Z)*ANG(0,yaw,0),rots)
    end
    task.wait(moving and .08 or .14)
   end
  end
 end)
 return model
end
for _,name in ipairs(biomeNames) do
 local b=biomeInfo[name]; local placed=0; local want=(name=='Earth') and 8 or 12
 while placed<want do
  local p=randomPos(b.center,270)
  if awayFromRoads(p.X,p.Z) and farFromFacilities(p.X,p.Z,125) then placed+=1; makeEnemy(name,p) end
 end
 task.wait()
end

------------------------------------------------------------------------------------------
-- COMPANION
------------------------------------------------------------------------------------------
-- Owner-only Titan: a double-scale rig generated from the owner's current Roblox avatar.
local function spawnOwnerTitan(plr)
 local old=companionFolder:FindFirstChild('OwnerTitan_'..plr.UserId); if old then old:Destroy() end
 local ok,desc=pcall(function() return Players:GetHumanoidDescriptionFromUserId(plr.UserId) end)
 if not ok or not desc then return false end
 desc.HeightScale=2; desc.WidthScale=2; desc.DepthScale=2; desc.HeadScale=2
 local made,model=pcall(function() return Players:CreateHumanoidModelFromDescription(desc,Enum.HumanoidRigType.R15) end)
 if not made or not model then return false end
 model.Name='OwnerTitan_'..plr.UserId; model.Parent=companionFolder
 local hum=model:FindFirstChildOfClass('Humanoid'); local root=model:FindFirstChild('HumanoidRootPart')
 if not hum or not root then model:Destroy(); return false end
 -- HumanoidDescription scales are already 2x; do not scale the rig a second time.
 hum.MaxHealth=100000; hum.Health=100000; hum.WalkSpeed=25; hum.DisplayName='GOD TITAN • F4R_R4N'
 local function armour(parent,name,size,offset,color,material)
  local p=Instance.new('Part'); p.Name=name; p.Size=size; p.Color=color; p.Material=material or MAT.Metal; p.CanCollide=false; p.Massless=true; p.Parent=model
  local w=Instance.new('WeldConstraint'); w.Part0=parent; w.Part1=p; w.Parent=p; p.CFrame=parent.CFrame*offset; return p
 end
 local torso=model:FindFirstChild('UpperTorso') or model:FindFirstChild('Torso'); local head=model:FindFirstChild('Head')
 if torso then
  armour(torso,'TitanChestPlate',V3(3.8,3.4,.65),CF(0,0,-.48),PAL.darkSteel)
  armour(torso,'TitanCrimsonSash',V3(4.05,.55,.78),CF(0,-1.05,-.5),PAL.crimson)
  armour(torso,'TitanGoldCrest',V3(2.1,.28,.16),CF(0,.65,-.88),PAL.gold,MAT.Neon)
  for _,sx in ipairs({-1,1}) do armour(torso,'TitanShoulder',V3(1.65,1.35,1.2),CF(sx*1.7,.85,0),PAL.gold); armour(torso,'TitanSode',V3(1.55,1.9,.65),CF(sx*1.65,-.15,-.35),PAL.crimson) end
 end
 if head then
  armour(head,'TitanKabuto',V3(2.8,.65,2.5),CF(0,.65,0),PAL.darkSteel)
  for _,sx in ipairs({-1,1}) do armour(head,'TitanHorn',V3(.38,2.5,.42),CF(sx*1.0,1.8,-.1)*ANG(0,0,RAD(sx*18)),PAL.gold) end
  armour(head,'TitanMask',V3(1.6,.65,.28),CF(0,-.15,-.62),PAL.crimson)
 end
 local blade=Instance.new('Part'); blade.Name='TitanEnergyKatana'; blade.Size=V3(.22,12,.65); blade.Material=MAT.Neon; blade.Color=PAL.cyan; blade.CanCollide=false; blade.Massless=true; blade.Parent=model
 local hand=model:FindFirstChild('RightHand') or model:FindFirstChild('Right Arm')
 if hand then blade.CFrame=hand.CFrame*CF(0,-5.8,-.5)*ANG(0,0,RAD(-12)); local w=Instance.new('WeldConstraint'); w.Part0=hand; w.Part1=blade; w.Parent=blade end
 local ch=plr.Character; local pr=ch and ch:FindFirstChild('HumanoidRootPart'); model:PivotTo(pr and (pr.CFrame*CF(8,0,5)) or CF(0,8,0))
 task.spawn(function() while model.Parent and plr.Parent and plr.Character do task.wait(.35); local target=plr.Character:FindFirstChild('HumanoidRootPart'); if target and (root.Position-target.Position).Magnitude>15 then hum:MoveTo((target.CFrame*CF(7,0,5)).Position) end end end)
 return true
end

local function spawnHeadlessIncubator(plr)
 local slot=plr:GetAttribute('FactoryPlot'); local plot=slot and plotModels[slot]; local def=slot and plotDefs[slot]
 if not plot or not def then return end
 local old=plot:FindFirstChild('IncubatorRobot_'..plr.UserId); if old then old:Destroy() end
 local model=Instance.new('Model'); model.Name='IncubatorRobot_'..plr.UserId; model.Parent=plot
 local rig,core=buildRobot(model,'Scrapling',false); model.PrimaryPart=core
 for i=#rig.items,1,-1 do
  local item=rig.items[i]
  if item.g=='Head' then item.p:Destroy(); table.remove(rig.items,i) end
 end
 local rootCF=CF(def.x,Y0+FEET*rig.s+1.1,def.z+12)
 rig:pose(rootCF,{})
 local socket=part(model,'ExposedHeadSocket',V3(1.5,.55,1.5),rootCF*CF(0,2.65*rig.s,0),PAL.cyan,MAT.Neon); socket.CanCollide=false; glow(socket,PAL.cyan,1.1,14)
 local sign=part(model,'IncubatorStatus',V3(13,1.8,.35),CF(def.x,Y0+14,def.z+12),PAL.ink,MAT.Metal)
 label(sign,Enum.NormalId.Back,'HEAD REQUIRED  •  CHOOSE A BRAIN',PAL.cyan,Enum.Font.GothamBlack)
end

local function makeCompanion(plr)
 local incubator=plotModels[plr:GetAttribute('FactoryPlot') or 0]
 incubator=incubator and incubator:FindFirstChild('IncubatorRobot_'..plr.UserId)
 if incubator then incubator:Destroy() end
 local existing=companionFolder:FindFirstChild('Companion_'..plr.UserId); if existing then existing:Destroy() end
 local d=state(plr); if not d or d.brainType=='Unassigned' or not (d.robots and d.robots.Scrapling) then return nil end
 local styleName=(d and STYLES[d.activeRobot]) and d.activeRobot or 'Scrapling'
 local model=Instance.new('Model'); model.Name='Companion_'..plr.UserId; model.Parent=companionFolder; model:SetAttribute('OwnerUserId',plr.UserId); model:SetAttribute('MaxHealth',100); model:SetAttribute('Health',100)
 local rig,core=buildRobot(model,styleName,false); model.PrimaryPart=core
 local robotStats=d and d.robots[d.activeRobot] or {level=1,power=8}
 local statTag=Instance.new('BillboardGui'); statTag.Name='RobotStatsTag'; statTag.Adornee=core; statTag.Size=UDim2.fromOffset(150,34); statTag.StudsOffset=V3(0,7.8*rig.s,0); statTag.AlwaysOnTop=false; statTag.MaxDistance=70; statTag.Parent=core
 local statText=Instance.new('TextLabel'); statText.Size=UDim2.fromScale(1,1); statText.BackgroundColor3=RGB(18,24,29); statText.BackgroundTransparency=.18; statText.BorderSizePixel=0; statText.Text=string.upper(styleName)..'  •  MK '..tostring(robotStats.level or 1)..'  •  ATK '..tostring(robotStats.power or 8); statText.TextColor3=PAL.cyan; statText.TextStrokeTransparency=.7; statText.Font=Enum.Font.GothamBold; statText.TextScaled=true; statText.Parent=statTag
 local tagCorner=Instance.new('UICorner'); tagCorner.CornerRadius=UDim.new(0,6); tagCorner.Parent=statText
 local s=rig.s; local cur=V3(9,Y0,8); local yaw=0; local phase=0; local atk=nil; local last=os.clock()
 local travelDir=V3(0,0,-1)
 local ch0=plr.Character; local r0=ch0 and ch0:FindFirstChild('HumanoidRootPart')
 if r0 then
  cur=V3(r0.Position.X+10,groundY(r0.Position.X+10,r0.Position.Z+10),r0.Position.Z+10)
  local look=r0.CFrame.LookVector; local flatLook=V3(look.X,0,look.Z)
  if flatLook.Magnitude>.01 then travelDir=flatLook.Unit end
 end
 rig:pose(CF(cur.X,cur.Y+FEET*s,cur.Z),{})
 task.spawn(function()
  while model.Parent and plr.Parent do
   local dt=math.clamp(os.clock()-last,.02,.12); last=os.clock()
   local ch=plr.Character; local root=ch and ch:FindFirstChild('HumanoidRootPart')
   if root and not plr:GetAttribute('MenuPaused') then
    local velocity=root.AssemblyLinearVelocity; local flat=V3(velocity.X,0,velocity.Z)
    local trainingMode=d and d.trainingMode
    if trainingMode then local p=({['Punch bag']=V3(-151,Y0,-107),['Weight training']=V3(-140,Y0,-106),['Agility treadmill']=V3(-128,Y0,-111)})[trainingMode] or V3(0,Y0,-57); cur=V3(p.X,groundY(p.X,p.Z),p.Z); yaw=-PI/2 end
    local movingPlayer=flat.Magnitude>1.6 and not trainingMode; local moving=false
    -- Follow travel direction only. Looking around cannot move the companion.
    if movingPlayer then
     -- Filter small direction changes from uneven character physics so the
     -- companion does not zig-zag when the player strafes or changes speed.
     travelDir=travelDir:Lerp(flat.Unit,math.clamp(dt*4,0,1))
     if travelDir.Magnitude>.01 then travelDir=travelDir.Unit else travelDir=flat.Unit end
     local side=V3(-travelDir.Z,0,travelDir.X)
     local target=root.Position-travelDir*12+side*2
     target=V3(target.X,groundY(target.X,target.Z),target.Z)
     local delta=V3(target.X-cur.X,0,target.Z-cur.Z); local dist=delta.Magnitude
     if dist>120 then cur=target
     elseif dist>1.35 then
      -- Keep pace with sprinting players while easing into the follow position.
      local speed=math.clamp((dist-1)*2.4,0,30); local step=math.min(dist,speed*dt)
      cur=cur+delta.Unit*step; moving=step>.04
     end
     cur=V3(cur.X,groundY(cur.X,cur.Z),cur.Z)
     if moving then yaw=turnToward(yaw,math.atan2(-travelDir.X,-travelDir.Z),math.min(1,dt*4)) end
    end
    local foe=nil; local foeCore=nil; local nearest=85; local priority=2
    for _,enemy in ipairs(enemyFolder:GetChildren()) do
     local ecore=enemy:FindFirstChild('Torso'); local eh=enemy:FindFirstChildOfClass('Humanoid')
     local owner=enemy:GetAttribute('LeagueOwner'); local target=enemy:GetAttribute('TargetedBy')
     if ecore and eh and eh.Health>0 and (not owner or owner==plr.UserId) and (not target or target==plr.UserId) then
      local fromPlayer=(ecore.Position-root.Position).Magnitude; local dd=(ecore.Position-cur).Magnitude
      local p=(target==plr.UserId) and 0 or 1
      if fromPlayer<75 and dd<nearest and p<=priority then nearest=dd; foe=eh; foeCore=ecore; priority=p end
     end
    end
    if foe and foe.Parent and not foe.Parent:GetAttribute('TargetedBy') then foe.Parent:SetAttribute('TargetedBy',plr.UserId) end
    if foe and foeCore and not trainingMode then
     local delta=V3(foeCore.Position.X-cur.X,0,foeCore.Position.Z-cur.Z)
     if delta.Magnitude>5 then local step=math.min(22*dt,delta.Magnitude-4); cur=cur+delta.Unit*step; cur=V3(cur.X,groundY(cur.X,cur.Z),cur.Z); moving=true; yaw=turnToward(yaw,math.atan2(-delta.X,-delta.Z),dt*6)
     elseif not atk and os.clock()-(model:GetAttribute('LastStrike') or 0)>1.25 then model:SetAttribute('LastStrike',os.clock()); atk={t=0,hit=false} end
    end
    if atk then
     atk.t+=dt
     if not atk.hit and atk.t>=.35 then atk.hit=true; if foe and foe.Health>0 then local data=state(plr); local robot=data and data.robots[data.activeRobot]; local level=robot and robot.level or 1; local power=robot and robot.power or 8; local strength=data and data.training and data.training.Strength or 0; foe:TakeDamage(math.max(8,power*.75+level*2+strength*.35)) end end
     if atk.t>=.75 then atk=nil end
    end
    if moving then phase+=dt*8 end
    local sw=moving and math.sin(phase)*.45 or 0
    local training=d and d.trainingMode; local trainWave=training and math.sin(os.clock()*5) or 0
    local rots={LegL=ANG(sw,0,0),LegR=ANG(-sw,0,0),ArmL=ANG(-sw*.7,0,0),ArmR=ANG(sw*.5,0,0),Cape=ANG(.05,0,0)}
    if training=='Punch bag' then rots.ArmR=ANG(.5+math.max(0,trainWave)*1.8,0,0); rots.ArmL=ANG(-.25,0,0)
    elseif training=='Weight training' then rots.ArmL=ANG(-1.1+trainWave*.55,0,0); rots.ArmR=ANG(-1.1+trainWave*.55,0,0)
    elseif training=='Agility treadmill' then rots.LegL=ANG(trainWave*.65,0,0); rots.LegR=ANG(-trainWave*.65,0,0); rots.ArmL=ANG(-trainWave*.35,0,0); rots.ArmR=ANG(trainWave*.35,0,0) end
    if atk then local p=atk.t; local a=(p<.35) and (-.2+(p/.35)*2.9) or (2.7-((p-.35)/.4)*2.5); rots.ArmR=ANG(a,0,0) end
    cur=V3(cur.X,groundY(cur.X,cur.Z),cur.Z)
    local bob=moving and math.abs(math.sin(phase))*.22*s or 0
    rig:pose(CF(cur.X,cur.Y+FEET*s+bob,cur.Z)*ANG(0,yaw,0),rots)
   end
   task.wait(.05)
  end
 end)
 return model
end

------------------------------------------------------------------------------------------
-- BIKES (pushbike and motorbike share one chassis; logic unchanged, models rebuilt)
------------------------------------------------------------------------------------------
local bikeInput={}
local function spawnBike(plr,kind)
 local oldBike=vehicleFolder:FindFirstChild(tostring(plr.UserId)); if oldBike then oldBike:Destroy() end
 local ch=plr.Character; local charRoot=ch and ch:FindFirstChild('HumanoidRootPart')
 local spawnPos=charRoot and (charRoot.CFrame*CF(7,0,-8)).Position or V3(0,3,-8)
 local yaw=charRoot and RAD(charRoot.Orientation.Y) or 0
 local moto=(kind=='Motorbike')
 local wheelRadius=moto and 1.25 or 1.05
 local model=Instance.new('Model'); model.Name=tostring(plr.UserId); model.Parent=vehicleFolder
 local body=moto and RGB(214,92,42) or RGB(70,128,150)
 -- Place the wheel bottoms on the actual terrain height, not at the
 -- character's hip height. Character height varies with spawn/animation,
 -- which was causing every owned vehicle to appear buried or floating.
 local floorY=groundY(spawnPos.X,spawnPos.Z)
 local rootY=floorY+wheelRadius+.12
 local root=part(model,'BikeFrame',V3(2.2,.8,5.8),CF(spawnPos.X,rootY,spawnPos.Z)*ANG(0,yaw,0),PAL.darkSteel,MAT.Metal,false)
 root.CanCollide=false; root.Massless=false; model.PrimaryPart=root
 local function welded(name,size,offset,color,mat,shape,rot)
  local p=part(model,name,size,root.CFrame*CF(offset)*(rot or CF()),color,mat,false)
  if shape then p.Shape=shape end
  p.CanCollide=false; p.Massless=true
  local w=Instance.new('WeldConstraint'); w.Part0=root; w.Part1=p; w.Parent=root
  return p
 end
 local undertray=part(model,'GroundStabilizer',V3(2.6,.28,4.8),root.CFrame*CF(0,-wheelRadius+.1,0),PAL.darkSteel,MAT.Metal,false)
 undertray.Transparency=1; undertray.CanCollide=true; undertray.Massless=true
 local uw=Instance.new('WeldConstraint'); uw.Part0=root; uw.Part1=undertray; uw.Parent=root
 welded('RiderSeat',V3(1.65,.42,2.3),V3(0,1.12,.55),PAL.ink,MAT.Fabric)
 local vs=Instance.new('VehicleSeat'); vs.Name='DriveSeat'; vs.Size=V3(1.8,.7,1.8)
 vs.CFrame=root.CFrame*CF(0,1.25,.45); vs.Transparency=1; vs.CanCollide=false; vs.Massless=true; vs.Parent=model
 local sw=Instance.new('WeldConstraint'); sw.Part0=root; sw.Part1=vs; sw.Parent=root
 local wheelWidth=moto and .72 or .5
 for _,z in ipairs({-2.15,2.15}) do
  local tyre=welded((z<0) and 'FrontWheel' or 'RearWheel',V3(wheelWidth,wheelRadius*2,wheelRadius*2),V3(0,-.12,z),PAL.ink,MAT.Rubber,Enum.PartType.Cylinder)
  tyre.CanCollide=false
  welded((z<0) and 'FrontRim' or 'RearRim',V3(wheelWidth+.05,wheelRadius*1.35,wheelRadius*1.35),V3(0,-.12,z),PAL.lightSteel,MAT.Metal,Enum.PartType.Cylinder)
  welded((z<0) and 'FrontHub' or 'RearHub',V3(wheelWidth+.1,.42,.42),V3(0,-.12,z),body,MAT.Metal,Enum.PartType.Cylinder)
  welded('Fender',V3(wheelWidth+.3,.18,wheelRadius*1.7),V3(0,1.0,z),body,MAT.Metal)
 end
 welded('ForkL',V3(.22,2.5,.22),V3(-.42,.65,-2.0),PAL.lightSteel,MAT.Metal,nil,ANG(RAD(-12),0,0))
 welded('ForkR',V3(.22,2.5,.22),V3(.42,.65,-2.0),PAL.lightSteel,MAT.Metal,nil,ANG(RAD(-12),0,0))
 welded('Handlebar',V3(3.1,.25,.25),V3(0,2.15,-1.95),PAL.darkSteel,MAT.Metal)
 for _,gx in ipairs({-1.65,1.65}) do welded('Grip',V3(.55,.38,.38),V3(gx,2.15,-1.95),PAL.ink,MAT.Rubber) end
 welded('FrameTop',V3(.3,.3,3.7),V3(0,.85,-.1),body,MAT.Metal)
 welded('FrameDown',V3(.3,.3,2.7),V3(0,.1,-.75),body,MAT.Metal,nil,ANG(RAD(-24),0,0))
 welded('Headlight',V3(.65,.65,.45),V3(0,1.65,-2.55),RGB(255,240,200),MAT.SmoothPlastic)
 if moto then
  welded('EngineBlock',V3(1.45,1.25,1.6),V3(0,-.15,.15),PAL.darkSteel,MAT.Metal)
  welded('FuelTank',V3(1.35,.8,1.7),V3(0,1.55,-.75),body,MAT.Metal)
  welded('Exhaust',V3(.35,.35,2.3),V3(.82,-.25,.9),PAL.lightSteel,MAT.Metal,Enum.PartType.Cylinder,ANG(0,PI/2,0))
  for _,mx in ipairs({-.9,.9}) do welded('Mirror',V3(.45,.35,.14),V3(mx,2.65,-1.95),PAL.darkSteel,MAT.Metal) end
 else
  welded('BatteryPack',V3(.9,.85,1.1),V3(0,.05,.45),body,MAT.Metal)
 end
 -- One-axis upright controller prevents the bike falling onto its side.
 local uprightAttachment=Instance.new('Attachment'); uprightAttachment.Name='UprightAttachment'; uprightAttachment.Parent=root
 local upright=Instance.new('AlignOrientation'); upright.Name='UprightStabilizer'
 upright.Mode=Enum.OrientationAlignmentMode.OneAttachment
 upright.Attachment0=uprightAttachment
 upright.RigidityEnabled=false; upright.Responsiveness=24
 upright.MaxTorque=10000000; upright.MaxAngularVelocity=18
 upright.CFrame=ANG(0,yaw,0); upright.Parent=root
 local prompt=Instance.new('ProximityPrompt'); prompt.ActionText='Ride'; prompt.ObjectText=kind
 prompt.MaxActivationDistance=10; prompt.RequiresLineOfSight=false; prompt.Parent=root
 prompt.Triggered:Connect(function(p)
  if p==plr then
   local hum=p.Character and p.Character:FindFirstChildOfClass('Humanoid')
   if hum then vs:Sit(hum) end
  end
 end)
 -- This bike is driven by the server loop below. Keep physics ownership on
 -- the server so a seated player's client cannot overwrite scripted velocity.
 pcall(function() root:SetNetworkOwner(nil) end)
 local speed=moto and 36 or 19
 local turnRate=moto and 1.65 or 1.35
 local last=os.clock()
 task.spawn(function()
  while model.Parent do
   task.wait(0.03)
   if not model.Parent or not root.Parent then break end
   local now=os.clock(); local dt=math.min(now-last,.1); last=now
   local occupant=vs.Occupant
   local throttle=0; local steer=0
   if occupant and occupant.Parent==plr.Character and not plr:GetAttribute('MenuPaused') then
    local input=bikeInput[plr]; throttle=input and input.throttle or vs.ThrottleFloat; steer=input and input.steer or vs.SteerFloat
   else bikeInput[plr]=nil end
   local current=root.AssemblyLinearVelocity
   if math.abs(throttle)>.02 then
    local maxSpeed=throttle>0 and speed or speed*.42
    local targetSpeed=throttle*maxSpeed
    local speedAlpha=1-math.exp(-(moto and 3.8 or 4.8)*dt)
    local currentForward=V3(current.X,0,current.Z)
    local forwardSpeed=currentForward:Dot(root.CFrame.LookVector)
    local nextSpeed=forwardSpeed+(targetSpeed-forwardSpeed)*speedAlpha
    yaw-=steer*turnRate*math.clamp(math.abs(forwardSpeed)/speed,.18,1)*dt
    upright.CFrame=ANG(0,yaw,0)
    local forward=V3(-math.sin(yaw),0,-math.cos(yaw))
    local nextPos=root.Position+forward*(nextSpeed*dt)
    root.CFrame=CF(nextPos.X,root.Position.Y,nextPos.Z)*ANG(0,yaw,0)
    root.AssemblyLinearVelocity=V3(forward.X*nextSpeed,current.Y,forward.Z*nextSpeed)
   else
    local flat=V3(current.X,0,current.Z)
    local slowed=flat*math.exp(-4.5*dt)
    root.AssemblyLinearVelocity=V3(slowed.X,current.Y,slowed.Z)
    upright.CFrame=ANG(0,yaw,0)
   end
  end
 end)
end

DriveBike.OnServerEvent:Connect(function(plr,throttle,steer)
 local bike=vehicleFolder:FindFirstChild(tostring(plr.UserId)); local seat=bike and bike:FindFirstChild('DriveSeat'); local hum=plr.Character and plr.Character:FindFirstChildOfClass('Humanoid')
 if not seat or not hum or seat.Occupant~=hum or plr:GetAttribute('MenuPaused') then bikeInput[plr]=nil; return end
 bikeInput[plr]={throttle=math.clamp(tonumber(throttle) or 0,-1,1),steer=math.clamp(tonumber(steer) or 0,-1,1)}
end)
local lastAttack={}
Attack.OnServerEvent:Connect(function(plr,combo)
 if plr:GetAttribute('MenuPaused') then return end
 local data=state(plr); local agility=data and data.training and data.training.Agility or 0
 if os.clock()-(lastAttack[plr] or 0)<math.max(.12,.32-agility*.002) then return end; lastAttack[plr]=os.clock()
 local ch=plr.Character; local root=ch and ch:FindFirstChild('HumanoidRootPart'); local d=state(plr); if not root or not d then return end
 local best,bestDist=nil,14
 for _,enemy in ipairs(enemyFolder:GetChildren()) do
  local ecore=enemy:FindFirstChild('Torso'); local hum=enemy:FindFirstChildOfClass('Humanoid')
  if ecore and hum and hum.Health>0 then
   local delta=V3(ecore.Position.X-root.Position.X,0,ecore.Position.Z-root.Position.Z); local dist=delta.Magnitude
   if dist<bestDist+ecore.Size.X*.5 and (dist<1 or root.CFrame.LookVector:Dot(delta.Unit)>.05) then best,bestDist=hum,dist end
  end
 end
 if best then
  if best.Parent then best.Parent:SetAttribute('TargetedBy',plr.UserId) end
  local robot=d.robots[d.activeRobot]; local strength=(d.training and d.training.Strength or 0)
  best:TakeDamage(((robot and robot.power or 8)*1.8+(tonumber(combo) or 0)*2+strength*.8)*(d.titanActive and 100 or (d.adminStrength or 1)))
 end
 local bestRobot,bestRobotDist=nil,14
 if math.abs(root.Position.X)<=500 and math.abs(root.Position.Z)<=500 then
  for _,robotModel in ipairs(companionFolder:GetChildren()) do
   local ownerId=robotModel:GetAttribute('OwnerUserId'); local core=robotModel.PrimaryPart
   if ownerId and ownerId~=plr.UserId and core and robotModel.Parent then
    local delta=V3(core.Position.X-root.Position.X,0,core.Position.Z-root.Position.Z); local dist=delta.Magnitude
    if dist<bestRobotDist+core.Size.X*.5 and (dist<1 or root.CFrame.LookVector:Dot(delta.Unit)>.05) then bestRobot,bestRobotDist=robotModel,dist end
   end
  end
 end
 if bestRobot then
  local hp=(bestRobot:GetAttribute('Health') or 100)-((d.robots[d.activeRobot] and d.robots[d.activeRobot].power or 8)*2*(d.titanActive and 100 or (d.adminStrength or 1)))
  bestRobot:SetAttribute('Health',hp)
  local owner=Players:GetPlayerByUserId(bestRobot:GetAttribute('OwnerUserId'))
  if owner then notify(owner,plr.Name..' is attacking your robot! '..math.max(0,hp)..' HP left') end
  if hp<=0 then
   local ownerId=bestRobot:GetAttribute('OwnerUserId'); bestRobot:Destroy()
   local owner=Players:GetPlayerByUserId(ownerId)
   if owner then notify(owner,'YOUR ROBOT WAS DEFEATED • rebuilding in 12 seconds'); task.delay(12,function() if owner.Parent then makeCompanion(owner) end end) end
  end
 end
end)
------------------------------------------------------------------------------------------
-- PROGRESSION: recipes, state, actions  (data format and DataStore key unchanged)
------------------------------------------------------------------------------------------
local recipes={
 ['Scrapling']={cost={Scrap=12,Bolts=5},level=1,power=8,desc='Starter scavenger'},
 ['Earth Defender']={cost={Scrap=25,Steel=12,Rubber=8,Battery=4},level=1,power=16,desc='Armoured all-rounder'},
 ['Sand Striker']={cost={['Heat Alloy']=18,Silicon=12,['Power Cell']=5,Copper=10},level=2,power=25,desc='Fast desert fighter'},
 ['Snow Guardian']={cost={Titanium=22,['Cryo Circuit']=12,Processor=5,Steel=18},level=3,power=36,desc='Heavy defensive robot'},
 ['Fire Destroyer']={cost={['Plasma Core']=20,['Heat Alloy']=25,['Rare Processor']=8,Titanium=20},level=4,power=55,desc='Endgame assault robot'},
 ['Ronin Samurai']={cost={Steel=45,Copper=30,Processor=8,['Cryo Circuit']=8},level=1,power=32,desc='Crimson kabuto, gold crest, layered sode armour and katana'},
 ['Shogun Sentinel']={cost={Titanium=65,Steel=80,['Rare Processor']=12,['Power Cell']=20},level=1,power=68,desc='Elite shogun armour with banner, ornate crest and twin katana'},
}
local baseCosts={[2]={Scrap=80,Steel=25,Bolts=35},[3]={Steel=90,Copper=60,Processor=12},[4]={Titanium=100,['Power Cell']=60,['Cryo Circuit']=30},[5]={['Plasma Core']=50,['Rare Processor']=35,Titanium=150}}
local factoryMachineDefs={
 HeadLine={title='Starter Head Conveyor',desc='Your first free head production line. Choose a brain pattern for your companion.',search='Start here at your factory.',cost={},output='One selected robot head',input='No materials for the starter head'},
 Extractor={title='Scrap Extractor',desc='Breaks recovered scrap into reusable raw materials.',search='Earth outskirts, roadside wrecks and abandoned farms',cost={Scrap=40,Bolts=20},output='8 Scrap + 2 Copper',input='1 Battery + 3 Scrap'},
 PartsDropper={title='Parts Press',desc='Presses prepared metal stock into fasteners and structural pieces.',search='Industrial wrecks and workshop containers',cost={Scrap=60,Steel=25},output='8 Bolts + 2 Steel',input='4 Steel + 2 Copper'},
 AssemblyLine={title='Robot Assembly Line',desc='Builds a complete robot from a blueprint and component stock.',search='Build after your refinery and parts press are running',cost={Steel=70,Processor=4},output='Completed robot blueprint',input='Blueprint-specific materials'},
 UpgradeCradle={title='Robot Upgrade Cradle',desc='Holds your companion while you install stronger systems.',search='Produce Steel and Processors first',cost={Steel=45,Copper=25,Processor=3},output='Robot level upgrades',input='Steel + Copper + Processors'},
 Refinery={title='Scrap Refinery',desc='Smelts recovered scrap into steel, bolts and copper.',search='Earth outskirts and industrial scrap piles',cost={Scrap=50,Copper=20,Battery=5},output='5 Steel + 5 Bolts + 3 Copper',input='10 Scrap'},
 ResearchLab={title='Research Lab',desc='Unlocks advanced production recipes and future factory tiers.',search='Electronics caches, offices and research facilities',cost={Steel=80,Processor=8,Silicon=20},output='Research XP and future blueprints',input='3 Processors + 10 Copper'}
}
local function spawnFactoryMachine(plr,name)
 local slot=plr:GetAttribute('FactoryPlot'); local plot=slot and plotModels[slot]; if not plot then return end
 local old=plot:FindFirstChild('Machine_'..name); if old then old:Destroy() end
 local positions={HeadLine={1,1},Extractor={2,1},PartsDropper={3,1},AssemblyLine={1,2},UpgradeCradle={2,2},Refinery={3,2},ResearchLab={0,2}}; local pos=positions[name] or {1,1}; local def=plotDefs[slot]
 local x=def.x-32+(pos[1]-1)*32; local z=def.z+(pos[2]==1 and -23 or 23)
 local model=Instance.new('Model'); model.Name='Machine_'..name; model.Parent=plot; local col=(name=='ResearchLab') and PAL.cyan or ((name=='AssemblyLine') and PAL.gold or PAL.steel)
 part(model,'MachineBase',V3(22,1.5,22),CF(x,Y0+.9,z),PAL.darkSteel,MAT.Metal)
 part(model,'ConveyorFrame',V3(9,.65,17),CF(x,Y0+2,z+1),PAL.darkSteel,MAT.Metal)
 part(model,'ConveyorBelt',V3(7,.18,15),CF(x,Y0+2.42,z+1),RGB(22,27,30),MAT.Rubber)
 for _,sx in ipairs({-4.5,4.5}) do part(model,'ConveyorRail',V3(.45,1,17),CF(x+sx,Y0+2.8,z+1),PAL.lightSteel,MAT.Metal) end
 for i=0,7 do local roller=part(model,'ConveyorRoller',V3(7.1,.55,.55),CF(x,Y0+2.4,z-6+i*2),PAL.steel,MAT.Metal); roller.Shape=Enum.PartType.Cylinder; roller.CFrame=roller.CFrame*ANG(0,0,PI/2) end
 part(model,'MachineHousing',V3(12,8,8),CF(x,Y0+6,z-5),col,MAT.Metal)
 part(model,'MachineFace',V3(8,5,.25),CF(x,Y0+6,z-9.15),PAL.ink,MAT.Metal)
 local g=deco(model,'MachineStatus',V3(5,.35,.3),CF(x,Y0+8,z-9.35),col,MAT.Neon); glow(g,col,1,20)
 for _,side in ipairs({-1,1}) do local bx=x+side*6.8; part(model,'RobotArmPedestal',V3(2,1.2,2),CF(bx,Y0+3.1,z+1),PAL.darkSteel,MAT.Metal); local lower=part(model,'RobotArmLower',V3(1.1,4.2,1.1),CF(bx,Y0+5.5,z+1),PAL.lightSteel,MAT.Metal); lower.CFrame=lower.CFrame*ANG(0,0,RAD(side*18)); ball(model,'RobotArmJoint',1.5,CF(bx-side*.4,Y0+7.6,z+1),col,MAT.Metal); local upper=part(model,'RobotArmUpper',V3(1,3.5,1),CF(bx-side*1.3,Y0+8.6,z+1),PAL.lightSteel,MAT.Metal); upper.CFrame=upper.CFrame*ANG(0,0,RAD(-side*32)); part(model,'RobotGripper',V3(2,.6,1.4),CF(bx-side*2.4,Y0+10.2,z+1),col,MAT.Metal) end
 local sign=part(model,'MachineLabel',V3(18,2,.3),CF(x,Y0+11.5,z-5),PAL.ink,MAT.Metal); label(sign,Enum.NormalId.Back,string.upper(name),col,Enum.Font.GothamBlack)
local prompt=Instance.new('ProximityPrompt'); prompt.ActionText='Manage machine'; prompt.ObjectText=factoryMachineDefs[name].title; prompt.MaxActivationDistance=12; prompt.RequiresLineOfSight=false; prompt.Parent=sign; prompt.Triggered:Connect(function(user) if user==plr then OpenStation:FireClient(user,'Base') end end)
 return model
end
renderFactoryMachine=spawnFactoryMachine
local function spawnFactoryUpgrade(plr,level)
 local slot=plr:GetAttribute('FactoryPlot'); local plot=slot and plotModels[slot]; local def=slot and plotDefs[slot]; if not plot or not def then return end
 local old=plot:FindFirstChild('FactoryExpansion_'..level); if old then old:Destroy() end
 local m=Instance.new('Model'); m.Name='FactoryExpansion_'..level; m.Parent=plot; local x,z=def.x,def.z
 if level==2 then
  part(m,'RoofCanopy',V3(98,1.2,76),CF(x,Y0+19,z-2),PAL.darkSteel,MAT.Metal)
  for _,sx in ipairs({-47,47}) do for _,sz in ipairs({-36,32}) do part(m,'CanopyColumn',V3(1.6,19,1.6),CF(x+sx,Y0+9.5,z+sz),PAL.steel,MAT.Metal) end end
  local lamp=deco(m,'FactoryRoofLight',V3(38,.3,2),CF(x,Y0+18.2,z-2),PAL.cyan,MAT.Neon); glow(lamp,PAL.cyan,1.1,44)
 elseif level==3 then
  for _,sx in ipairs({-43,43}) do part(m,'OverheadGantryLeg',V3(2.4,30,2.4),CF(x+sx,Y0+15,z-3),PAL.hazard,MAT.Metal) end
  part(m,'OverheadGantryBeam',V3(88,2.5,3),CF(x,Y0+30,z-3),PAL.hazard,MAT.Metal)
  local trolley=part(m,'GantryTrolley',V3(7,2,5),CF(x,Y0+28.5,z-3),PAL.darkSteel,MAT.Metal)
  local cable=part(m,'GantryCable',V3(.35,12,.35),CF(x,Y0+21,z-3),PAL.lightSteel,MAT.Metal); cable.Shape=Enum.PartType.Cylinder
  part(m,'GantryHook',V3(2,1,2),CF(x,Y0+14.5,z-3),PAL.gold,MAT.Metal)
 elseif level==4 then
  for _,sx in ipairs({-43,43}) do
   part(m,'StorageRackFrame',V3(2,12,24),CF(x+sx,Y0+6,z+13),PAL.steel,MAT.Metal)
   for _,y in ipairs({3,7,11}) do part(m,'StorageRackShelf',V3(8,.6,24),CF(x+sx*.82,Y0+y,z+13),PAL.darkSteel,MAT.Metal) end
  end
  local sign=part(m,'WarehouseExpansionSign',V3(22,4,.6),CF(x,Y0+12,z+40),PAL.ink,MAT.Metal); label(sign,Enum.NormalId.Back,'EXPANDED PARTS STORAGE',PAL.gold,Enum.Font.GothamBlack)
 elseif level==5 then
  part(m,'SecondAssemblyLane',V3(12,.5,62),CF(x,Y0+2.2,z-4),PAL.darkSteel,MAT.Metal)
  for i=0,11 do local r=part(m,'SecondLaneRoller',V3(11,.5,.5),CF(x,Y0+2.5,z-33+i*5),PAL.steel,MAT.Metal); r.Shape=Enum.PartType.Cylinder; r.CFrame=r.CFrame*ANG(0,0,PI/2) end
  local sign=part(m,'AutomationControl',V3(14,7,2),CF(x,Y0+4,z+39),PAL.darkSteel,MAT.Metal); label(sign,Enum.NormalId.Front,'AUTOMATION\nCONTROL',PAL.cyan,Enum.Font.GothamBlack)
 end
end

local function animateFactoryCycle(plr,name,duration)
 local slot=plr:GetAttribute('FactoryPlot'); local plot=slot and plotModels[slot]; local model=plot and plot:FindFirstChild('Machine_'..name); if not model then return end
 local deadline=os.clock()+(duration or 20)
 task.spawn(function()
  while os.clock()<deadline and model.Parent do
   for _,roller in ipairs(model:GetChildren()) do if roller.Name=='ConveyorRoller' then roller.CFrame=roller.CFrame*ANG(RAD(12),0,0) end end
   task.wait(.05)
  end
 end)
 task.spawn(function()
  while os.clock()<deadline and model.Parent do
   local pivot=model:GetPivot().Position
   local item=part(model,'MovingWorkpiece',V3(1.4,1.1,1.4),CF(pivot.X,Y0+3.35,pivot.Z+8),PAL.gold,MAT.Metal); item.CanCollide=false
   local tween=TweenService:Create(item,TweenInfo.new(3.2,Enum.EasingStyle.Linear),{CFrame=CF(pivot.X,Y0+3.35,pivot.Z-6)}); tween:Play(); tween.Completed:Wait(); if item.Parent then item:Destroy() end
   task.wait(.15)
  end
 end)
 task.spawn(function()
  local arm=model:FindFirstChild('RobotArmUpper'); if not arm then return end; local home=arm.CFrame
  while os.clock()<deadline and arm.Parent do
   local down=home*ANG(RAD(28),0,RAD(22)); local t1=TweenService:Create(arm,TweenInfo.new(.55,Enum.EasingStyle.Sine),{CFrame=down}); t1:Play(); t1.Completed:Wait()
   local t2=TweenService:Create(arm,TweenInfo.new(.55,Enum.EasingStyle.Sine),{CFrame=home}); t2:Play(); t2.Completed:Wait()
  end
 end)
end

local function isAtOwnFactory(plr)
 local slot=plr:GetAttribute('FactoryPlot'); local def=slot and plotDefs[slot]
 local root=plr.Character and plr.Character:FindFirstChild('HumanoidRootPart')
 return def~=nil and root~=nil and (root.Position-V3(def.x,Y0,def.z)).Magnitude<=100
end

local function fresh()
 return {materials={Scrap=0,Bolts=0,Copper=0,Rubber=0,Battery=0,Steel=0,Silicon=0,['Heat Alloy']=0,['Power Cell']=0,Titanium=0,['Cryo Circuit']=0,Processor=0,['Plasma Core']=0,['Rare Processor']=0},robots={},activeRobot='Unbuilt',baseLevel=1,xp=0,transport='None',packLevel=1,carriedUnits=0,carriedMaterials={},training={Strength=0,Stamina=0,Agility=0},trainingMode=nil,leagueRank=1,leagueWins=0,titanActive=false,factoryMachines={HeadLine=false,Extractor=false,PartsDropper=false,AssemblyLine=false,UpgradeCradle=false,Refinery=false,ResearchLab=false},factoryRunning={},inExpedition=false,brainType='Unassigned'}
end
send=function(plr) if playerData[plr] then StateChanged:FireClient(plr,pack(playerData[plr],plr)) end end
local biomesPublic={}
for name,b in pairs(biomeInfo) do biomesPublic[name]={level=b.level,desc=b.desc,materials=b.materials} end
local function applyAdminCharacter(plr)
 local d=playerData[plr]; local ch=plr.Character; if not d or not ch then return end
 local hum=ch:FindFirstChildOfClass('Humanoid')
 if hum then hum.WalkSpeed=16*(d.adminSpeed or 1) end
 for _,obj in ipairs(ch:GetDescendants()) do
  if obj:IsA('BasePart') or obj:IsA('Decal') then
   if d.adminInvisible then
    if obj:GetAttribute('RSAdminOriginalTransparency')==nil then obj:SetAttribute('RSAdminOriginalTransparency',obj.Transparency) end
    obj.Transparency=1
   else
    local original=obj:GetAttribute('RSAdminOriginalTransparency')
    if original~=nil then obj.Transparency=original; obj:SetAttribute('RSAdminOriginalTransparency',nil) end
   end
  end
 end
 if hum then hum.DisplayDistanceType=d.adminInvisible and Enum.HumanoidDisplayDistanceType.None or Enum.HumanoidDisplayDistanceType.Viewer end
 plr:SetAttribute('RSAdminFly',d.adminFly==true)
end
carryCapacity=function(d) return 10+((d.packLevel or 1)-1)*8+((d.transport=='Pushbike') and 18 or ((d.transport=='Motorbike') and 42 or ((d.transport=='Car') and 90 or 0))) end
pack=function(d,plr) return {baseLevel=tonumber(d.baseLevel) or 1,materials=d.materials,carriedMaterials=d.carriedMaterials or {},assemblyBusy=d.assemblyBusy,robots=d.robots,activeRobot=d.activeRobot,xp=d.xp,transport=d.transport or 'None',packLevel=d.packLevel or 1,carriedUnits=d.carriedUnits or 0,carryCapacity=carryCapacity(d),training=d.training or {Strength=0,Stamina=0,Agility=0},trainingMode=d.trainingMode,leagueRank=d.leagueRank or 1,leagueWins=d.leagueWins or 0,titanActive=d.titanActive==true,factoryMachines=d.factoryMachines or {},brainType=d.brainType or 'Unassigned',factoryRunning=d.factoryRunning or {},inExpedition=d.inExpedition==true,factoryMachineDefs=factoryMachineDefs,unlimitedSupplies=d.ownerUnlimitedSupplies==true,isOwner=isExperienceOwner(plr),adminSpeed=d.adminSpeed or 1,adminStrength=d.adminStrength or 1,adminFly=d.adminFly==true,adminInvisible=d.adminInvisible==true,recipes=recipes,baseCosts=baseCosts,biomes=biomesPublic} end
local function hasCost(d,c) if d.ownerUnlimitedSupplies then return true end; for k,v in pairs(c) do if (d.materials[k] or 0)<v then return false,k,v end end return true end
local function spend(d,c) if d.ownerUnlimitedSupplies then return end; for k,v in pairs(c) do d.materials[k]=(d.materials[k] or 0)-v end end

GetState.OnServerInvoke=function(plr) return pack(state(plr) or fresh(),plr) end
Action.OnServerInvoke=function(plr,action,arg)
 local d=state(plr); if not d then return {ok=false,message='Data still loading'} end
 if action=='SetTestResources' then
  if not isExperienceOwner(plr) then return {ok=false,message='Owner-only testing setting'} end
  d.ownerUnlimitedSupplies=(arg==true); send(plr)
  return {ok=true,message=d.ownerUnlimitedSupplies and 'TEST MODE ON • crafting and upgrades are free for you' or 'TEST MODE OFF • normal resource costs restored'}
 elseif action=='AdminTitan' then
   if not isExperienceOwner(plr) then return {ok=false,message='Owner-only Titan'} end
   d.titanActive=(arg==true)
   if d.titanActive then local made=spawnOwnerTitan(plr); if not made then d.titanActive=false; return {ok=false,message='Could not load your Roblox avatar for the Titan'} end else local old=companionFolder:FindFirstChild('OwnerTitan_'..plr.UserId); if old then old:Destroy() end end
   send(plr); return {ok=true,message=d.titanActive and 'TITAN SAMURAI DEPLOYED' or 'Titan recalled'}
  elseif action=='AdminSetSpeed' or action=='AdminSetStrength' or action=='AdminSetFly' or action=='AdminSetInvisible' or action=='AdminReset' then
  if not isExperienceOwner(plr) then return {ok=false,message='Owner-only admin tool'} end
  if action=='AdminSetSpeed' then
   local v=tonumber(arg); if not ({[1]=true,[1.5]=true,[2.5]=true,[4]=true})[v] then return {ok=false,message='Invalid speed setting'} end
   d.adminSpeed=v; applyAdminCharacter(plr)
  elseif action=='AdminSetStrength' then
   local v=tonumber(arg); if not ({[1]=true,[2]=true,[4]=true,[8]=true})[v] then return {ok=false,message='Invalid strength setting'} end
   d.adminStrength=v
  elseif action=='AdminSetFly' then d.adminFly=(arg==true); applyAdminCharacter(plr)
  elseif action=='AdminSetInvisible' then d.adminInvisible=(arg==true); applyAdminCharacter(plr)
  else
   d.ownerUnlimitedSupplies=false; d.adminSpeed=1; d.adminStrength=1; d.adminFly=false; d.adminInvisible=false; applyAdminCharacter(plr)
  end
  send(plr); return {ok=true,message='Admin settings updated'}
 elseif action=='DeployExpedition' then
  if d.inExpedition then return {ok=false,message='You are already deployed. Extract first.'} end
  local root=plr.Character and plr.Character:FindFirstChild('HumanoidRootPart'); if not root then return {ok=false,message='Character is not ready'} end
  d.inExpedition=true; root.CFrame=CF(0,groundY(0,-900)+5,-900); send(plr)
  return {ok=true,message='EXPEDITION STARTED • loot is at risk until you extract'}
 elseif action=='ExtractLoot' then
  if not d.inExpedition then return {ok=false,message='You are not on an expedition'} end
  d.materials=d.materials or {}; for k,v in pairs(d.carriedMaterials or {}) do d.materials[k]=(d.materials[k] or 0)+v end
  d.carriedMaterials={}; d.carriedUnits=0; d.inExpedition=false
  local slot=plr:GetAttribute('FactoryPlot'); local pad=slot and plotSpawnPads[slot]; local root=plr.Character and plr.Character:FindFirstChild('HumanoidRootPart')
  if root and pad then root.CFrame=pad.CFrame*CF(0,5,0) end
  send(plr); return {ok=true,message='EXTRACTION SUCCESSFUL • loot secured in your factory warehouse'}
 elseif action=='BuyFactoryMachine' then
  if not isAtOwnFactory(plr) then return {ok=false,message='Return to your own factory plot to purchase machinery'} end
  local def=factoryMachineDefs[arg]; if not def then return {ok=false,message='Unknown factory machine'} end
  d.factoryMachines=d.factoryMachines or fresh().factoryMachines; if d.factoryMachines[arg] then return {ok=false,message='You already own this machine'} end
  local ok,k,v=hasCost(d,def.cost); if not ok then return {ok=false,message='Machine needs '..v..' '..k} end
  spend(d,def.cost); d.factoryMachines[arg]=true; spawnFactoryMachine(plr,arg); send(plr); return {ok=true,message=def.title..' purchased and installed on your factory plot'}
 elseif action=='ChooseBrain' then
  local brains={Strategic=true,Aggressive=true,Guardian=true}; if not brains[arg] then return {ok=false,message='Unknown robot brain'} end
  d.brainType=arg; d.robots=d.robots or {}; d.robots.Scrapling={power=8,level=1}; d.activeRobot='Scrapling'; makeCompanion(plr); send(plr); return {ok=true,message=arg..' brain selected • your Scrapling head is installed'}
 elseif action=='StartFactoryMachine' then
  if not isAtOwnFactory(plr) then return {ok=false,message='You must be at your own factory to operate this machine'} end
  local cycles={Extractor={input={Battery=1,Scrap=3},output={Scrap=8,Copper=2}},PartsDropper={input={Steel=4,Copper=2},output={Bolts=8,Steel=2}},Refinery={input={Scrap=10},output={Steel=5,Bolts=5,Copper=3}}}; local cycle=cycles[arg]
  if not cycle or not (d.factoryMachines and d.factoryMachines[arg]) then return {ok=false,message='Purchase this machine first'} end
  d.factoryRunning=d.factoryRunning or {}; if d.factoryRunning[arg] then return {ok=false,message='Machine cycle already running'} end
  for k,v in pairs(cycle.input) do if (d.materials[k] or 0)<v and not d.ownerUnlimitedSupplies then return {ok=false,message='Load '..v..' '..k..' to start this machine'} end end
  spend(d,cycle.input); d.factoryRunning[arg]=true; send(plr); animateFactoryCycle(plr,arg,math.max(8,20-(d.baseLevel-1)*2)); notify(plr,arg..' started • conveyor running • '..tostring(math.max(8,20-(d.baseLevel-1)*2))..' seconds')
  task.delay(20,function() if plr.Parent and playerData[plr]==d and d.factoryRunning and d.factoryRunning[arg] then for k,v in pairs(cycle.output) do d.materials[k]=(d.materials[k] or 0)+v end; d.factoryRunning[arg]=nil; notify(plr,arg..' cycle complete • materials delivered to depot'); send(plr) end end)
  return {ok=true,message='Machine running • collect output in 20 seconds'}
 elseif action=='CraftRobot' then
  if not isAtOwnFactory(plr) then return {ok=false,message='Return to your factory assembly line to build a robot'} end
  if not (d.factoryMachines and d.factoryMachines.AssemblyLine) then return {ok=false,message='Purchase the Robot Assembly Line on your factory plot first'} end
  local r=recipes[arg]; if not r then return {ok=false,message='Unknown robot'} end
  if d.assemblyBusy then return {ok=false,message='The conveyor is already assembling '..d.assemblyBusy} end
  if d.robots[arg] then return {ok=false,message='You already own '..arg} end
  if d.baseLevel<r.level then return {ok=false,message='Upgrade your base to level '..r.level} end
  local ok,k,v=hasCost(d,r.cost); if not ok then return {ok=false,message='Need '..v..' '..k} end
  spend(d,r.cost); d.assemblyBusy=arg; send(plr); animateFactoryCycle(plr,'AssemblyLine',7); notify(plr,'CONVEYOR STARTED • '..arg..' is being assembled')
  task.delay(7,function()
   if plr.Parent and state(plr)==d and d.assemblyBusy==arg then
    d.robots[arg]={power=r.power,level=1}; d.activeRobot=arg; d.assemblyBusy=nil
    makeCompanion(plr); notify(plr,'ASSEMBLY COMPLETE • '..arg..' is ready'); send(plr)
   end
  end)
  return {ok=true,message='Conveyor started • '..arg..' will be ready in 7 seconds'}
 elseif action=='EquipRobot' then
  if d.robots[arg] then d.activeRobot=arg; makeCompanion(plr); send(plr); return {ok=true,message='Equipped '..arg} end
  return {ok=false,message='You have not built that robot yet'}
 elseif action=='UpgradeBase' then
  if not isAtOwnFactory(plr) then return {ok=false,message='Factory expansions can only be purchased at your own plot'} end
  local nextLevel=d.baseLevel+1; local cost=baseCosts[nextLevel]
  if not cost then return {ok=false,message='Your robot warehouse is fully upgraded'} end
  local ok,k,v=hasCost(d,cost); if not ok then return {ok=false,message='Need '..v..' '..k} end
  spend(d,cost); d.baseLevel=nextLevel; spawnFactoryUpgrade(plr,nextLevel); send(plr); return {ok=true,message='Factory expanded to level '..nextLevel}
 elseif action=='SpawnBike' then
  if not d.transport or d.transport=='None' then return {ok=false,message='Buy a pushbike first'} end
  spawnBike(plr,d.transport); return {ok=true,message=d.transport..' spawned beside you'}
 elseif action=='DespawnBike' then
  local bike=vehicleFolder:FindFirstChild(tostring(plr.UserId)); if bike then bike:Destroy() end; return {ok=true,message='Bike stored'}
 elseif action=='BuyBike' then
  if d.transport~='None' then return {ok=false,message='You already own a bike'} end
  local cost={Scrap=25,Bolts=12}; local ok,k,v=hasCost(d,cost); if not ok then return {ok=false,message='Garage needs '..v..' '..k} end
  spend(d,cost); d.transport='Pushbike'; spawnBike(plr,'Pushbike'); send(plr); return {ok=true,message='Pushbike purchased • ride it from the garage'}
 elseif action=='BuyMotorbike' then
  if d.baseLevel<3 then return {ok=false,message='Upgrade your yard to Industrial level first'} end
  if d.transport=='Motorbike' then return {ok=false,message='You already own the motorbike'} end
  local cost={Steel=40,Rubber=20,Battery=10}; local ok,k,v=hasCost(d,cost); if not ok then return {ok=false,message='Garage needs '..v..' '..k} end
  spend(d,cost); d.transport='Motorbike'; spawnBike(plr,'Motorbike'); send(plr); return {ok=true,message='Motorbike purchased • faster travel unlocked'}
 elseif action=='DepositLoad' then if d.inExpedition then return {ok=false,message='You must extract at the marked return point to secure expedition loot'} end; d.materials=d.materials or {}; for k,v in pairs(d.carriedMaterials or {}) do d.materials[k]=(d.materials[k] or 0)+v end; d.carriedMaterials={}; d.carriedUnits=0; send(plr); return {ok=true,message='Load deposited at the depot • backpack emptied'}
 elseif action=='UpgradePack' then
  local level=d.packLevel or 1; if level>=5 then return {ok=false,message='Backpack is fully upgraded'} end
  local cost={Scrap=25*level,Bolts=10*level}; local ok,k,v=hasCost(d,cost); if not ok then return {ok=false,message='Backpack upgrade needs '..v..' '..k} end
  spend(d,cost); d.packLevel=level+1; send(plr); return {ok=true,message='Backpack upgraded • capacity increased'}
 elseif action=='UpgradeRobot' then
  if not isAtOwnFactory(plr) then return {ok=false,message='Robot upgrades must be installed at your own service cradle'} end
  if not (d.factoryMachines and d.factoryMachines.UpgradeCradle) then return {ok=false,message='Purchase the Robot Upgrade Cradle on your factory plot first'} end
  local robot=d.robots[d.activeRobot]; if not robot then return {ok=false,message='No active robot selected'} end
  if (robot.level or 1)>=5 then return {ok=false,message='Robot is fully upgraded'} end
  local level=robot.level or 1; local cost={Steel=15*level,Copper=10*level,Processor=2*level}; local ok,k,v=hasCost(d,cost); if not ok then return {ok=false,message='Upgrade machine needs '..v..' '..k} end
  spend(d,cost); robot.level=level+1; robot.power=(robot.power or 8)+6*level; makeCompanion(plr); send(plr); return {ok=true,message=d.activeRobot..' upgraded to Mk '..robot.level}
 elseif action=='StartTraining' then
  local modes={['Punch bag']='Strength',['Weight training']='Strength',['Agility treadmill']='Agility'}
  if not modes[arg] then return {ok=false,message='Unknown training station'} end
  d.training=d.training or {Strength=0,Stamina=0,Agility=0}; d.trainingMode=arg; send(plr); return {ok=true,message='Training started: '..arg}
 elseif action=='StopTraining' then d.trainingMode=nil; send(plr); return {ok=true,message='Training stopped'}
 elseif action=='ChallengeLeague' then
  local rank=math.clamp(tonumber(d.leagueRank) or 1,1,5)
  for _,enemy in ipairs(enemyFolder:GetChildren()) do if enemy:GetAttribute('LeagueOwner')==plr.UserId then local eh=enemy:FindFirstChildOfClass('Humanoid'); if eh and eh.Health>0 then return {ok=false,message='Defeat your current league opponent first'} end end end
  local biome=LEAGUE_BIOMES[math.min(rank,4)]; local root=plr.Character and plr.Character:FindFirstChild('HumanoidRootPart'); local pos=root and (root.Position+root.CFrame.LookVector*24) or V3(0,0,-20)
  local foe=makeEnemy(biome,V3(pos.X,groundY(pos.X,pos.Z),pos.Z),plr.UserId,rank); foe.Name='League_'..rank..'_'..LEAGUE_NAMES[rank]
  for _,ui in ipairs(foe:GetDescendants()) do if ui:IsA('TextLabel') then ui.Text=string.upper(LEAGUE_NAMES[rank])..'  •  RANK '..rank end end
  local eh=foe:FindFirstChildOfClass('Humanoid')
  return {ok=true,message='League opponent deployed: '..LEAGUE_NAMES[rank]..' • find it and fight!'}
 elseif action=='RefineScrap' then
  if not isAtOwnFactory(plr) then return {ok=false,message='Return to your own refinery'} end
  if not (d.factoryMachines and d.factoryMachines.Refinery) then return {ok=false,message='Purchase the Scrap Refinery on your factory plot first'} end
  local cost={Scrap=10}; local ok,k,v=hasCost(d,cost); if not ok then return {ok=false,message='Refinery needs '..v..' '..k} end
  spend(d,cost); d.materials.Steel=(d.materials.Steel or 0)+5; d.materials.Bolts=(d.materials.Bolts or 0)+5; d.materials.Copper=(d.materials.Copper or 0)+3; d.xp+=10
  send(plr); return {ok=true,message='Scrap processed • +5 Steel, +5 Bolts, +3 Copper'}
 elseif action=='Research' then
  if not isAtOwnFactory(plr) then return {ok=false,message='Research must be performed at your own factory'} end
  if not (d.factoryMachines and d.factoryMachines.ResearchLab) then return {ok=false,message='Purchase the Research Lab on your factory plot first'} end
  local cost={Processor=3,Copper=10}; local ok,k,v=hasCost(d,cost); if not ok then return {ok=false,message='Research needs '..v..' '..k} end
  spend(d,cost); d.xp+=30; send(plr); return {ok=true,message='Research complete • +30 XP'}
 end
 return {ok=false,message='Unknown action'}
end

-- Physical factory purchase plates; construction is done on the plot, not in the menu.
local function createFactoryBuildPads(slot)
 local plot=plotModels[slot]; local def=plotDefs[slot]
 if not plot or not def then return end
 local existing=plot:FindFirstChild('FactoryPurchasePlates'); if existing then existing:Destroy() end
 local folderPads=Instance.new('Folder'); folderPads.Name='FactoryPurchasePlates'; folderPads.Parent=plot
 -- Show only the next machine in the factory progression. New plates appear after each purchase.
 local order={'HeadLine','Extractor','Refinery','PartsDropper','AssemblyLine','UpgradeCradle','ResearchLab'}
 local owned=playerData
 local owner=nil
 for plr,assigned in pairs(plotAssignments) do if assigned==slot then owner=plr; break end end
 local data=owner and playerData[owner]
 if not data then return end
 data.factoryMachines=data.factoryMachines or fresh().factoryMachines
 local machine=nil
 for _,candidate in ipairs(order) do
  if not data.factoryMachines[candidate] then machine=candidate; break end
 end
 if not machine then return end
 local isStarter=machine=='HeadLine'
 local defn=factoryMachineDefs[machine]
 local x,z=def.x,Y0 and def.z+34 or def.z+34
 local color=isStarter and RGB(48,210,112) or PAL.gold
 local plate=part(folderPads,'NextBuyPlate_'..machine,V3(18,.8,8),CF(x,Y0+.4,z),color,MAT.Neon)
 plate.TopSurface=Enum.SurfaceType.Smooth; plate.BottomSurface=Enum.SurfaceType.Smooth
 local rim=part(folderPads,'NextBuyPlateRim',V3(19,.18,9),CF(x,Y0+.08,z),color,MAT.Metal); rim.CanCollide=false; rim.Transparency=.12
 local costText='FREE • CLAIM STARTER HEAD LINE'
 if not isStarter then
  local entries={}
  for material,amount in pairs((defn and defn.cost) or {}) do table.insert(entries,tostring(amount)..' '..material) end
  table.sort(entries); costText=table.concat(entries,' + ')
 end
 label(plate,Enum.NormalId.Top,isStarter and 'STEP ON / PRESS E • FREE HEAD LINE' or 'NEXT MACHINE • PRESS E TO BUY',PAL.ink,Enum.Font.GothamBlack)
 local beacon=deco(folderPads,'NextPlateBeacon',V3(.8,3.5,.8),CF(x,Y0+2.4,z),color,MAT.Neon); glow(beacon,color,1.5,18)
 local sign=part(folderPads,'NextPurchaseSign',V3(13,1.2,.3),CF(x,Y0+4.2,z),PAL.ink,MAT.Metal)
 local signText=isStarter and 'FREE STARTER HEAD LINE' or (string.upper(defn.title)..'\n'..costText)
 label(sign,Enum.NormalId.Front,signText,isStarter and RGB(110,255,160) or PAL.gold,Enum.Font.GothamBlack)
 local billboard=Instance.new('BillboardGui'); billboard.Name='NextPurchaseBillboard'; billboard.Adornee=sign; billboard.Size=UDim2.fromOffset(260,58); billboard.StudsOffset=V3(0,1.6,0); billboard.AlwaysOnTop=true; billboard.MaxDistance=90; billboard.Parent=sign
 local billboardText=Instance.new('TextLabel'); billboardText.Size=UDim2.fromScale(1,1); billboardText.BackgroundColor3=PAL.ink; billboardText.BackgroundTransparency=.08; billboardText.Text=signText; billboardText.TextColor3=isStarter and RGB(110,255,160) or PAL.gold; billboardText.Font=Enum.Font.GothamBlack; billboardText.TextSize=14; billboardText.TextWrapped=true; billboardText.Parent=billboard
 local billboardCorner=Instance.new('UICorner'); billboardCorner.CornerRadius=UDim.new(0,8); billboardCorner.Parent=billboardText
 local prompt=Instance.new('ProximityPrompt')
 prompt.ActionText=isStarter and 'CLAIM FREE HEAD LINE' or ('BUY • '..costText)
 prompt.ObjectText=isStarter and 'STARTER HEAD LINE' or defn.title
 prompt.HoldDuration=.2; prompt.MaxActivationDistance=18; prompt.RequiresLineOfSight=false; prompt.KeyboardKeyCode=Enum.KeyCode.E; prompt.Parent=plate
 local function activatePurchase(plr)
  if plotAssignments[plr]~=slot then Notify:FireClient(plr,'This is not your factory plot.'); return end
  local d=playerData[plr]; if not d then return end
  d.factoryMachines=d.factoryMachines or fresh().factoryMachines
  if d.factoryMachines[machine] then Notify:FireClient(plr,'You already own this machine.'); return end
  if machine=='HeadLine' then
   d.factoryMachines.HeadLine=true
   if not plot:FindFirstChild('Machine_HeadLine') then spawnFactoryMachine(plr,'HeadLine') end
   OpenStation:FireClient(plr,'HeadLine')
   send(plr)
   task.defer(createFactoryBuildPads,slot)
   return
  end
  if not isAtOwnFactory(plr) then Notify:FireClient(plr,'Return to your own factory plot to purchase machinery.'); return end
  local ok,k,v=hasCost(d,defn.cost)
  if not ok then Notify:FireClient(plr,'Need '..v..' '..k..' for '..defn.title..'.'); return end
  spend(d,defn.cost); d.factoryMachines[machine]=true
  spawnFactoryMachine(plr,machine); send(plr)
  Notify:FireClient(plr,defn.title..' purchased and installed.')
  task.defer(createFactoryBuildPads,slot)
 end
 prompt.Triggered:Connect(activatePurchase)
 if isStarter then
  local touchLock={}
  plate.Touched:Connect(function(hit)
   local character=hit and hit:FindFirstAncestorOfClass('Model'); local plr=character and Players:GetPlayerFromCharacter(character)
   if plr and not touchLock[plr] then
    touchLock[plr]=true; activatePurchase(plr)
    task.delay(2,function() touchLock[plr]=nil end)
   end
  end)
 end
end
-- TRAINING CYCLE: selected exercise runs continuously until the player stops it.
task.spawn(function()
 while true do
  task.wait(2)
  for plr,d in pairs(playerData) do
   local mode=d.trainingMode
   if mode and not plr:GetAttribute('MenuPaused') then
    d.training=d.training or {Strength=0,Stamina=0,Agility=0}
    if mode=='Punch bag' then d.training.Strength=math.min(100,(d.training.Strength or 0)+1); d.xp+=2
    elseif mode=='Weight training' then d.training.Strength=math.min(100,(d.training.Strength or 0)+1); d.training.Stamina=math.min(100,(d.training.Stamina or 0)+1); d.xp+=2
    elseif mode=='Agility treadmill' then d.training.Agility=math.min(100,(d.training.Agility or 0)+1); d.training.Stamina=math.min(100,(d.training.Stamina or 0)+1); d.xp+=2 end
    send(plr)
   end
  end
 end
end)

------------------------------------------------------------------------------------------
-- MENU PAUSE: the client freezes its camera/input; the server makes the pause real.
-- While paused the player is anchored and shielded, enemies ignore them, and when every
-- player is paused the whole world holds still.
------------------------------------------------------------------------------------------
local pausedAt={}
local function setPaused(plr,on)
 on=(on==true)
 if (plr:GetAttribute('MenuPaused')==true)==on then return end
 plr:SetAttribute('MenuPaused',on and true or nil)
 pausedAt[plr]=on and os.clock() or nil
 local ch=plr.Character
 if ch then
  local oldShield=ch:FindFirstChild('MenuShield'); if oldShield then oldShield:Destroy() end
  if on then local ff=Instance.new('ForceField'); ff.Name='MenuShield'; ff.Visible=false; ff.Parent=ch end
  local root=ch:FindFirstChild('HumanoidRootPart')
  if root then
   if on then root.AssemblyLinearVelocity=V3(0,0,0); root.AssemblyAngularVelocity=V3(0,0,0) end
   root.Anchored=on
  end
 end
end
SetPaused.OnServerEvent:Connect(function(plr,on) setPaused(plr,on) end)
task.spawn(function() -- safety: nobody can stay invulnerable forever
 while true do
  task.wait(5)
  for plr,t in pairs(pausedAt) do
   if os.clock()-t>300 then setPaused(plr,false); SetPaused:FireClient(plr,false) end
  end
 end
end)

------------------------------------------------------------------------------------------
-- PLAYERS: join, spawn, save
------------------------------------------------------------------------------------------
local spawnCounter=0
local function savePlayer(plr) local d=playerData[plr]; if d then d.ownerUnlimitedSupplies=nil; if STORE then pcall(function() STORE:SetAsync('u'..plr.UserId,d) end) end end end
local function onPlayer(plr)
 if playerData[plr] then return end
 local d=fresh(); d.ownerUnlimitedSupplies=nil
 if STORE then local ok,saved=pcall(function() return STORE:GetAsync('u'..plr.UserId) end); if ok and type(saved)=='table' then for k,v in pairs(saved) do d[k]=v end end end
 d.materials=d.materials or fresh().materials; d.baseLevel=math.max(1,tonumber(d.baseLevel) or 1); d.titanActive=false; d.inExpedition=false; d.factoryMachines=d.factoryMachines or fresh().factoryMachines; d.brainType=d.brainType or 'Unassigned'; d.factoryRunning={}
  if d.brainType=='Unassigned' then d.factoryMachines.HeadLine=false; d.robots=d.robots or {}; d.robots.Scrapling=nil; d.activeRobot='Unbuilt' else d.factoryMachines.HeadLine=true; d.robots=d.robots or {}; d.robots.Scrapling=d.robots.Scrapling or {power=8,level=1}; d.activeRobot=d.activeRobot or 'Scrapling' end
  for material,amount in pairs(d.materials) do if type(amount)=='number' and amount>120 then d.materials[material]=120 end end
 for _,robot in pairs(d.robots) do robot.level=math.max(1,tonumber(robot.level) or 1); robot.power=tonumber(robot.power) or 8 end
 d.packLevel=d.packLevel or 1; d.carriedUnits=d.carriedUnits or 0; d.carriedMaterials=d.carriedMaterials or {}
 d.packLevel=d.packLevel or 1; d.carriedUnits=d.carriedUnits or 0; d.carriedMaterials=d.carriedMaterials or {}; d.assemblyBusy=nil
 d.training=d.training or {Strength=0,Stamina=0,Agility=0}; d.leagueRank=d.leagueRank or 1; d.leagueWins=d.leagueWins or 0; d.trainingMode=nil; d.adminSpeed=1; d.adminStrength=1; d.adminFly=false; d.adminInvisible=false
 playerData[plr]=d
 spawnCounter+=1; local pad=assignPlayerPlot(plr) or spawnPads[(spawnCounter%3)+1]
  local slot=plr:GetAttribute('FactoryPlot'); if slot and slot>0 then createFactoryBuildPads(slot) end
  for lvl=2,d.baseLevel do spawnFactoryUpgrade(plr,lvl) end
 local function placeCharacter(ch)
  plr:SetAttribute('MenuPaused',nil); pausedAt[plr]=nil
  local root=ch:WaitForChild('HumanoidRootPart',8)
  if root then task.wait(.2); root.Anchored=false; root.CFrame=pad.CFrame*CF(0,5,0)*ANG(0,PI,0); applyAdminCharacter(plr) end
   local hum=ch:FindFirstChildOfClass('Humanoid')
   if hum then hum.Died:Connect(function()
    local data=playerData[plr]
    if data and data.inExpedition then data.carriedMaterials={}; data.carriedUnits=0; data.inExpedition=false; notify(plr,'EXPEDITION LOST • carried loot was left behind'); send(plr) end
   end) end
 end
 plr.CharacterAdded:Connect(placeCharacter)
 if plr.Character then task.spawn(placeCharacter,plr.Character) end
 refreshSharedBase(); if d.brainType~='Unassigned' then makeCompanion(plr) else spawnHeadlessIncubator(plr) end
 if d.transport and d.transport~='None' then spawnBike(plr,d.transport) end
 send(plr)
end
Players.PlayerAdded:Connect(onPlayer)
Players.PlayerRemoving:Connect(function(plr)
 local d=playerData[plr]
 if d and d.assemblyBusy then local r=recipes[d.assemblyBusy]; if r then d.robots[d.assemblyBusy]={power=r.power,level=1}; d.activeRobot=d.assemblyBusy; d.assemblyBusy=nil end end
 savePlayer(plr); playerData[plr]=nil; pausedAt[plr]=nil; plotAssignments[plr]=nil
 local c=companionFolder:FindFirstChild('Companion_'..plr.UserId); if c then c:Destroy() end
 local v=vehicleFolder:FindFirstChild(tostring(plr.UserId)); if v then v:Destroy() end
 refreshSharedBase()
end)
task.spawn(function() while true do task.wait(120); for _,plr in ipairs(Players:GetPlayers()) do savePlayer(plr) end end end)
game:BindToClose(function() for _,plr in ipairs(Players:GetPlayers()) do savePlayer(plr) end end)

------------------------------------------------------------------------------------------
-- GO LIVE
------------------------------------------------------------------------------------------
BUILDING=false
Players.CharacterAutoLoads=true
for _,plr in ipairs(Players:GetPlayers()) do
 task.spawn(function() onPlayer(plr); plr:LoadCharacter() end)
end
print('Robot Scavenger v2.0 loaded: terrain world, districted city, four samurai-patrolled regions.')
