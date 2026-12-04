// E2E (integración front + back + BD): flujo completo de creación de un registro.
// Un usuario nuevo se registra desde la UI, se inscribe a un curso y la inscripción
// queda guardada en la base: después de recargar, el curso aparece en My Courses.

import { escapeRegex } from "../support/utils";

describe("Courses - enroll", () => {
  it("un usuario registrado se inscribe a un curso y lo ve en My Courses", () => {
    const stamp = Date.now();
    const user = {
      username: `Enroll-${stamp}`,
      email: `enroll+${stamp}@example.com`,
      password: `Pass-${stamp}`,
    };

    // Arrange: registro desde la UI (el registro inicia sesión y redirige al home)
    cy.visit("/auth/register", { timeout: 120000 });
    cy.get("[data-test='register-username-input']").type(user.username);
    cy.get("[data-test='register-email-input']").type(user.email);
    cy.get("[data-test='register-password-input']").type(user.password);
    cy.get("[data-test='register-submit-button']").click();
    cy.location("pathname", { timeout: 60000 }).should("eq", "/");
    cy.getCookie("token").should("exist");

    // Act: elegir el primer curso del listado e inscribirse desde el detalle
    cy.visit("/courses", { timeout: 120000 });
    cy.get("#courses [data-test='course-card']", { timeout: 60000 }).should(
      "have.length.at.least",
      1
    );
    cy.get("#courses [data-test='course-card-title']")
      .first()
      .invoke("text")
      .then((rawTitle) => {
        const title = new RegExp(escapeRegex(rawTitle.trim()), "i");

        cy.get("#courses [data-test='course-card']").first().click();
        cy.contains("button", /see more/i).click();
        cy.url().should("include", "/course-info");

        cy.contains("[data-test='course-enroll-button']", /^\s*Enroll\s*$/, {
          timeout: 60000,
        }).click();

        // Assert 1: la UI confirma la inscripción
        cy.get("[data-test='course-enroll-button']", { timeout: 60000 }).should(
          "contain.text",
          "Enrolled"
        );

        // Assert 2: la inscripción persiste en el backend (recarga completa de la página)
        cy.visit("/my-courses", { timeout: 120000 });
        cy.contains("h1", /my courses/i).should("be.visible");
        cy.contains(title, { timeout: 60000 }).should("exist");
      });
  });
});
