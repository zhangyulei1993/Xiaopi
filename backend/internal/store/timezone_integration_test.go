package store

import (
	"database/sql"
	"fmt"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/go-sql-driver/mysql"
)

func TestMySQLTimestampRoundTrip(t *testing.T) {
	dsn := os.Getenv("XIAOPI_STAGED_MEDIA_TEST_DSN")
	if dsn == "" {
		t.Skip("isolated MySQL DSN not configured")
	}
	cfg, err := mysql.ParseDSN(dsn)
	if err != nil {
		t.Fatal(err)
	}
	cfg.DBName = ""
	root, err := sql.Open("mysql", cfg.FormatDSN())
	if err != nil {
		t.Fatal(err)
	}
	defer root.Close()
	schema := fmt.Sprintf("xiaopi_time_test_%d", time.Now().UnixNano())
	if _, err := root.Exec("CREATE DATABASE " + schema); err != nil {
		t.Fatal(err)
	}
	defer root.Exec("DROP DATABASE " + schema)
	host, port, _ := strings.Cut(cfg.Addr, ":")
	for key, value := range map[string]string{"MYSQL_HOST": host, "MYSQL_PORT": port, "MYSQL_USER": cfg.User, "MYSQL_PASSWORD": cfg.Passwd, "MYSQL_DATABASE": schema} {
		t.Setenv(key, value)
	}
	s, err := OpenMySQL()
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	if _, err := s.db.Exec("CREATE TABLE clock_test (id INT PRIMARY KEY, explicit_time TIMESTAMP, default_time TIMESTAMP DEFAULT CURRENT_TIMESTAMP)"); err != nil {
		t.Fatal(err)
	}
	now := time.Now().UTC().Truncate(time.Second)
	if _, err := s.db.Exec("INSERT INTO clock_test (id,explicit_time) VALUES (1,?)", now); err != nil {
		t.Fatal(err)
	}
	var explicit, generated time.Time
	var zone string
	if err := s.db.QueryRow("SELECT explicit_time,default_time,@@session.time_zone FROM clock_test").Scan(&explicit, &generated, &zone); err != nil {
		t.Fatal(err)
	}
	if !explicit.Equal(now) || generated.Sub(now) > 5*time.Second || generated.Before(now.Add(-time.Second)) || zone != "+00:00" {
		t.Fatalf("timestamps differ: explicit=%s generated=%s now=%s zone=%s", explicit, generated, now, zone)
	}
}
