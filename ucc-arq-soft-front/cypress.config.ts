import { defineConfig } from "cypress";

export default defineConfig({
  e2e: {
    // En el pipeline se pasa la URL de QA con --config baseUrl=...;
    // localmente se puede usar CYPRESS_BASE_URL o el default (docker compose QA).
    baseUrl: process.env.CYPRESS_BASE_URL || "http://localhost:3001",
    // QA corre en un App Service B1 compartido: la primera respuesta de una página
    // puede tardar más que los 30s por defecto (ESOCKETTIMEDOUT). Damos más margen.
    responseTimeout: 90000,
    pageLoadTimeout: 120000,
    // Reintentos sólo en `cypress run` (CI): absorbe fallas de red/infra ("flaky"),
    // no oculta bugs reales porque un test roto falla en los 3 intentos.
    retries: { runMode: 2, openMode: 0 },
    video: false,
    setupNodeEvents(on, config) {
      // implement node event listeners here (screenshots, videos, etc.)
      return config;
    },
    reporter: "junit",
    reporterOptions: {
      mochaFile: "cypress/results/results-[hash].xml",
      toConsole: true,
    },
  },
  experimentalStudio: true,
});
