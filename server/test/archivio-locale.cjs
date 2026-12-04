const {Miniflare}=require('miniflare');const fs=require('node:fs');const os=require('node:os');const assert=require('node:assert/strict');const {promisify}=require('node:util');const exec=promisify(require('node:child_process').execFile);
const temp=fs.mkdtempSync(os.tmpdir()+'/surrexi-file-');for(const d of ['prima','dopo'])fs.mkdirSync(temp+'/'+d);
(async()=>{
let eliminazioni=0;
const mf=new Miniflare({host:'127.0.0.1',port:0,workers:[{
 name:'origine',compatibilityDate:'2025-11-01',modules:true,script:fs.readFileSync(process.env.SURREXI_TEST_BUNDLE,'utf8'),
 bindings:{RUNPOD_API_KEY:'solo-test'},r2Buckets:{ARCHIVIO_FILE:'file-private'},durableObjects:{DATI:{className:'Dati',useSQLite:true}},
 outboundService:async req=>{
 const u=new URL(req.url);
 if(u.pathname==='/graphql'){const b=await req.json();if(b.query.startsWith('mutation')){eliminazioni++;return Response.json({data:{podTerminate:true}});}return Response.json({data:{pod:{id:'prima'}}});}
 if(u.pathname.endsWith('/pronto'))return Response.json({surrexi:true,qwen4:true});
 if(u.pathname.endsWith('/salute'))return Response.json({pronto:true});
 return Response.json({},{status:503});
 }}]});
async function python(dir,src){
 const script="import importlib.util,os,sys,pathlib,hashlib\ns=importlib.util.spec_from_file_location('agent','server/bootstrap/archivio-agent.py'); a=importlib.util.module_from_spec(s);s.loader.exec_module(a)\n"+src;
 try { const r=await exec('python3',['-c',script],{env:{...process.env,SURREXI_RESTIC:process.env.SURREXI_TEST_RESTIC,SURREXI_VOLUME:temp+'/'+dir,SURREXI2_TOKEN:dir,SURREXI_ARCHIVIO_URL:new URL('/archivio-istanze/',await mf.ready).href,RESTIC_CACHE_DIR:temp+'/cache'},timeout:120000});return r.stdout.trim(); }
 catch(e){console.error(e.stderr?.slice(-2500));throw Error('Passaggio '+dir+' fallito');}
}
try {
 const ns=await mf.getDurableObjectNamespace('DATI','origine');const doo=ns.get(ns.idFromName('aethra'));
 await doo.preparaIstanza({provider:'runpod',id:'prima',token:'prima'});
 await python('prima',`p=a.piano('leggi');a.ripristina(p);a.piano('ripristinato',snapshot=p['snapshot'])
r=a.ROOT;(r/'adattatori').mkdir();(r/'adattatori'/'un file.bin').write_bytes(os.urandom(2**20+37));(r/'.nascosto').write_bytes(b'dato');(r/'vuoto').mkdir();(r/'collegamento').symlink_to('adattatori/un file.bin');os.chmod(r/'.nascosto',0o640)`);
 for(let i=0;i<15 && !(await doo.chatAttiva());i++)await new Promise(r=>setTimeout(r,500));
 assert.equal((await doo.chatAttiva()).id,'prima');
 assert.equal((await doo.cancellaConBackup('runpod','prima')).status,202);
 const hash=await python('prima',`p=a.piano('leggi');assert p['fermo'];s=a.salva(p);print(s)`);
 assert.match(hash,/^[0-9a-f]{64}$/);const bucket=await mf.getR2Bucket('ARCHIVIO_FILE','origine');
 const pack=(await bucket.list({prefix:'restic/data/'})).objects[0].key;
 const originale=await (await bucket.get(pack)).arrayBuffer();
 await bucket.put(pack,'contenuto corrotto');
 await python('prima',`import subprocess
p=a.piano('leggi')
try: a.restic(p['password'],'check','--read-data')
except subprocess.CalledProcessError: pass
else: raise AssertionError('La corruzione non è stata rilevata')`);
 assert.equal(eliminazioni,0);
 await bucket.put(pack,originale);
 await python('prima',`p=a.piano('leggi');a.restic(p['password'],'check','--read-data');a.piano('conferma',job=p['lavoro']['id'],snapshot='${hash}')`);
 for(let i=0;i<15&&!eliminazioni;i++)await new Promise(r=>setTimeout(r,500));
 assert.equal(eliminazioni,1);
 await doo.preparaIstanza({provider:'thunder',id:'42365671-47fe-481c-a069-c62e893dd031',token:'dopo'});
 await python('dopo',`p=a.piano('leggi');assert p['snapshot']=='${hash}';a.ripristina(p);a.piano('ripristinato',snapshot=p['snapshot'])`);
 for(const f of ['adattatori/un file.bin','.nascosto','collegamento'])assert.deepEqual(fs.readFileSync(temp+'/prima/'+f),fs.readFileSync(temp+'/dopo/'+f));
 assert.ok(fs.statSync(temp+'/dopo/vuoto').isDirectory());assert.equal(fs.readlinkSync(temp+'/dopo/collegamento'),'adattatori/un file.bin');assert.equal(fs.statSync(temp+'/dopo/.nascosto').mode&511,0o640);
 console.log('Restic 0.18.1 + workerd + R2 locale: backup, verifica integrale, eliminazione simulata e ripristino RunPod → Thunder riusciti. File binario, nascosto, directory vuota, collegamento e permessi verificati. Snapshot '+hash);
}finally{await mf.dispose();fs.rmSync(temp,{recursive:true,force:true});}
})().catch(e=>{console.error(e.stack);process.exitCode=1;});
