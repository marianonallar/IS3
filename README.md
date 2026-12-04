# IS3 – Plataforma de cursos (TP Integrador)

Trabajo Práctico Integrador de **Ingeniería de Software 3 (UCC)** · [Consignas](https://github.com/ingsoft3ucc/TPs_2025)

Es una app de cursos online con tres capas:
- **frontend:** Next.js;
- **backend:** API REST en Go;
- **base de datos:** PostgreSQL.

Se construye, testea y despliega con un pipeline de **Azure DevOps** en dos entornos de **Azure** (QA y PROD). PROD requiere aprobación manual.

> 📄 Las decisiones técnicas y su justificación están en **[decisiones.md](decisiones.md)**: arquitectura, costos, quality gates, QA vs PROD, secretos, testing, rollback y cómo se demuestra en la defensa.

## Entornos

| | QA | PROD |
|---|---|---|
| Frontend | https://is3-front-qa-nallar.azurewebsites.net | https://is3-front-prod-nallar.azurewebsites.net |
| Backend (health) | https://is3-back-qa-nallar.azurewebsites.net/health | https://is3-back-prod-nallar.azurewebsites.net/health |
| Despliegue | Automático, después de CI | Después de Cypress OK + aprobación manual |

Pipeline: `dev.azure.com/marianonallar/IS3`, archivo [`azure-pipelines.yaml`](azure-pipelines.yaml).

## Cómo funciona el pipeline

```mermaid
flowchart LR
  ci[CI<br/>lint · tests · cobertura ≥70% · build] --> img[Build & Push<br/>imágenes a ACR :BuildId]
  img --> qa[Deploy QA<br/>+ health checks]
  qa --> e2e[Cypress E2E<br/>contra QA]
  e2e -->|aprobación manual| prod[Deploy PROD<br/>mismo tag]
```

- **Merge a `main`:** corre el pipeline completo.
- **PR hacia `main`:** corre solo el stage CI.
- **Un test unitario que falla, o cobertura < 70 %:** el CI falla y no se construye ni se despliega nada.
- **Un test E2E que falla:** no se habilita PROD.
- **QA y PROD usan la misma imagen:** cambian solo las variables (App Settings), y el front lee la URL de la API en tiempo de ejecución.
- **Rollback:** se redespliega un tag anterior del ACR (ver [decisiones.md §9](decisiones.md#9-rollback)).

## Estructura del repo

| Ruta | Contenido |
|---|---|
| `ucc-arq-soft-front/` | Frontend Next.js: código, Jest (`src/__tests__`), Cypress (`cypress/e2e`) y Dockerfile |
| `ucc-soft-arch-golang/` | Backend Go: código, tests (`*_test.go`), seed de datos de demo (`src/seed`) y Dockerfile |
| `azure-pipelines.yaml` | Pipeline CI/CD completo (el único que se usa) |
| `scripts/provision_azure.ps1` | Crea toda la infraestructura en Azure (RG, ACR, plan, 4 Web Apps, Postgres) |
| `scripts/teardown_azure.ps1` | Borra toda la infraestructura |
| `scripts/test_coverage.ps1` | Tests del backend con cobertura (lo usa el pipeline) |
| `docker-compose*.y*ml` | Entornos locales (ver abajo) |
| `docs/evidencias/` | Capturas para la defensa |

## Correr localmente

Requisitos: Docker Desktop, Node 20 y Go 1.22.

**Backend y base de datos** (con cursos de demo):
```powershell
docker compose up -d --build
```
El backend queda en http://localhost:8000/health y Postgres en `localhost:5432`.

**Frontend** (modo desarrollo, apunta a `http://localhost:8000`):
```powershell
cd ucc-arq-soft-front
npm ci
npm run dev
```
Queda en http://localhost:3000.

> `docker-compose.qa.yml` y `docker-compose.prod.yml` son los del TP2. Levantan la app completa con imágenes publicadas de Docker Hub (QA en los puertos 3001/8001/5433 y PROD en 3000/8000/5432).

## Tests

| Tipo | Comando | Cantidad |
|---|---|---|
| Unitarios backend | `cd ucc-soft-arch-golang; go test ./...` | 147 funciones de test, cobertura 80,5 % |
| Cobertura backend | `./scripts/test_coverage.ps1` (genera `coverage.out` y `coverage.html`) | |
| Unitarios frontend | `cd ucc-arq-soft-front; npx jest --coverage` | 62 tests, cobertura de líneas 79,3 % |
| E2E (Cypress) | `cd ucc-arq-soft-front; npx cypress run --config baseUrl=http://localhost:3000` | 16 casos en 11 specs |

Si `CYPRESS_API_URL` no está definida, los tests de Cypress que llaman a la API usan `http://localhost:8000`. En el pipeline corren contra QA.

Guía detallada del testing del frontend: [testing_frontend.md](testing_frontend.md).

## Infraestructura en Azure

Los recursos están en el resource group `rg-is3-nallar` (Azure for Students):

| Recurso | Detalle |
|---|---|
| Registry | ACR `acris3nallar` (Basic) |
| App Service Plan | B1, compartido por las 4 Web Apps |
| Web Apps de contenedores | `is3-{front,back}-{qa,prod}-nallar` |
| Base de datos | PostgreSQL Flexible B1ms, con las bases `app_qa` y `app_prod` |

```powershell
./scripts/provision_azure.ps1     # crear todo
./scripts/teardown_azure.ps1      # borrar todo (después del examen)
```

Los secretos (`DATABASE_URL`, `JWT_SECRET`) viven en los App Settings de cada Web App. No están en el repo ni en el pipeline.
