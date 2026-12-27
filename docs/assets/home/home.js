(() => {
// Old links to sections that are pages of their own now.
const moved={'#widgets':'widgets.html','#touchbar':'touch-bar.html','#faq':'#install','#compare':'#install'}[location.hash];if(moved)location.replace(moved);

const IMG = new Proxy({}, { get: (_, name) => `assets/home/${name}.webp` });
const $=i=>document.getElementById(i),ui=$('ui'),bar=$('bar'),cam=$('cam'),say=t=>$('say').textContent=t,calm=matchMedia('(prefers-reduced-motion:reduce)').matches;
// One water surface covers the page. It runs only while something is moving, then stops completely.
const page=document.querySelector('.page');let cs=7,GW=0,GH=0,cur1,prev,next,tex,raf=0,last=0,debt=0,awake=0;
const HEAD=`precision highp float;uniform vec2 R;uniform vec4 B;uniform vec3 S;uniform sampler2D M;
vec2 slope(){vec2 f=gl_FragCoord.xy/R;vec2 q=B.xy+vec2(f.x,1.-f.y)*B.zw;return (texture2D(M,(q/S.x+.5)/S.yz).rg*255.-128.)/420.;}`;
const SEA=HEAD+`void main(){vec2 g=slope();float l=dot(g,vec2(-.6,-.8)),m=length(g);
float hi=smoothstep(.002,.06,l),lo=smoothstep(.002,.075,-l);vec3 tint=mix(vec3(.10,.30,.98),vec3(1.,.36,.28),smoothstep(-.03,.03,g.x-g.y*.35));
float a=lo*.34;vec3 c=tint*a+vec3(1.)*hi*.95;gl_FragColor=vec4(c,min(1.,a+hi*.95));}`;
const FS=HEAD+`uniform float T,Z;uniform vec2 O;
float wave(vec2 p){float d=distance(p,O);return T<0.?0.:exp(-pow((d-T*.95)*6.,2.))*exp(-T*1.15);}
float H(vec2 p){float w=wave(p);p*=Z;p+=vec2(1.3,.4);p+=.42*sin(p.yx*vec2(1.5,1.1)+vec2(.6,2.1));p+=.26*sin(p.yx*vec2(2.7,2.2)+vec2(4.2,.3));return sin(p.x*1.9+p.y*2.5)*.5+.22*sin(p.x*4.3-p.y*2.1+1.)+w*.55;}
void main(){vec2 w=slope()*vec2(1.,-1.);vec2 p=(gl_FragCoord.xy-.5*R)/R.y;p-=w*1.5;float e=.004,h=H(p);vec2 g=vec2(H(p+vec2(e,0.))-h,H(p+vec2(0.,e))-h)/e;g+=w*22.;vec3 n=normalize(vec3(-g*.42,1.));
float l=dot(n,normalize(vec3(-.55,.6,.6))),s=pow(max(dot(n,normalize(vec3(-.3,.55,.9))),0.),26.);
float k=h*.5+.5;vec3 c=mix(vec3(.015,.05,.27),vec3(.06,.27,.86),smoothstep(.05,.55,k));c=mix(c,vec3(.98,.33,.27),smoothstep(.5,.86,k+p.x*.22-p.y*.2));c=mix(c,vec3(1.,.76,.55),smoothstep(.82,1.2,k+p.x*.2-p.y*.16));
c*=.42+.78*clamp(l,0.,1.);c+=vec3(.75,.86,1.)*s*.42;c+=vec3(1.,.9,.82)*wave(p)*.4;c+=vec3(.8,.9,1.)*smoothstep(.006,.08,dot(w,vec2(-.6,.8)))*.4;
c+=(fract(sin(dot(gl_FragCoord.xy,vec2(12.9,78.2)))*43758.5)-.5)*.012;gl_FragColor=vec4(c,1.);}`;
const SHEEN=HEAD+`void main(){vec2 g=slope();float a=smoothstep(.006,.08,dot(g,vec2(-.6,-.8)))*.34;gl_FragColor=vec4(vec3(.85,.93,1.)*a,a);}`;
const surface=(cv,src,res,Z,O)=>{const g=cv.getContext('webgl',{preserveDrawingBuffer:true,antialias:false});if(!g){cv.remove();return null}
const P=g.createProgram();for(const[t,c]of[[g.VERTEX_SHADER,'attribute vec2 a;void main(){gl_Position=vec4(a,0.,1.);}'],[g.FRAGMENT_SHADER,src]]){const o=g.createShader(t);g.shaderSource(o,c);g.compileShader(o);if(!g.getShaderParameter(o,g.COMPILE_STATUS))console.error(g.getShaderInfoLog(o));g.attachShader(P,o)}g.bindAttribLocation(P,0,'a');g.linkProgram(P);g.useProgram(P);g.bindBuffer(g.ARRAY_BUFFER,g.createBuffer());g.bufferData(g.ARRAY_BUFFER,new Float32Array([-1,-1,3,-1,-1,3]),g.STATIC_DRAW);g.enableVertexAttribArray(0);g.vertexAttribPointer(0,2,g.FLOAT,false,0,0);
g.bindTexture(g.TEXTURE_2D,g.createTexture());for(const[k,v]of[[g.TEXTURE_WRAP_S,g.CLAMP_TO_EDGE],[g.TEXTURE_WRAP_T,g.CLAMP_TO_EDGE],[g.TEXTURE_MIN_FILTER,g.LINEAR],[g.TEXTURE_MAG_FILTER,g.LINEAR]])g.texParameteri(g.TEXTURE_2D,k,v);
const u={};for(const n of['R','B','S','T','Z','O'])u[n]=g.getUniformLocation(P,n);const me={cv,seen:true,t0:-1e9,
size(){const d=Math.min(Math.min(devicePixelRatio||1,1.5)*res,(O?1500:900)/Math.max(1,cv.clientWidth));cv.width=Math.max(1,cv.clientWidth*d);cv.height=Math.max(1,cv.clientHeight*d);me.place()},place(){const a=cv.getBoundingClientRect(),b=page.getBoundingClientRect();me.box=[a.left-b.left,a.top-b.top,a.width,a.height]},
draw(now){if(!tex)return;me.place();const T=(now-me.t0)/1000;g.viewport(0,0,cv.width,cv.height);g.texImage2D(g.TEXTURE_2D,0,g.RGBA,GW,GH,0,g.RGBA,g.UNSIGNED_BYTE,new Uint8Array(tex.buffer));g.uniform2f(u.R,cv.width,cv.height);g.uniform4f(u.B,...me.box);g.uniform3f(u.S,cs,GW,GH);if(O){g.uniform1f(u.T,T<3.2?T:-1);g.uniform1f(u.Z,Z);g.uniform2f(u.O,...O)}g.drawArrays(g.TRIANGLES,0,3)}};return me};
const sea=surface($('sea'),SEA,.6),s1=surface($('c1'),FS,1,1,[0,.5]),s2=surface($('c2'),FS,1,.62,[0,0]),s3=surface($('c3'),SHEEN,.5),s4=surface($('c4'),SHEEN,.5),all=[sea,s1,s2,s3,s4].filter(Boolean);
const flow=()=>{let top=0;for(let y=1;y<GH-1;y++)for(let i=y*GW+1,e=i+GW-2;i<e;i++){const v=(2*cur1[i]-prev[i]+.28*(cur1[i-1]+cur1[i+1]+cur1[i-GW]+cur1[i+GW]-4*cur1[i]))*.9925;next[i]=v;if(v>top)top=v;else if(-v>top)top=-v}
for(let x=0;x<GW;x++){next[x]=cur1[x+GW];next[(GH-1)*GW+x]=cur1[(GH-2)*GW+x]}for(let y=0;y<GH;y++){next[y*GW]=cur1[y*GW+1];next[y*GW+GW-1]=cur1[y*GW+GW-2]}
const o=prev;prev=cur1;cur1=next;next=o;return top};
const bake=()=>{for(let y=1;y<GH-1;y++)for(let i=y*GW+1,e=i+GW-2;i<e;i++){tex[i*4]=128+(cur1[i+1]-cur1[i-1])*210;tex[i*4+1]=128+(cur1[i+GW]-cur1[i-GW])*210}};
const press=(x,y,a,r=6)=>{x/=cs;y/=cs;const k=Math.ceil(r*2.4);for(let j=Math.max(1,y-k|0);j<Math.min(GH-1,y+k);j++)for(let i=Math.max(1,x-k|0);i<Math.min(GW-1,x+k);i++){const q=((i-x)**2+(j-y)**2)/(r*r),v=a*(1-q)*Math.exp(-q);cur1[j*GW+i]-=v;prev[j*GW+i]-=v*.8}};
const tick=now=>{raf=0;if(!GW)return;debt=Math.min(debt+(now-last)*.12,5);last=now;let top=0,ran=0;while(debt>=1){top=flow();debt--;ran=1}if(ran)awake=top>.014;if(!awake){cur1.fill(0);prev.fill(0)}bake();const lit=all.some(s=>now-s.t0<3300);all.forEach(s=>s.seen&&s.draw(now));if(awake||lit)raf=requestAnimationFrame(tick)};
const wake=()=>{awake=1;if(!raf){last=performance.now();raf=requestAnimationFrame(tick)}};
const fit=()=>{const w=page.clientWidth,h=page.clientHeight;cs=Math.max(6,Math.sqrt(w*h/52000));const gw=Math.ceil(w/cs)+1,gh=Math.ceil(h/cs)+1;if(gw!==GW||gh!==GH){GW=gw;GH=gh;[cur1,prev,next]=[0,0,0].map(()=>new Float32Array(GW*GH));tex=new Uint8ClampedArray(GW*GH*4).fill(128)}all.forEach(s=>{s.size();s.draw(performance.now())})};
new ResizeObserver(fit).observe(page);const eye=new IntersectionObserver(a=>a.forEach(x=>{const s=all.find(s=>s.cv===x.target);s.seen=x.isIntersecting;if(s.seen)s.draw(performance.now())}));all.forEach(s=>eye.observe(s.cv));
let mx=null,my=0;const move=e=>{if(calm||!GW)return;const b=page.getBoundingClientRect(),x=e.clientX-b.left,y=e.clientY-b.top;if(mx!==null){const d=Math.hypot(x-mx,y-my),n=Math.min(12,Math.ceil(d/14)),a=Math.min(d/60,1)*.62/Math.max(1,n*.55);if(d<400)for(let i=1;i<=n;i++)press(mx+(x-mx)*i/n,my+(y-my)*i/n,a)}mx=x;my=y;wake()};
addEventListener('pointermove',move,{passive:true});addEventListener('pointerdown',e=>{if(calm)return;const b=page.getBoundingClientRect();press(e.clientX-b.left,e.clientY-b.top,1.1,7);wake()},{passive:true});document.documentElement.addEventListener('pointerleave',()=>mx=null);
const burst=s=>()=>{if(calm||!s)return;s.t0=performance.now();wake()},ripple=burst(s1),ripple2=burst(s2);

const small=matchMedia('(max-width:600px)').matches;
const el=(t,c,x)=>{const e=document.createElement(t);if(c)e.className=c;if(x!=null)e.textContent=x;return e};
const P=n=>`calc(${n}*var(--p))`;
// A layer shows the piece of one real picture of Brim that belongs at x,y on the Mac's screen.
const SRC={pack:[8,37,1336,72],tray:[420,27,510,126],band:[0,180,676,70],bandp:[0,235,348,146]};
const layer=(img,x,y)=>{const l=el('span','l'),[a,b,w,h]=SRC[img.split('-')[0]];l.style.cssText=`background-image:url(${IMG[img]});background-size:${P(w)} ${P(h)};background-position:${P(a-x)} ${P(b-y)}`;return l};
const put=(t,o)=>{for(const k in o)t.style.setProperty('--'+k,o[k])};
let vol=55,play=true,dark=false,shelf=[],up=false,tray=false,timer,been=false;
const mk=(tag,label,w,layers,x)=>{const t=el(tag,'t away');put(t,{x:x[0],w});if(label)t.setAttribute('aria-label',label);t.L=layers.map(([n,i,to])=>{const l=layer(n,x[i],41);if(to)l.dataset.k=to;t.append(l);return l});bar.append(t);return t};
const all4=[['pack-0a',0],['pack-0b',0],['pack-2',1],['pack-1s',1]],two=[['pack-0a',0],['pack-2',1]],xs=new Map();
const add2=(label,w,l,x,say2)=>{const t=mk(label==='Sound'?'label':'button',label==='Sound'?'':label,w,l,x);xs.set(t,x);if(say2)t.onclick=()=>say(say2);return t};
const mus=add2('Music: play or pause',292,all4,[62,62]),snd=add2('Sound',216,[['pack-0b',0],['pack-0a',0],['pack-1s',1],['pack-2',1],['pack-0a',0],['pack-2',1]],[366,366]);
const foc=add2('Focus Timer',140,two,[606,606],'Focus Timer: 17 minutes to go.'),sky=add2('Weather',140,two,[758,682],'Weather: click it for today’s forecast.');
const mir=add2('Mirror',64,two,[910,834],'Mirror: check your hair before the call.'),drk=add2('Dark Mode',64,all4,[986,910]);
const bat=add2('Battery',64,two,[1062,986],'Battery: how much is left, and for how long.');
const shf=add2('File Shelf',64,[['pack-0a',0],['pack-1r',1],['pack-1s',1],['pack-2',1]],[1150,1074]),clp=add2('Clipboard',64,two,[1226,1226],'Clipboard: the last things you copied, ready to paste.');
const dot=el('i','dot'),rng=el('input');rng.type='range';rng.value=vol;rng.setAttribute('aria-label','Sound');snd.append(dot,rng);rng.oninput=()=>{vol=+rng.value;paint()};
const TK=['tray-0','tray-d','tray-s','tray-2'],TX=[[519,209,740],[466,316,794],[466,316,794],[435,377,824]];
const trays=[0,1].map(k=>{const t=el('div','t away');put(t,{y:35,h:112,r:30,x:TX[0][k*2],w:k?92:209});t.L=TK.map((n,i)=>{const l=layer(n,TX[i][k*2],35);t.append(l);return l});bar.append(t);return t});
const state=()=>shelf.length>1?3:shelf[0]==='Ridge'?1:shelf.length?2:0;
const on=(t,i)=>t.L.forEach((l,j)=>l.classList.toggle('on',i.includes(j)));
const paint=()=>{const f=shelf.length?1:0,s=state(),bars=[...xs.keys()];
bars.forEach(t=>put(t,{x:xs.get(t)[f]}));[sky,foc,bat,mir,clp].forEach(t=>on(t,[f]));put(foc,{w:f?64:140});
on(mus,[f*2+(play?0:1)]);mus.setAttribute('aria-pressed',play);on(drk,[f*2+(dark?1:0)]);drk.setAttribute('aria-pressed',dark);
on(snd,[f*2,f*2+1]);const e=33.8+vol*1.4;[1,3].forEach(i=>snd.L[i].style.clipPath=`inset(0 ${P(216-e)} 0 0)`);[4,5].forEach((i,j)=>{snd.L[i].style.clipPath='inset(0 0 0 '+P(176)+')';snd.L[i].style.opacity=j===f?vol/100:0});dot.style.left=P(e-2);dot.style.opacity=vol?1:0;
on(shf,[s]);put(shf,{w:f?140:64});shf.setAttribute('aria-expanded',tray);
trays.forEach((t,k)=>{on(t,[s]);put(t,{x:TX[s][k*2],w:k?92:TX[s][1]})});
bars.forEach(t=>{const h=!up||tray;t.classList.toggle('away',h);t.inert=h});trays.forEach(t=>{const h=!up||!tray;t.classList.toggle('away',h);t.inert=h});
trays[0].querySelectorAll('.pick').forEach(b=>b.remove());shelf.length&&(s===3?['Ridge','Sunset']:shelf).forEach((n,i)=>{const b=el('button','pick');b.style.left=P(12+i*61);b.setAttribute('aria-label','Put '+n+'.jpg back on the desktop');b.onclick=()=>{shelf=shelf.filter(x=>x!==n);icons();paint();say(n+' is back on the desktop.')};trays[0].append(b)})};
const open=(o,t=false)=>{if(o&&!up)ripple();if(!o&&up)say('Move up to the notch to bring it back.');if(o&&!up)say('Go on, try it. Drag a photo up to the notch.');up=o;tray=o&&t;paint()};
const add=n=>{if(!shelf.includes(n))shelf.push(n);ripple();icons();open(true,true);say(shelf.length>1?'Both safe. Click one to put it back.':'It stays there until you need it.')};
const spot={Ridge:small?[700,184]:[830,250],Sunset:small?[806,184]:[942,250]};
const icons=()=>{$('desk').replaceChildren();for(const n in spot){if(shelf.includes(n))continue;const b=el('button','fi'),i=el('i');i.style.backgroundImage=`url(${IMG[n]})`;b.append(i,n+'.jpg');b.style.left=P(spot[n][0]);b.style.top=P(spot[n][1]);b.setAttribute('aria-label',n+'.jpg. Press Enter to put it on the File Shelf');let s=null;
const near=e=>{const r=ui.getBoundingClientRect(),k=r.width/1352;return(e.clientY-r.top)/k<160&&Math.abs((e.clientX-r.left)/k-676)<330},end=()=>{s=null;b.classList.remove('drag');b.style.transform=''};
b.onpointerdown=e=>{clearTimeout(timer);const w=ui.getBoundingClientRect().width/ui.offsetWidth;s=[e.clientX,e.clientY,w];b.setPointerCapture(e.pointerId);b.classList.add('drag')};b.onpointermove=e=>{if(!s)return;b.style.transform=`translate(${(e.clientX-s[0])/s[2]}px,${(e.clientY-s[1])/s[2]}px)`;const v=near(e);if(v!==tray)open(true,v)};b.onpointerup=e=>{const v=s&&near(e);end();if(v)add(n)};b.onpointercancel=end;b.onkeydown=e=>{if(e.key==='Enter')add(n)};$('desk').append(b)}};
mus.onclick=()=>{play=!play;paint()};shf.onclick=()=>{open(true,true);if(!shelf.length)say('Drop a photo here.')};
drk.onclick=()=>{dark=!dark;document.documentElement.classList.toggle('dark',dark);paint();say(dark?'Dark Mode. One click.':'And back to light.')};
$('no').onclick=()=>tray?open(true):open(!up);$('no').onpointerenter=e=>{if(e.pointerType==='mouse'&&!up)open(true)};
bar.addEventListener('pointerover',()=>{been=true;clearTimeout(timer)});bar.addEventListener('pointerout',e=>{clearTimeout(timer);if(e.pointerType==='mouse'&&been)timer=setTimeout(()=>{if(!document.querySelector('.drag'))open(false)},1600)});
addEventListener('keydown',e=>{if(e.key==='Escape')tray?open(true):open(false)});
const B=small?'bandp':'band';(small?[[28,238,292],[28,314,140],[180,314,140]]:[[40,182,292],[344,182,140],[496,182,140]]).forEach(([x,y,w])=>{const t=el('div','t'),l=layer(B,x,y);l.classList.add('on');put(t,{x,y,w});t.append(l);t.setAttribute('role','img');t.setAttribute('aria-label',w>200?'Music':x>300||x===180?'Weather':'Focus timer');$('two').insertBefore(t,$('c4'))});
const seen=new IntersectionObserver(a=>a.forEach(x=>{if(x.isIntersecting){ripple2();seen.disconnect()}}),{threshold:.35});seen.observe($('c2'));
icons();paint();
// The whole Mac stays in view. Only the visitor moves closer, or back.
const closer=c=>{const st=$('stage');st.scrollLeft=0;cam.classList.toggle('far',!c);st.classList.toggle('near',c);if(c&&innerWidth<=900)st.scrollLeft=(cam.offsetWidth-st.clientWidth)/2;$('look').textContent=c?'Show the whole Mac':'Look closer';wake();setTimeout(wake,400);setTimeout(wake,1150)};
$('look').onclick=()=>closer(cam.classList.contains('far'));$('tap').onclick=()=>closer(true);
setTimeout(()=>open(true),calm?0:700);

})();
