local engine = require "engine"
local count = 0
local function check(ok, what) count = count + 1; if not ok then error("FALLITO: " .. what, 2) end end
local function with(t) local p = {}; for k,v in pairs(engine.DEFAULTS) do p[k]=v end
  for k,v in pairs(t or {}) do p[k]=v end; return p end
local function str(s,p,r) local o="" for _,v in ipairs(engine.euclid(s,p,r)) do o=o..(v and "x" or ".") end return o end

check(str(8,3) == "x..x..x.", "E(3,8) "..str(8,3))
check(str(16,4) == "x...x...x...x...", "E(4,16)")
check(str(8,3,1) == ".x..x..x", "rotazione")
for s=1,64 do for k=0,64 do local n=0
  for _,v in ipairs(engine.euclid(s,k,s//2)) do if v then n=n+1 end end
  check(n==math.min(s,k),"colpi") end end

check(engine.same(engine.render(with(),64), engine.render(with(),64)), "determinismo")
check(not engine.same(engine.render(with(),64), engine.render(with{seed=2},64)), "seme diverso")
do local e = engine.render(with(),64)
  for l=1,48 do local a,b=e[l],e[l+16]
    check((a==nil)==(b==nil) and (not a or a.note==b.note),"loop di 16") end end

-- fuzz: ogni combinazione resta nei limiti di Renoise
local r = engine.rng(42, 0)
local function int(a,b) return a+math.floor(r()*(b-a+1)) end
for _=1,20000 do
  local p = with{steps=int(1,64),pulses=int(0,64),rotation=int(0,63),step_lines=int(1,16),
    probability=r(),ghosts=r(),loop=int(0,40),melody=int(1,5),chaos=int(0,4)/4,scale=int(1,#engine.SCALES),
    root=int(0,11),octave=int(0,9),range=int(1,28),volume=int(1,127),accent=int(0,127),volume_random=r(),
    swing=int(0,2)/2,humanize=int(0,2)/2,length=int(0,20),fx=int(1,5),fx_amount=r(),seed=int(1,9999)}
  local lines, tpl = int(1,512), int(1,16)
  local n = engine.genome_length(p,lines)
  local m = engine.mutate(engine.no_mutations(), n, r(), r)
  local scale = {}; for _,x in ipairs(engine.SCALES[p.scale].notes) do scale[(x+p.root)%12]=true end
  for l,e in pairs(engine.render(p,lines,m,{lpb=int(1,16),tpl=tpl})) do
    check(l>=1 and l<=lines and l%1==0,"linea "..l)
    check(e.delay>=0 and e.delay<=255 and e.delay%1==0,"delay")
    if e.note~=120 then
      check(e.note>=0 and e.note<=119 and scale[e.note%12],"nota in scala")
      check(e.volume>=1 and e.volume<=127,"volume")
      if e.fx then check(e.fx_amount>=0 and e.fx_amount<=255,"fx")
        if e.fx=="0R" then check(tpl%e.fx_amount==0,"retrig") end end
    end
  end
end
-- caos massimo: orbita lunga, non collassata
for _,m in ipairs{4,5} do for s=1,200 do
  local seen,k={},0
  for _,e in pairs(engine.render(with{melody=m,chaos=1,seed=s,loop=0,range=14,pulses=16},256)) do
    if not seen[e.note] then seen[e.note]=true;k=k+1 end end
  check(k>=5,"orbita collassata "..m.." seme "..s) end end
-- le mutazioni non alterano l'originale
local a = engine.no_mutations(); engine.mutate(a,16,1,r); for _,t in pairs(a) do check(next(t)==nil,"copia") end
-- swing pieno: terzina
local e = engine.render(with{pulses=16,swing=1},16); check(e[2].delay==85,"swing "..e[2].delay)
print(("motore: %d controlli superati"):format(count))
