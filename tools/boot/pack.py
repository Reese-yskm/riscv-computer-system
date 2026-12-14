"""MyOS 开场：在电脑上生成逐帧写入指令，板上不解码 MP4。"""
import argparse
from pathlib import Path
import struct
import subprocess
import random
import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import imageio_ffmpeg

FPS, OPEN, RATE = 15, 60, 44100
BLOCK = 512
# 固定在屏幕坐标上的有序抖动，避免静止的天空随时间闪动。
BAYER = np.array([[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]],np.uint16)
DITHER = np.tile(BAYER,(150,200))[:,:,None]

def opening(font):
    # 独立矢量轮廓，斜切几何字、开口电源 O。高分辨率栅格化后缩小。
    mark = Image.new("RGB",(1600,1200))
    draw = ImageDraw.Draw(mark)
    def shape(points, color="#f7ffff"):
        draw.polygon([(2*(x+(320-y)*0.32),2*y) for x,y in points],fill=color)
    cyan="#06f8ff"
    shape([(100,320),(100,215),(132,215),(166,263),(200,215),(232,215),
           (232,320),(200,320),(200,262),(166,303),(132,262),(132,320)])
    shape([(244,242),(274,242),(274,296),(313,296),(313,242),(343,242),
           (343,337),(317,365),(261,365),(261,339),(306,339),(313,330),(313,320),(263,320),(244,302)])
    shape([(405,215),(382,215),(355,243),(355,294),(382,320),(462,320),
           (489,294),(489,243),(462,215),(439,215),(439,241),(450,241),
           (459,251),(459,284),(449,294),(395,294),(385,284),(385,251),(394,241),(405,241)],cyan)
    shape([(411,203),(433,203),(433,256),(411,256)],cyan)
    shape([(615,215),(523,215),(499,237),(499,259),(519,280),(581,280),
           (588,287),(581,294),(500,294),(500,320),(592,320),(616,296),
           (616,274),(596,255),(535,255),(528,248),(535,241),(615,241)],cyan)
    mark=mark.resize((800,600),Image.Resampling.LANCZOS)
    halo=np.asarray(mark.filter(ImageFilter.GaussianBlur(8)),np.float32)
    ink=np.asarray(mark,np.float32)
    rng=random.Random(362)
    columns=[(x,rng.randrange(-38,6),rng.uniform(.35,1.1),rng.randrange(8,22))
             for x in range(4,800,14)]
    body=ImageFont.truetype(font,14)
    sig=ImageFont.truetype(font,24)
    for n in range(OPEN):
        layer=Image.new("RGB",(800,600))
        pen=ImageDraw.Draw(layer)
        for x,y,v,h in columns:
            head=int(y+n*v)
            for k in range(h):
                yy=((head-k)%51)*16-16
                if yy>=600: continue
                dim=.11 if 62<x<685 and 164<yy<406 else 1
                l=int(222*dim*(1-k/h)**2)
                token=rng.choice("0123456789ABCDEF")
                if x%112==4 and k%5==1: token=rng.choice(["lui","jal","lw","xor","mul","addi"])
                pen.text((x,yy),token,font=body,fill=(l//8,l,l//3))
        pen.text((462,351),"by wxr&zbn"[:max(0,(n-28)*2)],font=sig,fill="#bac8ce")
        sweep=np.clip((n*35-270-np.arange(800))/55,0.,1.).astype(np.float32)[None,:,None]
        a=np.maximum(np.asarray(layer),sweep*(ink+.42*halo))
        yield np.clip(a*min(1,n/6,(OPEN-n)/7),0,255).astype(np.uint8)

def video(path):
    cap=cv2.VideoCapture(str(path))
    if not cap.isOpened() or abs(cap.get(cv2.CAP_PROP_FPS)-60)>.01:
        raise ValueError("Expected 60 fps source")
    i=0
    while cap.grab():
        if i%4==0:
            ok,bgr=cap.retrieve()
            if not ok: raise IOError("Cannot decode frame")
            a=np.zeros((600,800,3),np.uint8)
            a[75:525]=cv2.resize(bgr,(800,450),interpolation=cv2.INTER_AREA)[:,:,::-1]
            yield a
        i+=1
    cap.release()
    if i<1790 or i>1800: raise ValueError("Expected original 30 s wallpaper")

def encode(out,frames,threshold):
    # 交替写两个后台地址，差分的基准是同一槽上次实际保留的 RGB。
    history=[None,None]
    offsets=[]
    for n,a in enumerate(frames):
        offsets.append(out.tell())
        prev=history[n%2]
        p=a.reshape(600,200,12)
        if prev is None:
            mask=np.ones((600,200),bool)
            history[n%2]=p.copy()
        else:
            mask=cv2.absdiff(a,prev.reshape(a.shape)).reshape(p.shape).max(2)>threshold
            prev[mask]=p[mask]
        q=np.minimum((a.astype(np.uint16)+DITHER+1)//17,15)
        pix=((q[:,:,0]<<8)|(q[:,:,1]<<4)|q[:,:,2]).astype('<u2')
        # 每个块单独一次 AXI 读。相邻短跨度合并，写不跨行。
        edges=np.diff(np.pad(mask.astype(np.int8),((0,0),(1,1))),axis=1)
        starts=np.argwhere(edges==1)
        ends=np.where(edges==-1)[1]
        data=bytearray()
        for i,(y,x) in enumerate(starts):
            if i and starts[i-1,0]==y and x-ends[i-1]<=2: continue
            while i+1<len(starts) and starts[i+1,0]==y and starts[i+1,1]-ends[i]<=2: i+=1
            end=int(ends[i]);x=int(x);y=int(y)
            while x<end:
                space=64-(len(data)//8)%64
                if space==1:
                    data.extend(bytes(8));space=64
                count=min(space-1,end-x)
                data.extend(struct.pack('<Q',(count<<24)|(y<<11)|(x<<3)))
                data.extend(pix[y,4*x:4*(x+count)].tobytes())
                x+=count
        data.extend(struct.pack('<Q',0xffffffff))
        data.extend(bytes(-len(data)%BLOCK))
        out.write(data)
    return offsets

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("mp4",type=Path)
    ap.add_argument("directory",type=Path)
    ap.add_argument("--font",default="C:/Windows/Fonts/consola.ttf")
    ap.add_argument("--threshold",type=int,default=12)
    args=ap.parse_args()
    dest=args.directory
    dest.mkdir(parents=True,exist_ok=True)
    header=dest/'index.bin'
    if header.exists(): raise FileExistsError("Choose a new output directory")
    with (dest/'frames.bin').open('xb') as out:
        intro=encode(out,opening(args.font),0)
        print("Opening",out.tell(),flush=True)
        movie=encode(out,video(args.mp4),args.threshold)
        length=out.tell()
        print("Video frames",len(movie),"Total bytes",length)
        if length>112*1024**2: raise ValueError("Frames exceed DDR budget")
    pcm=subprocess.check_output([imageio_ffmpeg.get_ffmpeg_exe(),'-v','error','-i',str(args.mp4),
            '-vn','-ac','1','-ar',str(RATE),'-f','s16le','-'])
    samples=RATE*len(movie)//FPS
    if len(pcm)<2*(samples-RATE//3): raise ValueError("Audio too short")
    sound=np.frombuffer(pcm[:2*samples].ljust(samples*2,b'\0'),dtype='<i2').copy()
    ramp=np.linspace(0,1,2205)
    sound[:2205]=(sound[:2205]*ramp).astype(np.int16)
    sound[-2205:]=(sound[-2205:]*ramp[::-1]).astype(np.int16)
    (dest/'pcm.bin').write_bytes(sound.tobytes().ljust((2*samples+511)//512*512,b'\0'))
    fields=[0x31534f4d,length,len(intro),len(movie),samples,FPS,RATE,1]+intro+movie
    header.write_bytes(struct.pack('<%dI'%len(fields),*fields).ljust(4096,b'\0'))

if __name__=='__main__':
    main()
