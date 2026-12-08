# Decisiones técnicas – TP Integrador IS3

Este documento explica **qué se construyó, por qué se tomó cada decisión y cómo se verifica**. Está pensado para la defensa del TP Integrador de Ingeniería de Software 3 (UCC). El README tiene la versión corta y los comandos.

---

## 1. La aplicación

Plataforma de cursos online:

| Capa | Tecnología | Carpeta |
|---|---|---|
| Frontend | Next.js 14 (React, TypeScript, Tailwind) | `ucc-arq-soft-front/` |
| Backend | Go 1.22 (Gin + GORM), API REST con JWT | `ucc-soft-arch-golang/` |
| Base de datos | PostgreSQL 16 | Azure Database for PostgreSQL Flexible |

Funcionalidades:
- registro y login;
- listado y detalle de cursos, y cursos destacados ("Top Courses");
- inscripción y "My Courses";
- comentarios y ratings;
- ABM de cursos para administradores.

**Por qué esta app:** ya la conocíamos de otra materia y tiene las tres capas (front, back y base de datos) que pide el Integrador, así que el foco quedó en Docker, CI/CD y testing, no en programar una app nueva.

---

## 2. Arquitectura en Azure

```mermaid
flowchart LR
  dev[GitHub<br/>marianonallar/IS3] -->|push / PR a main| ado[Azure DevOps<br/>pipeline multi-stage]
  ado -->|corre en| agent[Agente self-hosted<br/>pool IS3-local]
  agent -->|docker push :BuildId| acr[(ACR<br/>acris3nallar)]
  acr -->|mismo tag| qa[Web Apps QA<br/>is3-front-qa / is3-back-qa]
  acr -->|mismo tag, con aprobación| prod[Web Apps PROD<br/>is3-front-prod / is3-back-prod]
  qa --> dbqa[(Postgres<br/>base app_qa)]
  prod --> dbprod[(Postgres<br/>base app_prod)]
```

Todos los recursos están en el resource group `rg-is3-nallar`. Los crea `scripts/provision_azure.ps1` y los borra `scripts/teardown_azure.ps1`.

| Recurso | Nombre | SKU | Por qué |
|---|---|---|---|
| Container Registry | `acris3nallar` | Basic | Registry privado para las imágenes. Es el SKU más barato y alcanza. |
| App Service Plan (Linux) | 1 plan compartido | B1 | Los 4 Web Apps comparten el plan: se paga uno solo. F1 (gratis) tiene una cuota diaria de CPU que no alcanza para 4 apps con contenedores siempre activas. |
| Web Apps (containers) | `is3-back-qa-nallar`, `is3-back-prod-nallar`, `is3-front-qa-nallar`, `is3-front-prod-nallar` | (del plan) | Front y back separados, y QA y PROD separados. |
| PostgreSQL Flexible | 1 servidor, bases `app_qa` y `app_prod` | Burstable B1ms | Un solo servidor con **dos bases** separa los datos de QA y PROD a la mitad de costo que dos servidores. |

**Restricción de costo:** todo corre con el crédito de Azure for Students (US$ 100), sin gastar plata real. Por eso:
- se eligieron los SKUs más chicos;
- hay un solo plan y un solo servidor de base de datos;
- el agente de build es la PC del alumno y no un agente pago;
- después del examen se borra todo con `teardown_azure.ps1`.

**Regiones:** la política de Azure for Students solo permite 5 regiones (`chilecentral`, `canadacentral`, `northcentralus`, `southafricanorth` y `newzealandnorth`). Los Web Apps y el ACR están en `chilecentral`. Postgres quedó en `canadacentral`: el script prueba regiones alternativas si la principal no tiene capacidad para Flexible Server.

---

## 3. Pipeline CI/CD (`azure-pipelines.yaml`)

Es **un único pipeline YAML multi-stage**. Reemplaza a los pipelines separados de los TPs anteriores, que se borraron del repo y siguen en el historial de git.

```mermaid
flowchart LR
  ci[CI<br/>lint, tests, cobertura, build] --> img[Build & Push<br/>imágenes a ACR]
  img --> qa[Deploy QA<br/>back + front + health checks]
  qa --> e2e[Tests E2E Cypress<br/>contra QA]
  e2e -->|aprobación manual| prod[Deploy PROD<br/>mismo tag]
```

| Stage | Qué hace | Si falla |
|---|---|---|
| **CI** | Valida, no empaqueta. Frontend: `npm ci`, lint, Jest con cobertura. Backend: `go vet`, `go test` con cobertura, `gofmt`. Publica los reportes JUnit y Cobertura en Azure DevOps. | El pipeline se corta: no se construyen imágenes ni se despliega nada. |
| **Build & Push** | `docker build` y `push` de las dos imágenes a ACR con tag `$(Build.BuildId)`. Reintenta hasta 2 veces si se corta la subida. | No hay deploy. |
| **Deploy QA** | Apunta los Web Apps de QA a la imagen nueva, configura los App Settings y hace health checks (`/health` del back, `/` del front). Después corre **Cypress contra QA**. | No se pide la aprobación de PROD. |
| **Deploy PROD** | Espera la **aprobación manual** del Environment `PROD`. Después despliega **el mismo tag** que se probó en QA y hace health checks. | PROD sigue con la versión anterior. |

**Disparadores:**
- `trigger: main`: cada merge a `main` corre el pipeline completo.
- `pr: main`: un PR hacia `main` corre **solo el stage CI** (tests y cobertura). El stage *Build & Push* tiene la condición `ne(variables['Build.Reason'], 'PullRequest')`, así que en un PR no se construyen imágenes ni se despliega nada. El código llega a QA y PROD recién después del merge.
- Los cambios que son solo de documentación (`*.md`) no disparan el pipeline.

**Build once, deploy many:** la imagen se construye una sola vez y QA y PROD usan exactamente el mismo tag (`acris3nallar.azurecr.io/is3-backend:<BuildId>`). Lo que se aprueba en QA es, byte a byte, lo que llega a PROD. Lo único que cambia entre entornos son las variables (ver sección 5).

**Versionado:** el tag es el `BuildId` del pipeline, que es inmutable: nunca se pisa un tag existente. Así cada despliegue se puede rastrear hasta una corrida y un commit, y el rollback consiste en volver a un tag anterior (ver sección 8).

### Agente self-hosted

El pipeline corre en un agente propio (pool `IS3-local`, la PC del alumno, Windows). Hay dos motivos:
1. Los agentes hospedados por Microsoft requieren pedir el beneficio gratuito, que tarda días, o pagar.
2. Docker ya está instalado localmente.

La contra es que el agente tiene que estar encendido (`C:\agents\is3\run.cmd`) mientras corre el pipeline.

Como el workspace persiste entre corridas, el pipeline se optimizó para aprovecharlo:
- **`node_modules` se conserva:** el checkout no usa `clean: true`. Se hace `git clean -ffdx -e node_modules` y `npm ci` solo corre si cambió `package-lock.json` (se guarda un hash). Antes eran unos 15 min de `npm ci` en CI y otros 15 en E2E; ahora el paso tarda segundos.
- **Sin `go mod verify`:** medido en el agente, re-hasheaba toda la caché de módulos en unos 4,5 min. `go mod download` ya valida cada módulo contra `go.sum`.
- **Un solo artefacto: la imagen Docker.** CI no compila ni publica el build de Next.js ni un binario del backend: nadie los usaba, porque cada Dockerfile compila la app una sola vez dentro de la imagen. Los únicos archivos que publica CI son reportes (tests y cobertura).
- **Los jobs de deploy no descargan artifacts** (`download: none`): despliegan imágenes del ACR.

---

## 4. Quality gates

Son las condiciones que **cortan el pipeline automáticamente**:

| Gate | Dónde | Regla |
|---|---|---|
| Tests unitarios del backend | CI | Si falla un `go test`, el job falla y no se construyen imágenes. |
| Tests unitarios del frontend | CI | Si falla un test de Jest, el job falla. |
| Cobertura del backend | CI | Total < **70 %**: falla (se calcula con `go tool cover`). Hoy está en **80,5 %**. |
| Cobertura del frontend | CI | `coverageThreshold` de Jest: statements, lines y functions < **70 %**, branches < 55 %: falla. Hoy: statements 79,8 %, lines 79,3 %, functions 74,2 %, branches 55,4 %. |
| Health checks | Deploy QA y PROD | Si `/health` (back) o `/` (front) no responden 200, falla. |
| Tests E2E (Cypress) | Después del Deploy QA | Si falla un test, **no se habilita PROD**. |
| Aprobación manual | Environment `PROD` | Nadie despliega a PROD sin aprobar en Azure DevOps. |

> **Sobre branches al 55 %:** muchas ramas del frontend son manejo de errores de red o de UI, difíciles de cubrir con unit tests y que se cubren con Cypress (por ejemplo, `api-error.cy.ts`).

**SonarCloud:** el pipeline tiene los pasos de análisis (TP7), pero están desactivados con la variable `sonarEnabled: 'false'`. Se incluyen en tiempo de compilación del YAML, así que el pipeline corre aunque la extensión no esté instalada. Para activarlo hay que crear el proyecto en SonarCloud y la service connection, y poner `sonarEnabled: 'true'`.

---

## 5. QA vs PROD

| | QA | PROD |
|---|---|---|
| Frontend | https://is3-front-qa-nallar.azurewebsites.net | https://is3-front-prod-nallar.azurewebsites.net |
| Backend | https://is3-back-qa-nallar.azurewebsites.net | https://is3-back-prod-nallar.azurewebsites.net |
| Base de datos | `app_qa` | `app_prod` |
| `ENV` (backend) | `qa` | `production` |
| URL de la API para el front (`RUNTIME_PUBLIC_API_URL`) | backend QA | backend PROD |
| Imagen | `:<BuildId>` | **el mismo** `:<BuildId>` |
| Cuándo se despliega | Automático, después de CI | Después de Cypress OK **y** aprobación manual |
| Tests que corren contra el entorno | Health checks + 16 casos E2E de Cypress | Health checks |
| App Service Plan | Compartido (B1) | Compartido (B1) |

**Una imagen para los dos entornos:** el frontend lee la URL de la API **en tiempo de ejecución**. `docker-entrypoint.sh` genera `public/runtime-config.js` a partir de `RUNTIME_PUBLIC_API_URL`, así que no hace falta reconstruir la imagen por entorno. Esto resolvió un problema de los TPs anteriores: Next.js "horneaba" la URL en el build y el front de QA terminaba apuntando al back de PROD.

**Limitación conocida (por costo):** QA y PROD comparten el App Service Plan y el servidor de Postgres. Si QA consume mucha CPU, PROD lo puede notar. En un proyecto real cada entorno tendría su propio plan y su propio servidor.

---

## 6. Secretos y configuración

| Dato | Dónde vive | Quién lo carga |
|---|---|---|
| `DATABASE_URL` (QA y PROD) | App Settings de cada Web App de backend | `provision_azure.ps1` |
| `JWT_SECRET` | App Settings de cada Web App de backend | `provision_azure.ps1` (aleatorio) |
| Contraseña de Postgres | Solo dentro de `DATABASE_URL`. El script la genera aleatoria o la pide con `Read-Host -AsSecureString` | `provision_azure.ps1` |
| Credenciales del ACR para que los Web Apps bajen imágenes | App Settings `DOCKER_REGISTRY_SERVER_*` | `provision_azure.ps1` |
| `ACR_PASSWORD` para el pipeline | Variable **secreta** del pipeline en Azure DevOps | A mano, una vez |
| Acceso a Azure desde el pipeline | Service connection `azure-is3` (Azure Resource Manager) | A mano, una vez |
| Acceso al ACR desde el pipeline | Service connection `acr-is3` (Docker Registry) | A mano, una vez |

Reglas que se siguieron:
- **Ningún secreto está en el repo.** `.env.example` solo trae valores de desarrollo local.
- `DATABASE_URL` y `JWT_SECRET` **no pasan por el pipeline**: el pipeline solo setea variables no sensibles (`PORT`, `ENV`, URLs, `SEED_DEMO_DATA`).
- El script de aprovisionamiento enmascara los secretos en su log (`PASSWORD=***`).

---

## 7. Estrategia de testing

| Nivel | Herramienta | Cantidad | Dónde se ve el reporte |
|---|---|---|---|
| Unitarios backend | `go test` + testify + sqlite en memoria | 147 funciones de test en 41 archivos | Azure DevOps → pestañas *Tests* y *Code Coverage* de la corrida |
| Unitarios frontend | Jest + Testing Library + MSW (mock de la API) | 62 tests en 28 suites | Azure DevOps → pestañas *Tests* y *Code Coverage* |
| Integración / E2E | Cypress contra QA real (front + back + base) | 16 casos en 11 specs | Azure DevOps → pestaña *Tests* (JUnit de Cypress). Si fallan, screenshots como artifact. |

### Unitarios del backend (por capa)
- **Controllers:** auth, categories, comments, courses, inscriptions, rating, users y health. Cubren las respuestas HTTP correctas y los errores (400, 401, 404, 409).
- **Middlewares:** autenticación de usuario y de admin, validación de registro, email disponible, inscripción y manejo de errores.
- **Services y clients:** lógica de negocio y acceso a datos con GORM sobre sqlite en memoria.
- **Utils:** bcrypt y JWT (firma y verificación).
- **Seed:** carga los datos de demo en una base vacía, es idempotente y devuelve error si faltan tablas.

### Unitarios del frontend
- **Componentes:** LoginForm, RegisterForm, CourseCard, CourseDetail, CoursesList, CommentsList, NewCourseForm y navbar.
- **Contextos y reducers:** AuthProvider y CoursesProvider (flujos felices y de error) y los reducers auth/courses/ui.
- **Páginas:** home, courses, course-info, my-courses y login.
- **Utils:** cliente de API, mappers y subida de imágenes.

### Casos E2E (Cypress contra QA)

| Spec | Caso |
|---|---|
| `auth-login.cy.ts` | Registra un usuario nuevo, hace logout y vuelve a entrar con login. |
| `auth-logout.cy.ts` | Logout y bloqueo de acceso a My Courses. |
| `auth-validation.cy.ts` | Errores de validación en login y en registro (2 casos). |
| `auth-guard.cy.ts` | Sin sesión, `/my-courses` redirige a login. |
| `courses-details.cy.ts` | El listado viene del backend y el detalle muestra el curso elegido. Sin sesión, el botón dice "Login to enroll". |
| `courses-enroll.cy.ts` | **Creación de un registro:** usuario nuevo → se inscribe a un curso → la inscripción queda guardada y aparece en My Courses. |
| `my-courses.cy.ts` | Prepara usuario e inscripción por la API y verifica que la UI lo muestre (contrato front ↔ back). |
| `api-error.cy.ts` | **Manejo de errores:** si falla el login o la carga de cursos, la UI muestra un mensaje y no se rompe (2 casos). |
| `home.cy.ts`, `home-and-navigation.cy.ts` | Carga del home y navegación por la navbar (5 casos). |
| `responsive.cy.ts` | Navegación en viewport mobile. |

**Robustez:** QA corre en un plan B1 que puede tardar en responder la primera vez. Para que un test no falle por eso:
- antes de Cypress hay un paso de *warm-up* que precalienta las páginas;
- los timeouts son amplios;
- hay `retries: 2` solo en modo `cypress run`.

Un test realmente roto falla en los 3 intentos, así que esto no oculta bugs.

Además, cada spec corre en su propio `cypress run`, con un navegador nuevo. Con los 11 specs en una sola corrida, el navegador de Cypress (Electron) se cerraba solo a mitad de camino en el agente y se abortaban los specs restantes. Si el navegador se cae o se cuelga (tope de 10 min) **sin escribir resultados**, ese spec se reintenta hasta 3 veces; un spec con tests fallidos no se reintenta y el paso falla.

---

## 8. Datos de demostración (seed)

QA y PROD arrancaban con la base vacía: no había cursos para mostrar ni para probar. Y crear cursos requiere un usuario **administrador**, que la API no permite crear.

**Decisión:** el backend tiene un paquete `src/seed`. Si la variable `SEED_DEMO_DATA=true` está definida y la base **no tiene cursos**, carga:
- 3 categorías;
- 6 cursos;
- algunos ratings, para que la sección "Top Courses" muestre cursos.

**Por qué así:**
- **Es idempotente:** si ya hay cursos, no hace nada. Nunca pisa ni borra datos.
- **No requiere abrir el firewall de Postgres** a la PC del alumno para insertar datos a mano.
- **Es explícito:** se activa por variable en cada entorno, que hoy está en `true` para QA y PROD. Para una base productiva real, se apaga.
- **El usuario "revisor"** que firma los ratings de demo tiene una contraseña inválida (no es un hash bcrypt): nadie puede iniciar sesión con él.
- Tiene sus propios tests unitarios.

---

## 9. Rollback

Como cada imagen tiene un tag inmutable que queda en el ACR, volver atrás es **desplegar un tag anterior**. No se reconstruye nada.

**Opción A, desde Azure DevOps (recomendada):** abrir una corrida anterior que estuvo bien → stage *Deploy to PROD* → **Rerun stage**. Esa corrida despliega su propio `BuildId`, o sea, la versión anterior, y pasa otra vez por la aprobación y los health checks.

**Opción B, con Azure CLI (si Azure DevOps no está disponible):**
```powershell
az webapp config container set -g rg-is3-nallar -n is3-back-prod-nallar --container-image-name acris3nallar.azurecr.io/is3-backend:<tagAnterior>
az webapp restart -g rg-is3-nallar -n is3-back-prod-nallar
```
Repetir lo mismo con `is3-front-prod-nallar` / `is3-frontend:<tagAnterior>`. Los tags disponibles se ven con:
```powershell
az acr repository show-tags -n acris3nallar --repository is3-backend
```

**Base de datos:** GORM solo hace migraciones aditivas (`AutoMigrate` agrega columnas y tablas, no borra). Por eso una versión anterior del backend sigue funcionando con la base actual.

---

## 10. Cómo se demuestra en la defensa

**1. Un cambio chico llega a PROD.** Ejemplo: cambiar un texto del home.
   1. Rama → commit → push → PR a `main` → merge.
   2. El pipeline arranca solo, pasa CI, despliega en QA y corre Cypress.
   3. Se aprueba PROD y se ve el cambio en las dos URLs.

**2. Un test unitario roto corta el pipeline.**
   1. En una rama, cambiar el `expect` de un test para que falle. Ejemplo: en `src/__tests__/pages/app/courses.page.test.tsx`, buscar `/Top Cursos/i` en lugar de `/Top Courses/i`.
   2. Push → PR a `main` → el pipeline de validación del PR corre el stage CI y **falla**.
   3. No se construye ni se despliega nada. Si el test roto llegara a `main`, *Build & Push*, *Deploy QA* y *Deploy PROD* quedarían **"Skipped"**.
   4. El test fallido aparece en la pestaña *Tests*.
   5. Se cierra el PR sin mergear.

**3. Rollback.** Rerun del stage *Deploy to PROD* de una corrida anterior (sección 9).

Antes de la defensa hay que:
- encender Docker Desktop;
- iniciar el agente (`cd C:\agents\is3; .\run.cmd`) hasta que diga *Listening for Jobs*.

---

## 11. Problemas encontrados y cómo se resolvieron

| Problema | Causa | Solución |
|---|---|---|
| El front de QA mostraba datos de PROD | Next.js fija `NEXT_PUBLIC_*` en el build | Configuración en runtime (`runtime-config.js` generado al arrancar el contenedor) |
| Azure DevOps no podía leer el JUnit del backend ("carácter 0x00") | En PowerShell 5.1, `>` escribe UTF-16 | Redirigir con `cmd /c` para que escriba en UTF-8 |
| Cobertura del backend con rutas rotas | `gocover-cobertura` deja rutas absolutas de Windows con espacios | Paso que normaliza el XML (`SelectNodes` + rutas relativas) |
| Cypress fallaba por timeouts contra QA | Arranque en frío del plan B1 | Warm-up previo, timeouts más altos y `retries` solo en CI |
| Tests E2E de cursos que pasaban sin cursos | La base de QA estaba vacía y los tests eran permisivos | Seed de datos de demo y tests que fallan si falta algo |
| Un test de Jest falló por timing en CI | `waitFor` espera 1 s por defecto y el agente es más lento | `asyncUtilTimeout` en 5 s y `testTimeout` en 20 s |
| Se cortaba el push de la imagen del front al ACR | Imagen de ~1,5 GB subida por conexión hogareña | `retryCountOnTaskFailure: 2` en los pasos de push |
| El pipeline tardaba unos 90 min | Reinstalación de `node_modules` dos veces, `go mod verify` y subida de `.next/cache` | Optimizaciones de la sección 3 |
| Las fotos de los cursos no cargaban (400) | `picsum.photos` no estaba en `images.domains`, y la imagen del front no incluía `next.config.mjs` | Dominio agregado y salida `standalone` de Next.js (la imagen pasó de ~1,5 GB a 255 MB) |
| Cypress abortaba a mitad de corrida ("electron tab ... closed unexpectedly") | El navegador de Cypress se cerraba solo en el agente con todos los specs en una corrida | Un `cypress run` por spec, reintento si el navegador se cae, `--disable-gpu` y gestión de memoria de Cypress |
| CI publicaba artefactos que no se desplegaban (`.next`, `app.exe`) | Restos de los TPs anteriores, antes de usar Docker | Se sacaron: el único artefacto es la imagen Docker |

---

## 12. Recorrido por los TPs

| TP | Qué aportó a este proyecto |
|---|---|
| TP1 – Git básico | Repo en GitHub, ramas y PRs |
| TP2 – Introducción a Docker | Dockerfiles multi-stage, `docker-compose` con QA y PROD locales y volúmenes persistentes |
| TP3 – Introducción a Azure DevOps | Organización y proyecto en Azure DevOps |
| TP4 – Build Pipelines | Agente self-hosted y pipeline de CI (build, tests y artifacts) |
| TP5 – Release Pipelines | QA → aprobación → PROD, Environments, health checks y rollback |
| TP6 – Pruebas unitarias | Tests unitarios (Jest y `go test`) con reportes en el pipeline |
| TP7 – Code coverage, análisis estático y pruebas de integración | Cobertura con quality gate ≥ 70 %, SonarCloud (preparado) y Cypress integrado al pipeline |
| TP8 – Implementación de contenedores | Azure Container Registry, imágenes versionadas y deploy de contenedores a Web Apps con Azure CLI |
| Integrador | Todo lo anterior unificado en un solo pipeline, sobre infraestructura propia y con datos de demo |

---

## 13. Uso de herramientas de IA

Se usó **Claude Code** (asistente de IA de Anthropic) como apoyo para:
- diagnosticar fallas del pipeline a partir de los logs del agente;
- escribir y ajustar los scripts de aprovisionamiento;
- endurecer los tests de Cypress y escribir el seed y sus tests;
- optimizar los tiempos del pipeline;
- redactar esta documentación.

Cada cambio se revisó, se corrió en el pipeline real y se entiende lo suficiente para explicarlo y modificarlo en la defensa.
