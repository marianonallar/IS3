// E2E (integración front + back + BD): My Courses muestra lo que el backend tiene guardado.
// El estado se prepara directamente contra la API de QA (registro + inscripción) y
// después se verifica que la UI lo refleje. Así se prueba el contrato front <-> back
// independientemente del flujo de pantallas que cubre courses-enroll.cy.ts.

const apiUrl = (): string => Cypress.env("API_URL") || "http://localhost:8000";

describe("My Courses - inscripciones guardadas en el backend", () => {
  it("muestra en My Courses el curso en el que el usuario está inscripto", () => {
    const stamp = Date.now();

    // Arrange: usuario nuevo y su token (POST /users/register)
    cy.request("POST", `${apiUrl()}/users/register`, {
      Username: `Api-${stamp}`,
      Email: `api+${stamp}@example.com`,
      Password: `Pass-${stamp}`,
    }).then((registerRes) => {
      expect(registerRes.status).to.eq(201);
      const token: string = registerRes.body.token;
      expect(token, "token JWT").to.be.a("string").and.not.be.empty;

      // Arrange: un curso existente (GET /courses)
      cy.request(`${apiUrl()}/courses`).then((coursesRes) => {
        expect(coursesRes.body, "cursos en QA").to.be.an("array").and.not.be.empty;
        const course = coursesRes.body[coursesRes.body.length - 1];

        // Act: inscripción (POST /enroll) y apertura de My Courses con la sesión del usuario
        cy.request({
          method: "POST",
          url: `${apiUrl()}/enroll`,
          headers: { Authorization: `Bearer ${token}` },
          body: { course_id: course.id },
        })
          .its("status")
          .should("eq", 201);

        // El frontend guarda la sesión en la cookie "token" (ver AuthProvider)
        cy.setCookie("token", token, {
          domain: new URL(Cypress.config("baseUrl") as string).hostname,
        });
        cy.visit("/my-courses", { timeout: 120000 });

        // Assert: la UI muestra el curso guardado en la base
        cy.contains("h1", /my courses/i).should("be.visible");
        cy.contains(course.course_name, { timeout: 60000 }).should("exist");
      });
    });
  });
});
