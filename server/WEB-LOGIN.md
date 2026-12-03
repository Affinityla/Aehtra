# Accesso web Aethra

Pagina prevista: https://aehtra.giveme1m.it/login. Usa un account Aethra esistente (nome e password), senza Google, registrazione, ripristino password o strumenti amministrativi. Il browser riceve un cookie HttpOnly; non salvare password o credenziali in strumenti di test o log. La chat non avvia il pod da questa pagina.

## Verifica e pubblicazione
1. Distribuire il backend con i controlli per sessione obbligatoria e senza avvio del pod, poi il Worker Aethra.
2. Dall’indirizzo attivo accedere con un account di test, provare un messaggio se il pod è pronto, uscire e verificare che la chat chieda un nuovo accesso.
3. Test senza rete o credenziali: node --test server/web-login.test.mjs.
