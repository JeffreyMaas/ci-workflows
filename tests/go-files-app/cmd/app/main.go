// Test fixture for templates/go with MAIN=./cmd/app and FILES=sql: prints "ok" only when both
// shipped files are readable at their absolute paths.
package main

import (
	"fmt"
	"os"
	"strings"
)

func main() {
	a, err := os.ReadFile("/sql/check.sql")
	if err != nil {
		fmt.Println(err)
		os.Exit(1)
	}
	b, err := os.ReadFile("/sql/nested/check.sql")
	if err != nil {
		fmt.Println(err)
		os.Exit(1)
	}
	if strings.TrimSpace(string(a)) != "-- ok" || strings.TrimSpace(string(b)) != "-- ok" {
		fmt.Println("unexpected file contents")
		os.Exit(1)
	}
	fmt.Println("ok")
}
