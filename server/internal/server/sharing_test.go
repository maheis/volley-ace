package server

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestTeamPublicationLifecycle(t *testing.T) {
	hash, err := hashPIN("ValidServerPin123")
	if err != nil {
		t.Fatal(err)
	}
	directory := t.TempDir()
	handler, err := NewHandlerWithSharing(hash, directory)
	if err != nil {
		t.Fatal(err)
	}
	payload := `{"type":"team-publication","formatVersion":1,"team":{"id":1,"name":"Team"}}`
	call := func(method, path, key, revision, body string) *httptest.ResponseRecorder {
		request := httptest.NewRequest(method, path, strings.NewReader(body))
		request.Header.Set("Authorization", "Bearer ValidServerPin123")
		request.Header.Set("X-Team-Key", key)
		request.Header.Set("If-Match", revision)
		result := httptest.NewRecorder()
		handler.ServeHTTP(result, request)
		return result
	}
	created := call(http.MethodPost, "/api/v1/teams", "", "", payload)
	if created.Code != http.StatusCreated {
		t.Fatalf("create: %d %s", created.Code, created.Body.String())
	}
	var credentials struct {
		ID       string `json:"id"`
		ReadPIN  string `json:"readPin"`
		WriteKey string `json:"writeKey"`
	}
	if err := json.Unmarshal(created.Body.Bytes(), &credentials); err != nil {
		t.Fatal(err)
	}
	if len(credentials.ReadPIN) != 8 || len(credentials.WriteKey) < 12 {
		t.Fatal("missing credentials")
	}
	path := "/api/v1/teams/" + credentials.ID
	aliasPath := "/api/v1/teams/" + credentials.ID[:16]
	if result := call(http.MethodGet, aliasPath, credentials.ReadPIN, "", ""); result.Code != http.StatusOK {
		t.Fatalf("short team ID: %d %s", result.Code, result.Body.String())
	}
	if result := call(http.MethodGet, path, "wrong", "", ""); result.Code != http.StatusForbidden {
		t.Fatal(result.Code)
	}
	read := call(http.MethodGet, path, credentials.ReadPIN, "", "")
	if read.Code != http.StatusOK || strings.Contains(read.Body.String(), "Hash") || strings.Contains(read.Body.String(), credentials.WriteKey) {
		t.Fatalf("read leaked credentials or failed: %s", read.Body.String())
	}
	if result := call(http.MethodPut, path, credentials.ReadPIN, "1", payload); result.Code != http.StatusForbidden {
		t.Fatal("reader can write")
	}
	if result := call(http.MethodDelete, path, credentials.ReadPIN, "1", ""); result.Code != http.StatusForbidden {
		t.Fatal("reader can delete")
	}
	if result := call(http.MethodPut, path, credentials.WriteKey, "0", payload); result.Code != http.StatusConflict {
		t.Fatal("stale revision accepted")
	}
	if result := call(http.MethodPut, path, credentials.WriteKey, "1", payload); result.Code != http.StatusOK {
		t.Fatalf("update: %d", result.Code)
	}
	handler, err = NewHandlerWithSharing(hash, directory)
	if err != nil {
		t.Fatal(err)
	}
	if result := call(http.MethodGet, path, credentials.ReadPIN, "", ""); result.Code != http.StatusOK || !strings.Contains(result.Body.String(), `"revision":2`) {
		t.Fatal("restart lost publication")
	}
	if result := call(http.MethodDelete, path, credentials.WriteKey, "2", ""); result.Code != http.StatusNoContent {
		t.Fatal("owner cannot delete")
	}
	revoked := call(http.MethodGet, path, credentials.ReadPIN, "", "")
	if revoked.Code != http.StatusGone || !strings.Contains(revoked.Body.String(), `"code":"team_publication_revoked"`) ||
		!strings.Contains(revoked.Body.String(), credentials.ID) || strings.Contains(revoked.Body.String(), "Team") {
		t.Fatalf("revocation response: %d %s", revoked.Code, revoked.Body.String())
	}
	if result := call(http.MethodGet, path, "wrong", "", ""); result.Code != http.StatusForbidden {
		t.Fatal("revocation disclosed without team access")
	}
	if result := call(http.MethodDelete, path, credentials.WriteKey, "2", ""); result.Code != http.StatusGone {
		t.Fatal("repeated delete did not report revocation")
	}
	retry := httptest.NewRequest(http.MethodPost, "/api/v1/teams", strings.NewReader(payload))
	retry.Header.Set("Authorization", "Bearer ValidServerPin123")
	retry.Header.Set("X-Team-ID", credentials.ID)
	retry.Header.Set("X-Team-Key", credentials.WriteKey)
	retry.Header.Set("X-Team-Read-PIN", credentials.ReadPIN)
	retryResult := httptest.NewRecorder()
	handler.ServeHTTP(retryResult, retry)
	if retryResult.Code != http.StatusGone {
		t.Fatal("revoked team was recreated by an upload retry")
	}
	tombstone, err := os.ReadFile(filepath.Join(directory, credentials.ID+".json"))
	if err != nil {
		t.Fatal(err)
	}
	var saved map[string]json.RawMessage
	if err := json.Unmarshal(tombstone, &saved); err != nil {
		t.Fatal(err)
	}
	if _, ok := saved["payload"]; ok {
		t.Fatal("revoked team payload retained")
	}
	handler, err = NewHandlerWithSharing(hash, directory)
	if err != nil {
		t.Fatal(err)
	}
	if result := call(http.MethodGet, path, credentials.ReadPIN, "", ""); result.Code != http.StatusGone {
		t.Fatal("revocation lost after restart")
	}
}

func TestPublicationRejectsGlobalData(t *testing.T) {
	if validPublicationPayload(json.RawMessage(`{"type":"team-publication","formatVersion":1,"team":{"id":1},"settings":{"serverPin":"secret"}}`)) {
		t.Fatal("global settings accepted")
	}
	if validPublicationPayload(json.RawMessage(`{"type":"full","formatVersion":1,"team":{"id":1}}`)) {
		t.Fatal("full backup accepted")
	}
}

func TestFirstPublicationRetryAndTeamLockout(t *testing.T) {
	hash, err := hashPIN(testPIN)
	if err != nil {
		t.Fatal(err)
	}
	handler, err := NewHandlerWithSharing(hash, t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	id := strings.Repeat("a", 32)
	readPIN := "01234567"
	writeKey := "Va1!" + strings.Repeat("secret", 8)
	payload := `{"type":"team-publication","formatVersion":1,"team":{"id":1,"name":"Team"}}`
	create := func() *httptest.ResponseRecorder {
		request := httptest.NewRequest(http.MethodPost, "/api/v1/teams", strings.NewReader(payload))
		request.Header.Set("Authorization", "Bearer "+testPIN)
		request.Header.Set("X-Team-ID", id)
		request.Header.Set("X-Team-Key", writeKey)
		request.Header.Set("X-Team-Read-PIN", readPIN)
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, request)
		return response
	}
	if response := create(); response.Code != http.StatusCreated {
		t.Fatalf("create: %d", response.Code)
	}
	if response := create(); response.Code != http.StatusOK || !strings.Contains(response.Body.String(), `"revision":1`) {
		t.Fatal("first publication retry was not idempotent")
	}
	for attempt := 0; attempt < 6; attempt++ {
		request := httptest.NewRequest(http.MethodGet, "/api/v1/teams/"+id, nil)
		request.Header.Set("Authorization", "Bearer "+testPIN)
		request.Header.Set("X-Team-Key", "wrong")
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, request)
		if attempt < 5 && response.Code != http.StatusForbidden {
			t.Fatalf("attempt %d: %d", attempt, response.Code)
		}
		if attempt == 5 && response.Code != http.StatusTooManyRequests {
			t.Fatal("team attempts were not blocked")
		}
	}
}
