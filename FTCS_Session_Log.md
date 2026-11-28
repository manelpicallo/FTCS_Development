# FTCS — Session Log (estado de trabajo entre sesiones)

> **PARA LA IA QUE RETOMA EL PROYECTO:** lee este fichero DESPUÉS del
> `FTCS (First-Person Tactical Command Simulation) - Documento de Notas….md`
> (Punto 0), `FTCS_Data_Structure_Reference.md` y `FTCS_Programming_Lessons.md`.
> Este fichero NO es documentación de diseño: es el **diario de sesión**, el punto
> exacto donde se dejó el trabajo, qué está probado y qué NO.
>
> Reglas de este fichero:
> - La entrada **más reciente va ARRIBA**, justo debajo de esta cabecera.
> - Cada entrada es un resumen cerrado de una sesión completa: qué se tocó, por qué,
>   qué está verificado y qué queda pendiente. No se reescriben entradas antiguas.
> - Cuando una sesión se cierra, su entrada se **consolida en un solo bloque**: las
>   entradas intermedias de esa misma sesión se agrupan aquí. El historial técnico
>   detallado de cada incidencia vive en `FTCS_Programming_Lessons.md`, numerado.
> - No duplica lecciones: cada hallazgo técnico vive en
>   `FTCS_Programming_Lessons.md` y aquí sólo se referencia por número.
> - Las entradas se escriben en **castellano** (es documentación para el humano),
>   igual que esta cabecera y el documento de diseño.

---

## SESIÓN 2026-11-27 (décimo) — CIERRE: de dónde salen los modos hoy (puntos de entrada) — cambio de arranque para la próxima

**Estado:** sesión cerrada. **NADA implementado** (auditoría pura, sin tocar código).

Antes del plan del perfil (§ más abajo, entrada novena, PASO A) hay que decidir **dónde se
pide cada modo**. Si el perfil sólo se aplica en las funciones de movimiento, cualquier otra
ruta que mande una orden a la escuadra seguirá escribiendo conducta por su cuenta.

### Todos los puntos de entrada de una orden (los que hoy escriben conducta)

| # | Entrada | Fichero | Origen del perfil hoy |
|---|---|---|---|
| 1 | Menú **Squad Directives** → Move & Keep / Hold / Defend / Rejoin / … | `Squads/fn_squadOrderApply.sqf` (y `fn_mvSquadAdvanceToPoint`, `fn_mvSquadDetachToHold`, `fn_mvSquadHoldMove`) | **no hay perfil**: cada rama decide sus setters |
| 2 | Menú **Platoon Directives** / fases (cross-country, trail, road) | `Formations/fn_formationsApplyPlatoonOrder.sqf` | tabla `switch (_platoonPhase)` duplicada |
| 3 | **Menú de interacción sobre una unidad/grupo** (clic en objetivo) | `Interactions/fn_applyCommandToTarget.sqf` | legacy mezclado: `setSpeedMode` / `setBehaviourStrong` / `setCombatMode "RED"` / `setFormation` directos junto a llamadas correctas a setters |
| 4 | Los bucles de marcha (tick a tick) | `fn_mvTeamMarchLoop`, `doFollow`, road/trail | sólo `setSpeedMode` del propio bucle + `disableAI "RADIOPROTOCOL"` (zona gris aceptada) |
| 5 | `fn_groupSetAdvanceMode` (heredada, MPG) | `Functions/Groups/` | **no está cableada** a ningún menú de FTCS; no la llama nadie |

`fn_groupSetFireMode` aparece en la tabla de setters de la entrada novena, pero **hoy no lo
llama ninguna entrada de orden**: sólo está en los perfiles heredados. Si el perfil lo empieza
a usar, hay que añadirle el centinela `fireMode` al registro.

### Registro real de los cuatro setters vivos (verificado en disco)

`fn_groupSetSpeed`, `fn_groupSetROE`, `fn_groupSetStance` y `fn_groupSetFireMode` **sí existen
en `Functions/Groups/`** (los de `backups/Ctrl_Group/` son la versión MPG, muerta).

| Setter | Vivo en | Escribe registro |
|---|---|---|
| `groupSetAwareMode` | `Functions/Groups/` | sí → `awareMode` |
| `groupSetStance` | `Functions/Groups/` | sí → `stance` (+ `groupObj` en `FOLLOW_COMMANDER_STANCE`) |
| `groupSetSpeed` | `Functions/Groups/` | sí → `speed` |
| `groupSetROE` | `Functions/Groups/` | sí → `roe` |
| `groupSetFireMode` | `Functions/Groups/` | **no** — y es el mismo comando que `ROE` |

### Hallazgo: `groupSetFireMode` y `groupSetROE` son la MISMA cosa (colisión)

Ambas emiten `setCombatMode` con los mismos cuatro colores:

| Valor | `groupSetROE` | `groupSetFireMode` |
|---|---|---|
| `HOLD_FIRE` | BLUE | BLUE |
| `FIRE_IF_FIRED_UPON` | GREEN | GREEN |
| `FIRE_AT_WILL` | YELLOW | YELLOW |
| `HOLD_FIRE_COVER` | WHITE | WHITE |
| `FIRE_AT_WILL_COVER` | RED | RED |
| Otro valor | `setCombatMode "GREEN"` + escribe ese valor en `roe` | no contemplado |

⇒ **No hay dos ejes: ROE y fire mode son el mismo canal (`setCombatMode`).** Si el perfil emitiera
los dos, el último gana y el registro quedaría mintiendo en el otro campo. Decisión para el
perfil: **sólo `groupSetROE`**, con su centinela `roe`. `groupSetFireMode` se queda como
sinónimo histórico (no se cablea). Si algún día hace falta un eje de fuego distinto del de ROE,
será otra API (`setWeaponState` / `enableGunLights`…), no un segundo `setCombatMode`.

⇒ Consecuencia directa para el perfil: al escribir el estado, el perfil escribe `registrySet`
para `stance`, `speed` y `roe` **sólo si el perfil los ha aplicado**; `awareMode` lo sigue
escribiendo `groupSetAwareMode` (único escritor de ese campo, sin cambios).

### Contrato que se deduce (para el perfil, no implementado)

1. **Las entradas 1, 2 y 3 no deciden conducta**: cada una traduce su opción a un **nombre de
   perfil** y llama a `groupApplyProfile`. Si una entrada no tiene perfil equivalente → se
   añade al enum, nunca se improvisan comandos nativos.

   **Excepción documentada (`SAME_MODE_ADVANCE`):** el valor es válido como *"no tocar el perfil,
   el grupo sigue con el que lleva"*. Es el único valor que **no** dispara `groupApplyProfile`.
   No se le asignan índices en ningún campo; sólo se lee.
   (Detalle → `FTCS_Programming_Lessons.md`, lecciones de los modos heredados.)
2. **Un enum de perfiles cerrado** (`FORMATION`, `HOLD`, `DEFEND`, `ROAD_MARCH`, `SCOUT`, …).
   `switch` con `default` que **loguea** el perfil desconocido y aplica `FORMATION` (nunca
   `AWARE` a secas: es lo que deja la conducta a medias).
3. **La entrada 3 (legacy) va última**: convertirlo primero es el mayor cambio y no bloquea las
   pruebas de la 1 y la 2.
4. **`fn_groupSetAdvanceMode` no se cablea**: sus cinco perfiles ya están en la tabla del plan
   (`FAST_ADVANCE`, `ASSAULT_ADVANCE`, `STEALTH_ADVANCE`, `FAST_RETREAT`, `STEALTH_RETREAT`).
   Se conserva la tabla como referencia y **no se añade un segundo campo**: `movingMode` es el
   campo (decisión cerrada; `advanceMode` nunca existe como campo aparte).

---

## SESIÓN 2026-11-27 (noveno) — CIERRE: auditoría de la Regla 15 y plan del PERFIL DE CONDUCTA

**Estado:** sesión cerrada. **NADA implementado en esta entrada** (solo auditoría). El trabajo
queda planificado abajo, listo para ejecutar en la próxima sesión.

---

### 1. Punto de partida de la próxima sesión

Todo lo anterior de hoy está **validado en partida por el usuario**:

| Funcionalidad | Estado |
|---|---|
| Menús (navegación, gates, dispatch, reapertura) | ✅ verificado |
| Move to Target & **Keep** | ✅ verificado |
| Move to Target & **Hold** | ✅ verificado (llega en formación y se queda) |
| Move to Target & **Defend** | ✅ verificado (igual, mirando al punto) |
| **Rejoin** de escuadra (menú `Squad Directives -> 10`) | ✅ verificado (los 4 grupos vuelven) |

**Problema pendiente detectado por el usuario:** tras el rejoin, las unidades **no
recuperan el comportamiento IA que tenían** (se agachan solas).

---

### 2. Causa raíz del problema pendiente

`fn_mvSquadHoldMove` (fase CONSOLIDATE) escribe comportamiento **nativo** de Arma:

```sqf
_x setFormation "LINE";
_x setBehaviour "AWARE";        // no pasa por el setter, no escribe el registro
_x setCombatMode "YELLOW";     // idem
{ _x setUnitPos "AUTO"; } ...  // idem
```

Y el `case REJOIN` de `fn_squadOrderApply` **solo** escribe `teamAttachment` y
`movingMode`: **no reaplica ningún perfil de conducta**. Resultado: la escuadra vuelve a
la formación arrastrando `LINE + AWARE + YELLOW + AUTO`.

Detalle importante: **`setUnitPos "AUTO"` significa "postura libre", no "sin postura".**
Con `AWARE`+`YELLOW` la IA decide por sí misma y tiende a agacharse. La formación, en
cambio, aplica `FOLLOW_COMMANDER_STANCE` (postura gobernada por el proyecto), y por eso
una formación nueva "lo arregla solo".

---

### 3. Auditoría de la Regla 15 (comandos IA aislados) — RESULTADO: **NO se cumple**

La directriz (Punto 0, Regla 15) obliga a que todo cambio de conducta pase por funciones
estandarizadas, que son las únicas que aplican **y registran** el estado.

**Setters correctos existentes** (`Functions/Groups/`):

| Función | Gobierna | Escribe centinela |
|---|---|---|
| `fn_groupSetAwareMode` | setBehaviour + AUTOCOMBAT/TARGET/COVER/SUPPRESSION | `awareMode` |
| `fn_groupSetROE` | setCombatMode | `roe` |
| `fn_groupSetStance` | setUnitPos | `stance` |
| `fn_groupSetSpeed` | setSpeedMode | `speed` |
| `fn_groupSetFireMode` / `fn_groupSetAdvanceMode` | fuego / avance | sí |
| `fn_commanderStanceSyncWorker` | postura espejo | — |

**Violaciones encontradas:**

| Fichero | Zona | Qué hace mal |
|---|---|---|
| `Movement/fn_mvSquadHoldMove.sqf` | consolidación (~líneas 147-151) | `setFormation` / `setBehaviour` / `setCombatMode` / `setUnitPos` directos (**introducido en esta sesión**) |
| `Squads/fn_squadOrderApply.sqf` | rama `SQD_DEFEND` sin target (~327, 338-339) | `setUnitPos "AUTO"`, `setBehaviour "AWARE"`, `setCombatMode "YELLOW"` directos |
| `Interactions/fn_applyCommandToTarget.sqf` | legacy (más de 20 sitios) | `setSpeedMode` en `PACE_*`/`LDA_*`/`OVERWATCH`/`SQD_PACE_*`, `setBehaviourStrong`, `setCombatMode "RED"`, `setFormation "LINE"`… **mezclado** con llamadas correctas a los setters en el mismo fichero |

**Zonas grises ACEPTADAS (no son violaciones):**

- Los propios setters (`fn_groupSet*`) usan comandos nativos: es su trabajo.
- `fn_groupAwakenForMarch`: único sitio autorizado para `enableAI/disableAI` de marcha (Lección 19).
- `disableAI "RADIOPROTOCOL"` en los bucles de marcha (road / trail / doFollow / mvTeamMarchLoop): disciplina de radio del bucle, con `enableAI` de restauración en cada salida. Repetido en 4 ficheros, pero aceptable.
- `setFormation` en `fn_formationsTypeSquadSet`: es geometría de formación (y sí escribe `teamFormation`).

---

### 4. Plan para la próxima sesión: PERFIL DE CONDUCTA empaquetado

**Objetivo del usuario (literal):** *"no quiero estar tocando las líneas de formación
porque según de dónde vengan nos dejaremos cosas; quiero que estén empaquetadas y que
cuando ejecutemos una sepamos de qué vienen, para poder modificarlas todas al unísono"*.

#### Paso 1 — Nueva función `FTCS_fnc_groupApplyProfile` (módulo `Groups`)

```
groupApplyProfile [grupo, perfil, fase]
```

Perfiles nombrados (ENUM, Directriz ENUM-REGISTRY):

| Perfil | awareMode | speed | roe | stance | formation nativa |
|---|---|---|---|---|---|
| `FORMATION` | según `fase` (1 CARELESS / 2 AWARE / 3 COMBAT) | NORMAL / LIMITED / FULL | FIRE_IF_FIRED_UPON / FIRE_AT_WILL | FOLLOW_COMMANDER_STANCE | la de la formación |
| `HOLD` | AWARE | NORMAL | FIRE_IF_FIRED_UPON | FORCE_MIDDLE (agachado, no "AUTO") | LINE |
| `DEFEND` | COMBAT | NORMAL | FIRE_AT_WILL | FORCE_MIDDLE | LINE |
| `ROAD_MARCH` | ROAD_MARCH | LIMITED | HOLD_FIRE | AUTO | COLUMN |
| `SCOUT` | AWARE | LIMITED | FIRE_IF_FIRED_UPON | FORCE_DOWN | — |

**Contrato:** la función **solo** llama a los setters (`groupSetAwareMode`,
`groupSetStance`, `groupSetROE`, `groupSetSpeed`) y, si procede, a `setFormation`
declarándolo como geometría. **Nunca** comandos nativos sueltos. Devuelve BOOLEAN.

#### Paso 2 — Migrar los sitios que ya nos han fallado

1. `fn_mvSquadHoldMove` → sustituir el bloque nativo por
   `[_grp, _intent, 0] call FTCS_fnc_groupApplyProfile;` (perfil `HOLD` o `DEFEND`).
2. `fn_squadOrderApply` rama `SQD_DEFEND` sin target → mismo cambio.
3. `fn_formationsApplyPlatoonOrder` → sustituir la tabla duplicada (`switch (_platoonPhase)`)
   por `[_grp, "FORMATION", _platoonPhase] call FTCS_fnc_groupApplyProfile;`.

#### Paso 3 — Arreglar el REJOIN (una línea)

En `case REJOIN` de `fn_squadOrderApply`, tras restaurar `SQUAD_BOUND`:

```sqf
[_x, "FORMATION", <fase operacional vigente>] call FTCS_fnc_groupApplyProfile;
```

La fase se obtiene del registro del pelotón (`FTCS_Platoons_Registry[plt]["currentPhase"]`
o `FTCS_Platoon_Phase_<N>`), **nunca** de un global suelto nuevo.

#### Paso 4 — Router legacy (`fn_applyCommandToTarget`)

Pasada aparte, fichero a fichero, sustituyendo `setSpeedMode` / `setBehaviourStrong` /
`setCombatMode` / `setFormation` por `groupApplyProfile` o por el setter concreto. Antes
de empezar: `grep -n "setBehaviour\|setCombatMode\|setUnitPos\|setSpeedMode"` y trabajar
una lista numerada para no dejarse ninguno.

#### Paso 5 — Verificación (centinela de deriva)

Añadir un diagnóstico bajo `FTCS_Debug_Mode` que recorra el registro y compare
`stance/awareMode/roe/speed` del registro con el motor (`unitPos`/`behaviour`/`combatMode`)
y loguee `*** DRIFT` cuando no coincidan. Detecta cualquier escritura que esquive el
setter, para siempre.

---

### 5. Contratos que NO se pueden romper en esta migración

1. **Los centinelas son la fuente de verdad** (Regla 20): si se escribe en el motor, se
escribe en el registro, siempre por el setter.
2. **`AUTO` no es "sin postura"**: usar `FORCE_*` o `FOLLOW_COMMANDER_STANCE` para
gobernar postura; `AUTO` deja decidir a la IA.
3. **Una sola tabla por perfil**: si la fase o el perfil cambia, se edita en UN sitio
(`groupApplyProfile`), nunca en las líneas de formación.
4. **REJOIN devuelve el perfil `FORMATION`** de la fase vigente; no una copia del perfil
que tuviera antes del Hold (ese perfil ya no existe).
5. Al añadir `groupApplyProfile` a `CfgFunctions` hay que **salir a 3DEN** y volver
(no lo arregla un Restart in-game).

### 6. Cómo probar el resultado (checklist)

1. Formación (fase 1) → todo `CARELESS`, postura espejo del líder.
2. Hold una escuadra → se agacha (FORCE_MIDDLE), no se mueve con el teniente.
3. Rejoin → **vuelve a `CARELESS`/espejo** y sigue al teniente. **Ya no debe quedarse
   agachada por su cuenta.**
4. Defend → `COMBAT` + `FIRE_AT_WILL`, mirando al punto.
5. En el RPT: `*** DRIFT` no debe aparecer en ninguna de las fases.

---

## SESIÓN 2026-11-27 (octavo) — REJOIN de escuadra: enumeración por identidad

**Estado:** aplicado en disco y verificado (`verify_syntax` OK). **PENDIENTE de validar en
partida.** Sin funciones nuevas (sin 3DEN).

### Diagnóstico (RPT 20:04)

El rejoin de la escuadra 1 **llegó y cambió el estado** (`mode=FOLLOWING_COMMANDER_REL`
confirmado en el `[MENU][STATE]` de las 20:04:49), pero en pantalla solo se movió el
primer grupo.

**Causa:** el rejoin construía su lista de participantes con
`[_group] call FTCS_fnc_movementBoundTeams`, que **filtra por `teamAttachment ==
"SQUAD_BOUND"`**. Una escuadra acabada de salir de Hold está **entera en
`DETACHED_HOLD`** (lo escribió el consolidador), así que la lista salía **vacía**, solo
entraba el anchor, y los 3 teams se quedaban desprendidos y sin hilo.

### Fix (Lección 49)

**Pertenencia por IDENTIDAD, no por estado:**

```sqf
squadId == squadId del anchor   AND   teamAttachment != "DETACHED_FREE"
```

- `DETACHED_HOLD` -> **se incluye** (es justo lo que el rejoin debe deshacer).
- `DETACHED_FREE` -> **se excluye** (scout desprendido a propósito; tiene su propio
  rejoin en `Platoon Scouts`).
- Fallback si el anchor no tiene `squadId` (doctrina malformada): se resuelve por el
  campo de enlace `parentSquadGroup` con igualdad de **referencia**, y se loguéa `***`.
- Traza nueva: `[FTCS][REJOIN] <grupo> squadId='SQD_1_1' -> N groups rejoined, M scouts left detached ([...])`.

### Cómo validar

1. Estado previo: escuadra en Hold/Defend (`mode=HOLD_POSITION`).
2. `Squad Directives -> <escuadra> -> 10. Rejoin Platoon Formation`.
3. En el RPT: `[FTCS][REJOIN] ... -> 4 groups rejoined, 0 scouts left detached`.
4. En pantalla: **los 4 grupos** vuelven a seguir al teniente (no solo uno).
5. Con scouts desprendidos: el contador debe decir `1 scouts left detached` y el scout
   debe seguir fuera, moviéndose con su propio hilo.

### Nota

El estado logueado a las 20:04:49 demostró que **el rejoin siempre funcionó a nivel de
estado**: el fallo era la lista de grupos. Por eso el fix es de enumeración y no de
lógica del rejoin.

---

## SESIÓN 2026-11-27 (séptimo) — HOLD/DEFEND como movimiento de RAÍZ (modelo de árbol)

**Estado:** aplicado en disco y verificado (balance de bloques). **PENDIENTE de validar en
partida.** **NUEVA FUNCIÓN en CfgFunctions -> exige salir a 3DEN y volver.**

### El cambio de modelo (Lección 48)

La escuadra es un **árbol de dos niveles**: el anchor tiene `relPosition` respecto al
pelotón y cada team respecto a su anchor. Cada hilo de follow proyecta desde SU propio
líder. Por tanto **mover el anchor mueve toda la escuadra conservando su geometría**,
que es exactamente lo que hace Keep y la razón de que funcionase.

Los dos diseños anteriores (solo el anchor / un destino por team) trataban la escuadra
como lista plana y fallaban por eso.

### Ciclo de vida implementado

```
1. MARCHA  root (anchor): movingMode = MOVING_TO_OBJECTIVE + despiertar + hilo de marcha
           teams: SIN TOCAR -> siguen a su anchor y llegan en formación
2. LLEGADA fn_mvTeamMarchLoop escribe HOLD_POSITION en el anchor
3. CONSOLIDACIÓN supervisor de fn_mvSquadHoldMove congelar a la escuadra
           (HOLD_POSITION + DETACHED_HOLD en anchor y teams, postura y orientación)
```

Congelar ANTES de marchar era el bug de la Lección 45; congelar AL LLEGAR es la fase
correcta.

### Ficheros tocados

| Fichero | Cambio |
|---|---|
| `Movement/fn_mvSquadHoldMove.sqf` | **NUEVA** - primitiva de raíz: marcha del anchor + supervisor de consolidación |
| `Movement/fn_mvSquadMoveOrder.sqf` | HOLD/DEFEND delegan en `mvSquadHoldMove` |
| `Movement/fn_mvSquadDetachToHold.sqf` | modo como **parámetro** (`HOLD_POSITION` / `MOVING_TO_OBJECTIVE`); solo SQUAD_BOUND; cabecera reescrita |
| `Movement/fn_mvSquadAdvanceToPoint.sqf` | vuelve a su línea de contacto única; ya no configuración de anchura para Hold/Defend |
| `Squads/fn_squadOrderApply.sqf` | DEFEND sin target congela sin desprender |
| `description.ext` | `class mvSquadHoldMove {};` |
| `tools/verify_syntax.ps1` | fichero nuevo en la lista |

### Centinela DETACHED_FREE (lo que pediste)

- `fn_movementBoundTeams` filtra por `teamAttachment == SQUAD_BOUND`: un scout desprendido
  **no entra en ninguna lista** de movimiento del squad.
- `fn_mvSquadHoldMove` **rechaza** el root si está `DETACHED_FREE` (con mensaje y `***`).
- `fn_mvSquadDetachToHold` solo escribe sobre SQUAD_BOUND.
- **No se reinserta** el grupo dirigido cuando no es SQUAD_BOUND (se retiró la excepción
  que lo hacía en `AdvanceToPoint`).

### Preparado para el futuro (cobertura)

El punto de extensión es la fase de **consolidado** de `fn_mvSquadHoldMove`:
HOLD congela con el eje `fn_platoonAdvanceAxis`; DEFEND congela mirando al punto marcado.
Añadir «buscar cobertura por team» se hace ahí, sin tocar la marcha.

### Cómo validar

Formación → marcar punto → **Move to Target & Hold**: los 4 grupos llegan EN FORMACIÓN
y se quedan; al mover el teniente no siguen. Luego **Defend**: igual, mirando al punto.

RPT esperado:
```
[MV] HOLD-MOVE root='<anchor>' intent=HOLD target=[...] facing=N teams=3
[MV] March loop started: <anchor> -> [...]
[MV] HOLD-CONSOLIDATED <anchor>: 4 groups anchored (intent HOLD, facing N)
```

---

## SESIÓN 2026-11-27 (sexto) — HOLD/DEFEND: destino propio para cada team

**Estado:** aplicado en disco y verificado (balance de bloques + `verify_syntax`).
**PENDIENTE de validar en partida.** Sin funciones nuevas (sin 3DEN).

### Problema

En HOLD/DEFEND solo se despachaba el ANCHOR (`_boundTeams = [_squad]`). Los demás teams
no tenían `mvTargetPos` ni hilo propios: dependían del `doFollow` y de su `setFormation`
nativo, así que se desparramaban o se quedaban atrás mientras el anchor caminaba.

### Modelo aplicado (Lección 47)

Una orden de OCUPAR TERRENO es un movimiento de **toda la escuadra**. Lo que cambia es
la GEOMETRÍA, no la lista de participantes:

| Intención | Participantes | Geometría |
|---|---|---|
| move-to-point normal | todos los bound teams | línea de contacto a 6 m del objetivo, lateral ±5/10/15 m |
| HOLD / DEFEND | todos los bound teams | **cola del anchor**: el anchor EN el punto, el resto detrás a una huella **nominal** (`men*3.5+3`) con escalonado lateral de 4 m |

Detalles implementados:

1. El **anchor va primero** en la lista (el orden de `fn_movementBoundTeams` viene de un
   HashMap: Lección 3), así que se mueve explícitamente a la cabeza.
2. La profundidad usa la **huella nominal**, nunca la dispersión medida.
3. Los scratch de geometría (`_arrivalPos`, `_shoulder`, `_depth`, `_behindPos`) se
   declaran UNA vez antes del bucle (Lección 42): el `private` interno invalidaba
   `_arrivalPos`.

### Cómo validar

Formación → marcar punto → **Move to Target & Hold** (y luego Defend): deben llegar
**4 grupos** al punto (no 1), escalonados detrás del anchor, y quedarse quietos al mover
el teniente. En el RPT debe verse `ADVANCE_TO_POINT: 4 teams dispatched` y cuatro
`March loop started` (uno por grupo).

### Pendiente

- **Defend sin target**: hoy hace freeze (rama sin target). Decidir si debe exigir target.

---

## SESIÓN 2026-11-27 (quinto) — Hold/Defend: el hilo de marcha moría al nacer (modo) y los teams no arrancaban (tipado)

**Estado:** aplicado en disco y verificado con `tools/verify_syntax.ps1`. **PENDIENTE de
validar en partida.** Sin funciones nuevas (sin 3DEN).

### Síntomas reportados

- Hold: solo se movió UN team de la escuadra (el anchor), el resto quieto.
- Defend: ningún grupo se movió.
- Al mover el teniente, ninguna de las dos escuadras le siguió (correcto: se quedan).
- Keep: sigue funcionando bien.

### Diagnóstico (RPT 19:16:32)

```
[MV-ORDER] ... intent='HOLD'
[MV] DETACH ...: 4 groups -> HOLD_POSITION, DETACHED_HOLD
[MV] ADVANCE_TO_POINT: 1 teams dispatched ...
[MV] March loop started: <anchor>
   <- nada más, nunca
```

**Causa 1 (por qué el anchor no avanzó):** `fn_mvSquadDetachToHold` escribía
`movingMode = HOLD_POSITION` y `fn_mvTeamMarchLoop` solo vive mientras el modo sea
`MOVING_TO_OBJECTIVE`. El `spawn` es asíncrono: el hilo evaluó el `while` en el primer
frame y salió sin mover a nadie. Lección 45.

**Causa 2 (por qué solo 1 team):** `fn_mvTeamMarchLoop` declaraba
`["_team", grpNull, [grpNull]]`. El slot de tipos CONVIERTE el GROUP a número
(Lección 41) y `isNull` lo rechaza. Los otros hilos morían sin dejar ni una línea.
Lección 46. `_dispatched` cuenta intenciones, no arranques reales.

**Causa 3 (Defend sin movimiento):** no hay ni una línea `MV-ORDER intent='DEFEND'`
ni `DETACH` en esa ejecución. `SQD_DEFEND` con `_hasTarget = false` cae en la rama
"freeze en el sitio" por diseño. **Pendiente de decidir** (ver abajo).

### Cambios aplicados (punto 1 y 2)

| Fichero | Cambio |
|---|---|
| `Movement/fn_mvSquadDetachToHold.sqf` | escribe `MOVING_TO_OBJECTIVE` (no `HOLD_POSITION`) + `DETACHED_HOLD`; cabecera y traza actualizadas |
| `Movement/fn_mvTeamMarchLoop.sqf` | `params` SIN slot de tipos; validación explícita con `isEqualType` + `*** REFUSED` antes del `exitWith` |
| `Movement/fn_mvSquadAdvanceToPoint.sqf` | `params` sin slot de tipos en `_squad`/`_arrivalFacing`; **despierta cada team** con `fn_groupAwakenForMarch` (Lección 19) antes de lanzar el hilo |
| `Movement/fn_mvSquadMoveOrder.sqf` | guard de tipo explícito para `_squad` |

### Cómo validar

Formación → marcar punto → **Move to Target & Hold**. En el RPT debe verse:

```
[MV] DETACH <grupo>: 4 groups -> movingMode=MOVING_TO_OBJECTIVE, teamAttachment=DETACHED_HOLD
[MV] ADVANCE_TO_POINT: 1 teams dispatched ... (HOLD, intent HOLD)
[MARCH] group '<anchor>' awakened (...)
[MV] March loop started: <anchor> -> [...]
```

Y la escuadra debe llegar al punto y quedarse aunque el teniente se mueva. **Con 1 team
marchando** (anchor) los demás siguen por cohesión: si la geometría se desparrama, ese
es el punto 3 (despacho por team) que quedó pendiente.

### Pendiente (NO tocado)

1. **Despacho por team en HOLD/DEFEND**: hoy solo se despacha el anchor; los teams
   dependen del `doFollow` del anchor. Si se desparraman, hay que darles destino propio.
2. **Defend sin target**: decidir si debe exigir target (mensaje y salir) o mantener el
   freeze actual.

---

## SESIÓN 2026-11-27 (cuater) — Move & Keep / Hold / Defend separados por INTENCIÓN

**Estado:** aplicado en disco y verificado con `tools/verify_syntax.ps1`. **PENDIENTE de
validar en partida.** **NUEVA FUNCIÓN en CfgFunctions -> exige salir a 3DEN y volver.**

### Diagnóstico (RPT 18:58:01 / 18:58:51 / 18:59:50)

Tres órdenes distintas, mismas tres entradas en el router, y **las tres acabaron en
`[MV-SHIFT]`**: las escuadras re-anclaban el slot y **seguían marchando con el teniente**.

Causa: `fn_mvSquadMoveOrder` elegía la primitiva **solo por `movingMode`**, y una
escuadra en formación **siempre** está en `FOLLOWING_COMMANDER_REL/ABS` → Keep, Hold y
Defend caían los tres en `fn_mvFormationShift`. Además:

- **Nadie escribía `teamAttachment = "DETACHED_HOLD"`** (solo existía en un backup y en
  comentarios): el estado "fuera de formación" no tenía productor.
- `SQD_DEFEND` escribía `HOLD_POSITION` **después** del shift, pero el shift no cambia
  `movingMode`: el hilo seguía vivo y lo pisaba.

### Modelo nuevo (Lección 44)

La **intención** viaja como 4º parámetro del dispatcher de movimiento:

| Intención | Qué hace |
|---|---|
| `KEEP` (por defecto) | `fn_mvFormationShift`: re-ancla el slot, la escuadra sigue en formación |
| `HOLD` | `fn_mvSquadDetachToHold` + `fn_mvSquadAdvanceToPoint`: sale de la formación (`DETACHED_HOLD` + `HOLD_POSITION` en anchor y teams), el anchor marcha AL punto y los teams le siguen |
| `DEFEND` | Igual que HOLD + al llegar mira **al punto marcado** |
| `MOVE` | comportamiento histórico por modo (ADVANCE / FLANK / FALL BACK) |

### Ficheros tocados

| Fichero | Cambio |
|---|---|
| `Movement/fn_mvSquadMoveOrder.sqf` | 4º parámetro de INTENCIÓN; HOLD/DEFEND fuerzan desprendimiento + primitiva libre |
| `Movement/fn_mvSquadDetachToHold.sqf` | **NUEVA** - ÚNICO escritor de `DETACHED_HOLD` (+ `HOLD_POSITION` en anchor y teams) |
| `Movement/fn_mvSquadAdvanceToPoint.sqf` | 5º parámetro de intención; HOLD/DEFEND = ANCHOR (el anchor va al punto, sin línea de contacto); DEFEND mira al punto |
| `Squads/fn_squadOrderApply.sqf` | pasa `HOLD` / `KEEP` / `DEFEND`; DEFEND reescrito; REJOIN restaura `SQUAD_BOUND` |
| `Interactions/fn_applyCommandToTarget.sqf` | `MOVE_KEEP` por el dispatcher de escuadra (antes iba por `_movementToken` sin intención) |
| `description.ext` | `class mvSquadDetachToHold {};` en `Movement` |
| `tools/verify_syntax.ps1` | añadido el fichero nuevo a la lista |

### Cómo validar (en este orden)

1. Ordenar formación (cross-country) → todo el pelotón en formación.
2. Escuadra A: **Move to Target & Keep** → camina al punto y **sigue** siguiendo al teniente (re-ancla su slot).
3. Escuadra B: **Move to Target & Hold** → camina al punto y **se queda**; al mover el teniente **NO** la arrastra.
4. Escuadra C: **Move to Target & Defend** → igual que B, pero mirando al punto marcado.
5. Escuadra B o C: **Rejoin Platoon Formation** → vuelve a `SQUAD_BOUND`, ocupa su slot y vuelve a seguir.

En el RPT (`FTCS_Debug_Mode = true`) debe verse `[FTCS][MV-ORDER] ... intent='HOLD'`,
`[FTCS][MV] DETACH <grupo>: N groups -> ... DETACHED_HOLD` y
`[FTCS][MV] ADVANCE_TO_POINT: 1 teams dispatched ... (HOLD, intent HOLD)`.

---

## SESIÓN 2026-11-27 (ter) — CERRADA: por qué "Move to Target" no movía nada (tuple del target)

**Estado:** aplicado en disco y verificado con `tools/verify_syntax.ps1`. **PENDIENTE de
validar en partida.** Sin funciones nuevas: no hace falta 3DEN, basta recargar la misión.

### Lo que decía el RPT (ejecución de las 18:44, `FTCS_Dev_Mission_2`)

```
18:44:00  [FTCS][MENU][DISPATCH] token='SQD:MOVE_KEEP:1' -> code='SQD_MOVE_ADVANCE_KEEP_1'
18:44:00  [FTCS][TARGET-GET] Called (require true).
   <- y nada más: sin [MV-SHIFT], sin rechazo, sin systemChat
```

El menú y el router funcionaban; la orden moría entre el router y la primitiva.

### Las tres causas (todas en el mismo dato) — Lección 43

1. **`params` sobre un tuple posicional que empieza por BOOLEAN.**
   `_target params [["_tPos",[0,0,0]], ["_tObj",objNull], ["_tLabel",""]]` asignaba
   en ORDEN: `_tPos` recibía `isObject` (false) y `_tObj` la cadena "terrain". Todo
   consumidor veía "sin target". → ahora se lee por índice (`select 3/2/7`).
2. **Longitud del tuple incoherente.** `fn_targetScan` devuelve 8 campos; `fn_targetGet`
   exigía `count >= 9` (campo `markTime` documentado y nunca escrito) → devolvía `[]`;
   el gate del menú aceptaba `>= 8` → fila blanca que no hacía nada.
   → `fn_targetMark` añade `time` (único escritor del tuple); `fn_targetGet` acepta un
   tuple legacy de 8 normalizando el sello a 0 y saltándose la caducidad.
3. **Huecos de `movingMode`.** `fn_mvSquadMoveOrder` no tenía rama para `STOP` ni
   `AT_WILL` (los estados reales tras un Hold o sin formación) y "Move & Hold" escribía
   `STOP` justo antes de llamarlo → se autorrechazaba. → ambos mapean a
   `fn_mvSquadAdvanceToPoint`.

### Corrección de un diagnóstico erróneo (dejar constancia)

En el análisis previo se afirmó que `switch (true) do { case (cond): {...} }` no ejecuta
los bloques. **Es falso**: `case (booleano)` es SQF válido y es el idioma que ya usan
`fn_menuGate`, `fn_mvFormationShift` y `fn_applyCommandToTarget`. No se reescribió ese
bloque; el bloqueador real era el tuple.

### Ficheros tocados

| Fichero | Cambio |
|---|---|
| `Functions/Targeting/fn_targetMark.sqf` | añade `time` al tuple y lo republica (9 campos) |
| `Functions/Targeting/fn_targetGet.sqf` | acepta 8 campos (legacy) + traza `count/type` |
| `Functions/Squads/fn_squadOrderApply.sqf` | lee el tuple por índice (pos/obj/label) |
| `Functions/Movement/fn_mvSquadMoveOrder.sqf` | `STOP` y `AT_WILL` → primitiva libre + traza de ENTRADA |
| `Functions/Movement/fn_mvFormationShift.sqf` | (sesión anterior) ancla y eje idénticos al hilo |
| `Functions/Menu/fn_menuGetState.sqf` | comentario del criterio `>= 8` compartido con el backend |

### Cómo validar

Recargar misión → formación → marcar punto → **Move to Target & Keep / Hold**. En el RPT
(`FTCS_Debug_Mode = true`) la secuencia debe ser:

```
[TARGET-GET] tuple count=9
[MV-ORDER] '<grupo>' mode='FOLLOWING_COMMANDER_ABS' target=[...]
[MV-SHIFT] DONE: ...            (Keep)
[MV-SHIFT] mode=... anchor='...' axis=... err=0.x m
```

Si el modo fuese `STOP`/`AT_WILL`, aparecerá `[FTCS][MV] ADVANCE_TO_POINT: N teams dispatched`.

---

## SESIÓN 2026-11-27 (bis) — MOVE & KEEP: ancla y eje unificados con el hilo de follow

**Estado:** aplicado en disco (`Functions/Movement/fn_mvFormationShift.sqf`) y verificado
con `tools/verify_syntax.ps1`. **PENDIENTE de validar en partida.** Sin funciones nuevas:
no hace falta 3DEN, basta recargar la misión.

### Diagnóstico (RPT `Arma3_x64_2026-11-27_17-46-10.rpt`, misión `FTCS_Dev_Mission_2`)

La cadena de "Move to Target & Keep Formation" estaba BIEN cableada y la función SI
se ejecutaba:

```
18:16:4x  [FTCS][MENU][DISPATCH] token='SQD:MOVE_KEEP:2' -> code='SQD_MOVE_ADVANCE_KEEP_2'
18:17:00  [FTCS][MV-SHIFT] DONE: 2nd Rifle Squad - Rifle Team A -> [7056.44,3363.51,0] (dist 36.8, bearing 289, 4 teams)
18:17:23  [FTCS][MV-SHIFT] DONE: ... -> [7031.54,3361.46,0] (dist 60.9, bearing 281, 4 teams)
18:18:53  [FTCS][MV-SHIFT] DONE: ... -> [7015.61,3363.59,0] (dist 60.9, bearing 257, 4 teams)
```

Sin ABORT y sin `[MV ORDER]` de rechazo (modo `FOLLOWING_COMMANDER_ABS`). El pedido
llegaba a la función; lo que estaba mal era **dónde se proyectaba**.

### Causa raíz

`fn_mvFormationShift` calculaba el slot (`dist`, `bearing`) con:

- el **eje** de `fn_platoonAdvanceAxis` (que en ABS devuelve `followModeFacing`, pero
  con su propia cascada y fallback `getDir _refLeader`), y
- la referencia `relPosition[2]`,

mientras que el hilo que CONSUME ese slot (`fn_formationsGroupDoFollowCommander`) lo
proyecta desde la unidad `_leader` recibida al arrancar, con el eje
`advanceDirection` (REL) / `followModeFacing` (ABS) resueltos en su cabecera. Dos
proyecciones del mismo offset con origen/eje potencialmente distintos → la escuadra
camina a decenas de metros del punto (mismo síntoma que la Lección 3).

### Cambio aplicado (punto 1 — solo el ancla y el eje)

- `_refHeading` se resuelve ahora **exactamente como el hilo**:
  `ABS -> followModeFacing (fallback advanceDirection -> getDir _refLeader)`;
  `REL -> advanceDirection (fallback getDir _refLeader)`. Ya NO se usa la cascada de
  `fn_platoonAdvanceAxis` (que además podía colar el eje del ancla de carretera).
- `_requiredBearing` con módulo positivo explícito (`((x % 360) + 360) % 360`).
- Traza de verificación bajo `FTCS_Debug_Mode`:
  `[FTCS][MV-SHIFT] mode=... anchor='<grupo>' axis=N slot=[d,b] mark=[...] projected=[...] err=Xm`
  — `err` debe salir ~0 si el ancla/eje coinciden con los del hilo.

### Lo que NO se ha tocado (punto 2, pendiente)

Los teams de la escuadra siguen sin recibir el nuevo slot: la función reescribe solo el
`relPosition` del anchor. Hasta hacer el punto 2, el anchor camina al punto y los
teams mantienen su geometría respecto de él. `pinnedKeepFormation` no existe como
campo con lector.

### Cómo validar

Ordenar formación → marcar punto → **Move to Target & Keep Formation**. En el RPT, bajo
`FTCS_Debug_Mode`, buscar el `[FTCS][MV-SHIFT] mode=... err=Xm`: si `err` es ~0, la
escuadra debe caminar al punto; si no, comparar `anchor='...'` con el grupo que sigue
el hilo de esa escuadra.

---

## SESIÓN 2026-11-27 — Prueba de los CALLS de escuadra: 4 bugs de cableado encontrados y corregidos

**Estado:** cambios aplicados en disco y revisados estáticamente. **PENDIENTE de validar en
partida** (no se ha ejecutado Arma). Cambios solo en `.sqf` ya registrados en
`CfgFunctions`: **no hace falta recompilar `description.ext`**, basta cargar de nuevo la
misión.

### Contexto

El sistema de menús (módulo `Menu`) ya está verificado: abre, pinta filas con gates y
despacha tokens. Lo que se estaba probando es el paso siguiente: que el **call de
squad** (submenú `Squad Directives`) ejecute de verdad la orden en el backend. Análisis
completo del flujo encontrado con **cuatro roturas reales de cableado**, todas entre el
router y el ejecutor de escuadra.

### Bugs encontrados y arreglados

1. **ADVANCE / FLANK L-R / FALL BACK no hacían nada (bug principal).**
   `fn_applyCommandToTarget` prefija `SQD_` a todo token de escuadra
   (`SQD_ADVANCE_1` -> orden `SQD_ADVANCE`), pero `fn_squadOrderApply` solo tenía
   `case "ADVANCE"` / `"FLANK_OPEN_L"` / `"FALL_BACK"` sin prefijo. Todo caía en el
   `default`.
   *Fix:* aceptar también las formas con prefijo (`SQD_ADVANCE`, `SQD_FLANK_OPEN_L/R`,
   `SQD_FALL_BACK`). El cálculo del flanco derecho ya no depende del literal exacto
   (nueva variable `_flankRight`).
2. **"Move to Target & Defend" no tenía rama propia.** `SQD_MOVE_ADVANCE_DEFEND_<n>`
   caía en el probe `ADVANCE_DEFEND` y se convertía en `ADVANCE_DETACH_DEFEND`, un
   código **sin implementación** en el dispatcher de escuadra. Ahora se enruta a
   `DEFEND` (que es contextual y resuelve el target él mismo) ANTES de los probes de
   `ADVANCE_DEFEND`. Además "Move to Target & Hold" tiene su propia rama explícita y
   `ADVANCE_DETACH_DEFEND` (sin backend, alcanzable solo desde código antiguo) grita
   `***` en lugar de fingir.
3. **"Rejoin Platoon Formation" no reanudaba el seguimiento.** Escribía
   `movingMode = FOLLOWING_COMMANDER_REL` sin relanzar hilo, y el lanzador
   (`fn_formationsGroupListFollowCommander`) escribe `STOP` en la primera pasada y se
   SALTA los grupos cuyo modo ya es `STOP`: la escuadra se quedaba "en formación" en
   el registro y sin nadie conduciéndola. Ahora la rama de REJOIN limpia los anclajes y
   relanza el lanzador sobre los `movementBoundTeams` de esa escuadra (deja el settle
   interno de 0,2 s).
4. **Órdenes sobre una escuadra fuera de `SQUAD_BOUND` no la movían.**
   `fn_mvSquadAdvanceToPoint` filtra por predicado y podía devolver 0 equipos (orden a
   una escuadra que venía de un HOLD, o grupo unificado): la orden se descartaba en
   silencio. Ahora la escuadra DIRIGIDA siempre entra en su propia orden; el resto de
   equipos `DETACHED_*` siguen excluidos.

### Extra arreglado en la capa de gates (afecta a los cuadros grises)

- `fn_menuGate`: las ramas `gate_scout` / `gate_squads` / `gate_layout_*` /
  `gate_compact` / `gate_flank_*` declaraban `private` DENTRO del `case`, violando su
  propia cabecera. Ahora todos los scratch están declarados una sola vez antes del
  `switch` (Lección 42).
- Se ha eliminado el bloque de "argumentos intercambiados", que era código muerto por
  el tipado de `params` (Lección 41): quedaba sólo el log `***` si el id de gate llega
  mal formado.

### Lo que el análisis confirmó que YA estaba bien (no tocar)

- Navegación de submenús de escuadra: `#USER:FTCS_MENU_FTCS_MENU_SquadOrders_<n>_Var`
  coincide con lo que publica `fn_menuOpen` (prefijo doble correcto).
- Preconstrucción de hijos/nietos en `fn_menuOpen`: necesaria porque la navegación por
  `submenu` es puramente del motor (no ejecuta código).
- Catálogo: la fila 5 (Compact) y 6-8 (arcén) arrancan con enabled `"0"` estático y el
  gate las decide; la fila 7/8 de Flank/Fall Back se grisan en columna (`gate_sqd_bound`).
- `fn_squadOrderApply` resuelve la escuadra por `SQD_<plt>_<n>` + `isSquadLeaderGroup`
  desde el registro (Regla 18 OK) y calcula los bounds sobre el eje canónico
  (`fn_platoonAdvanceAxis`).

### Pendiente de validar en partida

1. `Squad Directives` -> escuadra -> **Advance (25m)**: avanza 25 m por el eje del
   pelotón (en formación re-ancla slot; desprendida usa la primitiva libre).
2. **Open Flank L/R** y **Fall Back (25m)**: dirección correcta y sin girar el slot.
3. **Move to Target & Hold** (marca previa) -> camina y queda en `HOLD_POSITION`;
   **Move to Target & Defend** -> usa `DEFEND` (contextual).
4. **Rejoin Platoon Formation** después de un HOLD: la escuadra vuelve a seguir.
5. En el RPT, con `FTCS_Debug_Menu_Mode = true`: `[FTCS][MENU][DISPATCH]` debe mostrar
   `code='SQD_ADVANCE_1'` etc. y NO debe aparecer `*** UNHANDLED SQD TOKEN` ni
   `[SQD ORDER] Unknown order token`.
6. Reabrir el menú de escuadra tras cada orden (roleo de MouseButtonUp) y comprobar
   que `Squad Formation` / `Squad Stance` sigue abriendo con el nombre de la escuadra.

### Nota (observación, no tocado)

`fn_mvSquadAdvanceToPoint` sigue escribiendo el objetivo dentro del bucle con
`FTCS_Groups_Registry_Table getOrDefault [...] / set [...]` en vez del accesor
`FTCS_fnc_registrySet`. No se ha cambiado (fuera del alcance y funciona); si se migra,
usar el accesor para mantener un único punto de escritura.

---

**Estado:** aplicado en disco y verificado con `tools/verify_syntax.ps1` (los avisos
`MISSING ; after '}' forEach` son falsos positivos del verificador, presentes en
todo el proyecto). **PENDIENTE de validar en partida.**

### Contexto

Tras arreglar los submenús de escuadra vacíos (sesión de hoy, prefijo doble de
publicación `FTCS_MENU_<id>_Var` + pre-construcción de nietos), el usuario pidió
extender las órdenes de movimiento de escuadra para que funcionen también FUERA
de formación, y añadir la orden de ADVANCE que faltaba.

### Qué se aplicó

1. **ADVANCE (25m)** — orden nueva, simétrica a FALL_BACK (que usa +180°;
   ADVANCE usa +0° sobre el eje canónico del pelotón):
   - `fn_squadOrderApply.sqf`: caso `SQD_ADVANCE` (clon del patrón FALL_BACK).
   - `fn_menuDispatch.sqf`: `ADVANCE` -> `SQD_ADVANCE_%1`.
   - `fn_applyCommandToTarget.sqf`: casos `SQD_ADVANCE_1..4` + probe
     `ADVANCE_` (colocado DESPUÉS de los probes ADVANCE_DEFEND/DETACH/KEEP,
     que son subcadenas y lo absorberían).
   - `fn_menuCatalog.sqf`: fila nueva 6 en `SquadOrders_Template` (gate
     `gate_always`; 25m fijo, decisión del usuario).
2. **Dispatcher contextual completo** (`fn_mvSquadMoveOrder.sqf`): caso nuevo
   para `HOLD_POSITION` / `MOVING_TO_OBJECTIVE` / `FREE_MOVE` ->
   `mvSquadAdvanceToPoint`. Antes una escuadra anclada rechazaba toda orden de
   movimiento (rama FREE_MOVE inalcanzable: nadie escribe ese valor).
   NO se creó ningún estado nuevo: `HOLD_POSITION` reutilizado (ENUM-REGISTRY).
3. **Hold dirigido** (`fn_squadOrderApply.sqf`, `SQD_DEFEND`): con target
   marcado, bound corto por el dispatcher y anclaje en `HOLD_POSITION` (si la
   escuadra no quedó en cadena de formación); sin target, freeze en el sitio
   (comportamiento legacy). Postura defensiva en ambos.
4. **Gates honestos** (`fn_menuGate.sqf` + catálogo): los bounds de distancia
   fija se grisan con "in column march - leave it first" en
   `FOLLOWING_ROAD/TRAIL` (nuevo `gate_sqd_bound`; `gate_flank_L/R` ampliados).
5. **Inconsistencia 15m/25m corregida**: la fila Fall Back decía 15m y el
   backend aplicaba 25m. Etiqueta y comentarios alineados a 25m (decisión del
   usuario: 25m para todos los bounds).
6. **Sincronía documental**: comentario `movingMode` de `fn_registryInit`
   actualizado al censo completo de `FTCS_Data_Structure_Reference.md` (le
   faltaban 5 valores); `FTCS_Menu_Structure_Reference` con las 12 filas del
   submenú de escuadra.

### Contratos nuevos que NO se pueden romper

- `fn_mvSquadMoveOrder` acepta `HOLD_POSITION`/`MOVING_TO_OBJECTIVE`: cualquier
  estado futuro de marcha debe decidir SI acepta re-órdenes o se niega con
  mensaje - nunca quedarse en el `default` silencioso.
- `HOLD_POSITION` = "anclado al mundo, solo una orden nueva o REJOIN explícito
  lo mueve". Los follow loops ya lo tratan así por no casar FOLLOWING_*.
- Submenú Squad Orders: 12 filas = LÍMITE del motor. La fila siguiente exige
  submenú propio o retirar una fila.

### Pendiente

- Validar en partida: (a) ADVANCE en formación y desprendida; (b) DEFEND con y
  sin target (holding con facing); (c) gates grises en columna road/trail;
  (d) que REJOIN explícito levanta un HOLD_POSITION.
- Decidir el destino de `FREE_MOVE` (fantasma sin escritor): reservarlo como
  `CONVOY` o eliminar la rama.
- Quitar la traza temporal `[FTCS][MENU][PREBUILD]` de `fn_menuOpen` (sesión
  anterior) cuando se cierren las validaciones de menús.
- Mejora futura: distancias escalables (5/10/15/25) unificando los bounds
  legacy de Fase 3 (`PUSH_5M...` con `doMove` crudo) sobre `fn_mvSquadMoveOrder`.

---

## SESIÓN 2026-11-21 (vie) — CERRADA — Paridad HQ 9/4/10 en los tres modos + fuente única + ausencia explícita

**Estado:** aplicado en disco. **VALIDADO EN PARTIDA por el usuario:** los tres
modos (cross-country, trail y road) colocan correctamente los teams del HQ del
pelotón en los slots 9/4/10 y hacen seguimiento. Pendiente de validar SOLO el
caso de scouts desprendidos (ver Pendiente).

### Problema inicial y diagnóstico (con correcciones de rumbo)

Road no colocaba el HQ del pelotón en los slots doctrinales 9/4/10; cross-country
y trail sí. El diagnóstico avanzó en tres pasos, documentados para que no se
repita el error:

1. **Primera hipótesis (INCORRECTA):** "el mapa de slots vivo sobrescribía la
   pasada HQ". Motivó reordenar pasadas y añadir auto-reparación en road.
2. **Segunda hipótesis (INCORRECTA):** "los roles nunca se sembraban". Se
descartó comparando ejecuciones: trail SÍ colocaba el HQ (via fallback al
`allocationSlot`), luego el dato existía en parte.
3. **Causa raíz REAL (confirmada por RPT de la ejecución de las 13:04):** los
   `roleKey` del registro son NOMBRES DE VARIABLE DEL EDITOR
   ("PLT_1_RADIO_OPERATOR", "PLT_1_SERGEANT"...), NO tokens doctrinales. El
   matching de `hqElementRole` en `fn_registryInit` buscaba "PLATOON_LEADER"/
   "PLATOON_SERGEANT"/"PLATOON_GUIDE" dentro de esos strings y NUNCA casaba →
   `hqElementRole=""` / `hqFormationSlot=-1` para los 3 teams HQ.
   Cross-country y trail sobrevivían por sus vías secundarias
   (mapa `formationSlots` / `allocationSlot`); road era la única que dependía
   solo del campo canónico → los HQ quedaban sin slot y sin seguimiento.
   Lección de método: NO mezclar ejecuciones de sesiones distintas en el RPT
   (el código entre sesiones cambia) y contrastar SIEMPRE con la última.

### Qué quedó aplicado (estado FINAL del código)

1. **Campo canónico `hqFormationSlot`** (9/4/10/-1) en
   `FTCS_Groups_Registry_Table`. Escritor único: `fn_registryInit`, con DOS
   fuentes en cascada: PRIMARIA el slot doctrinal del team (`formationSlots`:
   `SQD_X_0_TEAM_1→9 / _TEAM_2→4 / _TEAM_3→10`, determinista, no depende de quién
   elige el motor como líder del grupo); SECUNDARIA el matching de rol sobre
   `roleKey` (para composiciones sin bindings de slots HQ). Documentado en
   `FTCS_Data_Structure_Reference.md`.
2. **Helper compartido `FTCS_fnc_columnSlotOrder`** (nuevo fichero
   `Functions/Formations/fn_columnSlotOrder.sqf`, registrado en CfgFunctions):
   la lista de orden de columna `[9,0,4,1,2,3,10,5]` ya no está duplicada
   (resuelve **PENDING-5**). Road y trail la consumen.
3. **Fuente única + ausencia explícita en los TRES pipelines** (refactor de
   coherencia a petición del usuario):
   - NO se creó `formationStatus`: se REUTILIZA `teamAttachment` (Directriz
     ENUM-REGISTRY punto 4). CONTRATO: cualquier valor distinto de `SQUAD_BOUND`
     = FUERA DE FORMACIÓN, en los tres modos. El grupo ausente NO ocupa asiento,
     NINGÚN fallback lo resucita, y el hueco queda vacío (la columna compacta
     por huella). "Quitar al Guide" = escribir ese campo.
   - **Trail** (`fn_trailColumnSet`): retirado el fallback rol/allocationSlot
     mezclado; filtro de ausencia (`continue` si no SQUAD_BOUND); slot solo
     desde el registro (HQ → `hqFormationSlot`, resto → `allocationSlot`).
   - **Cross-country** (`fn_formationsApplyPlatoonOrder`): eliminada la segunda
     pasada del mapa doctrinal `formationSlots` (podía sobrescribir el registro);
     filtro de ausencia al construir los buckets de HQ y de escuadras.
   - **Road** (`fn_applyCommandToTarget` + `fn_formationsRoadColumnSet`): filtro
     de ausencia en buckets, pasada HQ y auto-reparación (que queda como defensa
     en profundidad, no como fuente).
   - Invariante nuevo en Lesson 40: nunca reinsertar un grupo no-SQUAD_BOUND y
     nunca correr una segunda pasada de asignación tras la pasada del registro.
4. **Docs sincronizados:** `FTCS_Data_Structure_Reference.md` (`hqFormationSlot`
   con fuentes en cascada; `teamAttachment` con el contrato de ausencia),
   `FTCS_Programming_Lessons.md` (Lesson 40 completa, con invariantes para IA),
   `description.ext` (nueva clase `columnSlotOrder` en CfgFunctions).

### ⚠️ COMPORTAMIENTO VIGENTE (dejar asentado): scouts desprendidos requieren REJOIN explícito

Con el refactor de fuente única, el comportamiento actual —así decidido y así
queda— es:

- Un scout desprendido (Scout Screen, `teamAttachment = DETACHED_FREE`)
  **NO vuelve automáticamente** a su slot doctrinal al ordenar una nueva
  formación/columna (cross-country, trail o road). Antes la doctrina lo
  "resucitaba" en cada orden; ahora NO.
- La reincorporación es SOLO por la orden explícita **SCOUT REJOIN**
  (`PLT_SCOUT_REJOIN_ALL` / rejoin por squad), que restaura
  `teamAttachment = SQUAD_BOUND`, limpia `allocationSlot` y re-ancla al grupo.
- Mientras el scout esté fuera, su slot queda VACÍO en la formación/columna y
  la columna compacta por huella de los presentes.
- **NO se ha validado aún en partida este caso** (el usuario no ha corrido las
  pruebas de desprender scouts + rejoin). Si algo falla con scouts fuera/ dentro,
  revisar AQUÍ primero: es un cambio de comportamiento deliberado, no un bug
  nuevo. Contrato completo en Lesson 40 y en `FTCS_Data_Structure_Reference.md`
  (campo `teamAttachment`).

### Pendiente (para la próxima sesión)

- Validar en partida el caso de scouts desprendidos: (a) desprender scout y
  ordenar trail/road/cross-country → el scout NO debe aparecer en la cadena y
  su hueco queda vacío; (b) ejecutar REJOIN → debe volver a su asiento
  doctrinal; (c) comprobar que HALT/REJOIN con columna formada sigue colocando
  al HQ en 9/4/10.
- Recordar: cualquier cambio futuro en `description.ext` exige recarga completa
  vía 3DEN (Restart in-game NO recompila CfgFunctions).

---

## SESIÓN 2026-11-20 (ter) — Fila 4 (Follow Mode): modo por defecto, gate y función de menú no cargada

**Estado:** aplicado en disco; pendiente de validar en partida.

### Diagnóstico

1. El menú no cambiaba la etiqueta al ordenar una formación. La construcción de la fila
   (`fn_menuBuild`, `dynamic = "followmode"`) es correcta: muestra siempre el modo CONTRARIO.
   El fallo silencioso está antes: si la función `FTCS_fnc_menuGate`/`fn_menuBuild` no está
   compilada en la sesión (CfgFunctions no recompilado), el bloque de la fila aborta SIN
   error y la fila conserva su etiqueta ESTÁTICA del catálogo ("ABSOLUTE") y `enabled=1`.
   Resultado observable: "sigue diciendo lo mismo y al clicar no pasa nada".
2. El modo semilla era `REL`, no `ABS`.
3. No existía ningún escrito del modo al ordenar una formación.

### Qué se tocó

1. **`fn_initMenus`**: compila los ficheros del módulo Menu al arrancar
   (catálogo, gate, getState, build, open, dispatch, reopen) y avisa con `***` si
   `FTCS_fnc_menuGate` sigue sin existir. La capa de menú deja de depender de que
   `description.ext` se haya recompilado en la sesión.
2. **`fn_menuBuild`**: si `FTCS_fnc_menuGate` no existe, lo registra con `***` en vez de
   abortar en silencio (la fila queda blanca, pero el RPT lo dice).
3. **Semilla `ABS`**: `fn_registryInit` y `fn_initMenus` siembran `followMode = ABS`
   (espejo `FTCS_Platoon_Follow_Mode = FOLLOWING_COMMANDER_ABS`).
4. **Modo de nacimiento de la formación**: bloque nuevo en `fn_applyCommandToTarget` para
   `PLT_FORM_WEDGE/VEE/LINE/ECHELON_RIGHT/ECHELON_LEFT`: la formación **nace siempre en
   `followMode = ABS`** (contrato doctrinal elegido por el usuario). Column/File no lo tocan.
5. **Fila 4**: gate propio `gate_follow_mode` (líder válido + formación ordenada;
   sin formación: gris "order a platoon formation first").
6. **`platoonFormation` con valor explícito `NONE`**: semilla cambiada de `"COLUMN"` a
   `"NONE"` en los 3 sitios de `fn_registryInit`, y escritor nuevo en
   `fn_formationsApplyPlatoonOrder` (escribe la formación ordenada en cada grupo y en el
   grupo del líder; carretera/estela y Ground Lock no la escriben). `gate_follow_mode`
   trata `"NONE"`, `""` y `"MIXED"` como "sin formación". `fn_menuGetState` ya no re-lee el
   registro (`_pltRegState` = `_pltReg`).
7. Traza temporal `[FTCS][MENU][FOLLOW]` en `fn_menuOpen` (bajo `FTCS_Debug_Menu_Mode`).

### Pendiente

- Validar en partida: abrir menú sin formación (fila 4 gris), ordenar Vee y reabrir (fila 4
  blanca, etiqueta RELATIVE), clicar (pasa a ABS y la etiqueta vuelve a RELATIVE/ABSOLUTE
  según el registro). Revisar en el RPT `[FTCS][MENU][FOLLOW]` y `[FTCS][MENU][DISPATCH]`.
- Eliminar la traza temporal `[FTCS][MENU][FOLLOW]` de `fn_menuOpen` cuando se cierre el caso.
- Recordatorio: `platoonFormation` ya es `NONE` al arrancar, pero los consumidores que
  esperaban `"COLUMN"` por defecto deben comprobarlo (grep de `platoonFormation`).

---

## SESIÓN 2026-11-20 (bis) — Follow mode y eje de avance al registro de PELOTÓN

**Estado:** cambios aplicados en disco; pendiente de validación en partida.

### Qué se tocó

1. **Centinelas nuevos en `FTCS_Platoons_Registry[pltId]`:** `followMode` (`REL`|`ABS`),
   `followModeFacing` (rumbo congelado ABS), `advanceDirection` (eje vivo REL),
   `columnLayout` y `edgeMarginSteps` (sembrados a `""` / `0`). Semilla en
   `fn_registryInit` desde los globals legacy, sin pérdida de estado al arrancar.
2. **Escritor único** del modo: `PLT_MODE_RELATIVE` / `PLT_MODE_ABSOLUTE` en
   `fn_applyCommandToTarget`. El resto de escritores del eje (captura de posiciones,
   orden de formación, nacimiento de columna de carretera, REJOIN-KEEP, bucle de
   seguimiento) escriben `advanceDirection` / `followModeFacing` vía
   `FTCS_fnc_registrySetPlatoon`.
3. **Lectores migrados al registro:** `fn_platoonAdvanceAxis`, `fn_formationsGroupDoFollowCommander`,
   `fn_formationsLiveSlotsDebugWorker`, `fn_platoonHaltRejoin`, `fn_formationsApplyPlatoonOrder`,
   `fn_formationsCurrentPositionSet`, `fn_formationsGroupFollowRoad`, las 4 rutas de
   scouts del dispatcher, y el menú (`fn_menuGetState` + toggle de `fn_menuDispatch`).
4. **Restos del menú retirado eliminados** de los modos REL/ABS: ya no hay
   `showCommandingMenu "#USER:FTCS_MENU_PlatoonFormations_P1"` ni mutaciones directas
   de ese array (podían pisar la reapertura del menú nuevo).
5. **Globals legacy** (`FTCS_Platoon_Follow_Mode`, `FTCS_Platoon_Fixed_Abs_Dir`,
   `FTCS_Platoon_Advance_Direction`, `FTCS_Last_Commander_Dir`) quedan como espejos
   de solo escritura para el pipeline de despliegue. Documentado en
   `FTCS_Data_Structure_Reference.md` (árbol + tabla 1-bis) y Lección 39.

### Pendiente (acordado con el usuario)

- `columnLayout` / `edgeMarginSteps` ya existen en el registro, pero **los gates de
  menú siguen leyendo las anclas**: el paso siguiente (cuando el usuario lo pida) es
  mover `fn_menuGetState` y `gate_layout_*` / `gate_edge_*` a estos campos.
- `convoyMode` (embarcado / vehículos): NO se sembró (sin backend de transporte).

---

## SESIÓN 2026-11-20 — Bug trail resuelto + gates al registro + política de centinelas de menú

**Estado:** sesión cerrada con 4 fijaciones aplicadas y VERIFICADAS en disco (pendiente
solo la validación en partida del fix 4).

### Qué se tocó

1. **BUG PRINCIPAL RESUELTO** — el error `Undefined variable: _parsedsquads/_pltdata`
   del RPT del día 20 (17:41) tenía la causa raíz en `fn_applyCommandToTarget.sqf`,
   caso `PLT_TRAIL_COLUMN` línea 770: write-back `_platoonsMap set [_pltKey, _pltData]`
   con `_pltData` SIN DECLARAR (el caso ROAD sí la declara, línea 502). Envenenaba
   `FTCS_Company_Data > platoons > PLT_1` y reventaba al abrir cualquier menú.
   **Fix:** declarar `_pltData` igual que ROAD (confirmado por el usuario: "solucionado").

2. **Gates UNKNOWN eliminados** — `UNKNOWN GATE ''` (filas de navegación sin gate:
   ahora el build las deja enabled sin llamar al resolutor), `gate_scout` y
   `gate_squads` (añadidos como casos reales en fn_menuGate: al menos una escuadra
   con efectivos).

3. **Acción duplicada en la rueda eliminada** — borrado el bloque legacy
   `[Platoon Orders] Command Net (Radio / Voice)` en fn_initUnitInteractions.sqf
   (más sus 2 acciones SUSPENDED asociadas). Solo queda `[FTCS] Command Menu (Wheel)`
   de fn_initMenus. Cabecera del fichero actualizada (Regla 6).

4. **Compact en trail arreglado EN SERIO** — la fila 5 seguía gris con trail activo
   porque `gate_compact` decidía contra las ANCLAS (geometría que sobrevive al cambio
   de modo y que muta el queue-sync cada tick). Ahora decide contra
   `FTCS_Platoons_Registry[plt]["movementTechnique"]`: ROAD_COLUMN o TRAIL_COLUMN →
   blanca; CROSS_COUNTRY → gris. Igual criterio para gate_edge_push/pull (filas 6/7/8:
   solo ROAD_COLUMN). Pendiente de validar en partida.

### Política nueva registrada (mandato del usuario)

**Punto 0, Regla 20**: los menús deciden su estado SOLO contra centinelas (campos de
registro o flags catalogados); PROHIBIDO introspeccionar estado interno de funciones.
Catálogo completo en `FTCS_Data_Structure_Reference.md` sección 1-bis; lección técnica
en `FTCS_Programming_Lessons.md` Lesson 38.

### Pendiente

- Validar en partida el fix 4 (trail → fila 5 blanca; road → 5/6/7/8 blancas).
- Revisar el gate `gate_layout_*` (fn_menuGate líneas 160-170): todavía lee layouts de
  anclas para el matiz "already active". Candidato a migrar al mismo criterio registro
  en la próxima sesión.
- `FTCS_Menu_Structure_Reference` (referenciado en Punto 0 Regla 13) NO existe en el
  proyecto: decidir si se crea o se retira la regla.

### Cómo probarlo

Salir a Eden y re-entrar (no cambia CfgFunctions, pero los ficheros se compilan al
cargar la misión). Ordenar Trail → menú March Column: fila 5 blanca, 6/7/8 grises.
Compactar → fila 5 se re-grisa hasta re-emitir trail. Ordenar Road → 5/6/7/8 blancas.

---

## SESIÓN 2026-11-17 (CIERRE) — Rediseño de menús entregado; ERROR `_parsedSquads` SIN RESOLVER

**Estado:** el módulo `Menu` está implementado y ARRANCA, pero **el error
`Undefined variable: _parsedSquads / _pltData` SIGUE ABIERTO tras un día entero de
diagnóstico.** No hay solución aplicada.

### 1. Qué SÍ está hecho y funciona

- Módulo `Menu` con 8 ficheros: `menuCatalog` (datos), `menuGetState`, `menuGate`,
  `menuBuild`, `menuOpen`, `menuDispatch`, `menuReopen`, `initMenus`.
- Podados 17 menús sin backend y `SquadSelect_Common` (nombres hardcodeados).
- Borrado `fn_openSubordinateMenu.sqf` (405 líneas) y todas sus llamadas.
- `description.ext`: módulo `Menu` registrado, `openSubordinateMenu` dado de baja,
  **`class trailTrimToArc` restaurada** (se había perdido al reescribir el fichero).
- `fn_applyDoctrine`: `find "mortar"` → dato de doctrina `"unifiedSquads"` (+3 doctrinas).
- `fn_applyCommandToTarget`: `ADVANCE_DEFEND` antes de `ADVANCE_DETACH_`; `default`
  ya no miente (`*** UNHANDLED COMMAND`).
- `init.sqf`: eliminado el `addAction` viejo del líder.
- **Verificado en el RPT:** `[FTCS][MENU] initialized (mode=DEBUG)`, menú abierto con
  11 filas, órdenes despachadas (`SET_PHASE_2`, `PLT_TRAIL_COLUMN`), 5 escuadras
  detectadas por el registro. `fn_openSubordinateMenu.sqf not found`: desaparecido.

### 2. El error ABIERTO (lo que hay que resolver en la próxima sesión)

```
Error in expression <...isEqualType createHashMap)) then { _pltData = ...
Error Undefined variable in expression: _pltdata
Error Undefined variable in expression: _parsedsquads
File ...\Functions\Menu\fn_menuGetState.sqf
```

**Datos recogidos con `[FTCS][DIAG]` (los únicos hechos firmes):**

```
21:42:48  DIAG parsedSquads keys=["SQD_1_2","SQD_1_4",...]  name=1st Rifle Squad
21:42:55  DIAG parsedSquads keys=array                        name=any
```

- **`keys=array`**: en esa llamada `_parsedSquads` **no es un HashMap**.
- **`name=any`**: `getOrDefault` devuelve el valor por defecto.
- Correlación: falla **siempre tras ordenar `PLT_TRAIL_COLUMN`**, y la primera vez
  que se ordena trail funciona. Reiniciar la misión lo resetea.
- Las 10 apariciones del error son **siempre en la misma línea**
  (`if (!(_pltData isEqualType createHashMap))`).
- `line 770` de `fn_applyCommandToTarget` **NUNCA** dio error: descartado.

**Hipótesis DESCARTADAS (no volver a ellas):**

| Hipótesis | Por qué se descartó |
|---|---|
| Enlaces/junctions roto | Junction y hardlink verificados; hash idéntico |
| `description.ext` desincronizado | Sincronizado y verificado en las 3 misiones |
| Fichero recompilado en 3DEN | El error sale con el hash correcto en disco |
| `private` re-declarado en bucles | Corregido; el error persiste |
| Reentrada por `MouseButtonUp` | `[REOPEN] buttonUp` = 0 apariciones en el RPT |
| `params` heredando del hilo | Cambiado a `_this` + validación; **el usuario pidió revertir** |
| `_pltData` en la línea 770 | Nunca aparece ese error en el log |

### 3. Lo único que falta por probar

**Una línea de diagnóstico que muestre qué llega en la llamada que falla:**

```sqf
// Al principio de fn_menuGetState
diag_log format ["[FTCS][DIAG] _this=%1 type=%2 | _pltId=%3 type=%4",
    _this, typeName _this, _pltId, typeName _pltId];
```

**No se ha aplicado.** Es el siguiente paso.

### 4. Documentación borrada hoy

- **Lecciones 34, 38, 39** (eliminadas antes, todas con diagnóstico erróneo).
- **Lecciones 26 y 28** + sus filas del índice: describían este mismo error con la
  causa equivocada (`global como receptor`, `private` en `for` + reentrancia).
- Se conservan 35, 36, 37 (arquitectura del módulo, hardlinks, `description.ext`).

### 5. Aviso de compilación

> ⚠️ **Módulo `Menu` (8 funciones) en `CfgFunctions` y baja de
> `openSubordinateMenu` + `class trailTrimToArc` restaurada.**
> Imprescindible **salir a 3DEN y volver a entrar**.

---

**Estado:** implementado en disco. **NO probado en partida todavía.**

### 1. Qué se hizo

Se sustituyó la UI de menús (25 arrays hechos a mano + `fn_openSubordinateMenu` de
405 líneas) por un módulo de 8 funciones pequeñas con responsabilidad única:

```
fn_menuCatalog   DATOS: menús, filas, tokens, gates, marca de reapertura
fn_menuGetState  UNA pasada al registro -> snapshot de estado del pelotón
fn_menuGate      [gate, estado, escuadra] -> [enabled, motivo]
fn_menuBuild     catálogo + estado -> filas (labels, %1, filas dinámicas, hub)
fn_menuOpen      snapshot -> build -> publica copia -> showCommandingMenu
fn_menuDispatch  "FAMILIA:CODIGO[:ARG]" -> código del router existente
fn_menuReopen    reapertura de un disparo por MouseButtonUp
fn_initMenus     compila el catálogo una vez + addAction única del jugador
```

### 2. Decisiones cerradas (todas del programador)

- Números `N.` en todos los labels (el número es la tecla).
- Grises SÍ, pero solo para comandos implementados; cada gris muestra su motivo.
- Escuadra sin **líder vivo y no incapacitado** -> fila gris con el estado.
- Escuadras desde el registro; la que no existe no se pinta.
- Hub `Squad & Scout Directives` conservado (Scouts en fila 1, escuadras detrás).
- Scouts solo a nivel de pelotón (no dentro del menú de escuadra).
- Nombres SIEMPRE de la doctrina; cero nombres en el código.
- `FTCS_Debug_Menu_Mode` como tercer centinela, en `fn_registryInit`, inmutable en partida.
- Log completo en modo DEBUG, sin filas de diagnóstico en el menú.
- Reapertura por `MouseButtonUp` en navegación y estado.

### 3. Excepciones aprobadas (fuera de menús)

- `fn_applyCommandToTarget`: reordenado `ADVANCE_DEFEND` antes de `ADVANCE_DETACH_`
  (el segundo `case` nunca se alcanzaba) y `default` que ya no miente: loguea
  `*** UNHANDLED COMMAND`.
- `fn_applyDoctrine`: `find "mortar"` sustituido por el dato de doctrina
  `"unifiedSquads"` (Regla 18: el nombre no decide estructura).
- `Doctrines/Data/*.sqf` (3): alta de `"unifiedSquads"`.

### 4. Retirado

- `Functions/Interactions/fn_openSubordinateMenu.sqf` (borrado).
- 17 menús sin backend y los `FTCS_MENU_SquadSelect_Common` hardcodeados.
- `fn_commandMenusRefresh` (ya no existía en disco).

### 5. NO verificado

- No se ha ejecutado Arma: **falta la prueba en partida**.
- Sin probar: reapertura por MouseButtonUp, grises contra estado real,
  reordenación de `ADVANCE_DEFEND`, `unifiedSquads` en las 3 doctrinas.

### 6. Aviso de compilación

> ⚠️ **MÓDULO NUEVO EN `CfgFunctions`: `Menu`** (8 funciones) y baja de
> `openSubordinateMenu`. Es imprescindible **salir de la misión → editor 3DEN →
> volver a entrar**. Un *Restart* in-game no recompila `description.ext`.

---

**Estado:** la **columna de trail funciona perfectamente y es muy robusta tal y como
está implementada ahora** (valoración del programador en partida). Arranca en cascada,
todos los grupos entran, nadie corta camino, el TRIM no estrangula la traza y el último
grupo ya no se queda fuera. **Lo único pendiente es probar el COMPACT de trail.**

### 1. Cómo funciona la columna hoy (leer esto primero)

```
fn_trailColumnSet            reparte trailOffsetDist = (n-1)*3 + 8 por grupo
                             orden de la columna     = [9,0,4,1,2,3,10,5]  (RTO primero)
                             siembra el ancla: trailMinSeatArc/-1, trailMaxOffset,
                             trimCushion/150, trailLaneTargetIdx/-1
fn_trailAdvanceAnchor        hilo del recorder (0.25 s):
                             0) fn_trailTrimToArc ANTES de grabar
                             1) graba 1 punto / 2 m si fn_navIsValidGround (dz <= 0.5)
                             2) convergencia al parar (headDist = longitud real)
fn_trailTrimToArc            ÚNICO escritor del TRIM. Lee el registro él mismo y nunca
                             recorta dentro de la profundidad de la columna; lote de 20
                             puntos, colchón 150 m, mínimo 3 puntos. Desplaza headDist y
                             los arcos publicados, y renumera los índices persistidos.
fn_formationsTrailQueueSync  publica por grupo trailQueueIndex / trailQueueHasSeat /
                             trailQueueTipIdx y en el ancla trailMinSeatArc, trailTailArc,
                             trailMaxOffset. seat = trailIndexAtArc(headDist - offset),
                             encadenado ORDEN + SEPARACIÓN; si el archivo está comprimido,
                             mínima ORDEN (1 índice) antes que HOLDS.
fn_formationsGroupFollowTrail  un hilo por grupo (0.35 s). Camina PUNTO A PUNTO con
                             trailLaneTargetIdx (look-ahead 3), aplica
                             trailShoulderOffset (doble carril), timeout = salta UN índice.
fn_groupAwakenForMarch       ÚNICO sitio que emite enableAI/disableAI (Regla 15)
```

**Invariantes que NO se pueden romper:**

1. `trailPath` sólo lo escribe `fn_trailAdvanceAnchor`, y sólo con puntos que pasan
   `fn_navIsValidGround` (dz ≤ 0.5 m). El congelamiento en el puente ES la barrera.
2. Todo índice persistido en el registro debe renumerarse cuando el TRIM recorta
   (hoy: `trailCursorIdx`, `trailLaneTargetIdx`). Si se añade otro campo de índice,
   **hay que añadirlo a esa lista**.
3. La cola garantiza ORDEN y SEPARACIÓN; nunca recalcula el espaciado doctrinal. La
   separación **cede ante el orden** cuando el archivo está comprimido contra la punta.
4. Ningún límite de memoria puede depender de un valor que otro hilo publique DESPUÉS
   de él (Lección 32).
5. El grupo siempre camina puntos reales de la traza, en orden: nunca se le manda al
   asiento de golpe (Lección 31).

### 2. Lo verificado en partida

| Comprobación | Resultado |
|---|---|
| Arranque en cascada | ✅ todos los grupos arrancan, mucho más rápido que antes |
| Orden de la columna | ✅ RTO primero (`off=1`), Guide último |
| Separación doctrinal | ✅ asientos distintos y escalonados |
| Sin cortar camino | ✅ todos siguen la traza del líder |
| Último grupo | ✅ entra en la columna (orden mínima si hace falta) |
| Cruce de puente | ✅ verificado en sesiones anteriores |
| Menú de órdenes | ✅ se abre; Compact se habilita sin reabrir |

### 3. Problemas encontrados hoy y su causa raíz (todas cerradas)

| Problema | Causa | Lección |
|---|---|---|
| Menú no se abría (`_pltdatad` línea 281) | global `FTCS_Company_Data` usado como receptor de `getOrDefault` | 26 |
| El mismo error se repetía en partida | fichero sin recompilar + Arma retenía el fichero abierto | 26 |
| Error de variables de menú en cascada | `private` dentro de `for` + reentrancia → se extrajo `fn_commandMenusRefresh` | 28 |
| Compact trail: dos últimos sin compactar | participantes filtrados solo por `trailOffsetDist > 0` (fantasmas de otra marcha) | 29 |
| Últimos grupos tardaban / no arrancaban | el TRIM se comía la traza bajo su profundidad | 30, 32 |
| Grupos cortaban camino | el timeout saltaba al asiento en vez de un índice | 31 |
| Último grupo fuera de la columna | `frontSeat - gapIdx` negativo → HOLDS | 33 |

### 4. Ficheros tocados en la sesión

| Fichero | Qué se hizo |
|---|---|
| `Functions/UI/fn_commandMenusRefresh.sqf` | **NUEVA.** Único dueño del estado de los menús; guard de reentrancia. `description.ext > UI` |
| `Functions/Interactions/fn_openSubordinateMenu.sqf` | Adelgazado: refresca y muestra, ya no recalcula flags |
| `Functions/Interactions/fn_applyCommandToTarget.sqf` | Llama al refresco al final de cada cambio de marcha |
| `Functions/Roads/fn_trailTrimToArc.sqf` | **NUEVA.** Único escritor del TRIM, con guard de profundidad propio |
| `Functions/Roads/fn_trailAdvanceAnchor.sqf` | TRIM delegado (sección 0) |
| `Functions/Movement/fn_formationsTrailQueueSync.sqf` | Publica `trailMinSeatArc`, `trailTailArc`, `trailMaxOffset`; orden mínima si el archivo está comprimido |
| `Functions/Formations/fn_formationsTrailCompactColumn.sqf` | Filtro de participantes = el de la cola; arco propio por miembro; footprint nominal |
| `Functions/Formations/fn_formationsGroupFollowTrail.sqf` | Timeout de un índice; fallback al índice 0 si no hay asiento |
| `Functions/Formations/fn_trailColumnSet.sqf` | Siembra de trim (`trailMinSeatArc`, `trailMaxOffset`, `trimCushion` 150) |
| `description.ext`, `tools/verify_syntax.ps1` | Registro de las dos funciones nuevas |

Documentación al día: `FTCS_Data_Structure_Reference.md` (§3, campos nuevos del ancla),
`FTCS_Programming_Lessons.md` (Lecciones 24-33), `FTCS_Menu_Structure_Reference`
(propiedad del estado de los menús).

### 4-bis. Episodio de la tarde: regresión del refresco de menús (CERRADA por reversión)

Entre las **19:00 y las 19:30** aparecieron errores `Undefined variable` en
`fn_commandMenusRefresh` que no existían a las 15:02. **Los introduje yo** con ediciones
sucesivas del guard y del punto de llamada; el código de las 15:02 (commit `1896911`
"Trail mode prefecta") funcionaba y siguió funcionando hasta que se tocó.

**Cerrado revirtiendo el fichero a `1896911`**, byte a byte, y el dispatcher a `call`.
Fuera todo lo añadido en esa franja: guard por `FTCS_Menu_RefreshTick`, las locales
`_menu*`, `spawn` y `_registryRef`.

**Dos diagnósticos descartados que deben olvidarse** (no se recogen en las lecciones
porque era falso): “global como receptor de `select`/`forEach`” y “scope de `call`”.
El código que funcionaba ya hacía AMBAS cosas.

> **Regla de trabajo para la próxima sesión:** ante un informe de regresión, comparar
> con el ÚLTIMO COMMIT CONOCIDO BUENO antes de diagnosticar. Había commits disponibles
y no se usaron hasta mucho después.

### 5. Pendiente — lo único que queda

1. **Probar el COMPACT de trail con la columna ya robusta.** Qué comprobar:
   - Las parejas marchan **a la par** (±0.75 m del eje) y el **último** equipo también.
   - El log `[FTCS][TRAIL][COMPACT] plt N: X participants -> Y pairs, unpaired=Z`
     cuadra con la columna real (`unpaired` 0 o 1).
   - Giro cerrado, parada/arranque (dispara el TRIM) y puente **con la columna
     compactada**.
   - Descompactar re-ordenando Leader Trail Column.

### 6. Deuda técnica conocida (no bloquea)

1. `trailSlotIndex` sigue sin escritor pero el follower lo **prefiere**: reservado y
   documentado, no escribir sin revisar el consumidor.
2. Fusionar `fn_formationsRoadCompactColumn` y `fn_formationsTrailCompactColumn` en un
   helper común con dos samplers.
3. Compact de carretera: pasar del footprint medido al nominal (el de trail ya lo usa).
4. **PENDING-5**: `_slotOrder = [9,0,4,1,2,3,10,5]` duplicado → extraer a función.
5. **PENDING-6 (prioridad)**: auditar los globals usados como receptor (`getOrDefault` /
   `forEach` / `select`) en TODO el proyecto. Ya ha mordido tres veces (Lecciones 26 y
   35). Un grep inicial encontró ~72 coincidencias; solo rompen en posición de
   receptor, pero hay que revisarlas una a una.
6. Grupo sin líder vivo / líder inconsciente: no comprobado; el watchdog cubre sólo
   líder VIVO.

---

## SESIÓN 2026-11-15 (CIERRE) — Columna TRAIL: estado final, verificado y pendientes

**Estado:** la columna de estela **funciona**: arranca en cascada, respeta el orden
(RTO primero), mantiene la separación doctrinal y **cruza el puente** liberando a los
grupos uno tras otro. Queda **un bug conocido** (un grupo puede perder su sitio si su
líder muere) y varios pendientes. Última prueba: RPT `Arma3_x64_2026-11-15_17-04-23.rpt`,
recorrido largo con paradas, puente y bajas.

### 1. Cómo está montado ahora (leer esto primero)

```
fn_trailColumnSet          reparte trailOffsetDist  = (n-1)*3 + 8   por grupo
                           orden de la columna      = [9,0,4,1,2,3,10,5]  (RTO primero)
fn_trailAdvanceAnchor      graba la traza del líder (1 punto / 2 m, se congela si el
                           líder está elevado = puente); delega el TRIM (ver la
                           entrada de cierre 2026-11-16, el modelo cambió)
fn_formationsTrailQueueSync publica por grupo: trailQueueIndex (su asiento),
                           trailQueueHasSeat, trailQueueTipIdx
                           seat = trailIndexAtArc(trail, headDist - offset)
                           acotado por el grupo de delante (orden + separación)
fn_formationsGroupFollowTrail  camina PUNTO A PUNTO: guarda trailLaneTargetIdx, va
                           a un punto 3 índices por delante, y solo renueva cuando
                           llega (2.5 m). HOLD si la cola no le da asiento.
fn_groupAwakenForMarch     ÚNICO sitio que emite enableAI/disableAI (Regla 15)
```

**Invariantes que NO se pueden romper:**
1. `trailPath` sólo lo escribe `fn_trailAdvanceAnchor`, y sólo con puntos que pasan
   `fn_navIsValidGround` (dz ≤ 0.5 m). El congelamiento en el puente ES la barrera.
2. Todo índice persistido en el registro debe renumerarse cuando el TRIM recorta
   (hoy: `trailCursorIdx`, `trailLaneTargetIdx`). Si se añade otro campo de índice,
   **hay que añadirlo a esa lista**.
3. La cola garantiza ORDEN y SEPARACIÓN; nunca recalcula el espaciado doctrinal.
4. `_targetIdx` se acota con `(x min _maxIdx) max 0` antes de indexar `trailPath`.

### 2. Lo verificado en el RPT final

| Comprobación | Resultado |
|---|---|
| Cascada de arranque | ✅ cada grupo arranca al alcanzar su profundidad |
| Orden de la columna | ✅ RTO primero (`off=1`), Guide último |
| Separación doctrinal | ✅ asientos distintos y escalonados (115, 112, 105, 101, 92, 88, 82, 75...) |
| Cruce de puente | ✅ esperan en la orilla y pasan en orden; la columna se recompleta |
| Movimiento fluido | ✅ sin tirones de 2 m |
| Giros cerrados | ✅ el grupo sigue sin quedarse clavado |
| Sin errores de código en el flujo | ✅ (sólo el error de menú, ver §5) |

### 3. BUG CONOCIDO — un grupo puede perder su posición (ENTRADA HISTÓRICA)

> **Desactualizado el 2026-11-16:** la cola se reescribió por completo (ver la entrada
> de cierre de 2026-11-16). Se conserva como historial del diagnóstico, NO como estado
> actual del código.

**Síntoma:** al morir el líder de un grupo (cayó al agua en el puente), ese grupo se
quedó plantado y terminó con el asiento de **otro** grupo (`seat 31` cuando le
tocaba ~60). El resto de la columna funcionó y dejó el hueco libre.

**Evidencia del RPT:**

```
20:21:43  '2nd Rifle Squad - Rifle Team B'  off=86  seat=43  (cap=3)  -> HOLDS
20:21:44  '2nd Rifle Squad - Rifle Team B'  off=86  seat=0   (cap=44) -> SEAT
```

El `cap` (asiento del grupo de delante) saltó de **3 a 44** en un tick.

**Diagnóstico:** la cola construye la cadena filtrando por `movingMode ==
"FOLLOWING_TRAIL"`. Si un grupo parpadea fuera de ese modo (reorganización tras la
muerte del líder) o cambia de identidad, la cadena se reconstruye sin él y vuelve a
entrar con el `_frontIdx` de otro grupo → hereda un asiento ajeno.

**Corrección propuesta entonces (superada):** asiento monótono creciente por grupo. La
cola actual resuelve el mismo problema de otra forma: el orden es una cadena estricta
por `trailOffsetDist` y el asiento se deriva por arco en cada tick, sin memoria previa
que pueda quedar desfasada.

**Nota:** Arma reasigna el líder del grupo automáticamente al morir, y el follower usa
`_group move` / `leader _group`, así que **el grupo sí continúa**; lo que se rompe es
su ASIENTO, no su movimiento.

### 4. Errores encontrados y corregidos HOY (no repetirlos)

| # | Error | Causa | Lección |
|---|---|---|---|
| 1 | `_queueflagearly` undefined | `registryGet` devuelve `nil` y `private x = nil` no crea la variable | 16 |
| 2 | Columna invertida | el asiento se medía desde el ORIGEN, no desde el frente | 18 |
| 3 | RTO casi al final de la fila | se ordenaba por `allocationSlot`, no por la lista de marcha | 17 |
| 4 | Puntos pegados uno tras otro | la cadena forzaba `frontIdx - 1` (2 m) en vez de la distancia doctrinal | 21 |
| 5 | Tirones de 2 m | objetivo `cursor+1` con tick de 1 s | 23 |
| 6 | Todos al último punto | mazclé índice y arco; cursor realimentado | 22, 23 |
| 7 | `_entry` / `_targetPos` undefined | `select` con índice fuera de rango tras el trim | — |
| 8 | Grupos dando la vuelta tras parar | el TRIM recorta por delante y desplaza TODOS los índices; `trailLaneTargetIdx` no se renumeraba | — |

El nº 8 es el que explica el "llega, se marca atrás y vuelve" que sólo pasaba al
parar y arrancar (de un tirón el trim no se dispara).

### 5. Error de menú encontrado en el RPT — ARREGLADO el 2026-11-16

```
20:41:25  Error Undefined variable: _pltdatad / _parsedsquadsd / _sdatad
          en fn_openSubordinateMenu.sqf (líneas 271-283)
```

Se diagnosticó aquí como "cosmético"; en realidad **impedía abrir el menú** (el script
abortaba antes de `showCommandingMenu`). Cerrado en la sesión del 2026-11-16: lectura
vía `missionNamespace getVariable` + guardas de tipo, y el refresco de flags se extrajo
a `fn_commandMenusRefresh`. Ver Lecciones 26 y 28.

### 6. Comportamiento esperado que NO es un bug

- **Los grupos del fondo tardan en arrancar en el puente**: su asiento es alto (hasta
  ~115 índices = ~230 m de traza) y el líder debe grabar hasta ahí. Es la cascada.
- **El `max`/`tip` baja en el RPT durante el trim**: es el recorte funcionando. Las
  posiciones de los grupos ya se renumeran.
- **Soldados que se caen del puente**: es el pathfinding del motor en un navmesh
  estrecho con varios grupos convergiendo. No se controla desde la lógica.

### 7. Pendientes que quedaron en esta fecha — estado al 2026-11-16

| # | Pendiente | Estado hoy |
|---|---|---|
| 1 | Asiento monótono en la cola | **Superado.** La cola se reescribió (2026-11-16) |
| 2 | Guard del menú | **Hecho.** Lecciones 26 y 28 |
| 3 | Cláusulas de líder (líder muerto / inconsciente) | **Sigue abierto.** Sólo está el watchdog de líder vivo |
| 4 | Fórmula del footprint en el compact de trail | **Hecho.** Usa el modelo nominal |
| 5 | PENDING-5: `_slotOrder` duplicado | **Sigue abierto** |
| 6 | Lección 14 (modelo de arcos) marcada como histórica | **Hecho** |
| 7 | Migración arco→índice documentada | **Hecho** (Lección 22 y entrada de cierre) |

### 8. Aviso de compilación

> ⚠️ **`fn_groupAwakenForMarch` es una función NUEVA en `CfgFunctions`.**
> Es imprescindible **salir de la misión → editor 3DEN → volver a entrar**.
> Un *Restart* in-game no recompila `description.ext`.

---

## SESIÓN 2026-11-15 (mañana/tarde) — Columna TRAIL: cola de cruce (puentes), orden de marcha y despertar de la IA

> **Estado actual (2026-11-16):** cerrada. `fn_groupAwakenForMarch` está registrada y
> compilada; la columna funciona. Se conserva como historial del diseño de la cola de
> cruce.

**Estado en su fecha:** implementado. **Orden y cascada VERIFICADOS en el RPT** (15:22);
quedaba recompilar `CfgFunctions` para que existiese `FTCS_fnc_groupAwakenForMarch`.
**Foco:** seguimiento en columna de estela (TRAIL_COLUMN) y su cruce de puentes / cortes.

### 1. El modelo que se acordó (esto es lo que hay que entender primero)

Una columna de estela es un **tren**. Arma 3 no puede generar un punto de destino
fiable sobre la cubierta de un puente (la IA acaba nadando por debajo), así que el
puente se trata como un **CORTE de la traza**:

- `fn_trailAdvanceAnchor` **deja de grabar** mientras el líder está elevado
  (`fn_navIsValidGround`, dz > 0.5 m). La traza se congela en la orilla de salida y
  **se reanuda al otro lado**. Ese congelamiento es deliberado: es la barrera.
- Mientras la traza no crece, `maxIdx` no avanza → **nadie pasa el corte**.
- Cuando el líder marca puntos al otro lado, cada grupo entra en su punto **en
  cascada, de delante a atrás**, conservando su distancia doctrinal.

**La regla de medida (crítica — se implementó mal dos veces):**

```
seat(k) = maxIdx − round( trailOffsetDist(k) / recordStep )
```

Se mide **desde el FRENTE**, igual que la columna de carretera
(`fn_formationsGroupFollowRoad` → `sample(headDist − offsetDist)`).
Medir `round(offset / recordStep)` sin restar `maxIdx` da distancias **desde el
origen** de la traza y **invierte la columna entera** (Lección 18).

- `seat >= 0` → el líder ya ha andado esa profundidad → **el grupo camina a su punto**.
- `seat < 0` → todavía no → **HOLD** (el grupo espera, pero nunca se mueve al punto 0
  ni al `maxIdx`: eso es lo que apelmazaba el pelotón sobre el teniente).

### 2. Orden de la columna

El orden **no** es `allocationSlot` ascendente. Es la **misma lista explícita que la
columna de carretera**:

```sqf
_slotOrder = [9, 0, 4, 1, 2, 3, 10, 5];
//             9 = HQ Escort (el RTO) → PRIMERO detrás del teniente
//             0 → 4 → 1 → 2 → 3 → 10 (Guide) → 5 (Reserve);  scouts 6/7/8 excluidos
```

Ver Lección 17. Antes el RTO (slot 9) caía casi al final de la fila.

### 3. Ficheros tocados (todos con fecha 2026-11-15)

| Fichero | Qué cambió |
|---|---|
| `Functions/Movement/fn_formationsTrailQueueSync.sqf` | **Reescrito.** Lee la traza del ANCLA (`FTCS_Trail_Anchor_PLT_<id> > trailPath`); orden por `trailOffsetDist`; `seat = maxIdx − round(off/step)`; publica `trailQueueIndex` (−1 = HOLD), `trailQueueHasSeat`, `trailQueueTipIdx`; el encadenado respeta la distancia doctrinal y nunca deja que un coche alcance al de delante |
| `Functions/Formations/fn_formationsGroupFollowTrail.sqf` | Consume la cola (`trailQueueHasSeat` / `trailQueueIndex`); `_naturalIdx = maxIdx − round(offset/step)`; protección `isNil` en todas las lecturas del registro (Lección 16); HOLD sin `doStop`; despertar de la IA vía la función nueva |
| `Functions/Formations/fn_trailColumnSet.sqf` | Orden por `_slotOrder = [9,0,4,1,2,3,10,5]` (antes `allocationSlot` ascendente) |
| `Functions/Formations/fn_groupAwakenForMarch.sqf` | **NUEVA.** Único sitio del proyecto que emite comandos de IA de movimiento |
| `Functions/Formations/fn_formationsApplyPlatoonOrder.sqf` | Bloque inline de `enableAI` → llamada a la función nueva |
| `Functions/Formations/fn_formationsGroupFollowRoad.sqf` | Bloque inline de `enableAI` → llamada a la función nueva |
| `Functions/Interactions/fn_applyCommandToTarget.sqf` | Dos bloques inline (rama road y rama trail) → llamada a la función nueva |
| `Functions/Groups/fn_platoonSetOperationalPhase.sqf` | Tres bloques inline (fases 1/2/3) → llamada a la función nueva |
| `description.ext` | Nueva clase `groupAwakenForMarch` en `CfgFunctions > Formations` |
| `tools/verify_syntax.ps1` | Añadidos `fn_groupAwakenForMarch.sqf` y `fn_formationsTrailQueueSync.sqf` a la lista verificada |

### 4. Documentación actualizada

- `FTCS_Data_Structure_Reference.md` §3: campos `trailOffsetDist`, `trailSlotIndex`,
  `trailQueueIndex`, `trailQueueHasSeat`, `trailQueueTipIdx` (escritor + consumidor).
- `FTCS_Programming_Lessons.md`: **Lecciones 15, 16, 17, 18, 19** y **PENDING-5**.

### 5. Estado real de la verificación en partida

**✔ Verificado en el RPT de las 15:22** (`Arma3_x64_2026-11-15_12-03-50.rpt`):

- **El orden de la columna es correcto.** `HQ - 1st Platoon (Command Element)`
  aparece con `off=1`, es decir, **el RTO es el primero** de la cadena
  (Lección 17 arreglada).
- **La cascada funciona.** Todos los grupos profundos emiten
  `-> HOLDS (depth not walked yet)` con `seat` negativo al arrancar: nadie se mueve
  hasta que el líder ha andado su profundidad (Lección 18 arreglada).
- **Los errores anteriores ya no aparecen:** ni `_queueflagearly` ni `_queuespoke`
  (Lección 16 arreglada).

**✘ ÚNICO ERROR PENDIENTE — no es de lógica, es de compilación:**

```
15:22:47  Error Undefined variable in expression: ftcs_fnc_groupawakenformarch
File ...\FTCS_Dev_Mission_2.Prokhorovka\functions\Formations\fn_formationsGroupFollowTrail.sqf, line 75
```

La misión se ejecutó **sin recompilar `CfgFunctions`**. `fn_groupAwakenForMarch`
no existe en el motor porque `description.ext` no se releyó, así que las 6 llamadas
fallan y el hilo del follower muere en su primera línea (antes de publicar
movimiento). Verificado en disco: el registro en `description.ext` es correcto y no
hay clases duplicadas — **es exclusivamente falta de recompilación.**

**Consecuencia esperada tras recompilar:** el `enableAI` pasa a ejecutarse y los
grupos que hoy dicen `HOLDS` deben empezar a moverse en cascada.

**✔ Verificado en el RPT de las 17:04** (primera prueba con la función compilada):
los grupos **se mueven bien** y el RTO va delante. Ningún error de código.

**✘ SEGUNDO BUG ENCONTRADO Y CORREGIDO — la mitad trasera quedó huérfana:**

```
trail RESUMED at [3398.27,5846.52] dz=0.25
trail RECORD: LARGE STEP 108.4m at point 55 -> segment spans water/props
```

Al cruzar el puente el recorder graba **un solo punto** que abarca los 108 m del
cruce, así que `headDist` creció 108 m pero `maxIdx` creció **1** (54 → 55).
Calcular `seat = maxIdx − offset/2` supone 2 m por índice y revienta tras un salto:
todo grupo con offset > ~110 m quedaba con `seat` negativo y **esperaba para
siempre** (2nd Scout, 3rd Squad completo, Mortars, Guide).

Corregido: el asiento se resuelve **POR ARCO** con la función nueva
`FTCS_fnc_trailIndexAtArc`, igual que hace carretera (`sample(headDist − offset)`).
Nunca se divide por `recordStep`. Ver **Lección 20**.

**✘ TERCER PROBLEMA — el follower SALTABA puntos (aplicado PASO 1 + PASO 2):**

Con el arco resuelto, los asientos ya eran correctos, pero el follower seguía
mandando cada grupo **directamente a su asiento**. El motor tomaba el camino más
corto, así que la columna **no pisaba la traza**: cortaba esquinas y nunca pasaba
por los puntos grabados.

**Solución aplicada: el CARRIL (lane).** Ver **Lección 22**.

- Nuevo campo de registro `trailCursorIdx`: último índice de traza **pisado de
  verdad** por el grupo. Se siembra a `-1` en `fn_trailColumnSet`.
- El follower ya **no** manda al asiento: manda a `min(cursor + 1, seat, maxIdx)`,
  es decir **un punto por tick**. El cursor avanza sólo al llegar
  (`arriveDist = max(1.5, segLen * 0.35)`, proporcional para que un segmento de
  puente de 100 m sea alcanzable).
- Timeout de 20 s por punto inalcanzable (salta uno y loguea `***`).
- **El puente ya no necesita caso especial:** mientras la traza está cortada,
  `maxIdx` no crece, `cursor + 1` no existe y el grupo espera en la orilla. Cuando
  aparece un punto al otro lado, el grupo recibe **ese único segmento real** y el
  motor lo resuelve por el deck.

**✘ CUARTO PROBLEMA — el carril de 1 índice: tirones y adelantamientos
(corregido, ver Lección 23):**

1. **Tirones:** el objetivo era `cursor + 1` con un tick de **1 s**. Un soldado anda
   ~1,4 m en 1 s, así que nunca alcanzaba los 2 m antes del siguiente tick, y cada
   `move` reiniciaba el pathfinding → **arranca, frena, arranca, frena**.
   *Corrección:* el cursor es una POSICIÓN que avanza con un `while` sobre todos los
   puntos alcanzados; el objetivo va con **look-ahead (+3 índices)**; tick a **0,35 s**;
   y **catch-up** (si el grupo está a más de 12 m de su punto de cursor, salta al
   índice más cercano de los siguientes 60).
2. **Adelantamientos:** el techo era sólo doctrinal, así que si uno se atascaba el de
   detrás tenía su propio asiento libre y lo pasaba.
   *Corrección:* `seat(k) = min( seatDoctrinal(k), seat(k-1) )` — el de detrás nunca
   pasa del techo del de delante. Mientras la columna fluye el `min` no hace nada
   (el doctrinal es menor), así que el espaciado no se toca.

**Pendiente de verificar en juego:** fluidez (sin tirones), que nadie adelante, y el
cruce de puente completo.

**NO hecho (Paso 3, descartado por el usuario):** portar el carril a ROAD.

### 6. Cómo verificar (próxima sesión, en este orden)

1. **Salir a 3DEN y volver a entrar** — OBLIGATORIO y causa del error anterior.
   Hay una función nueva en `description.ext` y un *Restart* in-game no recompila
   `CfgFunctions`. Confirmación de que ha funcionado: en el RPT ya **no** aparece
   `Undefined variable ftcs_fnc_groupawakenformarch`.
2. Con `FTCS_Debug_Mode` activo, ordenar `PLT_TRAIL_COLUMN` y buscar en el RPT:
   - `[FTCS][MARCH] group 'X' awakened (...)` → el despertar de la IA funciona.
   - `[FTCS][TRAIL][QUEUE] 'HQ ... Command Element' off=1 seat=<maxIdx> -> SEAT`
     como **primera** línea de la cadena → el RTO va delante.
   - `... -> HOLDS (depth not walked yet)` en los grupos profundos al arrancar.
3. Cruzar un puente y comprobar que **nadie entra** hasta que el líder graba al otro
   lado, y que después entran **uno a uno, de delante a atrás**.

### 7. Pendientes abiertos que salieron de esta sesión

- **PENDING-5** (`FTCS_Programming_Lessons.md`): `_slotOrder` está **duplicado** en
  `fn_formationsRoadColumnSet` y `fn_trailColumnSet`. Extraer a
  `FTCS_fnc_columnSlotOrder` cuando se toque la columna de carretera.
- **`fn_formationsTrailCompactColumn`** reescribe `trailOffsetDist` **sin avisar a la
  cola**, y su lógica es del modelo anterior. Hay que re-derivar la cadena o impedir
  Compact durante un cruce. **No se ha tocado.**
- **Lección 14** del fichero de lecciones sigue describiendo el modelo de **arcos**
  (`trailQueueInheritArc`), que fue abandonado. Marcarla como histórica.
- Detección de puentes como sistema propio (hoy es consecuencia del congelamiento de
  la traza, no un detector explícito), y reutilización para otros cortes
  (claros de bosque, zonas de peligro).
- Columna de carretera (`fn_formationsRoadColumnSet`) y su tratamiento de puentes:
  se dejaron explícitamente para después.

### 8. Aviso de compilación

> ⚠️ **NUEVA FUNCIÓN EN `CfgFunctions`:** `groupAwakenForMarch`.
> Es imprescindible **salir de la misión → editor 3DEN → volver a entrar**.
> Un *Restart* in-game no recompila `description.ext` y las llamadas fallarán con
> `Undefined variable FTCS_fnc_groupAwakenForMarch`.

## Anexo 2026-11-27 (bis) — Cadena REAL de los tokens de escuadra (cableado de los 9 calls)

Resumen técnico de lo que se encontró al auditar el paso "menú → backend" de las órdenes
de escuadra, para no volver a diagnosticarlo desde cero:

| Fila del submenú | Token de menú | Código del router | Orden en `fn_squadOrderApply` | Primitiva |
|---|---|---|---|---|
| 1 Mark Target | `SQD:TARGET_MARK:n` | `SQD_TARGET_MARK_n` | `fn_squadTarget3DScan` (captura) | — |
| 2 Move & Hold | `SQD:MOVE_DETACH:n` | `SQD_MOVE_ADVANCE_DETACH_n` | `SQD_MOVE_ADVANCE_DETACH` | `mvSquadMoveOrder` → HOLD_POSITION al llegar |
| 3 Move & Defend | `SQD:MOVE_DEFEND:n` | `SQD_MOVE_ADVANCE_DEFEND_n` | `SQD_DEFEND` | `mvSquadMoveOrder` + postura |
| 4 Move & Keep | `SQD:MOVE_KEEP:n` | `SQD_MOVE_ADVANCE_KEEP_n` | `SQD_MOVE_ADVANCE_KEEP` | `mvSquadMoveOrder` (re-ancla slot) |
| 5 Hold / Defend | `SQD:DEFEND:n` | `SQD_DEFEND_n` | `SQD_DEFEND` | freeze o bound + HOLD_POSITION |
| 6 Advance 25m | `SQD:ADVANCE:n` | `SQD_ADVANCE_n` | `SQD_ADVANCE` | 25 m por `platoonAdvanceAxis` |
| 7 Flank Left | `SQD:FLANK_L:n` | `SQD_FLANK_OPEN_L_n` | `SQD_FLANK_OPEN_L` | −90° del eje, 25 m |
| 8 Flank Right | `SQD:FLANK_R:n` | `SQD_FLANK_OPEN_R_n` | `SQD_FLANK_OPEN_R` | +90° del eje, 25 m |
| 9 Fall Back | `SQD:FALL_BACK:n` | `SQD_FALL_BACK_n` | `SQD_FALL_BACK` | +180° del eje, 25 m |
| 10 Rejoin | `SQD:REJOIN_FORMATION:n` | `SQD_REJOIN_FORMATION_n` | `SQD_REJOIN_FORMATION` | limpia anclas + **relanza** el follow |
| 11/12 Formaciones / Postura | `SQDF:` / `SQDS:` | `SQD_FORM_<F>` / `STANCE_<S>` | casos del router | `formationsTypeSquadSet` / posture setters |

Antes de este anexo, filas 6-9 no hacían nada (el dispatcher solo conocía los nombres
sin prefijo), filas 2, 3, 4 y 10 se convertían en un REJOIN silencioso, y la fila 10 no
recuperaba realmente el seguimiento. Arreglado todo en la sesión de hoy (ver entrada
principal de arriba).
