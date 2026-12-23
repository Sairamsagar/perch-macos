// Exports the original SVG emblem as an Apple iconset plus a 4096px master.
const fs=require('node:fs'),sharp=require('sharp');
const src=fs.readFileSync('Assets/Quindeo.svg','utf8');
const icon=fs.readFileSync('Assets/Icon.svg','utf8').replace('<!--mark-->',src.slice(src.indexOf('>')+1,src.lastIndexOf('</svg>')));
async function build(){
 const dir=process.argv[2]||'/tmp/QuindeoNext.iconset';fs.mkdirSync(dir,{recursive:true});
 fs.writeFileSync("Design/Quindeo-Icon.svg",icon);
 const master=await sharp(Buffer.from(icon)).png().toBuffer();
 fs.writeFileSync('Design/Quindeo-4096.png',master);
 for(const side of [16,32,128,256,512])for(const scale of [1,2])
   await sharp(master).resize(side*scale).png().toFile(dir+'/icon_'+side+'x'+side+(scale===2?'@2x':'')+'.png');
 const imgs=['Quindeo',...fs.readdirSync('Assets/Providers').filter(f=>f.endsWith('.svg')).map(f=>'Providers/'+f.slice(0,-4))];
 await sharp('Assets/Providers/agy.svg',{density:144}).resize(512,512).png().toFile('Assets/Providers/agy.png');
 const target="Design/Marks-4096";fs.mkdirSync(target,{recursive:true});
 for (const path of imgs) {
   const original='Assets/'+path+'.svg';
   await sharp(original,{density:576}).resize(4096,4096,{fit:'contain',background:'#00000000'}).png({compressionLevel:9}).toFile(target+'/'+path.split('/').at(-1)+'.png')
 }
}
build().catch(e=>{console.error(e);process.exitCode=1});
