import { defineConfig } from "cypress";

export default defineConfig({
  e2e: {
    // En el pipeline se pasa la URL de QA con --config baseUrl=...;
    // localmente se puede usar CYPRESS_BASE_URL o el default (docker compose QA).
    baseUrl: process.env.CYPRESS_BASE_URL || "http://localhost:3001",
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
