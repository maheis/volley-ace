package server

import (
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"math/big"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

const maxPublicationBytes = 32 << 20

var publicationIDPattern = regexp.MustCompile(`^[a-f0-9]{32}$`)
var publicationAliasPattern = regexp.MustCompile(`^[a-f0-9]{16}$`)

type publication struct {
	ID        string          `json:"id"`
	Revision  int64           `json:"revision"`
	UpdatedAt time.Time       `json:"updatedAt"`
	Payload   json.RawMessage `json:"payload,omitempty"`
	ReadHash  string          `json:"readHash,omitempty"`
	WriteHash string          `json:"writeHash,omitempty"`
	Revoked   bool            `json:"revoked,omitempty"`
}

type publicationStore struct {
	directory string
	mu        sync.Mutex
	limiter   *ipLockout
}

func newPublicationStore(directory string) (*publicationStore, error) {
	if err := os.MkdirAll(directory, 0o700); err != nil {
		return nil, err
	}
	info, err := os.Lstat(directory)
	if err != nil || !info.IsDir() || info.Mode()&os.ModeSymlink != 0 {
		return nil, errors.New("publication directory must be a regular directory")
	}
	if err := os.Chmod(directory, 0o700); err != nil {
		return nil, err
	}
	return &publicationStore{directory: directory, limiter: newIPLockout()}, nil
}

func validPublicationPayload(payload json.RawMessage) bool {
	var fields map[string]json.RawMessage
	if json.Unmarshal(payload, &fields) != nil {
		return false
	}
	allowed := map[string]bool{"type": true, "formatVersion": true, "exportedAt": true,
		"team": true, "teams": true, "teamId": true, "people": true, "matchStats": true,
		"training": true, "trainingPlans": true, "trainingExercises": true}
	for key := range fields {
		if !allowed[key] {
			return false
		}
	}
	var kind string
	var version int
	var team map[string]json.RawMessage
	return json.Unmarshal(fields["type"], &kind) == nil && kind == "team-publication" &&
		json.Unmarshal(fields["formatVersion"], &version) == nil && version == 1 &&
		json.Unmarshal(fields["team"], &team) == nil && len(team) > 0
}

func (store *publicationStore) save(value publication) error {
	file, err := os.CreateTemp(store.directory, ".publication-*")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	if err := json.NewEncoder(file).Encode(value); err != nil {
		file.Close()
		return err
	}
	if err := file.Sync(); err != nil {
		file.Close()
		return err
	}
	if err := file.Close(); err != nil {
		return err
	}
	return os.Rename(file.Name(), filepath.Join(store.directory, value.ID+".json"))
}

func (store *publicationStore) load(id string) (publication, error) {
	var value publication
	if publicationAliasPattern.MatchString(id) {
		matches, err := os.ReadDir(store.directory)
		if err != nil {
			return value, err
		}
		resolved := ""
		for _, entry := range matches {
			name := entry.Name()
			if entry.Type().IsRegular() && strings.HasPrefix(name, id+"") && strings.HasSuffix(name, ".json") {
				candidate := strings.TrimSuffix(name, ".json")
				if publicationIDPattern.MatchString(candidate) && strings.HasPrefix(candidate, id) {
					if resolved != "" {
						return value, os.ErrNotExist
					}
					resolved = candidate
				}
			}
		}
		if resolved == "" {
			return value, os.ErrNotExist
		}
		id = resolved
	}
	if !publicationIDPattern.MatchString(id) {
		return value, os.ErrNotExist
	}
	path := filepath.Join(store.directory, id+".json")
	info, err := os.Lstat(path)
	if err != nil {
		return value, err
	}
	if !info.Mode().IsRegular() {
		return value, errors.New("invalid publication file")
	}
	bytes, err := os.ReadFile(path)
	if err != nil {
		return value, err
	}
	err = json.Unmarshal(bytes, &value)
	return value, err
}

func publicPublication(value publication) publication {
	value.ReadHash = ""
	value.WriteHash = ""
	return value
}

func writeJSON(writer http.ResponseWriter, status int, value any) {
	writer.Header().Set("Content-Type", "application/json")
	writer.Header().Set("Cache-Control", "no-store")
	writer.WriteHeader(status)
	_ = json.NewEncoder(writer).Encode(value)
}

func readPublicationPayload(writer http.ResponseWriter, request *http.Request) (json.RawMessage, bool) {
	bytes, err := io.ReadAll(http.MaxBytesReader(writer, request.Body, maxPublicationBytes))
	if err != nil {
		writeError(writer, http.StatusRequestEntityTooLarge, "publication too large or unreadable")
		return nil, false
	}
	if !validPublicationPayload(bytes) {
		writeError(writer, http.StatusBadRequest, "invalid team publication")
		return nil, false
	}
	return bytes, true
}

func (store *publicationStore) register(mux *http.ServeMux) {
	mux.HandleFunc("POST /api/v1/teams", func(writer http.ResponseWriter, request *http.Request) {
		payload, valid := readPublicationPayload(writer, request)
		if !valid {
			return
		}
		idBytes := make([]byte, 16)
		secretBytes := make([]byte, 32)
		if _, err := rand.Read(idBytes); err != nil {
			writeError(writer, http.StatusInternalServerError, "cannot generate credentials")
			return
		}
		if _, err := rand.Read(secretBytes); err != nil {
			writeError(writer, http.StatusInternalServerError, "cannot generate credentials")
			return
		}
		pinNumber, err := rand.Int(rand.Reader, big.NewInt(100000000))
		if err != nil {
			writeError(writer, http.StatusInternalServerError, "cannot generate credentials")
			return
		}
		readPIN := strconv.FormatInt(pinNumber.Int64()+100000000, 10)[1:]
		writeKey := "Va1!" + base64.RawURLEncoding.EncodeToString(secretBytes)
		id := hex.EncodeToString(idBytes)
		if requestedID := request.Header.Get("X-Team-ID"); requestedID != "" {
			id = requestedID
			readPIN = request.Header.Get("X-Team-Read-PIN")
			writeKey = request.Header.Get("X-Team-Key")
			if !publicationIDPattern.MatchString(id) || !regexp.MustCompile(`^[0-9]{8}$`).MatchString(readPIN) || len(writeKey) < 32 || len(writeKey) > 256 {
				writeError(writer, http.StatusBadRequest, "invalid publication credentials")
				return
			}
		}
		readHash, err := hashPIN(readPIN)
		if err != nil {
			writeError(writer, http.StatusInternalServerError, "cannot secure credentials")
			return
		}
		writeHash, err := hashPIN(writeKey)
		if err != nil {
			writeError(writer, http.StatusInternalServerError, "cannot secure credentials")
			return
		}
		value := publication{ID: id, Revision: 1,
			UpdatedAt: time.Now().UTC(), Payload: payload, ReadHash: readHash, WriteHash: writeHash}
		store.mu.Lock()
		if existing, loadErr := store.load(id); loadErr == nil {
			store.mu.Unlock()
			if !verifyPIN(existing.WriteHash, writeKey) || !verifyPIN(existing.ReadHash, readPIN) {
				writeError(writer, http.StatusForbidden, "publication already exists")
				return
			}
			if existing.Revoked {
				writeJSON(writer, http.StatusGone, map[string]string{
					"code": "team_publication_revoked", "id": existing.ID,
				})
				return
			}
			writeJSON(writer, http.StatusOK, publicPublication(existing))
			return
		} else if !errors.Is(loadErr, os.ErrNotExist) {
			store.mu.Unlock()
			writeError(writer, http.StatusInternalServerError, "cannot read publication")
			return
		}
		err = store.save(value)
		store.mu.Unlock()
		if err != nil {
			writeError(writer, http.StatusInternalServerError, "cannot persist publication")
			return
		}
		writeJSON(writer, http.StatusCreated, struct {
			publication
			ReadPIN  string `json:"readPin"`
			WriteKey string `json:"writeKey"`
		}{publicPublication(value), readPIN, writeKey})
	})
	mux.HandleFunc("/api/v1/teams/{id}", func(writer http.ResponseWriter, request *http.Request) {
		if request.Method != http.MethodGet && request.Method != http.MethodPut && request.Method != http.MethodDelete {
			writer.Header().Set("Allow", "GET, PUT, DELETE")
			writeError(writer, http.StatusMethodNotAllowed, "method not allowed")
			return
		}
		clientIP := requestClientIP(request)
		if store.limiter.retryAfter(clientIP) > 0 {
			writeError(writer, http.StatusTooManyRequests, "temporarily blocked")
			return
		}
		store.mu.Lock()
		defer store.mu.Unlock()
		value, err := store.load(request.PathValue("id"))
		if err != nil {
			store.limiter.recordFailure(clientIP)
			writeError(writer, http.StatusNotFound, "publication unavailable")
			return
		}
		key := request.Header.Get("X-Team-Key")
		writeAccess := verifyPIN(value.WriteHash, key)
		if !writeAccess && (request.Method != http.MethodGet || !verifyPIN(value.ReadHash, key)) {
			store.limiter.recordFailure(clientIP)
			writeError(writer, http.StatusForbidden, "invalid team access")
			return
		}
		store.limiter.recordSuccess(clientIP)
		if value.Revoked {
			writeJSON(writer, http.StatusGone, map[string]string{
				"code": "team_publication_revoked", "id": value.ID,
			})
			return
		}
		if request.Method == http.MethodGet {
			writeJSON(writer, http.StatusOK, publicPublication(value))
			return
		}
		if request.Header.Get("If-Match") != strconv.FormatInt(value.Revision, 10) {
			writeError(writer, http.StatusConflict, "publication revision changed; reload first")
			return
		}
		if request.Method == http.MethodDelete {
			value.Revoked = true
			value.Payload = nil
			value.UpdatedAt = time.Now().UTC()
			if err := store.save(value); err != nil {
				writeError(writer, http.StatusInternalServerError, "cannot delete publication")
				return
			}
			writer.WriteHeader(http.StatusNoContent)
			return
		}
		payload, valid := readPublicationPayload(writer, request)
		if !valid {
			return
		}
		value.Payload = payload
		value.Revision++
		value.UpdatedAt = time.Now().UTC()
		if err := store.save(value); err != nil {
			writeError(writer, http.StatusInternalServerError, "cannot persist publication")
			return
		}
		writeJSON(writer, http.StatusOK, publicPublication(value))
	})
}
