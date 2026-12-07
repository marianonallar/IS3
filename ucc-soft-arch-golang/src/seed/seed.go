// Package seed carga datos de demostración (categorías, cursos y ratings) en una base vacía.
//
// Se activa con la variable de entorno SEED_DEMO_DATA=true (ver main.go). En Azure se
// define como App Setting de cada Web App de backend: así QA y PROD arrancan con cursos
// para mostrar y para que las pruebas E2E de Cypress validen flujos reales.
//
// Es idempotente: si ya hay al menos un curso, no hace nada. Nunca borra ni modifica datos.
package seed

import (
	"fmt"

	"github.com/Guidotss/ucc-soft-arch-golang.git/src/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// ReviewerEmail identifica al usuario técnico que firma los ratings de demostración.
// No se usa para iniciar sesión: su contraseña es un valor aleatorio que nadie conoce.
const ReviewerEmail = "demo-reviewer@is3.local"

type demoCourse struct {
	name        string
	description string
	category    string
	price       float64
	duration    int
	capacity    int
	initDate    string
	image       string
	rating      int // 0 = sin rating; >= 4 aparece en "Top Courses"
}

var demoCategories = []string{"Programación", "DevOps", "Bases de Datos"}

var demoCourses = []demoCourse{
	{"Go desde cero", "Fundamentos del lenguaje Go: tipos, funciones, structs, interfaces y manejo de errores.", "Programación", 0, 20, 30, "2027-03-01", "https://picsum.photos/seed/is3-go/600/400", 5},
	{"React y Next.js", "Componentes, hooks, rutas y renderizado del lado del servidor con Next.js.", "Programación", 15000, 30, 25, "2027-03-15", "https://picsum.photos/seed/is3-next/600/400", 4},
	{"Testing de software", "Pruebas unitarias con Jest y Go test, mocks, cobertura y pruebas E2E con Cypress.", "Programación", 12000, 16, 20, "2027-04-01", "https://picsum.photos/seed/is3-testing/600/400", 0},
	{"Docker para desarrolladores", "Imágenes, contenedores, volúmenes, redes y docker compose para entornos reproducibles.", "DevOps", 0, 12, 40, "2027-03-08", "https://picsum.photos/seed/is3-docker/600/400", 5},
	{"CI/CD con Azure DevOps", "Pipelines YAML multi-stage, agentes, environments, aprobaciones y despliegue a Azure.", "DevOps", 18000, 24, 20, "2027-04-10", "https://picsum.photos/seed/is3-cicd/600/400", 0},
	{"PostgreSQL esencial", "Modelado relacional, consultas SQL, índices y administración básica de PostgreSQL.", "Bases de Datos", 10000, 18, 25, "2027-05-02", "https://picsum.photos/seed/is3-pg/600/400", 3},
}

// Run inserta los datos de demostración si la base no tiene cursos.
// Devuelve true si insertó datos y false si la base ya tenía cursos.
func Run(db *gorm.DB) (bool, error) {
	var count int64
	if err := db.Model(&model.Course{}).Count(&count).Error; err != nil {
		return false, fmt.Errorf("seed: no se pudo contar cursos: %w", err)
	}
	if count > 0 {
		return false, nil
	}

	err := db.Transaction(func(tx *gorm.DB) error {
		categoryIDs := make(map[string]uuid.UUID, len(demoCategories))
		for _, name := range demoCategories {
			cat := model.Category{CategoryName: name}
			if err := tx.Create(&cat).Error; err != nil {
				return fmt.Errorf("seed: categoría %q: %w", name, err)
			}
			categoryIDs[name] = cat.Id
		}

		reviewer := model.User{
			Email:    ReviewerEmail,
			Name:     "Demo Reviewer",
			Password: uuid.NewString(), // no es un hash válido: nadie puede iniciar sesión con este usuario
		}
		if err := tx.Where(model.User{Email: ReviewerEmail}).FirstOrCreate(&reviewer).Error; err != nil {
			return fmt.Errorf("seed: usuario reviewer: %w", err)
		}

		for _, dc := range demoCourses {
			course := model.Course{
				CourseName:        dc.name,
				CourseDescription: dc.description,
				CoursePrice:       dc.price,
				CourseDuration:    dc.duration,
				CourseCapacity:    dc.capacity,
				CourseInitDate:    dc.initDate,
				CourseState:       true,
				CourseImage:       dc.image,
				CategoryID:        categoryIDs[dc.category],
			}
			if err := tx.Create(&course).Error; err != nil {
				return fmt.Errorf("seed: curso %q: %w", dc.name, err)
			}
			if dc.rating > 0 {
				r := model.Rating{CourseId: course.Id, UserId: reviewer.Id, Rating: dc.rating}
				if err := tx.Create(&r).Error; err != nil {
					return fmt.Errorf("seed: rating de %q: %w", dc.name, err)
				}
			}
		}
		return nil
	})
	if err != nil {
		return false, err
	}
	return true, nil
}
