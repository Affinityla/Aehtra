# Accesso web Aethra

Pagina prevista: https://aehtra.giveme1m.it/login. È una chat, non una replica del pannello amministratore. Il browser riceve un cookie HttpOnly; il token Google non viene salvato dal client, né restituito dal server in risposta. La chat non può avviare il pod tramite questa pagina.

## Verifica e pubblicazione
1. Verificare che il client OAuth di Aethra Lab in Google Cloud autorizzi esattamente l'origine JavaScript https://aehtra.giveme1m.it. Non aggiungere origini di anteprima o di altri siti.
2. Distribuire prima il backend con /api/aehtra/account-google-web, poi il Worker Aethra. L’endpoint web non emette né sostituisce la credenziale del pannello Lab.
3. Dall’URL attivo accedere con un account di test, provare un messaggio se il pod è già pronto, uscire e verificare che la chat chieda un nuovo accesso. Controllare che nell’app il pannello già aperto funzioni ancora.
4. Test unitari del Worker, senza rete o credenziali: node --test server/web-login.test.mjs.
