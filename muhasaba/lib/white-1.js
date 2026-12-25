/* «خلفية بيضا»: a photo taken on a plain light background gets a pure white background; the product keeps its own tones and engraving.
   Any other photo (shop, cartons, a hand) is only resized. The same file runs as a worker (several photos at once, the screen stays smooth)
   and, on old devices without OffscreenCanvas, as a normal script. lib files are kept on the device for good: after a change give the file a new number. */
(()=>{
const DOC=typeof document!=='undefined',cv0=(w,h)=>{if(!DOC)return new OffscreenCanvas(w,h);const c=document.createElement('canvas');c.width=w;c.height=h;return c};
/* GT: an edge stronger than this stops the background · DT: how dark a soft shadow may be · IN: what background grey becomes when seen through the product · CL: strength of the small pattern */
const GT=9,DT=62,IN=.85,CL=1;
/* plain light background (paper / studio grey) -> white, then trim the empty margin. Any other photo stays exactly as it is. */
function whiten(im,max){const W0=im.naturalWidth||im.width,H0=im.naturalHeight||im.height,z=Math.min(1,max/Math.max(W0,H0)),w=Math.round(W0*z),h=Math.round(H0*z),c=cv0(w,h),x=c.getContext('2d',{willReadFrequently:true});x.imageSmoothingQuality='high';x.drawImage(im,0,0,w,h);
  const D=x.getImageData(0,0,w,h),d=D.data,P=[],st=Math.max(1,Math.round((w+h)/220)),b=Math.max(2,Math.round(Math.min(w,h)*.02));
  const add=(i,j)=>{const o=(j*w+i)*4;P.push([i/w,j/h,d[o],d[o+1],d[o+2]])};for(let i=b;i<w-b;i+=st){add(i,b);add(i,h-1-b)}for(let j=b;j<h-b;j+=st){add(b,j);add(w-1-b,j)}
  const lum=p=>(p[2]+p[3]+p[4])/3,med=[...P].map(lum).sort((a,b)=>a-b)[P.length>>1];
  let Q=P.filter(p=>Math.abs(lum(p)-med)<34&&Math.max(p[2],p[3],p[4])-Math.min(p[2],p[3],p[4])<30);
  if(med<140||Q.length<P.length*.8)return{c,clean:false,share:Q.length/P.length};
  /* light falls off across the table: fit a smooth surface to the border, per colour */
  const fit=ch=>{const n=5,A=Array.from({length:n},()=>new Float64Array(n+1));for(const p of Q){const [u,v]=p,f=[1,u,v,u*u,v*v];for(let a=0;a<n;a++){for(let q=0;q<n;q++)A[a][q]+=f[a]*f[q];A[a][n]+=f[a]*p[ch]}}
    for(let a=0;a<n;a++){let m=a;for(let r=a+1;r<n;r++)if(Math.abs(A[r][a])>Math.abs(A[m][a]))m=r;[A[a],A[m]]=[A[m],A[a]];const pv=A[a][a]||1e-9;for(let q=a;q<=n;q++)A[a][q]/=pv;for(let r=0;r<n;r++)if(r!==a){const k=A[r][a];for(let q=a;q<=n;q++)A[r][q]-=k*A[a][q]}}return A.map(r=>r[n])};
  const F=[fit(2),fit(3),fit(4)],N=w*h,bgAt=(q,u,v)=>{const f=F[q];return Math.max(120,f[0]+f[1]*u+f[2]*v+f[3]*u*u+f[4]*v*v)};
  /* 1) what is background: smooth area reached from the border (soft shadows too). An edge or a pattern stops it, so the product is never touched */
  const lu=new Float32Array(N),df=new Float32Array(N),sm=new Float32Array(N);for(let j=0,i=0;j<h;j++)for(let k=0;k<w;k++,i++){const o=i*4,u=k/w,v=j/h,r=d[o]/bgAt(0,u,v),g=d[o+1]/bgAt(1,u,v),e=d[o+2]/bgAt(2,u,v),m=(r+g+e)/3;lu[i]=m*200;df[i]=Math.max(Math.abs(r-m),Math.abs(g-m),Math.abs(e-m))*200}
  const box3=(A,B)=>{for(let j=0,i=0;j<h;j++)for(let k=0;k<w;k++,i++){let t=0,n=0;for(let a=-1;a<2;a++)for(let q=-1;q<2;q++){const y=j+a,z=k+q;if(y>=0&&z>=0&&y<h&&z<w){t+=A[y*w+z];n++}}B[i]=t/n}};box3(lu,sm);
  const ok=new Uint8Array(N);for(let j=0,i=0;j<h;j++)for(let k=0;k<w;k++,i++){const gx=Math.abs(sm[j*w+Math.min(w-1,k+2)]-sm[j*w+Math.max(0,k-2)]),gy=Math.abs(sm[Math.min(h-1,j+2)*w+k]-sm[Math.max(0,j-2)*w+k]);ok[i]=gx+gy<GT&&sm[i]>200-DT&&df[i]<14?1:0}
  const flood=src=>{const m=new Uint8Array(N),st=[];const pu=i=>{if(src[i]&&!m[i]){m[i]=1;st.push(i)}};for(let k=0;k<w;k++)for(let q=0;q<3;q++){pu(q*w+k);pu((h-1-q)*w+k)}for(let j=0;j<h;j++)for(let q=0;q<3;q++){pu(j*w+q);pu(j*w+w-1-q)}
    while(st.length){const i=st.pop(),k=i%w;if(k)pu(i-1);if(k<w-1)pu(i+1);if(i>=w)pu(i-w);if(i<N-w)pu(i+w)}return m};
  /* distance-free erode/dilate by r (two passes) */
  const mor=(m,r,on)=>{const t=new Uint8Array(N),o=new Uint8Array(N);for(let j=0;j<h;j++){let c=-1e9;for(let k=0;k<w;k++){if(m[j*w+k]===on)c=k;if(k-c<=r)t[j*w+k]=1}c=1e9;for(let k=w-1;k>=0;k--){if(m[j*w+k]===on)c=k;if(c-k<=r)t[j*w+k]=1}}
    for(let k=0;k<w;k++){let c=-1e9;for(let j=0;j<h;j++){if(t[j*w+k])c=j;if(j-c<=r)o[j*w+k]=1}c=1e9;for(let j=h-1;j>=0;j--){if(t[j*w+k])c=j;if(c-j<=r)o[j*w+k]=1}}return o};
  /* narrow leaks into the product are closed: shrink the background, reach it again from the border, grow it back */
  const r0=Math.max(2,Math.round(Math.max(w,h)/170)),nb=mor(flood(ok),r0,0),core=new Uint8Array(N);for(let i=0;i<N;i++)core[i]=nb[i]?0:1;const bk=mor(flood(core),r0+2,1),nr=mor(bk,r0+4,1);for(let i=0;i<N;i++)if(!bk[i]&&nr[i]&&ok[i]&&sm[i]>184)bk[i]=1;
  /* rough background (concrete, cloth): no clean cut there, use the plain way */
  let rg=0,rn=0;for(let k=b;k<w-b;k+=2){rg+=bk[b*w+k]+bk[(h-1-b)*w+k];rn+=2}for(let j=b;j<h-b;j+=2){rg+=bk[j*w+b]+bk[j*w+w-1-b];rn+=2}const cut=rg/rn>.8;if(!cut)bk.fill(1);
  /* clarity: small pattern (engraving, mesh) stands out again on the product */
  const bl=(A,r)=>{const t=new Float32Array(N),o=new Float32Array(N),n=2*r+1;for(let j=0;j<h;j++){let q=0;for(let k=-r;k<=r;k++)q+=A[j*w+Math.min(w-1,Math.max(0,k))];for(let k=0;k<w;k++){t[j*w+k]=q/n;q+=A[j*w+Math.min(w-1,k+r+1)]-A[j*w+Math.max(0,k-r)]}}for(let k=0;k<w;k++){let q=0;for(let j=-r;j<=r;j++)q+=t[Math.min(h-1,Math.max(0,j))*w+k];for(let j=0;j<h;j++){o[j*w+k]=q/n;q+=t[Math.min(h-1,j+r+1)*w+k]-t[Math.max(0,j-r)*w+k]}}return o},b1=bl(lu,Math.max(3,r0+1));
  /* 2) soft edge between the two */
  let al=new Float32Array(N),t2=new Float32Array(N);for(let i=0;i<N;i++)al[i]=bk[i];box3(al,t2);box3(t2,al);
  let x0=w,y0=h,x1=0,y1=0;for(let j=0,o=0,i=0;j<h;j++){const v=j/h;for(let k=0;k<w;k++,o+=4,i++){const u=k/w,a=al[i];let mn=255;for(let q=0;q<3;q++){const bg=bgAt(q,u,v),c=d[o+q],full=Math.min(255,c*255/(bg*.955));
        /* the product: its own colours and pattern. Light is lifted so that background grey seen through it reads as near white, and bright parts keep their steps instead of burning out */
        const cl=c+Math.max(-34,Math.min(20,(lu[i]-b1[i])*(bg/200)*CL)),e=Math.max(0,Math.min(1,cl/255)),e0=bg/255,p=Math.log(1-IN)/Math.log(1-Math.min(.97,e0)),pr=255*(1-Math.pow(1-e,Math.max(1,p)));d[o+q]=full*a+pr*(1-a);if(d[o+q]<mn)mn=d[o+q]}
      if((mn<205||a<.5)&&k>b&&j>b&&k<w-b&&j<h-b){if(k<x0)x0=k;if(k>x1)x1=k;if(j<y0)y0=j;if(j>y1)y1=j}}}
  x.putImageData(D,0,0);if(x1-x0<w*.1||y1-y0<h*.1)return{c,clean:true};const m=Math.round(Math.max(w,h)*.025);x0=Math.max(0,x0-m);y0=Math.max(0,y0-m);x1=Math.min(w,x1+m);y1=Math.min(h,y1+m);
  const t=cv0(x1-x0,y1-y0);t.getContext('2d').drawImage(c,x0,y0,t.width,t.height,0,0,t.width,t.height);return{c:t,clean:true}}
const run=async(im,max,q)=>{const R=whiten(im,max),b=R.c.convertToBlob?await R.c.convertToBlob({type:'image/jpeg',quality:q}):await new Promise(r=>R.c.toBlob(r,'image/jpeg',q));const o={b,w:R.c.width,h:R.c.height,clean:R.clean};R.c.width=0;return o};
if(DOC)window.whiteRun=run;
else onmessage=async e=>{const {id,im,max,q}=e.data;try{const o=await run(im,max,q);im.close();postMessage({id,...o})}catch(x){postMessage({id,err:String(x)})}};
})();
