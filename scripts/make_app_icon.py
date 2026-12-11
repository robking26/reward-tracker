import sys
# Renders the app icon: "75" inside a three-quarter lime ring on charcoal.
# Usage: python3 scripts/make_app_icon.py <Inter-Black.otf> <out-1024.png> <preview-256.png>
from PIL import Image, ImageDraw, ImageFont
S=4096; W=1024
bg=(0x17,0x19,0x1B); track=(0x30,0x35,0x36); lime=(0xC5,0xF2,0x77)
img=Image.new('RGB',(S,S),bg); d=ImageDraw.Draw(img)
c=S/2; r=S*0.345; w=int(S*0.085)
box=[c-r,c-r,c+r,c+r]
d.arc(box,0,360,fill=track,width=w)
start=-90; end=-90+270  # three quarters: 75%
d.arc(box,start,end,fill=lime,width=w)
import math
for a in (start,end):  # round caps
    x=c+(r-w/2)*math.cos(math.radians(a)); y=c+(r-w/2)*math.sin(math.radians(a))
    d.ellipse([x-w/2,y-w/2,x+w/2,y+w/2],fill=lime)
font=ImageFont.truetype(sys.argv[1], int(S*0.30))
t="75"; bb=d.textbbox((0,0),t,font=font)
d.text((c-(bb[0]+bb[2])/2, c-(bb[1]+bb[3])/2), t, font=font, fill=(0xF5,0xF5,0xF3))
img.resize((W,W),Image.LANCZOS).save(sys.argv[2])
img.resize((256,256),Image.LANCZOS).save(sys.argv[3])
