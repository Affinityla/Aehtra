import {chiaveVolume,hashToken} from './archivio-file.js';
import {eliminaThunder} from './thunder.js';
import {gql} from './runpod.js';

const J=(o,status=200)=>Response.json(o,{status,headers:{'cache-control':'no-store'}});
const idBackup=/^[a-f0-9]{64}$/;
const lavoro=tipo=>({id:crypto.randomUUID(),tipo});
export async function associaVolume(tx,p,key) {
  const volume=chiaveVolume(p);
  if (await tx.get(volume)) return;
  const precedente=await tx.get('istanzaAttiva');
  const selezionata=await tx.get('fileScelta');
  const fonte=precedente && await tx.get(chiaveVolume(precedente));
  let attendi=null;
  if (fonte && !selezionata) {
    attendi=chiaveVolume(precedente);
    await tx.put(attendi,{...fonte,lavoro:lavoro('copia')});
  }
  const copia=selezionata || await tx.get('fileUltima') || null;
  await tx.put({[volume]:{id:p.id,provider:p.provider,key,attendi,copia,pronto:false},
    ['disco:'+key]:volume});
  await tx.delete('fileScelta');
  if (!await tx.get('filePassword')) await tx.put('filePassword',crypto.randomUUID()+crypto.randomUUID());
}
export async function pianificaEliminazione(st,provider,id) {
  return st.transaction(async tx=>{
    const ref=chiaveVolume({provider,id}), v=await tx.get(ref);
    if (!v?.pronto) return J({errore:"Il disco deve essere acceso e registrato nel servizio di backup prima della cancellazione."},409);
    const d=await tx.get('fileElimina');
    if (d && d.ref!==ref || await tx.get('istanzaInAttesa') || await tx.get('ordineIstanza'))
      return J({errore:"Attendi il completamento del trasferimento già in corso."},409);
    if (!d) {
      const job=lavoro('elimina');
      await tx.put({[ref]:{...v,lavoro:job},fileElimina:{ref,id,provider,job:job.id,fase:'backup'}});
      await tx.setAlarm(Date.now()+30000);
    }
    return J({ok:true,inCorso:true,nota:"Backup richiesto. La cancellazione avverrà dopo la verifica della copia."},202);
  });
}
export async function pianoDisco(st,env,key,msg) {
  const ref=await st.get('disco:'+key);
  if (!ref) return J({errore:'Istanza sconosciuta.'},403);
  const snapshot=msg.snapshot || null;
  if (msg.azione==='conferma' && (!idBackup.test(snapshot) || !await env.ARCHIVIO_FILE.head('restic/snapshots/'+snapshot)))
    return J({errore:'Snapshot assente.'},409);
  return st.transaction(async tx=>{
    const v=await tx.get(ref);
    if (!v || v.key!==key) return J({},403);
    if(msg.azione==='ripristinato'){
      if(v.attendi || snapshot!==v.copia) return J({},409);
      await tx.put(ref,{...v,pronto:true,errore:null});
      return J({ok:true});
    }
    if(msg.azione==='errore'){
      await tx.put(ref,{...v,errore:'Backup o ripristino incompleto. La macchina riprova.'});
      return J({ok:true});
    }
    if(msg.azione==='conferma'){
      if(!v.lavoro || msg.job!==v.lavoro.id) return J({ok:v.ultimoJob===msg.job},v.ultimoJob===msg.job?200:409);
      const ricevuta=await tx.get('ricevutaFile:'+snapshot);
      if(ricevuta?.key!==key || ricevuta?.job!==msg.job) return J({errore:'Copia estranea a questa operazione.'},409);
      const data={id:snapshot,origine:v.provider+' '+v.id,quando:new Date().toISOString()};
      await tx.put({[ref]:{...v,lavoro:null,ultimoJob:msg.job,salvata:snapshot,errore:null},['fileCopia:'+snapshot]:data});
      const attiva=await tx.get('istanzaAttiva');
      if(!attiva || chiaveVolume(attiva)===ref || !await tx.get('fileUltima')) await tx.put('fileUltima',snapshot);
      const nuova=await tx.get('istanzaInAttesa');
      if(nuova){
        const nref=chiaveVolume(nuova),n=await tx.get(nref);
        if(n?.attendi===ref) await tx.put(nref,{...n,attendi:null,copia:snapshot});
      }
      const d=await tx.get('fileElimina');
      if(d?.ref===ref && d.job===msg.job){
        await tx.put('fileElimina',{...d,fase:'verificato',snapshot});
        await tx.setAlarm(Date.now()+1000);
      }
      return J({ok:true});
    }
    if(msg.azione!=='leggi') return J({},400);
    const d=await tx.get('fileElimina');
    return J({id:v.id,attendi:Boolean(v.attendi),snapshot:v.copia,pronto:v.pronto,
      lavoro:v.lavoro,fermo:d?.ref===ref,password:await tx.get('filePassword')});
  });
}
export async function eliminaVerificata(st,env) {
  const d=await st.get('fileElimina');
  if(!d) return false;
  await st.setAlarm(Date.now()+30000);
  if(d.fase!=='verificato') return true;
  const copia=await st.get('fileCopia:'+d.snapshot);
  if(!copia || !await env.ARCHIVIO_FILE?.head('restic/snapshots/'+d.snapshot)) return true;
  if(d.provider==='thunder') await eliminaThunder(env,d.id);
  else {
    if(!/^[a-z0-9]{1,40}$/.test(d.id)) throw Error('ID RunPod non valido');
    const r=await gql(fetch,env.RUNPOD_API_KEY,`query { pod(input: {podId: "${d.id}"}) { id } }`);
    if(r?.pod?.id===d.id) await gql(fetch,env.RUNPOD_API_KEY,`mutation { podTerminate(input: {podId: "${d.id}"}) }`);
  }
  await st.transaction(async tx=>{
    if((await tx.get('fileElimina'))?.job!==d.job) return;
    const attiva=await tx.get('istanzaAttiva');
    if(attiva && chiaveVolume(attiva)===d.ref){
      await tx.delete('istanzaAttiva');
      await tx.put({podurl:'',podPreferito:'',fileSenzaIstanza:true,fileUltima:d.snapshot});
    }
    const v=await tx.get(d.ref);
    if(v) await tx.delete('disco:'+v.key);
    await tx.delete([d.ref,'fileElimina','thunder:'+d.id]);
    await tx.put('fileUltimaEliminazione',{id:d.id,snapshot:d.snapshot});
  });
  return false;
}
export {hashToken};
