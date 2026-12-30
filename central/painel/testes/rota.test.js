// Anda por uma rota de mentira e confere que o painel não recalcula à toa. Rodar: node testes/rota.test.js (na pasta central/painel)
const fs=require('fs');
function roda(arq,acc,desvia){
 const s=fs.readFileSync(arq,'utf8');const pega=(a,b)=>{const i=s.indexOf(a);if(i<0)throw a;return s.slice(i,s.indexOf(b,i));};
 let code=pega('function distM(','\n')+'\n'+pega('function grudaRota(','function tick()')+pega('var POSU=null,','\n')+'\n'+pega('function posCarro(','/* próxima manobra')+pega('var MANOBRA=','/* lista de todas')
 +(s.includes('function naRota(')?pega('/* 8.74: onde o carro','function metros('):pega('function proxPasso(','function metros('))
 +pega('function guardaRota(','var LS_PESSOAIS')+pega('function kmRestante(','\n')+'\n'+pega('/* refaz a rota sozinho','/* voz: só com rota');
 const R=6371000*Math.PI/180,lat0=-23.4,k=Math.cos(lat0*Math.PI/180);const g=(x,y)=>[lat0+y/R,-46.5+x/(R*k)];
 // reta de 2 km com pontos só a cada 500 m, vira à direita e segue 1 km
 const pts=[[0,0],[0,500],[0,1000],[0,1500],[0,2000],[500,2000],[1000,2000]].map(p=>g(...p));
 const rota=()=>({ok:true,km:3,min:4,pontos:pts,passos:[{tipo:'depart',lat:pts[0][0],lon:pts[0][1],m:2000},{tipo:'turn',lado:'right',rua:'B',lat:pts[4][0],lon:pts[4][1],m:1000},{tipo:'arrive',lat:pts[6][0],lon:pts[6][1],m:0}]});
 let now=1e9,rec=[],falas=0;const env=`var RUMO_CONF=true,RUMO_ALVO=0,NAV=true,ROTA_DEPOIS=null,ROTA=null,ALTS=null,PASSAG_ATE=0,ANUNCIOS={},BASE='',U={dados:{}};var localStorage={setItem(){},removeItem(){}};function n(v){return v===undefined||v===null?null:+v}function vel(){return 50}function passageiro(){return false}function lerLS(a,b){return b}function salvaLS(){}function lg(){}function mapaEscuro(){return 0}function fala(){}
 function get(u,cb){REC(u);cb(null)}\n`;
 const f=new Function('REC','Date',env+code+`;return {ini(r){guardaRota(r,{lat:r.pontos[6][0],lon:r.pontos[6][1]})},passo(p,a){U.dados={kff1006:p[0],kff1005:p[1],kff1239:a};var c=posCarro(),x=proxPasso(c);confereRota(c,x);return x},km:kmRestante}`)(u=>rec.push(u),{now:()=>now});
 f.ini(rota());let cedo=0,fora=0,kmErr=0,i=0;
 for(let m=0;m<2900;m+=14){now+=1000;const e=8*Math.sin(m/40);let p=m<2000?[e,m]:[m-2000,2000+e];if(desvia&&m>1200)p=[m-1200,1200];
  const x=f.passo(g(...p),acc);if(!x||x.fora)fora++;else if(!desvia&&m<1990&&x.p.tipo!=='turn')cedo++;
  if(!desvia)kmErr=Math.max(kmErr,Math.abs(f.km()*1000-(3000-m)));}
 return {recalculos:rec.length,telaRecalculando:fora,manobraErradaSeg:cedo,erroMaxKm:Math.round(kmErr)+' m',url:rec[0]&&rec[0].slice(-60)};}
const a=roda('painel3.html',8,false),b=roda('painel3.html',8,true);
if(a.recalculos||a.telaRecalculando||a.manobraErradaSeg||parseInt(a.erroMaxKm,10)>20)throw new Error('na rota: '+JSON.stringify(a));
if(!b.recalculos||!/rumo=/.test(b.url))throw new Error('fora da rota: '+JSON.stringify(b));
console.log('rota: ok');
