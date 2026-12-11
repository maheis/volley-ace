package server

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"sync"
	"testing"
)

func TestPersonRegistryIsDurableIdempotentAndScoped(t *testing.T) {
	directory := filepath.Join(t.TempDir(), "people")
	registry, err := openPersonRegistry(directory)
	if err != nil {
		t.Fatal(err)
	}
	token := bytes.Repeat([]byte{0x42}, 32)
	first, err := registry.register(token)
	if err != nil || first.Value != "A" {
		t.Fatalf("first = %+v, %v", first, err)
	}
	retry, err := registry.register(token)
	if err != nil || retry != first {
		t.Fatalf("retry = %+v, %v", retry, err)
	}
	registry, err = openPersonRegistry(directory)
	if err != nil {
		t.Fatal(err)
	}
	retry, err = registry.register(token)
	if err != nil || retry != first {
		t.Fatalf("restart retry = %+v, %v", retry, err)
	}
	second, err := registry.register(bytes.Repeat([]byte{0x43}, 32))
	if err != nil || second.Value != "B" || second.ServerID != first.ServerID {
		t.Fatalf("second = %+v, %v", second, err)
	}
	other, err := openPersonRegistry(filepath.Join(t.TempDir(), "other"))
	if err != nil {
		t.Fatal(err)
	}
	otherFirst, err := other.register(token)
	if err != nil || otherFirst.Value != "A" || otherFirst.ServerID == first.ServerID {
		t.Fatal("independent servers must have different identities")
	}
	data, err := os.ReadFile(filepath.Join(directory, "registry.json"))
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(data, []byte("BBBBBBBB")) {
		t.Fatal("plaintext registration token persisted")
	}
	info, err := os.Stat(filepath.Join(directory, "registry.json"))
	if err != nil || info.Mode().Perm() != 0o600 {
		t.Fatalf("registry permissions: %v, %v", info, err)
	}
}

func TestPersonRegistryConcurrentRegistration(t *testing.T) {
	registry, err := openPersonRegistry(filepath.Join(t.TempDir(), "people"))
	if err != nil {
		t.Fatal(err)
	}
	const count = 60
	results := make(chan personReference, count)
	errors := make(chan error, count)
	var workers sync.WaitGroup
	for index := 0; index < count; index++ {
		workers.Add(1)
		go func(index int) {
			defer workers.Done()
			value, err := registry.register(bytes.Repeat([]byte{byte(index)}, 32))
			results <- value
			errors <- err
		}(index)
	}
	workers.Wait()
	close(results)
	close(errors)
	for err := range errors {
		if err != nil {
			t.Fatal(err)
		}
	}
	seen := make(map[string]bool)
	for result := range results {
		if seen[result.Value] {
			t.Fatalf("duplicate ID: %s", result.Value)
		}
		seen[result.Value] = true
	}
	if len(seen) != count || !seen["A"] || !seen["Z"] || !seen["AA"] || !seen["BA"] {
		t.Fatalf("unexpected IDs: %v", seen)
	}
}

func TestPersonRegistryRejectsInvalidAndCorruptedState(t *testing.T) {
	directory := filepath.Join(t.TempDir(), "people")
	registry, err := openPersonRegistry(directory)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := registry.register([]byte("short")); err == nil {
		t.Fatal("short token accepted")
	}
	state := registry.state
	state.LastIssued = 1
	state.Entries = map[string]uint64{string(bytes.Repeat([]byte{'a'}, 64)): 1, string(bytes.Repeat([]byte{'b'}, 64)): 1}
	data, err := json.Marshal(state)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(directory, "registry.json"), data, 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := openPersonRegistry(directory); err == nil {
		t.Fatal("duplicate identities accepted")
	}
}

func TestPersonRegistryDoesNotReinitializeMissingState(t *testing.T) {
	directory := filepath.Join(t.TempDir(), "people")
	registry, err := openPersonRegistry(directory)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := registry.register(bytes.Repeat([]byte{0x42}, 32)); err != nil {
		t.Fatal(err)
	}
	if err := os.Remove(filepath.Join(directory, "registry.json")); err != nil {
		t.Fatal(err)
	}
	if _, err := openPersonRegistry(directory); err == nil {
		t.Fatal("missing registry was silently reinitialized")
	}
}
