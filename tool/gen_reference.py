# Generates assets/reference/*.json – values rebuilt from freely published standards data.
import json, math, os
from fractions import Fraction
OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'reference')
os.makedirs(OUT, exist_ok=True)
cats = {}
def T(cat, id, title, cols, rows, source, indicative=False, notes=''):
    cats.setdefault(cat, []).append(dict(id=id, category=cat, title=title, columns=cols,
        rows=[[str(c) for c in r] for r in rows], source=source, indicative=indicative, notes=notes))

# ---------- Threads ----------
mc = [('M1.6',0.35,1.25),('M2',0.4,1.6),('M2.5',0.45,2.05),('M3',0.5,2.5),('M4',0.7,3.3),('M5',0.8,4.2),('M6',1.0,5.0),
 ('M8',1.25,6.8),('M10',1.5,8.5),('M12',1.75,10.2),('M14',2.0,12.0),('M16',2.0,14.0),('M18',2.5,15.5),('M20',2.5,17.5),
 ('M22',2.5,19.5),('M24',3.0,21.0),('M27',3.0,24.0),('M30',3.5,26.5),('M36',4.0,32.0),('M42',4.5,37.5),('M48',5.0,43.0)]
As = {'M3':5.03,'M4':8.78,'M5':14.2,'M6':20.1,'M8':36.6,'M10':58.0,'M12':84.3,'M14':115,'M16':157,'M18':192,'M20':245,'M22':303,'M24':353,'M27':459,'M30':561,'M36':817,'M42':1121,'M48':1473}
T('Threads','metric_coarse','ISO metric coarse threads',['Size','Pitch (mm)','Tap drill (mm)','Stress area (mm²)'],
  [(s,p,d,As.get(s,'–')) for s,p,d in mc],'ISO 261 / ISO 724 / ISO 898-1 (tensile stress area); tap drill ≈ d − P (freely published values)')
mf=[('M4×0.5',3.5),('M5×0.5',4.5),('M6×0.75',5.25),('M8×1',7.0),('M10×1',9.0),('M10×1.25',8.8),('M12×1.25',10.8),('M12×1.5',10.5),
 ('M14×1.5',12.5),('M16×1.5',14.5),('M18×1.5',16.5),('M20×1.5',18.5),('M22×1.5',20.5),('M24×2',22.0),('M30×2',28.0)]
T('Threads','metric_fine','ISO metric fine threads',['Size × pitch','Tap drill (mm)'],mf,'ISO 261 / ISO 262; tap drill ≈ d − P')
T('Threads','unc','UNC – Unified coarse',['Size','TPI','Tap drill','Tap drill (mm)'],[
 ('#2-56',56,'#50',1.78),('#4-40',40,'#43',2.26),('#6-32',32,'#36',2.71),('#8-32',32,'#29',3.45),('#10-24',24,'#25',3.80),
 ('1/4-20',20,'#7',5.11),('5/16-18',18,'F',6.53),('3/8-16',16,'5/16',7.94),('7/16-14',14,'U',9.35),('1/2-13',13,'27/64',10.72),
 ('9/16-12',12,'31/64',12.30),('5/8-11',11,'17/32',13.49),('3/4-10',10,'21/32',16.67),('7/8-9',9,'49/64',19.45),('1-8',8,'7/8',22.23)],
 'ASME B1.1 thread series; 75 % thread tap drills (widely published)')
T('Threads','unf','UNF – Unified fine',['Size','TPI','Tap drill','Tap drill (mm)'],[
 ('#4-48',48,'#42',2.37),('#6-40',40,'#33',2.87),('#8-36',36,'#29',3.45),('#10-32',32,'#21',4.04),('1/4-28',28,'#3',5.41),
 ('5/16-24',24,'I',6.91),('3/8-24',24,'Q',8.43),('7/16-20',20,'25/64',9.92),('1/2-20',20,'29/64',11.51),('5/8-18',18,'37/64',14.68),
 ('3/4-16',16,'11/16',17.46),('1-12',12,'59/64',23.42)],'ASME B1.1; 75 % thread tap drills')
T('Threads','bsw','BSW – British Standard Whitworth',['Size','TPI','Tap drill (mm)'],[
 ('1/8',40,2.55),('3/16',24,3.7),('1/4',20,5.1),('5/16',18,6.5),('3/8',16,7.9),('7/16',14,9.3),('1/2',12,10.5),('5/8',11,13.5),
 ('3/4',10,16.25),('7/8',9,19.25),('1',8,22.0)],'BS 84 (withdrawn); 55° thread form; tap drills as commonly published',True)
T('Threads','bsf','BSF – British Standard Fine',['Size','TPI','Tap drill (mm)'],[
 ('3/16',32,4.0),('7/32',28,4.6),('1/4',26,5.3),('5/16',22,6.8),('3/8',20,8.3),('7/16',18,9.7),('1/2',16,11.1),('5/8',14,14.0),
 ('3/4',12,16.75),('7/8',11,19.75),('1',10,22.75)],'BS 84 (withdrawn); tap drills as commonly published',True)
T('Threads','bsp','BSP – G (parallel) and R (taper, BSPT)',['Size','TPI','Major dia (mm)','Tap drill G (mm)','Tap drill R (mm)'],[
 ('1/8',28,9.728,8.8,8.4),('1/4',19,13.157,11.8,11.2),('3/8',19,16.662,15.25,14.75),('1/2',14,20.955,19.0,18.25),
 ('5/8',14,22.911,21.0,'–'),('3/4',14,26.441,24.5,23.75),('1',11,33.249,30.75,30.0),('1-1/4',11,41.910,39.5,38.5),
 ('1-1/2',11,47.803,45.25,44.5),('2',11,59.614,57.0,56.0)],'ISO 228-1 (G), ISO 7-1 (R/Rp/Rc); major diameters from the standard, tap drills commonly published',True,
 'Taper (R) tap drills vary by maker – check before drilling.')
T('Threads','npt','NPT – American taper pipe',['Size','TPI','OD (mm)','Tap drill','Tap drill (mm)'],[
 ('1/16',27,7.95,'D',6.3),('1/8',27,10.29,'R',8.6),('1/4',18,13.72,'7/16',11.1),('3/8',18,17.15,'37/64',14.7),('1/2',14,21.34,'23/32',18.3),
 ('3/4',14,26.67,'59/64',23.4),('1',11.5,33.40,'1-5/32',29.4),('1-1/4',11.5,42.16,'1-1/2',38.1),('1-1/2',11.5,48.26,'1-47/64',44.0),
 ('2',11.5,60.33,'2-7/32',56.4)],'ASME B1.20.1; tap drills without reamer, commonly published',True)
cl={'M2':(2.2,2.4,2.6),'M2.5':(2.7,2.9,3.1),'M3':(3.2,3.4,3.6),'M4':(4.3,4.5,4.8),'M5':(5.3,5.5,5.8),'M6':(6.4,6.6,7.0),'M8':(8.4,9,10),
 'M10':(10.5,11,12),'M12':(13,13.5,14.5),'M14':(15,15.5,16.5),'M16':(17,17.5,18.5),'M18':(19,20,21),'M20':(21,22,24),'M22':(23,24,26),
 'M24':(25,26,28),'M27':(28,30,32),'M30':(31,33,35),'M36':(37,39,42)}
T('Threads','clearance','Clearance holes for metric bolts',['Size','Fine (mm)','Medium (mm)','Coarse (mm)'],[(k,*v) for k,v in cl.items()],'ISO 273 clearance holes')
T('Threads','counterbore','Counterbores for socket cap screws',['Size','Counterbore dia (mm)','Depth (mm)','Clearance hole (mm)'],[
 ('M3',6.5,3.4,3.4),('M4',8,4.4,4.5),('M5',10,5.4,5.5),('M6',11,6.4,6.6),('M8',15,8.6,9),('M10',18,10.6,11),('M12',20,12.6,13.5),
 ('M16',26,16.6,17.5),('M20',33,20.6,22),('M24',40,24.8,26)],'DIN 974-1 style counterbores for ISO 4762 heads (commonly published)',True,'Depth gives head flush plus a small allowance.')
T('Threads','countersink','Countersinks for ISO 10642 screws (90°)',['Size','Head dia max (mm)','Clearance hole (mm)'],[
 ('M3',6.72,3.4),('M4',8.96,4.5),('M5',11.2,5.5),('M6',13.44,6.6),('M8',17.92,9),('M10',22.4,11),('M12',26.88,13.5),('M16',33.6,17.5),('M20',40.32,22)],
 'ISO 10642 head diameters; ISO 273 medium clearance',False,'Countersink slightly larger than head dia for a flush fit.')

# ---------- Fasteners ----------
T('Fasteners','bolt_torque','Bolt tightening torque by grade (Nm)',['Size','8.8 (Nm)','10.9 (Nm)','12.9 (Nm)','A2-70 (Nm)'],[
 ('M4',3.0,4.4,5.1,'1.7'),('M5',5.9,8.7,10,'3.4'),('M6',10,15,18,'5.9'),('M8',25,36,43,'14'),('M10',49,72,84,'28'),('M12',85,125,145,'48'),
 ('M14',135,200,235,'77'),('M16',210,310,365,'118'),('M20',425,610,710,'230'),('M24',730,1050,1220,'–'),('M30',1450,2100,2450,'–')],
 'Steel values in line with widely published VDI 2230 tables, μ≈0.14, ~90 % yield utilisation. A2-70 values from common supplier tables.',True,
 'Indicative only. Use maker or design torque where given; lubrication changes torque a lot.')
T('Fasteners','socket_cap','Socket head cap screws',['Size','Head dia (mm)','Head height (mm)','Hex key (mm)'],[
 ('M3',5.5,3,2.5),('M4',7,4,3),('M5',8.5,5,4),('M6',10,6,5),('M8',13,8,6),('M10',16,10,8),('M12',18,12,10),('M14',21,14,12),('M16',24,16,14),('M20',30,20,17),('M24',36,24,19)],
 'ISO 4762 / DIN 912 nominal dimensions')
T('Fasteners','hex_head','Hex head bolts and nuts',['Size','AF ISO (mm)','AF DIN (old) mm','Head height (mm)','Nut height ISO 4032 (mm)'],[
 ('M3',5.5,5.5,2,2.4),('M4',7,7,2.8,3.2),('M5',8,8,3.5,4.7),('M6',10,10,4,5.2),('M8',13,13,5.3,6.8),('M10',16,17,6.4,8.4),('M12',18,19,7.5,10.8),
 ('M14',21,22,8.8,12.8),('M16',24,24,10,14.8),('M20',30,30,12.5,18),('M24',36,36,15,21.5),('M30',46,46,18.7,25.6)],'ISO 4017/4014, DIN 933/931, ISO 4032')
T('Fasteners','button_head','Button head socket screws',['Size','Head dia (mm)','Head height (mm)','Hex key (mm)'],[
 ('M3',5.7,1.65,2),('M4',7.6,2.2,2.5),('M5',9.5,2.75,3),('M6',10.5,3.3,4),('M8',14,4.4,5),('M10',17.5,5.5,6),('M12',21,6.6,8)],'ISO 7380-1 nominal dimensions')
T('Fasteners','washers','Plain washers (normal series)',['Size','ID (mm)','OD (mm)','Thickness (mm)'],[
 ('M3',3.2,7,0.5),('M4',4.3,9,0.8),('M5',5.3,10,1),('M6',6.4,12,1.6),('M8',8.4,16,1.6),('M10',10.5,20,2),('M12',13,24,2.5),('M16',17,30,3),('M20',21,37,3),('M24',25,44,4)],'ISO 7089 / ISO 7090')
T('Fasteners','nuts','Nut types',['Type','Standard','Height (×d approx)','Use'],[
 ('Hex nut','ISO 4032','0.8–0.9','General'),('Thin / jam nut','ISO 4035','0.5','Locking against a full nut'),('Nyloc','ISO 7040','~1.2','Vibration, single use preferred'),
 ('Flange nut','EN 1661','~1','Spreads load'),('All-metal lock nut','ISO 7042','~1','Higher temperature'),('Dome / acorn','DIN 1587','~1.8','Covers thread end')],'Standard titles as published')
T('Fasteners','circlips_ext','External circlips (shaft)',['Shaft (mm)','Groove dia (mm)','Groove width (mm)','Clip thickness (mm)'],[
 (10,9.6,1.1,1.0),(12,11.5,1.1,1.0),(15,14.3,1.1,1.0),(16,15.2,1.1,1.0),(20,19.0,1.3,1.2),(25,23.9,1.3,1.2),(30,28.6,1.6,1.5),(35,33.0,1.85,1.75),(40,37.5,1.85,1.75)],
 'DIN 471 (commonly published values)',True)
T('Fasteners','circlips_int','Internal circlips (bore)',['Bore (mm)','Groove dia (mm)','Groove width (mm)','Clip thickness (mm)'],[
 (20,21.0,1.1,1.0),(22,23.0,1.1,1.0),(25,26.2,1.3,1.2),(30,31.4,1.3,1.2),(35,37.0,1.6,1.5),(40,42.5,1.85,1.75),(47,49.5,1.85,1.75),(52,55.0,2.15,2.0)],
 'DIN 472 (commonly published values)',True)
T('Fasteners','dowels','Dowel pins',['Nominal dia (mm)','Pin tolerance','Hole for press fit','Hole for slip fit'],[
 (d,'m6','H7 (reamed)','F7 / G7') for d in [2,3,4,5,6,8,10,12,16,20]],'ISO 8734 (hardened, m6); hole guidance general practice',True)
T('Fasteners','keys','Parallel keys and keyways',['Shaft dia (mm)','Key b×h mm','Shaft depth t1 (mm)','Hub depth t2 (mm)'],[
 ('6–8','2×2',1.2,1.0),('8–10','3×3',1.8,1.4),('10–12','4×4',2.5,1.8),('12–17','5×5',3.0,2.3),('17–22','6×6',3.5,2.8),('22–30','8×7',4.0,3.3),
 ('30–38','10×8',5.0,3.3),('38–44','12×8',5.0,3.3),('44–50','14×9',5.5,3.8),('50–58','16×10',6.0,4.3),('58–65','18×11',7.0,4.4),('65–75','20×12',7.5,4.9)],
 'DIN 6885-1 / BS 4235-1 (commonly published values)')

# ---------- Fits & finish ----------
T('Fits & finish','fits','Common hole-basis fits',['Fit','Type','Description'],[
 ('H11/c11','Clearance','Loose running – wide tolerances, dirty conditions'),('H9/d9','Clearance','Free running – large temperature changes'),
 ('H8/f7','Clearance','Close running – accurate location, moderate speed'),('H7/g6','Clearance','Sliding – precise location, moves freely'),
 ('H7/h6','Clearance','Locational clearance – snug, can be assembled by hand'),('H7/k6','Transition','Locational transition – accurate, light press'),
 ('H7/n6','Transition','Tighter transition – more accurate location'),('H7/p6','Interference','Locational interference – rigid, no load transfer'),
 ('H7/s6','Interference','Medium drive – shrink or heavy press'),('H7/u6','Interference','Force fit – high loads, shrink fit')],
 'ISO 286-1 preferred fits; descriptions as commonly published (e.g. BS EN ISO 286, ANSI B4.2)')
ranges=['3–6','6–10','10–18','18–30','30–50','50–80','80–120']
H7=[12,15,18,21,25,30,35]; h6=[8,9,11,13,16,19,22]
g6=[(-4,-12),(-5,-14),(-6,-17),(-7,-20),(-9,-25),(-10,-29),(-12,-34)]
k6=[(9,1),(10,1),(12,1),(15,2),(18,2),(21,2),(25,3)]
p6=[(20,12),(24,15),(29,18),(35,22),(42,26),(51,32),(59,37)]
f7=[(-10,-22),(-13,-28),(-16,-34),(-20,-41),(-25,-50),(-30,-60),(-36,-71)]
fmt=lambda a:f"{a[0]:+d}/{a[1]:+d}"
T('Fits & finish','tolerances','Tolerance limits (µm)',['Size (mm)','H7 hole','h6 shaft','g6 shaft','f7 shaft','k6 shaft','p6 shaft'],
  [(ranges[i],f"+{H7[i]}/0",f"0/-{h6[i]}",fmt(g6[i]),fmt(f7[i]),fmt(k6[i]),fmt(p6[i])) for i in range(7)],'ISO 286-2 limit deviations (over/up to size)')
proc={1:'Lapping, superfinish',2:'Lapping',3:'Lapping, honing',4:'Fine grinding, honing',5:'Grinding',6:'Grinding, fine turning',7:'Fine turning, reaming',
 8:'Turning, milling',9:'Milling, rough turning',10:'Rough machining',11:'Sawing, rough',12:'Flame cut, cast'}
T('Fits & finish','surface_finish','Surface finish: N grade, Ra',['N grade','Ra (µm)','Ra (µin)','Typical process'],[
 (f'N{n}',r,u,proc[n]) for n,r,u in zip(range(1,13),[0.025,0.05,0.1,0.2,0.4,0.8,1.6,3.2,6.3,12.5,25,50],[1,2,4,8,16,32,63,125,250,500,1000,2000])],
 'ISO 1302 (N grades, withdrawn in the 2002 edition but still used); typical processes indicative',True)

# ---------- Materials ----------
T('Materials','density','Material densities',['Material','Density (g/cm³)','kg/m³'],[(m,d,int(d*1000)) for m,d in [
 ('Mild steel',7.85),('Stainless 304/316',7.95),('Cast iron (grey)',7.2),('Aluminium (pure/6082)',2.70),('Aluminium 7075',2.81),('Brass CZ121',8.5),
 ('Copper',8.96),('Phosphor bronze',8.8),('Titanium Ti-6Al-4V',4.43),('Inconel 718',8.19),('Nickel',8.9),('Tungsten carbide',15.6),
 ('PTFE',2.2),('Nylon 6/6',1.14),('Acetal (POM)',1.41),('PEEK',1.32)]],'Typical values from freely published material data',True)
T('Materials','steel_equiv','Steel equivalents',['EN number','EN name','BS 970 (old EN)','AISI/SAE'],[
 ('1.0038','S235JR','40B (old)','A36 (approx.)'),('1.0503','C45','080M46','1045'),('1.0511','C40','080M40 (EN8)','1040'),('1.0718','11SMnPb30','230M07 Pb (EN1A Pb)','12L14'),
 ('1.7225','42CrMo4','708M40 (EN19)','4140'),('1.6582','34CrNiMo6','817M40 (EN24)','4340'),('1.3505','100Cr6','535A99 (EN31)','52100'),
 ('1.4301','X5CrNi18-10','304S31 (EN58E)','304'),('1.4305','X8CrNiS18-9','303S31 (EN58M)','303'),('1.4401','X5CrNiMo17-12-2','316S31 (EN58J)','316'),
 ('1.2379','X153CrMoV12','BD2 (approx.)','D2'),('1.2510','100MnCrW4','BO1','O1')],'EN 10027, BS 970 cross-references as commonly published',True,'Equivalents are near, not identical – check the spec.')
T('Materials','hardness','Hardness conversion (steel)',['HRC','HV','HB'],[(20,238,226),(25,266,253),(30,302,286),(35,345,327),(40,392,371),(45,446,421),(50,513,481),(55,595,'–'),(60,697,'–'),(65,832,'–')],
 'ASTM E140 / ISO 18265 approximate conversions for steel',True)

# ---------- Drills & conversions ----------
num={60:1.016,55:1.321,50:1.778,45:2.083,43:2.261,40:2.489,36:2.705,33:2.870,30:3.264,29:3.454,25:3.797,21:4.039,20:4.089,15:4.572,10:4.915,7:5.105,5:5.220,3:5.410,1:5.791}
T('Drills & conversions','number_drills','Number drill sizes',['Number','mm','inch'],[(f'#{k}',v,f'{v/25.4:.4f}') for k,v in num.items()],'ASME B94.11M number drill sizes')
let=dict(zip('ABCDEFGHIJKLMNOPQRSTUVWXYZ',[5.944,6.045,6.147,6.248,6.350,6.528,6.629,6.756,6.909,7.036,7.137,7.366,7.493,7.671,8.026,8.204,8.433,8.611,8.839,9.093,9.347,9.576,9.804,10.084,10.262,10.490]))
T('Drills & conversions','letter_drills','Letter drill sizes',['Letter','mm','inch'],[(k,v,f'{v/25.4:.4f}') for k,v in let.items()],'ASME B94.11M letter drill sizes')
fr=[]
for i in range(1,65):
    f=Fraction(i,64); fr.append((f'{f.numerator}/{f.denominator}' if f<1 else '1',f'{float(f):.4f}',f'{float(f)*25.4:.3f}'))
T('Drills & conversions','fractions','Fraction / decimal / (mm)',['Fraction in','Decimal in','mm'],fr,'Exact conversion (1 in = 25.4 mm)')
T('Drills & conversions','metric_drills','Metric drill to nearest imperial',['mm','inch','Nearest fractional'],[
 (d,f'{d/25.4:.4f}',(lambda f:f'{f.numerator}/{f.denominator}')(Fraction(round(d/25.4*64),64))) for d in [1,1.5,2,2.5,3,3.5,4,4.5,5,5.5,6,6.5,7,8,9,10,11,12,13,14,16,18,20]],'Exact conversion; nearest 1/64')

# ---------- Machining ----------
T('Machining','cutting_speeds','Cutting speeds Vc (m/min)',['Material','HSS','Carbide','Feed/tooth mm (carbide mill)'],[
 ('Aluminium','60–100','200–600','0.05–0.20'),('Brass','50–90','150–300','0.05–0.15'),('Mild steel','25–35','150–250','0.05–0.15'),
 ('Alloy steel','15–25','100–180','0.04–0.12'),('Stainless 304/316','10–20','80–150','0.03–0.10'),('Cast iron','15–25','80–150','0.05–0.15'),
 ('Titanium alloy','6–10','40–70','0.03–0.08'),('Inconel 718','4–8','20–40','0.02–0.06'),('Plastics','50–100','150–300','0.05–0.20')],
 'Typical starting values compiled from freely published tooling guidance',True,'rpm = Vc×1000/(π×D). Always prefer the tool maker\'s data.')
T('Machining','wheel_marking','Grinding wheel marking (ISO 525)',['Position','Meaning','Examples'],[
 ('1 (optional)','Maker\'s abrasive prefix','e.g. 38, 19'),('2','Abrasive type','A aluminium oxide, WA white, C silicon carbide, B CBN, D diamond'),
 ('3','Grit size','8–24 coarse, 30–60 medium, 70–180 fine, 220+ very fine'),('4','Grade (hardness)','A–H soft, I–P medium, Q–Z hard'),
 ('5','Structure','0 (dense) … 14+ (open)'),('6','Bond','V vitrified, B resinoid, R rubber, E shellac, M metal'),('7 (optional)','Maker\'s code',''),
 ('Example','A 60 K 5 V','Al oxide, 60 grit, medium-soft, medium structure, vitrified')],'ISO 525 bonded abrasives marking')
T('Machining','wheel_speed','Grinding wheel maximum speeds (typical)',['Bond / use','Typical max peripheral speed (m/s)'],[
 ('Vitrified, general','35'),('Vitrified, high speed (marked)','45–63'),('Resinoid cut-off','80'),('Resinoid, grinding','50')],
 'EN 12413 typical marked speeds; the speed marked on the wheel is the limit',True,'Never exceed the speed marked on the wheel or blotter.')
T('Machining','edm_basics','EDM basics',['Topic','Guidance'],[
 ('Process','Material removed by repeated sparks across a gap in a dielectric; workpiece must conduct.'),
 ('Sinker EDM','Shaped electrode (graphite or copper) in oil dielectric.'),('Wire EDM','Brass or coated wire, deionised water dielectric.'),
 ('Fast hole drilling','Rotating brass or copper tube electrode, high-pressure deionised water through the tube; used for turbine cooling holes.'),
 ('Spark gap / overcut','Hole is larger than electrode by the gap each side (typically 0.01–0.1 mm, depends on settings).'),
 ('Electrode wear','Tube electrodes wear fast; allow for wear when setting depth.'),('Recast layer','Thin re-solidified layer on the cut surface; may need removal on critical parts.'),
 ('Dielectric care','Watch conductivity/resin bed and filters; poor dielectric gives unstable cutting.'),('Safety','Fire risk with oil dielectric – keep oil level above the work; never leave unattended.')],
 'General process knowledge from freely published EDM guidance',True)

# ---------- Bearings & seals ----------
def brg(series,data): return [(f'{series}{i:02d}',b,o,w) for i,(b,o,w) in enumerate(data)]
T('Bearings & seals','brg_6000','Deep groove ball bearings 6000 series',['Bearing','Bore (mm)','OD (mm)','Width (mm)'],
  brg('60',[(10,26,8),(12,28,8),(15,32,9),(17,35,10),(20,42,12),(25,47,12),(30,55,13),(35,62,14),(40,68,15),(45,75,16),(50,80,16)]),'ISO 15 boundary dimensions')
T('Bearings & seals','brg_6200','Deep groove ball bearings 6200 series',['Bearing','Bore (mm)','OD (mm)','Width (mm)'],
  brg('62',[(10,30,9),(12,32,10),(15,35,11),(17,40,12),(20,47,14),(25,52,15),(30,62,16),(35,72,17),(40,80,18),(45,85,19),(50,90,20)]),'ISO 15 boundary dimensions')
T('Bearings & seals','brg_6300','Deep groove ball bearings 6300 series',['Bearing','Bore (mm)','OD (mm)','Width (mm)'],
  brg('63',[(10,35,11),(12,37,12),(15,42,13),(17,47,14),(20,52,15),(25,62,17),(30,72,19),(35,80,21),(40,90,23),(45,100,25),(50,110,27)]),'ISO 15 boundary dimensions')
T('Bearings & seals','brg_codes','Bearing designation decoding',['Code','Meaning'],[
 ('6','Deep groove ball bearing'),('7','Angular contact ball'),('1 / 2 (prefix)','Self-aligning ball / spherical roller'),('N, NU, NJ','Cylindrical roller variants'),('3','Taper roller'),
 ('Series digit (0,2,3)','Light (0), medium (2), heavy (3) dimension series'),('Bore 00/01/02/03','10 / 12 / 15 / 17 mm'),('Bore 04 and up','× 5 = bore mm (e.g. 08 = 40 mm)'),
 ('Z / ZZ, 2Z','One / two metal shields'),('RS / 2RS, 2RS1','One / two rubber seals'),('C3','Internal clearance greater than normal'),('K','Tapered bore 1:12'),
 ('N / NR','Snap ring groove / with snap ring'),('P5, P6','Higher precision classes')],'ISO 15 / ISO 5753 conventions; suffixes vary slightly by maker',True)
asm=[('-006',2.90,1.78),('-010',6.07,1.78),('-012',9.25,1.78),('-014',12.42,1.78),('-016',15.60,1.78),('-018',18.77,1.78),('-020',21.95,1.78),
 ('-110',9.19,2.62),('-112',12.37,2.62),('-114',15.54,2.62),('-116',18.72,2.62),('-120',25.07,2.62),('-210',18.64,3.53),('-214',24.99,3.53),
 ('-220',34.52,3.53),('-325',37.47,5.33),('-330',53.34,5.33)]
T('Bearings & seals','orings','O-ring sizes AS568 / BS 1806 (common)',['Dash no.','ID (mm)','Cross-section (mm)'],asm,'AS568 dash numbers (BS 1806 uses the same inch sizes)')
T('Bearings & seals','oring_groove','O-ring groove guidance',['Cross-section (mm)','Static groove depth (mm)','Groove width (mm)','Squeeze'],[
 (1.78,1.30,2.4,'15–30 % static'),(2.62,2.00,3.6,'15–30 % static'),(3.53,2.75,4.8,'15–30 % static'),(5.33,4.30,7.1,'15–30 % static'),('Dynamic','shallower squeeze','—','10–20 %')],
 'General design guidance as freely published by seal makers',True,'Keep groove fill at or below about 85 %.')

# ---------- Power transmission ----------
T('Power transmission','vbelts','V-belt sections',['Section','Top width (mm)','Height (mm)','Type'],[
 ('Z',10,6,'Classical'),('A',13,8,'Classical'),('B',17,11,'Classical'),('C',22,14,'Classical'),('SPZ',10,8,'Wedge'),('SPA',13,10,'Wedge'),('SPB',16,13,'Wedge'),('SPC',22,18,'Wedge')],
 'ISO 4184 / BS 3790 nominal section sizes')
T('Power transmission','chains','Roller chain (simplex)',['ISO (BS)','ANSI','Pitch (mm)','Inner width (mm)','Roller dia (mm)'],[
 ('06B','35 (approx.)',9.525,5.72,6.35),('08B','40 (approx.)',12.7,7.75,8.51),('10B','50 (approx.)',15.875,9.65,10.16),('12B','60 (approx.)',19.05,11.68,12.07),('16B','80 (approx.)',25.4,17.02,15.88)],
 'ISO 606 B-series dimensions; ANSI sizes share pitch but differ in width/roller',False,'BS (B) and ANSI (A) chains do not interchange.')

# ---------- Electrical ----------
T('Electrical','cable_rating','Cable current rating (indicative)',['Size (mm²)','Method A (A)','Method B (A)','Method C (A)'],[
 (1.0,11,13.5,15),(1.5,14.5,17.5,19.5),(2.5,19.5,24,27),(4,26,32,36),(6,34,41,46),(10,46,57,63),(16,61,76,85)],
 'In line with BS 7671 Appendix 4 Table 4D1A (2-core PVC 70 °C, 30 °C ambient)',True,'INDICATIVE ONLY – apply grouping, temperature and insulation factors; check BS 7671.')
awg=[(30,0.0509,0.255),(28,0.0810,0.321),(26,0.129,0.405),(24,0.205,0.511),(22,0.326,0.644),(20,0.518,0.812),(18,0.823,1.024),(16,1.31,1.291),(14,2.08,1.628),(12,3.31,2.053),(10,5.26,2.588),(8,8.37,3.264),(6,13.3,4.115),(4,21.2,5.189),(2,33.6,6.544)]
T('Electrical','awg','AWG to mm²',['AWG','mm²','Dia (mm)'],awg,'ASTM B258 (AWG geometric series)')
T('Electrical','fuses','Fuse and MCB types',['Type','Standard','Use'],[
 ('gG','IEC 60269','General purpose, full-range protection'),('aM','IEC 60269','Motor circuits – short-circuit only, use with overload'),
 ('aR / gR','IEC 60269-4','Semiconductor (drives, rectifiers) – very fast'),('BS 88','BS 88 / IEC 60269','Industrial HRC cartridge'),('BS 1362','BS 1362','UK plug fuse 3/5/13 A'),
 ('20×5 mm F / T','IEC 60127','Glass/ceramic, fast (F) or time-delay (T)'),('MCB type B','BS EN 60898','Trips at 3–5 × In – resistive/general'),
 ('MCB type C','BS EN 60898','Trips at 5–10 × In – motors, inductive'),('MCB type D','BS EN 60898','Trips at 10–20 × In – high inrush')],'Standard titles and trip bands as published')
flc=[(0.37,1.1),(0.55,1.5),(0.75,1.9),(1.1,2.6),(1.5,3.5),(2.2,5.0),(3,6.5),(4,8.5),(5.5,11.5),(7.5,15.5),(11,22),(15,29),(18.5,35),(22,41),(30,55),(37,66),(45,80),(55,97),(75,132)]
T('Electrical','motor_flc','Motor full-load current, 3-phase 400 V',['kW','Approx. FLC (A)','Approx. FLC at 230 V 3-ph (A)'],[(k,a,round(a*400/230,1)) for k,a in flc],
  'Typical 4-pole IE2/IE3 values compiled from freely published maker tables',True,'Use the rating plate where available.')
T('Electrical','ip','IP ratings (IEC 60529)',['Digit','1st: solids','2nd: water'],[
 (0,'No protection','No protection'),(1,'> 50 mm','Dripping water'),(2,'> 12.5 mm (fingers)','Drips tilted 15°'),(3,'> 2.5 mm (tools)','Spraying water'),
 (4,'> 1 mm (wires)','Splashing water'),(5,'Dust protected','Water jets'),(6,'Dust tight','Powerful water jets'),(7,'—','Immersion to 1 m'),(8,'—','Continuous immersion (maker states)'),(9,'—','High-pressure, high-temperature wash (9K)')],'IEC 60529')
T('Electrical','nema','NEMA enclosure types',['Type','Use','Rough IP equivalent'],[
 ('1','Indoor, general','IP20'),('3R','Outdoor, rain','IP24'),('4','Indoor/outdoor, hose-down','IP66'),('4X','As 4 plus corrosion resistant','IP66'),('12','Indoor, dust and drips','IP54'),('13','Indoor, dust, oil and coolant','IP54')],
 'NEMA 250; IP equivalents are approximate only – they are not a direct conversion',True)
T('Electrical','resistor_code','Resistor colour code',['Colour','Digit','Multiplier','Tolerance'],[
 ('Black',0,'×1','—'),('Brown',1,'×10','±1 %'),('Red',2,'×100','±2 %'),('Orange',3,'×1k','—'),('Yellow',4,'×10k','—'),('Green',5,'×100k','±0.5 %'),
 ('Blue',6,'×1M','±0.25 %'),('Violet',7,'×10M','±0.1 %'),('Grey',8,'—','±0.05 %'),('White',9,'—','—'),('Gold','—','×0.1','±5 %'),('Silver','—','×0.01','±10 %')],'IEC 60062')
T('Electrical','e_series','E12 / E24 preferred values',['Series','Values'],[('E12','10 12 15 18 22 27 33 39 47 56 68 82'),('E24','10 11 12 13 15 16 18 20 22 24 27 30 33 36 39 43 47 51 56 62 68 75 82 91')],'IEC 60063')
T('Electrical','cap_code','Capacitor codes',['Code','Meaning'],[
 ('3-digit (e.g. 104)','Two digits + number of zeros, in pF: 104 = 100 000 pF = 100 nF'),('102','1 nF'),('103','10 nF'),('474','470 nF'),('R or decimal','4R7 = 4.7 pF'),
 ('F / G / J','±1 % / ±2 % / ±5 %'),('K / M','±10 % / ±20 %'),('Z','+80 / −20 %')],'IEC 60062')
T('Electrical','wiring_colours','Wiring colours',['Conductor','UK old (pre-2004)','UK / EU new (harmonised)','US (typical)'],[
 ('Line (1-phase)','Red','Brown','Black'),('Neutral','Black','Blue','White'),('Earth','Green/yellow','Green/yellow','Green or bare'),
 ('L1','Red','Brown','Black (208 V) / Brown (480 V)'),('L2','Yellow','Black','Red / Orange'),('L3','Blue','Grey','Blue / Yellow'),
 ('AC control','—','Red (IEC 60204-1)','Red (NFPA 79)'),('DC control','—','Dark blue','Blue'),('Interlock from external supply','—','Orange','Yellow / orange')],
 'BS 7671 harmonised colours, IEC 60204-1, NFPA 79 / NEC (typical practice)',True,'Never rely on colour alone – always test.')
T('Electrical','star_delta','Star / delta reference',['Item','Star (Y)','Delta (Δ)'],[
 ('Line voltage','V_L = √3 × V_ph','V_L = V_ph'),('Line current','I_L = I_ph','I_L = √3 × I_ph'),('Terminal links','W2–U2–V2 linked','U1–W2, V1–U2, W1–V2'),
 ('Starting current','≈ ⅓ of DOL','Full DOL'),('Starting torque','≈ ⅓ of DOL','Full'),('Contactors','KM1 main + KM2 star','KM1 main + KM3 delta'),
 ('Changeover','Timer, typically 5–10 s, with mechanical interlock','')],'Standard 3-phase theory; terminal marking per IEC 60034-8')
T('Electrical','three_phase','3-phase formulas',['Quantity','Formula'],[
 ('Real power','P = √3 × V_L × I_L × cos φ'),('Apparent power','S = √3 × V_L × I_L'),('Reactive power','Q = √3 × V_L × I_L × sin φ'),
 ('Motor current','I = P_out / (√3 × V × cos φ × η)'),('Torque','T (Nm) = 9550 × P (kW) / n (rpm)'),('Synchronous speed','n_s = 120 × f / poles'),('Slip','s = (n_s − n) / n_s')],'Standard electrical theory')
T('Electrical','sensor_wiring','Sensor wiring (3/4-wire DC)',['Wire','Colour','PNP (sourcing)','NPN (sinking)'],[
 ('1','Brown','+24 V','+24 V'),('3','Blue','0 V','0 V'),('4','Black','Output switches +24 V to load (load to 0 V)','Output switches 0 V to load (load to +24 V)'),
 ('2','White','2nd output / NC (4-wire)','2nd output / NC (4-wire)'),('PLC input','—','Sinking input (EU usual)','Sourcing input')],'IEC 60947-5-2 colour coding; M12 pin numbers')
T('Electrical','ma_scaling','4–20 mA scaling',['mA','% of span','Volts across 250 Ω'],[(4,0,1.0),(8,25,2.0),(12,50,3.0),(16,75,4.0),(20,100,5.0),('< 3.6','Fault (low)','—'),('> 21','Fault (high)','—')],
 'Linear scaling; fault levels per NAMUR NE 43',False,'Value = min + (mA − 4)/16 × (max − min).')

# ---------- Fluid power ----------
T('Fluid power','iso1219','ISO 1219 symbol meanings',['Symbol','Meaning'],[
 ('Circle with filled triangle out','Hydraulic pump (fixed)'),('Circle with open triangle out','Compressor / pneumatic source'),('Circle with triangle in','Motor'),
 ('Rectangle with piston line','Cylinder, single/double acting'),('Squares side by side','Directional valve, one square per position'),('Numbers e.g. 5/2','Ports / positions'),
 ('Zigzag spring','Spring return / centre'),('Dashed line','Pilot or drain line'),('Diamond','Filter, lubricator, cooler (by inner mark)'),
 ('Ball on seat','Check (non-return) valve'),('Arrow through restriction','Adjustable flow control'),('Open triangle','Pneumatic'),('Filled triangle','Hydraulic'),('Dot on line','Connection'),
 ('Gauge circle with arrow','Pressure gauge'),('Lever/button/solenoid box','Actuation (manual, mechanical, solenoid)')],'ISO 1219-1 symbol meanings (described, not reproduced)')
T('Fluid power','port_threads','Common port threads',['Port','Typical tube OD (pneumatic)','Notes'],[
 ('M5','3–4 mm','Small valves, sensors'),('G1/8','4–6 mm','Small cylinders, valves'),('G1/4','6–8 mm','Common cylinder/valve ports'),('G3/8','8–10 mm','Medium'),
 ('G1/2','12 mm','Large'),('1/4 NPT','—','US equipment'),('7/16-20 UNF (SAE -4)','—','Hydraulic ORB'),('9/16-18 UNF (SAE -6)','—','Hydraulic ORB')],'Typical practice from maker catalogues',True)
T('Fluid power','tube_sizes','Pneumatic tube sizes',['OD (mm)','ID mm (typical PU/nylon)','Max pressure bar (nylon, 20 °C, typical)'],[
 (4,2.5,'~25'),(6,4,'~25'),(8,6,'~20'),(10,8,'~18'),(12,9,'~18'),(16,12,'~15')],'Typical maker catalogue values',True,'Pressure rating depends on material and temperature.')
T('Fluid power','pressure_conv','Pressure conversions',['bar','psi','kPa','MPa'],[(b,round(b*14.5038,1),b*100,b/10) for b in [1,2,4,6,8,10,16,25,50,100,160,200,250,350]],'Exact: 1 bar = 100 kPa = 14.5038 psi')
rods={10:4,12:6,16:6,20:8,25:10,32:12,40:16,50:20,63:20,80:25,100:25,125:32}
def F(d,p): return round(math.pi/4*d*d*p*0.1)  # d mm, p bar -> N
T('Fluid power','cyl_force','Pneumatic cylinder force at 6 bar (theoretical)',['Bore (mm)','Rod (mm)','Extend (N)','Retract (N)'],[
 (b,r,F(b,6),round(math.pi/4*(b*b-r*r)*0.6)) for b,r in rods.items()],'F = p × A (theoretical, no friction); rod sizes per ISO 15552 / ISO 6432 typical',False,'Allow ~10–20 % for friction; size cylinders with margin.')
T('Fluid power','hose_ratings','Hydraulic hose working pressure (typical)',['DN','Inch','EN 853 1SN (bar)','EN 853 2SN (bar)'],[
 (6,'1/4',225,400),(10,'3/8',180,330),(12,'1/2',160,275),(16,'5/8',130,250),(19,'3/4',105,215),(25,'1',88,165)],'EN 853 typical minimum working pressures as published by hose makers',True,'Check the hose layline and fitting rating.')

# ---------- Units & maths ----------
T('Units & maths','units','Unit conversions',['From','To','Multiply by'],[
 ('in','mm',25.4),('ft','m',0.3048),('lb','kg',0.45359),('lbf','N',4.44822),('kgf','N',9.80665),('Nm','lbf·ft',0.73756),('Nm','lbf·in',8.8507),
 ('kW','hp',1.34102),('hp','kW',0.74570),('bar','psi',14.5038),('l/min','US gal/min',0.26417),('l/min','UK gal/min',0.21997),('m³/h','l/min',16.6667),
 ('kWh','MJ',3.6),('mm²','in²',0.00155),('litre','UK gallon',0.21997),('°C','°F','× 9/5 + 32'),('°F','°C','(−32) × 5/9'),('K','°C','− 273.15')],'Exact or standard SI conversion factors (NIST SP 811)')
T('Units & maths','geometry','Geometry formulas',['Shape','Formula'],[
 ('Circle area','A = π d² / 4'),('Circumference','C = π d'),('Cylinder volume','V = π d² h / 4'),('Sphere volume','V = π d³ / 6'),('Cone volume','V = π r² h / 3'),
 ('Rectangle / box','A = l × w; V = l × w × h'),('Triangle area','A = ½ b h'),('Hexagon AF → AC','AC = AF / cos 30° = 1.1547 AF'),('Chord length','c = 2 r sin(θ/2)'),
 ('Bolt hole on PCD','x = r cos θ, y = r sin θ'),('Taper (included angle)','tan(α/2) = (D − d) / (2 L)'),('Sine bar','h = L sin θ')],'Standard mathematics')
T('Units & maths','trig','Right-angled triangle',['Find','Formula'],[('sin θ','opposite / hypotenuse'),('cos θ','adjacent / hypotenuse'),('tan θ','opposite / adjacent'),('Hypotenuse','√(a² + b²)'),('Angle','θ = atan(opp / adj)')],'Standard mathematics')

# ---------- Drawing symbols ----------
T('Drawing symbols','gdt','GD&T symbols',['Symbol','Characteristic','Datum needed'],[
 ('⏤','Straightness','No'),('⏥','Flatness','No'),('○','Circularity (roundness)','No'),('⌭','Cylindricity','No'),('⌒','Profile of a line','Optional'),('⌓','Profile of a surface','Optional'),
 ('⟂','Perpendicularity','Yes'),('∠','Angularity','Yes'),('∥','Parallelism','Yes'),('⌖','Position','Usually'),('◎','Concentricity / coaxiality','Yes'),('⌯','Symmetry','Yes'),
 ('↗','Circular run-out','Yes'),('⌰','Total run-out','Yes'),('Ⓜ','Maximum material condition','—'),('Ⓛ','Least material condition','—'),('Ⓕ','Free state','—'),('Ⓟ','Projected tolerance zone','—'),('Ⓔ','Envelope requirement (ISO)','—')],
 'ISO 1101 / ASME Y14.5 symbol meanings')
T('Drawing symbols','welding','Welding symbols basics',['Element','Meaning'],[
 ('Triangle','Fillet weld'),('Two parallel lines','Square butt weld'),('V','Single-V butt weld'),('Half V (one vertical)','Single-bevel butt'),('U / J shapes','Single-U / single-J butt'),
 ('Rectangle','Plug or slot weld'),('Circle on the line','Spot weld'),('Circle with two lines','Seam weld'),('Circle at arrow/line junction','Weld all round'),
 ('Flag at junction','Site (field) weld'),('Symbol below solid ref. line (ISO)','Weld on arrow side'),('Symbol on dashed line (ISO)','Weld on other side'),
 ('Number before fillet','Throat (a) or leg (z) size, mm'),('Tail','Process or specification reference')],'ISO 2553 / AWS A2.4 basic conventions',True,'ISO and AWS differ on arrow/other side placement.')

idx=[]
for c,tables in cats.items():
    fn=c.lower().replace(' & ','_').replace(' ','_')+'.json'
    json.dump(tables,open(os.path.join(OUT,fn),'w'),ensure_ascii=False,indent=1)
    idx.append({'category':c,'file':fn,'count':len(tables)})
json.dump(idx,open(os.path.join(OUT,'index.json'),'w'),indent=1)
for i in idx: print(i['category'],i['count'])
print('TOTAL',sum(i['count'] for i in idx))
