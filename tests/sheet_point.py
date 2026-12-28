import json,os,re,random,subprocess as sp,sys,time
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); os.environ['LANE']='8'; from ctl import call
S=os.environ['S']; p=sp.Popen([os.path.dirname(os.path.abspath(__file__))+'/lab/SheetLab'],stdin=sp.PIPE,stdout=sp.PIPE,text=True,bufsize=1); time.sleep(1.2)
def sel(r,c): p.stdin.write(f'sel {r} {c}\n'); p.stdin.flush(); l=p.stdout.readline().split(); time.sleep(.35); return float(l[1]),float(l[2])
W=1512; wd=[48.0,92,60,110,150,170,92,92,104,104,84,84,90,90]; heads=["序号","姓名","性别","手机号","身份证号","个人邮箱","所在城市","在职状态","课程领域","擅长学科","是否在读","学历"]; x0,y0,h=34.0,268.0,14.0; L='ABCDEFGHIJKLMN'; random.seed(7)
def cell(x,y,bar,H):
    X=x/1000*W-x0; Y=y/1000*H-bar-y0; r=int(Y//h); c=-1; a=0
    for i,q in enumerate(wd):
        if a<=X<a+q: c=i
        a+=q
    return r,c
yuan=0; res={}
def ask(q):
    global yuan
    r=call({"op":"ask","app":"SheetLab","text":q,"system":"按要求回答，只给结果，不解释。坐标用 0 到 1000 的整数，左上角是 0 0，右下角是 1000 1000。"},40); yuan+=((r.get('in',0)-max(0,r.get('hit',0)))*.15+max(0,r.get('hit',0))*.003+r.get('out',0)*.6)/1e6*7.1; return r.get('answer',str(r))
for name in ('按地址','按意思'):
    ok=row=col=0; N=16; off=[]
    for k in range(N):
        bar,H=sel(random.randrange(2,20),random.randrange(1,12)); c=random.randrange(1,12); r=random.randrange(3,9) if name=='按地址' else 3
        a=ask(f"要点中 {L[c]}{r+1} 这个格子，点哪里？只回：x y" if name=='按地址' else f"要在“李明”下面一行填一个新人的“{heads[c]}”，该点哪个格子？只回：x y"); g=re.findall(r'\d+\.?\d*',a)
        if len(g)<2: print('答非所问',a[:40]); continue
        rr,cc=cell(float(g[0]),float(g[1]),bar,H); ok+=(rr,cc)==(r,c); row+=rr!=r; col+=cc!=c; off.append(rr-r)
    res[name]=(ok,N); print(name,'点中',ok,'/',N,'行错',row,'列错',col,'差几行',off)
good=0
for k in range(12):
    r,c=random.randrange(2,20),random.randrange(1,12); sel(r,c); a=ask("现在选中的是哪个格子？只回地址，比如 A1"); good+=a.strip().upper().startswith(f"{L[c]}{r+1}") and not a.strip()[len(f"{L[c]}{r+1}"):][:1].isdigit()
print('看得出选中了哪格',good,'/ 12'); print('花费',round(yuan,4),'元'); p.kill()
