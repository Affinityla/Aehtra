# Thunder Compute per Surrexi

La build iOS 0.18.38 (67) protegge anche i file della macchina. Il pannello Admin → Pod mostra il costo orario di GPU, vCPU e disco prima della conferma. La vecchia istanza ha fatturazione indipendente. La creazione e la cancellazione usano l’API di Thunder nel workspace principale. Le conversazioni e le note rimangono sul telefono.

## Prima di spendere per una GPU

Nel dashboard Cloudflare attivare **R2 Object Storage**; l’account richiede questo passaggio per abilitare la fatturazione dello spazio usato. Creare il bucket privato **surrexi-file-istanze**. Nel Worker **aehtra → Bindings**, aggiungere un binding **R2 Bucket** chiamato **ARCHIVIO_FILE** verso quel bucket e distribuire la configurazione. Il bucket deve restare privato. Collocare il token Thunder come secret del Worker come indicato sotto. Verificare che il pannello admin riconosca l’archivio prima del noleggio della VM di preparazione.

## File conservati

Il server usa R2 per snapshot cifrati con restic. Il volume applicativo `/workspace` contiene modelli, pesi Qwen4, adattatori, script, log, cache e file personalizzati. Salvare i nuovi file di Surrexi sotto questa cartella. I dati del telefono seguono il loro ciclo locale. Il sistema operativo e le credenziali tecniche dell’istanza vengono ricreati dal template.

Per cancellare usare il cestino **nell’app** con la VM accesa. La macchina ferma i processi di inferenza, salva il volume e rilegge l’intero archivio. Il server esegue la cancellazione solo dopo la verifica della copia e la registrazione dello snapshot. In caso di errore mantiene l’istanza e riprova. Durante il backup la GPU può continuare a costare. La cancellazione eseguita direttamente dalla console di un provider aggira questa protezione.

Al prossimo acquisto da Thunder o RunPod, l’app ripristina la copia sul nuovo disco, verifica i file e solo allora permette il trasferimento delle due chatbot. Se la macchina precedente è ancora attiva, il server richiede un nuovo salvataggio prima del passaggio. Per usare una versione specifica, selezionarla nel pannello prima dell’acquisto. Le copie restano nel bucket anche dopo aver eliminato la VM. Gli oggetti R2 occupano spazio fatturabile. Conservare anche il Durable Object **DATI** del Worker: custodisce il catalogo e la chiave di cifratura.

## Preparare il template una volta

1. In Thunder Compute → Instances, creare una sola VM base Ubuntu con PyTorch e CUDA nel workspace principale. Una GPU e il disco incluso bastano per preparare il template. **L’addebito della VM parte alla creazione.**
2. Aprire il terminale della VM da Thunder, oppure usare il comando SSH mostrato da Connect. Copiare qui il pacchetto di configurazione scaricato, estrarlo ed eseguire il comando.

```bash
sudo bash prepara-template.sh
```

3. Alla scritta **Template predisposto**, nella console Thunder scegliere **Create snapshot**, usare il nome **surrexi-duale-v1** e attendere **READY**. Lo snapshot ha una propria tariffa di archiviazione. La VM di preparazione rimane a pagamento finché è presente. Una volta verificato lo snapshot, si può eliminarla dalla console.

Lo snapshot va creato dalla VM pulita prima del primo avvio del servizio. Il file /var/lib/surrexi/runtime.json deve essere assente. Escludere chiavi personali, credenziali e dati di chat dall’immagine. Il Worker fornisce a Thunder una chiave pubblica nuova a ogni acquisto. Il servizio verifica la firma prima di accettare i token di inferenza. Il servizio riparte da solo a ogni avvio della VM.

## Collegare Cloudflare

Nel Worker **aehtra**, impostare **THUNDER_API_TOKEN** come secret del workspace Thunder. Il Worker ha già **THUNDER_SNAPSHOT** impostato a **surrexi-duale-v1**. Queste impostazioni si possono inserire nella dashboard Cloudflare. Il token deve consentire la lettura degli snapshot e la creazione, configurazione delle porte e cancellazione delle istanze nel workspace. Nessuna credenziale Thunder va nell’app. Se il template manca dal catalogo il server blocca l’acquisto.

## Prima istanza acquistata nell’app

1. Installare la build 67 su iPhone con la stessa firma della build precedente e accedere come amministratore.
2. Aprire **Pannello admin → Pod → Acquista su Thunder Compute**. Scegliere la GPU e verificare il costo orario con il disco incluso nel preventivo. La conferma **Acquista** avvia un nuovo addebito.
3. Il server apre le porte Thunder, configura la VM tramite firma, ripristina gli adattatori e scarica i pesi di Qwen4. Il pannello aggiorna lo stato anche riaprendo l’app. Lo stato **Entrambe le chatbot sono su…** indica che è avvenuto il passaggio.
4. Su iPhone inviare una domanda a ciascuna chatbot. Provare una foto con Surrexi 2.0 e riaprire una conversazione esistente. Il vecchio pod resta disponibile e conserva il suo ciclo di fatturazione.

## Verificare e tornare indietro

Dopo un acquisto il server controlla l’istanza in background. Quando Surrexi risponde a /salute e il gateway verifica che Qwen4 sia caricato, aggiorna la destinazione delle due chat in una sola transazione. Una risposta persa durante un acquisto viene riconciliata con il provider usando la chiave dell’ordine. Il pannello permette di eliminare anche l’ultima istanza gestita, dopo il backup finale. I pod precedenti a questa versione richiedono l’installazione del servizio di backup prima della cancellazione.

Per il rollback del software, ripristinare prima il Worker surrexi alla versione 63fdf288-d71c-4990-9c77-5933c54f7d70 e poi aehtra alla versione 32dd0af7-971a-49ea-acc6-f9449710a066. Se sono già migrati entrambi i modelli, scegliere prima il precedente pod pronto. Per l’app, reinstallare la build 65 con la stessa firma e lo stesso bundle ID per conservare i dati locali.
