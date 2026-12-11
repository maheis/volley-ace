package server

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestPersonRoutesRequireServerPINAndAreIdempotent(t *testing.T) {
	hash, err := hashPIN(testPIN)
	if err != nil {
		t.Fatal(err)
	}
	directory := t.TempDir()
	handler, err := NewHandlerWithSharing(hash, directory)
	if err != nil {
		t.Fatal(err)
	}
	request := func(method, path, body string, authenticated bool) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		if authenticated {
			req.Header.Set("Authorization", "Bearer "+testPIN)
		}
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, req)
		return response
	}
	body := `{"token":"` + strings.Repeat("ab", 32) + `"}`
	if response := request("POST", "/api/v1/people", body, false); response.Code != http.StatusUnauthorized {
		t.Fatal("unauthenticated registration accepted")
	}
	first := request("POST", "/api/v1/people", body, true)
	if first.Code != http.StatusOK {
		t.Fatalf("register: %d %s", first.Code, first.Body)
	}
	var reference personReference
	if err := json.Unmarshal(first.Body.Bytes(), &reference); err != nil {
		t.Fatal(err)
	}
	if reference.Value != "A" || len(reference.ServerID) != 32 || strings.Contains(first.Body.String(), "token") {
		t.Fatal("invalid or secret-bearing response")
	}
	retry := request("POST", "/api/v1/people", body, true)
	if retry.Body.String() != first.Body.String() {
		t.Fatal("retry produced different ID")
	}
	if response := request("GET", "/api/v1/people/A", "", true); response.Body.String() != first.Body.String() {
		t.Fatal("lookup mismatch")
	}
	if response := request("GET", "/api/v1/people/B", "", true); response.Code != http.StatusNotFound {
		t.Fatal("unknown ID accepted")
	}
	if response := request("POST", "/api/v1/people", `{"token":"x"}`, true); response.Code != http.StatusBadRequest {
		t.Fatal("invalid token accepted")
	}
	handler, err = NewHandlerWithSharing(hash, directory)
	if err != nil {
		t.Fatal(err)
	}
	if response := request("GET", "/api/v1/people/A", "", true); response.Body.String() != first.Body.String() {
		t.Fatal("identity changed across restart")
	}
}
