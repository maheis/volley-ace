package server

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

const testPIN = "ValidServerPin123"

func TestLoadConfigHashesPINAndKeepsItHashOnly(t *testing.T) {
	configPath := filepath.Join(t.TempDir(), "config.json")
	if err := os.WriteFile(configPath, []byte(`{"listen_address":"","server_pin":"`+testPIN+`"}`), 0o600); err != nil {
		t.Fatal(err)
	}

	config, err := LoadConfig(configPath)
	if err != nil {
		t.Fatalf("LoadConfig() error = %v", err)
	}
	if config.ListenAddress != defaultListenAddress {
		t.Fatalf("listen address = %q, want %q", config.ListenAddress, defaultListenAddress)
	}
	if config.ServerPIN == testPIN || !isArgon2idHash(config.ServerPIN) {
		t.Fatalf("server PIN was not replaced with an Argon2id hash")
	}
	if !verifyPIN(config.ServerPIN, testPIN) {
		t.Fatal("stored hash does not verify the configured PIN")
	}

	storedConfig, err := os.ReadFile(configPath)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(storedConfig), testPIN) {
		t.Fatal("plaintext PIN remains in the config file")
	}
	if info, err := os.Stat(configPath); err != nil {
		t.Fatal(err)
	} else if info.Mode().Perm() != 0o600 {
		t.Fatalf("config permissions = %o, want 600", info.Mode().Perm())
	}
}

func TestLoadConfigAcceptsHashWithoutRehashing(t *testing.T) {
	hash, err := hashPIN(testPIN)
	if err != nil {
		t.Fatal(err)
	}
	configPath := filepath.Join(t.TempDir(), "config.json")
	encoded, err := json.Marshal(Config{ListenAddress: "127.0.0.1:8443", ServerPIN: hash})
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(configPath, encoded, 0o644); err != nil {
		t.Fatal(err)
	}

	config, err := LoadConfig(configPath)
	if err != nil {
		t.Fatalf("LoadConfig() error = %v", err)
	}
	if config.ServerPIN != hash {
		t.Fatal("existing hash changed during config load")
	}
	if info, err := os.Stat(configPath); err != nil {
		t.Fatal(err)
	} else if info.Mode().Perm() != 0o600 {
		t.Fatalf("config permissions = %o, want 600", info.Mode().Perm())
	}
}

func TestLoadConfigRejectsSymlink(t *testing.T) {
	directory := t.TempDir()
	targetPath := filepath.Join(directory, "target.json")
	linkPath := filepath.Join(directory, "config.json")
	if err := os.WriteFile(targetPath, []byte(`{"server_pin":"ValidServerPin123"}`), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(targetPath, linkPath); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadConfig(linkPath); err == nil {
		t.Fatal("LoadConfig() accepted a symlink")
	}
}

func TestLoadConfigRejectsWeakPIN(t *testing.T) {
	configPath := filepath.Join(t.TempDir(), "config.json")
	if err := os.WriteFile(configPath, []byte(`{"server_pin":"weakpinonly"}`), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadConfig(configPath); err == nil {
		t.Fatal("LoadConfig() accepted a PIN without uppercase and digits")
	}
}

func TestLoadConfigRejectsPublicListenAddress(t *testing.T) {
	configPath := filepath.Join(t.TempDir(), "config.json")
	if err := os.WriteFile(configPath, []byte(`{"listen_address":"0.0.0.0:8443","server_pin":"ValidServerPin123"}`), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadConfig(configPath); err == nil {
		t.Fatal("LoadConfig() accepted a public listen address")
	}
}

func TestBearerAuthenticationAndStatusEndpoint(t *testing.T) {
	hash, err := hashPIN(testPIN)
	if err != nil {
		t.Fatal(err)
	}
	handler := NewHandler(hash)

	unauthorized := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodGet, "/api/v1/status", nil)
	request.RemoteAddr = "127.0.0.1:1234"
	handler.ServeHTTP(unauthorized, request)
	if unauthorized.Code != http.StatusUnauthorized {
		t.Fatalf("unauthenticated status = %d, want 401", unauthorized.Code)
	}

	response := httptest.NewRecorder()
	request = httptest.NewRequest(http.MethodGet, "/api/v1/status", nil)
	request.RemoteAddr = "127.0.0.1:1234"
	request.Header.Set("Authorization", "Bearer "+testPIN)
	handler.ServeHTTP(response, request)
	if response.Code != http.StatusOK {
		t.Fatalf("authenticated status = %d, want 200", response.Code)
	}
	if !strings.Contains(response.Body.String(), `"status":"ok"`) {
		t.Fatalf("unexpected status response: %s", response.Body.String())
	}
}

func TestFiveFailuresBlockIPAndSuccessResetsState(t *testing.T) {
	hash, err := hashPIN(testPIN)
	if err != nil {
		t.Fatal(err)
	}
	limiter := newIPLockout()
	now := time.Date(2026, 12, 8, 12, 0, 0, 0, time.UTC)
	limiter.now = func() time.Time { return now }
	handler := authenticate(hash, limiter, http.HandlerFunc(func(writer http.ResponseWriter, _ *http.Request) {
		writer.WriteHeader(http.StatusNoContent)
	}))
	for attempt := 1; attempt <= maximumFailedAttempts; attempt++ {
		response := httptest.NewRecorder()
		request := httptest.NewRequest(http.MethodGet, "/", nil)
		request.RemoteAddr = "192.0.2.15:4321"
		request.Header.Set("Authorization", "Bearer wrong")
		handler.ServeHTTP(response, request)
		if attempt < maximumFailedAttempts && response.Code != http.StatusUnauthorized {
			t.Fatalf("attempt %d status = %d, want 401", attempt, response.Code)
		}
		if attempt == maximumFailedAttempts && response.Code != http.StatusTooManyRequests {
			t.Fatalf("attempt %d status = %d, want 429", attempt, response.Code)
		}
	}

	blockedResponse := httptest.NewRecorder()
	blockedRequest := httptest.NewRequest(http.MethodGet, "/", nil)
	blockedRequest.RemoteAddr = "192.0.2.15:4321"
	blockedRequest.Header.Set("Authorization", "Bearer "+testPIN)
	handler.ServeHTTP(blockedResponse, blockedRequest)
	if blockedResponse.Code != http.StatusTooManyRequests {
		t.Fatalf("blocked valid request status = %d, want 429", blockedResponse.Code)
	}

	now = now.Add(lockoutDuration + time.Second)
	allowedResponse := httptest.NewRecorder()
	allowedRequest := httptest.NewRequest(http.MethodGet, "/", nil)
	allowedRequest.RemoteAddr = "192.0.2.15:4321"
	allowedRequest.Header.Set("Authorization", "Bearer "+testPIN)
	handler.ServeHTTP(allowedResponse, allowedRequest)
	if allowedResponse.Code != http.StatusNoContent {
		t.Fatalf("request after lockout status = %d, want 204", allowedResponse.Code)
	}
}

func TestRequestClientIPOnlyTrustsXRealIPFromLoopback(t *testing.T) {
	forwardedIP := "198.51.100.25"
	request := httptest.NewRequest(http.MethodGet, "/", nil)
	request.RemoteAddr = "192.0.2.10:1234"
	request.Header.Set("X-Real-IP", forwardedIP)
	if got := requestClientIP(request); got != "192.0.2.10" {
		t.Fatalf("untrusted forwarded IP = %q, want remote IP", got)
	}

	request.RemoteAddr = "127.0.0.1:8443"
	if got := requestClientIP(request); got != forwardedIP {
		t.Fatalf("trusted proxy IP = %q, want %q", got, forwardedIP)
	}
}
