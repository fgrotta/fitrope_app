# FitRope App - Guida al Deployment

## Workflow CI/CD

Questo progetto utilizza GitHub Actions per automatizzare il processo di build e deployment.

### Branch e Workflow

#### Pull Request verso `main` e `develop`
- **Workflow**: `ci.yml`
- **Azioni**: Test, analisi del codice, controllo formattazione, build di test
- **Trigger**: Pull Request e avvio manuale

#### Branch `develop`
- **Workflow**: `staging.yml`
- **Azioni**: Test completi, build web staging, deploy Functions + seed, deploy GitHub Pages, deploy Firestore Rules, smoke test
- **Trigger**: Push e avvio manuale

#### Branch `release`
- **Workflow**: `release.yml`
- **Azioni**: **Solo validazione** — test, analisi, formattazione, build web wasm, test Functions unit e integrazione
- **Trigger**: Push e Pull Request

### Preparare lo ZIP PRD da main

1. Verificare su staging la versione di `develop` da promuovere. Dopo il merge
   su `main`, **Version Bump** incrementa la patch in `pubspec.yaml` e passa a
   `release.yml` lo SHA pubblicato. Il riepilogo del job indica lo SHA del bump,
   che è successivo al commit di merge mostrato da GitHub per la run.
2. Aprire **Actions → Version Bump** e selezionare la run. Per rigenerare lo ZIP
   senza incrementare la versione, scegliere **Actions → Release PRD - Hostinger
   → Run workflow → main**. Attendere che il commit di bump sia su `main`.
   Non rieseguire l'intero workflow Version Bump per ricreare lo ZIP.
3. Scaricare `fit-house-prd-v<versione>-<sha7>.zip` dal riepilogo o da
   **Artifacts** entro 30 giorni. Verificare SHA del commit, versione e dimensione.
   Su macOS, confrontare `shasum -a 256 <file.zip>` con lo SHA-256 nel riepilogo.

Il pacchetto viene pubblicato solo dopo i test Functions ed Emulator Suite
(`demo-fitrope`), i controlli Flutter, la build WASM, le verifiche di Firebase
PRD e OneSignal nei bundle, del branding, della versione e di Brotli su Apache.
Il workflow non riceve credenziali Firebase PRD e non esegue deploy o migrazioni
su dati reali. Se un controllo fallisce, correggere la causa prima del rilancio.

### Pubblicazione manuale

**Primo passaggio a V2.** Seguire il [runbook di rilascio](docs/operations/RILASCIO_STAGING_PRD.md).
Prima di pubblicare la web servono backup, Functions compatibili e migrazione
verificata. Eseguire la [migrazione V2](docs/migrations/course-model-v2/RUNBOOK.md)
solo da terminale, su comando esplicito. Conservare manifest e CSV esclusivamente
in `.context/migrations/`. Pubblicare le rules subito dopo la web nella stessa
finestra di manutenzione.

**Rilasci ordinari dopo il passaggio a V2**

1. Conservare la web precedente con la sua `.htaccess` per il rollback. Per le
   modifiche backend, usare lo stesso commit dello ZIP e predisporre i backup
   necessari. Pubblicare le Functions solo se richiesto dal rilascio con
   `firebase deploy --project prod --only functions`.
2. Estrarre lo ZIP nella root di `app.fithousemonza.it` su Hostinger. Verificare
   che `index.html` e `.htaccess` siano alla radice e che i file `.br` siano
   accanto agli originali. Rimuovere lo ZIP dal sito dopo l'estrazione.
3. Se previste, pubblicare le rules con `firebase deploy --project prod --only firestore:rules`
   secondo l'ordine di compatibilità del rilascio. Nessuna migrazione di routine.
4. Verificare `https://app.fithousemonza.it/version.json`, login e funzionalità
   interessate da una sessione nuova. Il comando
   `tool/hostinger/verify_brotli.sh https://app.fithousemonza.it main.dart.js`
   deve restituire `ESITO: OK`.

### Ambiente Staging

Progetto Firebase separato (`fit-rope-staging`), sito su GitHub Pages, tutto automatico su `develop`.

- **URL**: https://fgrotta.github.io/fitrope_app/
- **Ordine dei job — vincolante**: `deploy-functions` (+ seed) → `deploy-pages` → `deploy-rules` → `smoke-test`. Le callable devono esistere prima della web nuova; le rules vanno per ultime perché bloccano le scritture dirette del client e uscendo prima romperebbero i client sulla build vecchia.
- **Autenticazione**: OIDC / Workload Identity Federation, nessuna service-account key nel repo. Vars richieste nell'environment GitHub `staging`: `FIREBASE_STAGING_*`, `GCP_WORKLOAD_IDENTITY_PROVIDER`, `GCP_STAGING_DEPLOY_SERVICE_ACCOUNT`, `ONESIGNAL_APP_ID`, `STAGING_NOTIFICATION_EMAIL_ALLOWLIST`.
- **Smoke test**: verifica che il sito risponda (`index.html`, `version.json`, `flutter_bootstrap.js`) e che tutte le callable enrollment esistano davvero sul progetto staging.
- **Concurrency**: `staging-deploy` con `cancel-in-progress` — un push nuovo annulla il deploy in corso.
- **Dati**: solo sintetici, creati da `functions/scripts/seedStaging.js`. Mai copiare dati reali in staging.

### Build Output

#### Web
- **Directory**: `build/web`
- **Produzione**: https://app.fithousemonza.it — Hostinger, upload ed estrazione manuale dello ZIP PRD
- **Staging**: https://fgrotta.github.io/fitrope_app/ — GitHub Pages via `actions/deploy-pages` (artifact, nessun branch `gh-pages`), automatico da `develop`

### Configurazione Locale

Per eseguire build locali:

```bash
# Installazione dipendenze
flutter pub get

# Test
flutter test

# Analisi (come la CI: gli info restano visibili ma non bloccano)
flutter analyze --no-fatal-infos

# Formattazione (gate della CI)
dart format --set-exit-if-changed .

# Build Web — --wasm è il path usato da CI e produzione
flutter build web --wasm --release
# Per Hostinger: .br precompressi (vedi tool/hostinger/README.md)
python3 tool/precompress_web.py build/web

# Cloud Functions
cd functions && npm ci && npm run build && npm test
npm run test:integration   # richiede Java 21 nel PATH
```

### Dependabot

Il progetto utilizza Dependabot per:
- Aggiornamenti automatici delle dipendenze Dart/Flutter
- Aggiornamenti delle GitHub Actions
- Pull Request automatici ogni lunedì alle 9:00

### Troubleshooting

#### Build Fallite
1. Verificare che tutti i test passino localmente (`flutter test` e `cd functions && npm test`)
2. Controllare la formattazione del codice: `dart format --set-exit-if-changed .`
3. Verificare le dipendenze: `flutter pub deps`

#### Deploy staging fallito
1. `deploy-functions` in errore su vars vuote: il job deve avere `environment: staging` e dichiarare `STAGING_PROJECT_ID` nel proprio blocco `env` — su questo workflow la variabile è per job, non a livello di workflow.
2. `smoke-test` che segnala una callable mancante: il deploy Functions è andato solo in parte, ri-lanciare il workflow (`workflow_dispatch`) prima di considerare staging usabile.
3. Errori di autenticazione: controllare `GCP_WORKLOAD_IDENTITY_PROVIDER` / `GCP_STAGING_DEPLOY_SERVICE_ACCOUNT` nell'environment `staging` e che il job abbia `permissions: id-token: write`.

### Contatti

Per problemi relativi al deployment, contattare il team di sviluppo. 
