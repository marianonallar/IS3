# Evidencias para la defensa del TP Integrador

Guardar las capturas en esta carpeta con el nombre indicado. Cada una respalda un requisito del Integrador. Están pensadas para mostrar si en el momento algo no se puede hacer en vivo (agente apagado, Azure lento, etc.).

## 1. Pipeline completo en verde

| Archivo | Qué capturar |
|---|---|
| `01-pipeline-stages.png` | La corrida con los 4 stages en verde: CI → Build & Push → Deploy QA → Deploy PROD |
| `02-tests-unitarios.png` | Pestaña **Tests** de la corrida: tests de Go y Jest, 100 % passed |
| `03-cobertura.png` | Pestaña **Code Coverage** con el reporte Cobertura |
| `04-tests-e2e.png` | Resultados de Cypress (job *Integration Tests (Cypress) on QA*) |

## 2. Aprobación manual a PROD

| Archivo | Qué capturar |
|---|---|
| `05-env-prod-approvals.png` | Azure DevOps → Pipelines → **Environments** → `PROD` → *Approvals and checks* |
| `06-aprobacion-pendiente.png` | La corrida esperando aprobación ("Waiting for approval") |

## 3. Quality gate: un test roto corta el pipeline

| Archivo | Qué capturar |
|---|---|
| `07-test-roto-ci-falla.png` | Corrida con el stage CI en rojo y los demás stages en "Skipped" |
| `08-test-roto-detalle.png` | Pestaña **Tests** mostrando cuál test falló |

## 4. Entornos funcionando

| Archivo | Qué capturar |
|---|---|
| `09-front-qa.png` | https://is3-front-qa-nallar.azurewebsites.net/courses con los cursos |
| `10-front-prod.png` | https://is3-front-prod-nallar.azurewebsites.net/courses |
| `11-health.png` | `/health` de los backends de QA y PROD respondiendo 200 |

## 5. Infraestructura y configuración

| Archivo | Qué capturar |
|---|---|
| `12-resource-group.png` | Portal de Azure → `rg-is3-nallar` con todos los recursos |
| `13-acr-tags.png` | ACR `acris3nallar` → Repositories → `is3-backend` / `is3-frontend` con varios tags (BuildId) |
| `14-appsettings-qa-prod.png` | App Settings del backend de QA y de PROD (`ENV`, `DATABASE_URL` oculta, etc.) |
| `16-mismo-tag-qa-prod.png` | `az webapp config show ... --query linuxFxVersion` de QA y de PROD mostrando el mismo tag (*build once, deploy many*) |

## 6. Rollback

| Archivo | Qué capturar |
|---|---|
| `15-rollback.png` | Rerun del stage *Deploy to PROD* de una corrida anterior, con PROD corriendo el tag viejo (`az webapp config show ... --query linuxFxVersion`) |
