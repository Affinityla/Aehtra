# Thunder Compute per Surrexi

Il pannello Admin → Pod mostra il costo orario di GPU, vCPU e disco prima della conferma. La vecchia istanza ha fatturazione indipendente. La creazione e la cancellazione usano l’API di Thunder nel workspace principale. Le conversazioni e le note rimangono sul telefono.

## Preparare il template una volta

Il template privato si prepara su una VM Thunder base con Ubuntu, CUDA, PyTorch, Python, Git, curl e gli strumenti di compilazione. Creare la VM genera costi. Nella VM, dalla copia di questo ramo, installare il servizio.

```bash
sudo apt-get install -y python3-cryptography python3-venv build-essential cmake
sudo install -Dm644 server/bootstrap/thunder-init.py /opt/surrexi/thunder-init.py
sudo install -Dm644 server/bootstrap/surrexi-thunder.service /etc/systemd/system/surrexi-thunder.service
sudo systemctl daemon-reload
sudo systemctl enable surrexi-thunder.service
```

Creare lo snapshot privato della VM pulita prima del primo avvio del servizio. Il file /var/lib/surrexi/runtime.json deve essere assente. Escludere chiavi personali, credenziali e dati di chat dall’immagine. Il Worker fornisce a Thunder una chiave pubblica nuova a ogni acquisto. Il servizio verifica la firma prima di accettare i token di inferenza. Il servizio riparte da solo a ogni avvio della VM.

## Collegare Cloudflare

Nel Worker **aehtra**, impostare **THUNDER_API_TOKEN** come secret del workspace Thunder. Impostare **THUNDER_SNAPSHOT** al nome esatto dello snapshot READY. Queste impostazioni si possono inserire nella dashboard Cloudflare. Il token deve consentire la lettura degli snapshot e la creazione, configurazione delle porte e cancellazione delle istanze nel workspace. Nessuna credenziale Thunder va nell’app. Se il template manca dal catalogo il server blocca l’acquisto.

## Verificare e tornare indietro

Dopo un acquisto il server controlla l’istanza in background. Quando Surrexi risponde a /salute e il gateway verifica che Qwen4 sia caricato, aggiorna la destinazione delle due chat in una sola transazione. Una risposta persa durante un acquisto viene riconciliata con il provider usando la chiave dell’ordine. Il pannello permette di eliminare le istanze Thunder acquistate qui, con conferma dell’UUID. Per lasciare un’istanza attiva, scegliere il precedente pod pronto nel pannello admin prima di eliminarla.

Per il rollback del software, ripristinare prima il Worker surrexi alla versione 63fdf288-d71c-4990-9c77-5933c54f7d70 e poi aehtra alla versione 32dd0af7-971a-49ea-acc6-f9449710a066. Se sono già migrati entrambi i modelli, scegliere prima il precedente pod pronto. Per l’app, reinstallare la build 65 con la stessa firma e lo stesso bundle ID per conservare i dati locali.
