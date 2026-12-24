import pdfplumber
def scan(path):
    out=[]
    with pdfplumber.open(path) as p:
        for pi,pg in enumerate(p.pages):
            cs=sorted(pg.chars,key=lambda c:(round(c['bottom']/3),c['x0']))
            lines=[]
            for c in sorted(pg.chars,key=lambda c:c['bottom']):
                if lines and abs(lines[-1][0]['bottom']-c['bottom'])<2.5: lines[-1].append(c)
                else: lines.append([c])
            for L in lines:
                L.sort(key=lambda c:c['x0']); i=0; lab=''
                while i<len(L):
                    c=L[i]
                    if c['text']=='_':
                        j=i
                        while j+1<len(L) and L[j+1]['text']=='_' and L[j+1]['x0']-L[j]['x1']<1.5: j+=1
                        if j>i:
                            out.append(dict(k='b',p=pi,x=round(c['x0'],1),w=round(L[j]['x1']-c['x0'],1),y=round(float(pg.height)-c['bottom'],1),s=round(c['size'],1),lab=lab.strip()[-28:]))
                            lab=''
                        i=j+1; continue
                    if c['text']=='☐':
                        nxt=''.join(x['text'] for x in L[i+1:i+22]).split('☐')[0]
                        out.append(dict(k='c',p=pi,x=round(c['x0'],1),w=round(c['width'],1),y=round(float(pg.height)-c['bottom'],1),s=round(c['size'],1),lab=nxt.strip()[:20]))
                        i+=1; lab=''; continue
                    lab+=c['text']; i+=1
    return out
