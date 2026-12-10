"""Career simulation: a player who races every event on Medium, retries until they succeed,
buys a mid-priced car in each class when they move up, and grinds repeat races only when
short of money. Uses the real roster, event list, payouts, XP, levels and goals."""
import json, math, random, statistics, sys
import os
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
cars = json.load(open(ROOT + "/data/cars.json"))
TRACK_LEN = {"riviera": 3056, "lakeside": 3472, "oldcity": 3710, "corniche": 3582, "marina": 3554, "neon": 3478}
CLASS_PAY = {"D": 4000, "C": 9000, "B": 20000, "A": 45000, "S": 100000, "R": 230000}
CLASSES = ["D", "C", "B", "A", "S", "R"]
SPLIT = [1.0, 0.72, 0.52, 0.4, 0.3, 0.22, 0.16, 0.12, 0.09, 0.07, 0.05, 0.04]
GOALS = [("wins",1,3000),("wins",5,8000),("wins",25,30000),("wins",100,100000),("podiums",10,7000),("podiums",50,35000),
 ("races",25,6000),("races",150,40000),("clean",5,9000),("clean",30,40000),("overtakes",25,6000),("overtakes",150,25000),
 ("overtakes",500,60000),("km",100,8000),("km",750,40000),("km",3000,100000),("fastest",10,15000),("wet_wins",1,6000),
 ("wet_wins",10,30000),("night_wins",5,15000),("golds",3,12000),("golds",12,45000),("titles",1,20000),("title_classes",6,150000),
 ("owned",3,10000),("owned",10,40000),("owned",30,120000),("win_C",1,8000),("win_B",1,15000),("win_A",1,30000),("win_S",1,60000),
 ("win_R",1,120000),("level",10,20000),("level",25,80000)]
def xp_for_level(n): return round(500*(n-1)**1.4/50)*50
def level(xp):
    lv=1
    while xp_for_level(lv+1) <= xp: lv+=1
    return lv
def level_reward(lv): return round((1000+500*lv+15*lv*lv)/100)*100
def lap_time(pi, track):
    x = ((pi-100)/899)**0.8
    t_ref = 135 - x*72
    return t_ref * 1.41 * TRACK_LEN[track.replace("_r","")] / 3056

def run(win_p=0.6, seed=1, pay=1.0, overhead=75):
    rnd = random.Random(seed)
    st = {"money": 20000, "xp": 0, "races": 0, "wins": 0, "podiums": 0, "clean": 0, "overtakes": 0, "km": 0, "fastest": 0,
          "wet_wins": 0, "night_wins": 0, "golds": 0, "titles": 0, "title_classes": 0, "owned": 1}
    claimed=set(); t_total=0.0; starts=0; log=[]
    cls_pi = {"D": 330, "C": 470, "B": 570, "A": 670, "S": 770, "R": 860}
    def race(cls, track, laps, result_pos, grid, wet=False, night=False, mode="race", reward=0, clean_p=0.6):
        nonlocal t_total, starts
        pi = cls_pi[cls]
        secs = laps*lap_time(pi, track)*(1.12 if wet else 1.0) + 8
        t_total += secs + overhead; starts += 1
        st["races"]+=1; st["km"] += laps*TRACK_LEN[track.replace("_r","")]/1000
        earned=0; xp=40+int(laps*TRACK_LEN[track.replace("_r","")]/1000*30)
        if result_pos>=1:
            base = reward*SPLIT[min(result_pos-1,11)]*pay*(0.45 if mode=="champ" else 1)
            earned += base
            clean = rnd.random()<clean_p; fastest = result_pos==1 and rnd.random()<0.5
            gained = max(grid-result_pos,0)
            if clean and mode!="clean": earned += base*0.15
            if fastest: earned += base*0.1+300
            if gained and mode!="overtake": earned += base*min(0.06*gained,0.36)
            st["overtakes"]+=gained; st["clean"]+=clean; st["fastest"]+=fastest
            xp += [220,160,130,110,95,80,70,60,55,50,45,40][min(result_pos-1,11)] + 50*clean + 40*fastest + 25*gained
            if result_pos==1:
                st["wins"]+=1; st["win_"+cls]=st.get("win_"+cls,0)+1
                if wet: st["wet_wins"]+=1
                if night: st["night_wins"]+=1
            if result_pos<=3: st["podiums"]+=1
        return earned, xp
    def bank(earned, xp, success):
        if success: xp += 80
        xp = int(xp*(0.8+0.4*(pay-0.8)/0.75))
        lv0=level(st["xp"]); st["xp"]+=xp; lv1=level(st["xp"])
        cash = earned + sum(level_reward(n) for n in range(lv0+1, lv1+1))
        st["level"]=lv1
        for key,n,r in GOALS:
            if (key,n) not in claimed and st.get(key,0)>=n:
                claimed.add((key,n)); cash+=r
        st["money"]+=cash
        return cash
    rot = list(TRACK_LEN.keys())
    car_costs={}
    for ci,cls in enumerate(CLASSES):
        # buy a car near the top of the class (needed to win), with a little upgrade money
        pool = sorted([c for c in cars if c["cls"]==cls], key=lambda c: c["pi"])
        pick = pool[int(len(pool)*0.75)]
        cost = pick["price"] if cls!="D" else 0
        cost += int(pick["price"]*0.2)  # a few upgrades
        grind=0
        while st["money"] < cost:
            # grind: repeat the class-below sprint (or the daily)
            prev = CLASSES[max(ci-1,0)]
            pos = 1 if rnd.random()<win_p else rnd.choice([2,2,3,4])
            e,x = race(prev, rnd.choice(rot), 2 if prev in "DC" else 3, pos, 5, reward=CLASS_PAY[prev])
            bank(e,x,pos==1); grind+=1
        st["money"]-=cost; st["owned"]+=1
        car_costs[cls]=(pick["name"], pick["pi"], cost, grind)
        P=CLASS_PAY[cls]; L=2 if cls in "DC" else 3
        t=[rot[(ci+j)%6] for j in range(6)]
        events=[("race",[t[0]],L,P,False,False),("night",["neon"],L,int(P*1.1),False,True),("duel",[t[2]],L+1,int(P*1.3),False,False),
                ("overtake",[t[4]],L,int(P*1.2),cls in "CAR",False),("clean",[t[3]+"_r"],L,int(P*1.1),True,False)]
        for kind,tr,laps,rew,wet,night in events:
            done=False; first=True
            while not done:
                if kind=="overtake":
                    pos = rnd.choice([1,2,3]) if rnd.random()<win_p+0.1 else rnd.choice([4,5,6])
                    grid=11; done = pos<=3
                    e,x = race(cls,tr[0],laps,pos,grid,wet,night,"overtake",rew)
                    e = rew*pay if done else e*0.3
                elif kind=="clean":
                    pos = 1 if rnd.random()<0.5 else rnd.choice([2,3,4,5,6])
                    cl = rnd.random()<0.55
                    e,x = race(cls,tr[0],laps,pos,5,wet,night,"clean",rew,clean_p=1.0 if cl else 0.0)
                    done = pos<=5 and cl
                    e = rew*pay if done else e*0.3
                else:
                    pos = 1 if rnd.random()<win_p else rnd.choice([2,2,3,3,4,5])
                    e,x = race(cls,tr[0],laps,pos,5 if kind!="duel" else 2,wet,night,kind,rew)
                    done = pos==1
                    if kind=="duel": e = rew*pay if done else rew*0.15*pay
                if done: e += rew*0.5*pay
                bank(e,x,done)
        # hot lap: gold on the third try on average
        for k in range(3):
            pi=cls_pi[cls]; secs=3*lap_time(pi,t[5])+8; t_total+=secs+overhead; starts+=1
            st["races"]+=1; st["km"]+=3*TRACK_LEN[t[5]]/1000
            medal=[1,2,3][k]
            e=int(P*0.8*[0,0.35,0.6,1.0][medal]*pay)+ (int(P*0.8*0.5*pay) if medal==1 and k==0 else 0)
            if medal==3: st["golds"]+=1
            bank(e, 40+int(9*30)+[0,70,120,200][medal], medal>=1)
        # championship: 4 rounds; title in ~70% of seasons, else run it again
        tries=0
        while True:
            tries+=1; pts=0
            for r,tr in enumerate([t[1],t[2]+"_r",t[3],t[4]+"_r"]):
                pos = 1 if rnd.random()<win_p else rnd.choice([2,2,3,3,4,5,6])
                pts += [25,18,15,12,10,8,6,4,2,1,0][pos-1]
                e,x=race(cls,tr,laps if False else L,pos,5,r==2,False,"champ",P*3)
                bank(e,x,False)
            won = pts>=75 or (pts>=62 and rnd.random()<0.6)
            if won:
                st["titles"]+=1; st["title_classes"]+=1
                bank(P*3*pay+P*3*0.5*0, 0, True)
                break
            else:
                bank(P*3*0.6*pay if pts>=55 else 0, 0, False)
        log.append((cls, car_costs[cls], round(t_total/3600,2), starts, int(st["money"]), st["level"]))
    return t_total, starts, st, log, claimed

for wp,label in [(0.75,"strong player"),(0.6,"average player"),(0.45,"newer player")]:
    hrs=[];sts=[]
    for seed in range(40):
        t,s,st,log,cl = run(wp, seed)
        hrs.append(t/3600); sts.append(s)
    t,s,st,log,cl = run(wp, 7)
    print(f"{label} (wins {int(wp*100)}%): {statistics.mean(hrs):.1f} h (range {min(hrs):.1f}-{max(hrs):.1f}), {statistics.mean(sts):.0f} races, level {st['level']}, goals {len(cl)}/34, km {st['km']:.0f}")
    for row in log:
        print("   ", row)
