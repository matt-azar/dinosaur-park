const {chromium}=require('playwright');
(async()=>{const [,,url,out,w,h]=process.argv;const b=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']});
const p=await b.newPage({viewport:{width:+w||1600,height:+h||800}});p.on('pageerror',e=>console.log('err',e.message));
await p.goto(url);await p.waitForFunction('window.DONE',null,{timeout:120000});
console.log(await p.evaluate('window.INFO.join("\\n")'));await p.screenshot({path:out});await b.close();})();
