const {chromium}=require('playwright');const fs=require('fs');
(async()=>{const [,,url,out]=process.argv;const b=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']});
const p=await b.newPage();p.on('pageerror',e=>console.log('err',e.message));
await p.goto(url);await p.waitForFunction('window.DONE',null,{timeout:120000});
fs.writeFileSync(out,await p.evaluate('window.OUT'));await b.close();})();
