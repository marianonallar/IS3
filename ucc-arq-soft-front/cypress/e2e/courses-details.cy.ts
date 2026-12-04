// E2E (integración front + back + BD): el listado de cursos viene del backend de QA
// y el detalle muestra el curso elegido. QA arranca con datos de demostración
// (SEED_DEMO_DATA=true), así que si no aparece ningún curso, el test falla.

import { escapeRegex } from "../support/utils";

describe("Courses - listado y detalle", () => {
  it("lista los cursos del backend y abre el detalle de uno", () => {
    cy.visit("/courses", { timeout: 120000 });

    // Arrange: las cards se renderizan con datos reales de GET /courses
    cy.get("#courses [data-test='course-card']", { timeout: 60000 }).should(
      "have.length.at.least",
      1
    );

    cy.get("#courses [data-test='course-card-title']")
      .first()
      .invoke("text")
      .then((rawTitle) => {
        const title = new RegExp(escapeRegex(rawTitle.trim()), "i");

        // Act: abrir el modal y navegar al detalle
        cy.get("#courses [data-test='course-card']").first().click();
        cy.contains("button", /see more/i).click();

        // Assert: el detalle corresponde al curso elegido y sin sesión no se puede inscribir
        cy.url().should("include", "/course-info");
        cy.contains("h1", title).should("be.visible");
        cy.get("[data-test='course-enroll-button']")
          .should("be.visible")
          .and("contain.text", "Login to enroll");
      });
  });
});
