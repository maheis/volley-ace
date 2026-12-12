package server

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"sync"
)

const maxPersonRegistryBytes = 32 << 20

var registryHexPattern = regexp.MustCompile(`^[0-9a-f]{32}$`)
var registrationHashPattern = regexp.MustCompile(`^[0-9a-f]{64}$`)

type personRegistryState struct {
	Version    int               `json:"version"`
	ServerID   string            `json:"serverId"`
	LastIssued uint64            `json:"lastIssued"`
	Entries    map[string]uint64 `json:"entries"`
}

type personReference struct {
	ServerID string `json:"serverId"`
	Value    string `json:"value"`
}

type personRegistry struct {
	directory string
	mu        sync.Mutex
	state     personRegistryState
	failed    bool
}

func openPersonRegistry(directory string) (*personRegistry, error) {
	if err := os.MkdirAll(filepath.Dir(directory), 0o700); err != nil {
		return nil, err
	}
	created := false
	if err := os.Mkdir(directory, 0o700); err == nil {
		created = true
	} else if !errors.Is(err, os.ErrExist) {
		return nil, err
	}
	info, err := os.Lstat(directory)
	if err != nil || !info.IsDir() || info.Mode()&os.ModeSymlink != 0 {
		return nil, errors.New("person registry must be a regular directory")
	}
	if err := os.Chmod(directory, 0o700); err != nil {
		return nil, err
	}
	registry := &personRegistry{directory: directory}
	path := filepath.Join(directory, "registry.json")
	info, err = os.Lstat(path)
	if errors.Is(err, os.ErrNotExist) {
		if !created {
			return nil, errors.New("person registry is missing from existing directory; restore it from backup")
		}
		identifier := make([]byte, 16)
		if _, err := rand.Read(identifier); err != nil {
			return nil, err
		}
		registry.state = personRegistryState{Version: 1, ServerID: hex.EncodeToString(identifier), Entries: make(map[string]uint64)}
		if err := registry.save(registry.state); err != nil {
			return nil, err
		}
		return registry, nil
	}
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() || info.Size() > maxPersonRegistryBytes {
		return nil, errors.New("invalid person registry file")
	}
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	decoder := json.NewDecoder(io.LimitReader(file, maxPersonRegistryBytes+1))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&registry.state); err != nil {
		return nil, fmt.Errorf("decode person registry: %w", err)
	}
	if err := decoder.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		return nil, errors.New("person registry must contain exactly one JSON object")
	}
	if registry.state.Version != 1 || !registryHexPattern.MatchString(registry.state.ServerID) || registry.state.Entries == nil {
		return nil, errors.New("invalid person registry metadata")
	}
	seen := make(map[uint64]bool, len(registry.state.Entries))
	for tokenHash, number := range registry.state.Entries {
		if !registrationHashPattern.MatchString(tokenHash) || number == 0 || number > registry.state.LastIssued || seen[number] {
			return nil, errors.New("invalid or duplicate person registry entry")
		}
		seen[number] = true
	}
	return registry, nil
}

func (registry *personRegistry) save(state personRegistryState) error {
	file, err := os.CreateTemp(registry.directory, ".registry-*")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	if err := json.NewEncoder(file).Encode(state); err != nil {
		file.Close()
		return err
	}
	info, err := file.Stat()
	if err != nil {
		file.Close()
		return err
	}
	if info.Size() > maxPersonRegistryBytes {
		file.Close()
		return errors.New("person registry exceeds storage limit")
	}
	if err := file.Sync(); err != nil {
		file.Close()
		return err
	}
	if err := file.Close(); err != nil {
		return err
	}
	if err := os.Rename(file.Name(), filepath.Join(registry.directory, "registry.json")); err != nil {
		return err
	}
	directory, err := os.Open(registry.directory)
	if err != nil {
		registry.failed = true
		return err
	}
	defer directory.Close()
	if err := directory.Sync(); err != nil {
		registry.failed = true
		return err
	}
	return nil
}

func (registry *personRegistry) register(token []byte) (personReference, error) {
	if len(token) != 32 {
		return personReference{}, errors.New("registration token must be 32 bytes")
	}
	hash := sha256.Sum256(token)
	key := hex.EncodeToString(hash[:])
	registry.mu.Lock()
	defer registry.mu.Unlock()
	if registry.failed {
		return personReference{}, errors.New("person registry requires restart after a storage error")
	}
	if number, ok := registry.state.Entries[key]; ok {
		value, err := formatPersonID(number)
		return personReference{ServerID: registry.state.ServerID, Value: value}, err
	}
	if registry.state.LastIssued == math.MaxUint64 {
		return personReference{}, errors.New("person IDs exhausted")
	}
	next := personRegistryState{
		Version: registry.state.Version, ServerID: registry.state.ServerID,
		LastIssued: registry.state.LastIssued + 1,
		Entries:    make(map[string]uint64, len(registry.state.Entries)+1),
	}
	for existingKey, number := range registry.state.Entries {
		next.Entries[existingKey] = number
	}
	next.Entries[key] = next.LastIssued
	if err := registry.save(next); err != nil {
		return personReference{}, err
	}
	registry.state = next
	value, err := formatPersonID(next.LastIssued)
	return personReference{ServerID: next.ServerID, Value: value}, err
}

func (registry *personRegistry) lookup(value string) (personReference, bool) {
	registry.mu.Lock()
	defer registry.mu.Unlock()
	if registry.failed || len(value) == 0 || len(value) > 14 {
		return personReference{}, false
	}
	for _, number := range registry.state.Entries {
		id, err := formatPersonID(number)
		if err == nil && id == value {
			return personReference{ServerID: registry.state.ServerID, Value: id}, true
		}
	}
	return personReference{}, false
}

func (registry *personRegistry) registerRoutes(mux *http.ServeMux) {
	mux.HandleFunc("POST /api/v1/people", func(writer http.ResponseWriter, request *http.Request) {
		var input struct {
			Token string `json:"token"`
		}
		decoder := json.NewDecoder(http.MaxBytesReader(writer, request.Body, 4096))
		decoder.DisallowUnknownFields()
		if err := decoder.Decode(&input); err != nil {
			writeError(writer, http.StatusBadRequest, "invalid registration")
			return
		}
		if err := decoder.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
			writeError(writer, http.StatusBadRequest, "invalid registration")
			return
		}
		token, err := hex.DecodeString(input.Token)
		if err != nil || len(token) != 32 {
			writeError(writer, http.StatusBadRequest, "invalid registration")
			return
		}
		reference, err := registry.register(token)
		if err != nil {
			writeError(writer, http.StatusInternalServerError, "cannot register person")
			return
		}
		writeJSON(writer, http.StatusOK, reference)
	})
	mux.HandleFunc("GET /api/v1/people/{id}", func(writer http.ResponseWriter, request *http.Request) {
		reference, ok := registry.lookup(request.PathValue("id"))
		if !ok {
			writeError(writer, http.StatusNotFound, "person not found")
			return
		}
		writeJSON(writer, http.StatusOK, reference)
	})
}
