"""MultiSenseBadminton v1, Figshare 10.6084/m9.figshare.c.6725706.v1.
Needs curl, Python 3, NumPy and an HTTPS connection.
Usage: python3 tools/motion_reference.py [--out build/motion-profile.json]
Approximately 81 MB transferred in memory. The JSON contains aggregates only.
Data Archive Part 1: 10.6084/m9.figshare.25383010.v1 (CC0).
Documentations: 10.6084/m9.figshare.25383004.v1 (CC0).
Methods reference: 10.1038/s41597-024-03144-z.
The paper reports real-time stroke windows, not exact impacts. This
exploratory reanalysis aligns each window to peak elbow extension rate.
No racket-head, shuttle or contact measurements can be inferred here.
Only numeric-sensor HDF5 tails and the annotation workbook are fetched.
Only time bounds and Level 1 from the workbook inform the statistics.
No videos, audio, surveys, skill ratings or record-level outputs are saved.
"""
import argparse
from pathlib import Path
import json, subprocess, struct, io, zlib, zipfile
import numpy as np
from concurrent.futures import ThreadPoolExecutor
import xml.etree.ElementTree as ET

CC0 = "https://creativecommons.org/publicdomain/zero/1.0/"
TIMES_MS = (-200, -100, 0, 100, 200)
STROKES = {"Forehand Clear":"forehand_clear", "Backhand Driving":"backhand_drive"}
# Keys in data order. Keep the original seven metrics first for CLI compatibility.
METRICS = {
    "hand_speed": ("m/s", "골반 중심에 대한 오른손 노드의 3차원 속력"),
    "hand_above_shoulder": ("cm", "오른손 높이에서 오른쪽 상완 시작점의 높이를 뺀 값"),
    "hand_lateral": ("cm", "양쪽 상완 시작점의 중점에서 오른손까지를 수평 어깨선에 투영. 몸 오른쪽이 양수"),
    "elbow_inside": ("deg", "오른 팔꿈치 내각. 곧게 펴면 180도"),
    "upper_arm_lift": ("deg", "오른 위팔이 수직 아래 방향과 이루는 각"),
    "spine_tilt": ("deg", "골반 중심에서 spine 2로 향하는 벡터와 수직 위 방향 사이의 각. 기울기 방향은 구분하지 않음"),
    "shoulder_yaw": ("deg", "−200 ms에 대한 수평 어깨선의 회전"),
    "pelvis_yaw": ("deg", "−200 ms에 대한 수평 골반선의 회전"),
    "shoulder_vs_pelvis": ("deg", "같은 시점의 수평 골반선에서 수평 어깨선까지의 상대각"),
    "foot_spacing": ("cm", "두 발 노드 사이의 수평 거리. 해부학적 발목 중심의 근사치"),
    "pelvis_above_feet": ("cm", "골반 중심의 높이에서 양발 노드의 평균 높이를 뺀 값. 바닥 기준 높이가 아님"),
    "right_knee_flexion": ("deg", "오른쪽 무릎 굽힘. 180도에서 허벅지-무릎-발 노드의 내각을 뺀 값"),
    "left_knee_flexion": ("deg", "왼쪽 무릎 굽힘. 곧게 펴면 0도"),
}

def profile():
    return {
        "schema_version": 1,
        "sources": {
            "dataset":"https://doi.org/10.6084/m9.figshare.c.6725706.v1",
            "sensor_archive":"https://doi.org/10.6084/m9.figshare.25383010.v1",
            "annotations":"https://doi.org/10.6084/m9.figshare.25383004.v1",
            "input_license":{"id":"CC0-1.0","url":CC0,"scope":["sensor_archive","annotations"]},
            "joint_order":"https://doi.org/10.1038/s41597-024-03144-z",
            "axis_reference":"https://shopcdn.noitom.com.cn/newimage/0c51544770fb49d79f814e9446875121.pdf#page=4",
            "generator":"tools/motion_reference.py",
        },
        "sample":{"participants":1, "sensor_logs":2, "label":"Level 1",
                  "limitation":"한 참가자의 반복 스윙 중 일부를 분석한 참고값. 표준 자세나 모집단 분포로 해석할 수 없음"},
        "coordinates":{
            "stream":"pns-joint/global-position",
            "unit":"cm",
            "axes":"XYZ. +Y는 위쪽, XZ는 수평면. 코트 방향은 추정하지 않음",
            "origin":"매 시점 hip 노드 중심",
            "nodes_zero_based":{"hip":0,"right_up_leg":1,"right_leg":2,"right_foot":3,
                "left_up_leg":4,"left_leg":5,"left_foot":6,"spine_2":9,"head":12,
                "right_arm":14,"right_forearm":15,"right_hand":16,"left_arm":18},
            "axes_for_yaw":"어깨선은 18→14, 골반선은 4→1을 수평면에 투영. 두 벡터 a에서 b로의 각은 atan2((a×b).y, a·b), −180~180도",
        },
        "alignment":{
            "resample_hz":60, "times_ms":TIMES_MS,
            "zero":"오른 팔꿈치 내각의 증가율이 최대인 시점. 임팩트, 셔틀 발사, 라켓 속도 피크를 측정한 값이 아님",
            "derivative":"중심점 앞뒤 2프레임을 포함한 5점 최소제곱 기울기",
            "selection":"라벨 구간당 최대 1개. 손 속력 2.7~14 m/s 후보를 1.5초 이상 간격으로 고른 뒤 구간 내 가장 빠른 후보의 −23~+6프레임에서 기준점을 찾음",
            "filters":"펴는 속도 >180도/s, ±100 ms 사이 내각 증가 >28도, ±200 ms가 라벨 안에 위치. 결측 간격 40 ms 초과 제외",
        },
        "statistics":"각 시점과 항목별 선형 보간 백분위수. p50은 중앙값, p25와 p75는 사분위수. 소수 둘째 자리까지 반올림. 각 항목의 중앙값을 합친 자세는 실제 단일 스윙이 아님",
        "metrics":{key:{"unit":unit,"definition":definition} for key,(unit,definition) in METRICS.items()},
        "strokes":{},
    }

def summarize(mm, events):
    if not np.isfinite(mm).all() or mm.shape[1:] != (len(TIMES_MS),len(METRICS)):
        raise ValueError("Invalid metric sample")
    q = np.percentile(mm, [25,50,75], axis=0).round(2)
    q[q==0] = 0.0
    return {
        "source_label":events[0][2], "intervals":len(events), "included":len(mm),
        "excluded":len(events)-len(mm),
        "series":{key:{name:q[i,:,j].tolist() for i,name in enumerate(("p25","p50","p75"))}
                  for j,key in enumerate(METRICS)},
    }

def curl(url,*opts):
    return subprocess.check_output(['curl','-fsSL','--retry','2','--max-time','45',*opts,url])
def archive(id):
    x=json.loads(curl('https://api.figshare.com/v2/articles/'+str(id)+'/versions/1'))
    if x['doi']!=f'10.6084/m9.figshare.{id}.v1' or x['license']['name']!='CC0' or x['license']['url']!=CC0:
        raise ValueError('Expected the CC0 v1 archive')
    f,=x['files']
    print(x['doi'],x['license']['name'],f['id'])
    return f
def get(f,a,b):
    assert 0<=a<b<=f['size']
    url=f['download_url']
    assert url.startswith('https://ndownloader.figshare.com/files/')
    bs=curl(url,'-r',f'{a}-{b-1}','--max-filesize',str(b-a))
    assert len(bs)==b-a,(len(bs),b-a)
    return bs
def entries(f):
    n=f['size']
    tail=get(f,n-98,n)
    assert tail[:4]==b'PK\x06\x06' and tail[-22:-18]==b'PK\x05\x06'
    size,base=struct.unpack_from('<QQ',tail,40)
    assert base+size+98==n
    buf=bytearray(get(f,base,base+size)+tail)
    struct.pack_into('<Q',buf,len(buf)-34,size)
    struct.pack_into('<Q',buf,len(buf)-50,0)
    return [m for m in zipfile.ZipFile(io.BytesIO(buf)).infolist() if m.filename.endswith('.hdf5') and 'badminton-wearables' in m.filename]
def suffix_recover(buf):
    # Deflate streams have block boundaries, the first 32 KiB of history
    # is undefined on restart. Verify alignment by independently inflating
    # from a second boundary, and return only the matching suffix.
    def recover(skip):
        a=np.frombuffer(buf,dtype='u1',offset=skip)
        for shift in range(8):
            head=(a[:90000]>>shift)|(a[1:90001]<<(8-shift))
            data=head.tobytes()
            for i in np.flatnonzero((head&7)==4):
                d=zlib.decompressobj(-15,zdict=bytes(32768))
                try:
                    if len(d.decompress(data[i:i+30000],500000))<31000:continue
                    body=((a[i:-1]>>shift)|(a[i+1:]<<(8-shift))).tobytes()+bytes([int(a[-1])>>shift])
                    d=zlib.decompressobj(-15,zdict=bytes(32768))
                    raw=d.decompress(body)
                    if d.eof and len(d.unused_data)<=1:return raw
                except zlib.error:continue
        raise ValueError('deflate block unavailable')
    a=recover(0);b=recover(200000)
    assert a[-len(b)+1_000_000:]==b[1_000_000:]
    return b[1_000_000:]

def tail(f,m):
    # Transfer the last 40 MB of the compressed anonymous sensor log only.
    a=m.header_offset
    h=get(f,a,a+30)
    assert h[:4]==b'PK\x03\x04' and m.compress_type==8
    stop=a+30+sum(struct.unpack_from('<HH',h,26))+m.compress_size
    def chunk(i):
        return get(f,stop-i-4_000_000,stop-i)
    buf=b''.join(reversed(list(ThreadPoolExecutor(4).map(chunk,range(0,40000000,4000000)))))
    return suffix_recover(buf)


def annotations():
    # Official Level 1 stroke type and real-time start / stop, columns B,C,E.
    f=archive(25383004)
    assert f["id"] == 44974654
    buf=get(f,0,598941)
    assert b'Annotation Data File.xlsx' in buf[:70]
    raw=zlib.decompress(buf[70:],-15)
    z=zipfile.ZipFile(io.BytesIO(raw))
    xml=lambda name:ET.fromstring(z.read('xl/'+name+'.xml'))
    def rows():
     for _,row in ET.iterparse(z.open('xl/worksheets/sheet1.xml')):
      if row.tag.endswith('}row'):
       cells={}
       for cell in row.findall('{*}c'):
        key=cell.attrib['r'].rstrip('1234567890')
        if key not in ('B','C','E'):continue
        v=cell.findtext('{*}v')
        if cell.attrib.get('t')=='s':v=''.join(xmlstr[int(v)].itertext())
        cells[key]=v
       row.clear()
       yield cells
    xmlstr=xml('sharedStrings')
    r=rows()
    assert "Level 1" in next(r)["E"]
    intervals=[]
    for row in r:
     try:intervals.append([float(row['B']),float(row['C']),row['E']])
     except (KeyError, ValueError, TypeError):continue
    return intervals


def candidates(d,t):
    # Hip-relative positions resampled to 60 Hz. In the sliced trace,
    # [4, 5, 6, 8] index the right shoulder, elbow, wrist, left shoulder.
    # Use a centred five-point least-squares derivative in m/s. Keep
    # strong peaks 1.5 s apart, with no sensor dropout over 40 ms.
    ts=np.arange(t[0],t[-1],1/60)
    trace=d[:,[0,9,12,13,14,15,16,17,18,1,2,3,4,5,6],:]
    trace=trace-trace[:,0:1,:]
    xy=np.array([np.interp(ts,t,line) for line in trace.reshape(len(d),-1).T]).T.reshape(-1,trace.shape[1],3)
    hand=xy[:,6]
    speed=np.zeros(len(ts))
    speed[2:-2]=np.linalg.norm(2*hand[4:]+hand[3:-1]-hand[1:-3]-2*hand[:-4],axis=1)*.06
    idx=[]
    for j in np.argsort(-speed):
        if speed[j]<2.7:break
        if j<25 or j>=len(ts)-25 or speed[j]>14:continue
        if any(abs(j-i)<90 for i in idx):continue
        first,last=np.searchsorted(t,[ts[j]-.4,ts[j]+.4])
        if np.max(np.diff(t[first-1:last+1]))>.040:continue
        idx.append(j)
    return xy,speed,np.sort(idx)
def metrics(xy,speed,idx):
    right=xy[:,4]-xy[:,8]
    right[:,1]=0.
    right/=np.linalg.norm(right,axis=1,keepdims=True)
    hand=xy[:,6]-xy[:,4]
    cross=(right*(xy[:,6]-(xy[:,4]+xy[:,8])/2)).sum(1)
    arm=xy[:,5]-xy[:,4]
    fore=xy[:,6]-xy[:,5]
    normal=lambda x:x/np.linalg.norm(x,axis=1,keepdims=True)
    angle=lambda a,b:np.degrees(np.arccos(np.clip((normal(a)*normal(b)).sum(1),-1,1)))
    bend=angle(-arm,fore)
    lift=angle(arm,np.tile([0.,-1.,0.],(len(arm),1)))
    tilt=angle(xy[:,1],np.tile([0.,1.,0.],(len(arm),1)))
    data=np.stack([speed,hand[:,1],cross,bend,lift,tilt],axis=-1)
    # Added nodes 9:15 are hip, knee and foot origins, right then left.
    rh,rk,rf,lh,lk,lf = xy[:,9:15].transpose(1,0,2)
    pelvis=rh-lh
    pelvis[:,1]=0.
    pelvis=normal(pelvis)
    spacing=np.linalg.norm((rf-lf)[:,[0,2]],axis=1)
    height=-(rf[:,1]+lf[:,1])/2
    knees=np.column_stack((180-angle(rh-rk,rf-rk),180-angle(lh-lk,lf-lk)))
    def yaw(a,b):
        return np.degrees(np.arctan2(np.cross(a,b)[:,1],(a*b).sum(1)))
    samples=[]
    for ms in TIMES_MS:
        j=idx+ms*60//1000
        samples.append(np.column_stack((data[j],yaw(right[idx-12],right[j]),
            yaw(pelvis[idx-12],pelvis[j]),yaw(pelvis[j],right[j]),spacing[j],height[j],knees[j])))
    return np.stack(samples,axis=1)

def check_axes(data):
    # Verify the paper's node order and +Y assumption independently on
    # each log. Head must sit above hip, hip above both feet on average.
    head=data[:,12]-data[:,0]
    feet=data[:,0]-(data[:,3]+data[:,6])/2
    for vector in (head,feet):
        axis=np.median(vector,axis=0)
        if axis[1]<40 or abs(axis).argmax()!=1:
            raise ValueError("Unverified Y axis")
    for a,b in ((1,2),(2,3),(4,5),(5,6)):
        length=np.linalg.norm(data[:,b]-data[:,a],axis=1)
        if not np.all((length>20)&(length<70)):
            raise ValueError("Unexpected leg segments")

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out",type=Path,help="Optional UTF-8 JSON file with aggregate statistics")
    args=parser.parse_args()
    result=profile()
    intervals = annotations()
    # Known contiguous little-endian offsets for pns-joint/global-position,
    # (n,63) float32 in cm, followed by time_s (n,1) float64. Pinned to v1.
    # Two logs of one anonymous participant. No survey or video ratings.
    f=archive(25383010)
    assert f['id']==44975182
    e=entries(f)
    for i,n,offset in [(11,98903,99167876+2*(286*98903+2048)),(12,102300,107530336+2*(286*102300+2048))]:
        m=e[i]
        assert m.CRC == {11:377643698,12:21320825}[i]
        raw=tail(f,m)
        start=m.file_size-len(raw)
        first=(start-offset+251)//252
        assert 0<first<n
        data=np.frombuffer(raw,'<f4',(n-first)*63,offset+first*252-start).reshape(-1,21,3)
        t=np.frombuffer(raw,'<f8',n,offset+252*n-start)[first:]
        assert np.all(np.diff(t)>0) and np.isfinite(data).all()
        for bone in (14,15):
            length=np.linalg.norm(data[:,bone+1]-data[:,bone],axis=1)
            assert np.all((length>24)&(length<34))
        check_axes(data)
        events=[(a,b,k) for a,b,k in intervals if t[0]<=a<b<=t[-1]]
        assert len(set(k for a,b,k in events))==1
        x,s,peaks=candidates(data,t)
        # Choose at most one primary swing per labelled interval. The hand
        # maximum can occur on recovery; align on peak elbow extension rate.
        arm=x[:,5]-x[:,4]
        fore=x[:,6]-x[:,5]
        normal=lambda x:x/np.linalg.norm(x,axis=1,keepdims=True)
        elbow=np.degrees(np.arccos(np.clip((normal(-arm)*normal(fore)).sum(1),-1,1)))
        vel=np.zeros(len(s))
        vel[2:-2]=(2*elbow[4:]+elbow[3:-1]-elbow[1:-3]-2*elbow[:-4])*6
        # Analyst-defined filters: >180 degrees/s and a net gain above
        # 28 degrees over 200 ms. The entire +/-200 ms window must fit.
        ids=[]
        for a,b,k in events:
            subset=[j for j in peaks if a<=t[0]+j/60<=b]
            if not subset:continue
            best=max(subset,key=lambda j:s[j])
            j=best-23+np.argmax(vel[best-23:best+7])
            if j<26 or vel[j]<=180 or elbow[j+6]-elbow[j-6]<=28:continue
            if not a<=t[0]+j/60-.2<t[0]+j/60+.2<=b:continue
            l,r=np.searchsorted(t,[t[0]+j/60-.2,t[0]+j/60+.2])
            if np.max(np.diff(t[l-1:r+1]))<=.04:ids.append(j)
        assert len(ids)==len(set(ids))
        mm=metrics(x,s,np.array(ids))
        result["strokes"][STROKES[events[0][2]]] = summarize(mm, events)
        mm=mm[:,:,:7]
        print(events[0][2], 'intervals',len(events),'included',len(ids))
        print('Median: hand speed relative to hips (m/s), hand minus shoulder height (cm), hand lateral (cm), elbow inside (deg), upper arm from down (deg), spine tilt (deg), shoulder-line yaw from -200ms (deg)')
        for dt,row in zip(TIMES_MS,np.median(mm,axis=0)):
            print(dt,*np.round(row,2))
        print('p25/p75 at peak',np.round(np.percentile(mm[:,2,:],[25,75],axis=0),2))


    if set(result["strokes"])!=set(STROKES.values()):
        raise ValueError("Expected both labelled strokes")
    if args.out:
        args.out.write_text(json.dumps(result,ensure_ascii=False,allow_nan=False,indent=2)+"\n",encoding="utf-8")

if __name__ == "__main__":
    main()
