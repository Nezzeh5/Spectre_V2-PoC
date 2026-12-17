# Spectre v2 (BTB Injection) - Proof of Concept & ASMETA Formal Model

Proof of Concept didattica che dimostra l'attacco **Spectre v2 (Branch Target Injection)**, sfruttando l'esecuzione speculativa e un canale laterale basato sulla cache (Flush+Reload) per estrarre dati sensibili dalla memoria di processo, accompagnata dalla relativa **modellazione formale in ASMETA** e dalla validazione tramite scenari **Avalla**.

Realizzata nell'ambito di attività di ricerca su vulnerabilità microarchitetturali e metodi formali.

## Struttura del repository

```text
Spectre_V2-PoC/
├── poc/
│   └── poc_spectre_v2.c                  # Proof of Concept in C (Flush+Reload)
├── asmeta/
│   ├── spectreV2.asm                     # Ground model (livello astratto)
│   ├── spectreV2Refinement1.asm          # Raffinamento 1 (training concreto del BTB)
│   ├── spectreV2Refinement2.asm          # Raffinamento 2 (canale laterale cache e CTLSPEC)
│   ├── relazione.pdf                     # Documentazione tecnica e corrispondenza C <-> ASMETA
│   └── scenarios/
│       ├── scenario1_attack_success.avalla   # Scenario di validazione: attacco riuscito
│       ├── scenario2_btb_interference.avalla # Scenario di validazione: interferenza sul BTB
│       └── scenario3_short_window.avalla     # Scenario di validazione: finestra speculativa breve
└── README.md
```

## Contesto

Le CPU moderne utilizzano predittori di branch per anticipare il target dei salti indiretti, eseguendo speculativamente le istruzioni successive prima di conoscere il target reale. Se la predizione è errata, le istruzioni eseguite speculativamente vengono annullate, ma i loro effetti collaterali sulla cache **non vengono ripristinati**. Questo PoC dimostra come tali effetti possano essere osservati per ricostruire dati che non dovrebbero essere accessibili.

## Come funziona il PoC in C

Il flusso dell'attacco si articola in cinque fasi, ripetute per ogni byte del segreto:

1. **Training del Branch Target Buffer (BTB)**
   Un puntatore a funzione viene invocato ripetutamente puntando a `funzione_vittima`, per addestrare il predittore di branch ad associare quel sito di chiamata a quel target.

2. **Flush del sensor array**
   L'intero *sensor array* (256 pagine da `STRIDE` byte) viene evictato dalla cache tramite `_mm_clflush`, così da partire da uno stato noto per la fase di reload.

3. **Flush della catena di puntatori**
   Anche i nodi della catena (`n1`, `n2`, `n3`) vengono rimossi dalla cache, in modo che il loro caricamento nella fase successiva richieda tempo e lasci margine all'esecuzione speculativa.

4. **Attacco speculativo (misprediction)**
   La CPU attraversa la catena di puntatori; poiché i nodi non sono in cache, il processore specula sul branch predetto in fase di training e **esegue speculativamente** `funzione_vittima` con l'indice del byte segreto come argomento, prima ancora di aver risolto il puntatore reale. Durante questa finestra speculativa, il valore segreto viene usato per indicizzare `sensor_array`, portando in cache la pagina corrispondente al suo valore.

5. **Reload (canale laterale)**
   Per ciascuno dei 256 possibili valori di byte, si misura il tempo di accesso alla pagina corrispondente in `sensor_array` tramite `__rdtscp`. Un tempo sotto la soglia calibrata indica un *cache hit*, ovvero che quella pagina è stata toccata durante l'esecuzione speculativa, rivelando il valore del byte segreto.

Il processo viene ripetuto per `ATTACK_REPS` iterazioni per ogni posizione, accumulando uno *score* per ciascun valore candidato; il valore con lo score più alto viene considerato quello corretto.

## Componenti principali (C)

| Elemento | Ruolo |
|---|---|
| `sensor_array` | Array usato come canale laterale basato su cache (un blocco da `STRIDE` byte per ogni valore possibile 0–255) |
| `funzione_vittima` | Simula il codice che accede a un dato segreto in modo condizionato, target dell'esecuzione speculativa |
| `funzione_training` | Target "legittimo" usato per addestrare il predittore di branch |
| Catena di puntatori (`n1`, `n2`, `n3`) | Introduce latenza controllata per aprire la finestra speculativa al momento dell'attacco |
| Calibrazione soglia | Misura i tempi di cache hit/miss di riferimento per distinguere gli accessi speculativi da rumore |

## Compilazione ed esecuzione del PoC

```bash
gcc -O0 -march=native poc/poc_spectre_v2.c -o spectre
./spectre
```

**Requisiti**: CPU x86 con supporto a `RDTSCP` e `CLFLUSH` (`x86intrin.h`).

**Nota**: efficacia e affidabilità dell'attacco dipendono fortemente da microarchitettura, mitigazioni del kernel/firmware (es. IBRS, retpoline) e rumore di sistema. Su CPU con mitigazioni Spectre attive l'attacco potrebbe non produrre risultati affidabili.

## Output atteso

Per ogni posizione del segreto, il programma stampa il byte con lo score più alto:

```text
Calibrazione: HIT <cicli>, MISS <cicli>, SOGLIA <valore>
Pos 0: 's' (Score: ...)
Pos 1: 'u' (Score: ...)
...
```

## Modellazione formale in ASMETA

Nella cartella `asmeta/` è presente la specifica formale dell'attacco strutturata come catena di raffinamenti ASM (*Abstract State Machine*) con due agenti (`attacker` e `victim`) eseguiti in parallelo (`par`):

* **`spectreV2.asm` (Ground model):** cattura le fasi astratte dell'attacco (`SETUP`, `POISON_BTB`, `TRIGGER_CALL`, `RELOAD_PROBE`, `TERMINATED`) con esito nondeterministico del poisoning e canale laterale rappresentato da un singolo booleano (`leaked`).
* **`spectreV2Refinement1.asm` (Raffinamento 1):** sostituisce la scelta nondeterministica con un ciclo di training esplicito su un `BranchSlot` (`predictedTarget`, `trainCounter`, `training_loops`) e introduce la variabile ambientale `interference`.
* **`spectreV2Refinement2.asm` (Raffinamento 2):** modella lo stato esplicito della cache (`cacheState` su dominio finito `CacheLine`), la tecnica Flush+Reload tramite scansione con `probeIndex` e osservazione indiretta via `measuredLatency`, e include le proprietà temporali **CTL** (`CTLSPEC`) per la verifica tramite **AsmetaSMV**.

### Validazione con AsmetaV e verifica con AsmetaSMV

I modelli sono validati tramite tre scenari **Avalla** situati in `asmeta/`:

* **`scenario1_attack_success.avalla`:** training completato senza interferenza, finestra speculativa sufficiente (`windowSufficient = true`), hit sulla riga di cache acceduta dalla vittima e terminazione dell'attaccante (`TERMINATED`).
* **`scenario2_btb_interference.avalla`:** interferenza sul BTB (`interference = true`) che impedisce l'ingresso in esecuzione speculativa e forza l'attaccante a ripartire da `SETUP`.
* **`scenario3_short_window.avalla`:** poisoning riuscito ma finestra speculativa insufficiente (`windowSufficient = false`), nessun riscaldamento della cache e ritorno a `SETUP`.

Per eseguirli in **Eclipse** (con il plugin **ASMETA**):
1. Importare la cartella `asmeta/` nel workspace Eclipse.
2. Aprire il file `.avalla` desiderato e avviare **AsmetaV** dalla toolbar (icona di validazione Avalla) o dal menu **Asmeta**.
3. Per la verifica delle proprietà CTL definite in `spectreV2Refinement2.asm`, aprire il modello e lanciare **AsmetaSMV**.

I dettagli completi sulla corrispondenza tra codice C e modelli ASMETA, sui risultati della validazione e sulle proprietà CTL sono documentati in `asmeta/relazione.pdf`.

## Finalità e limitazioni

Questo codice e la relativa specifica formale sono stati sviluppati **esclusivamente a scopo didattico e di ricerca**, per analizzare e documentare la classe di vulnerabilità Spectre v2 nell'ambito di un percorso accademico in sicurezza informatica. Non sono pensati per l'uso contro sistemi di terzi senza autorizzazione esplicita.
