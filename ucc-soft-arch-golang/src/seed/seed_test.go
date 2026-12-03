package seed

import (
	"testing"

	"github.com/glebarez/sqlite"
	"github.com/stretchr/testify/require"
	"gorm.io/gorm"

	coursesClient "github.com/Guidotss/ucc-soft-arch-golang.git/src/clients/courses"
	"github.com/Guidotss/ucc-soft-arch-golang.git/src/model"
)

func setupDB(t *testing.T) *gorm.DB {
	t.Helper()
	db, err := gorm.Open(sqlite.Open(":memory:"), &gorm.Config{})
	require.NoError(t, err)
	require.NoError(t, db.AutoMigrate(&model.User{}, &model.Category{}, &model.Course{}, &model.Rating{}))
	return db
}

func TestRun_EmptyDB_InsertsDemoData(t *testing.T) {
	// Arrange
	db := setupDB(t)

	// Act
	inserted, err := Run(db)

	// Assert
	require.NoError(t, err)
	require.True(t, inserted)

	var categories, courses, ratings int64
	db.Model(&model.Category{}).Count(&categories)
	db.Model(&model.Course{}).Count(&courses)
	db.Model(&model.Rating{}).Count(&ratings)
	require.EqualValues(t, len(demoCategories), categories)
	require.EqualValues(t, len(demoCourses), courses)
	require.EqualValues(t, 4, ratings)
}

func TestRun_SeededCoursesAreListedWithCategoryAndRating(t *testing.T) {
	// Arrange
	db := setupDB(t)
	_, err := Run(db)
	require.NoError(t, err)

	// Act: misma consulta que usa GET /courses
	list, err := coursesClient.NewCourseClient(db).GetAll("")

	// Assert
	require.NoError(t, err)
	require.Len(t, list, len(demoCourses))
	byName := map[string]model.Course{}
	for _, c := range list {
		byName[c.CourseName] = c
	}
	require.Equal(t, 5.0, byName["Go desde cero"].RatingAvg)
	require.Equal(t, 0.0, byName["Testing de software"].RatingAvg)
	require.Equal(t, "DevOps", byName["Docker para desarrolladores"].Category.CategoryName)
}

func TestRun_IsIdempotent(t *testing.T) {
	// Arrange
	db := setupDB(t)
	_, err := Run(db)
	require.NoError(t, err)

	// Act
	inserted, err := Run(db)

	// Assert
	require.NoError(t, err)
	require.False(t, inserted)
	var courses int64
	db.Model(&model.Course{}).Count(&courses)
	require.EqualValues(t, len(demoCourses), courses)
}

func TestRun_DBError(t *testing.T) {
	// Arrange: base sin tablas
	db, err := gorm.Open(sqlite.Open(":memory:"), &gorm.Config{})
	require.NoError(t, err)

	// Act
	inserted, err := Run(db)

	// Assert
	require.Error(t, err)
	require.False(t, inserted)
}
