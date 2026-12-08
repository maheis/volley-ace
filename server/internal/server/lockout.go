package server

import (
	"sync"
	"time"
)

const (
	maximumFailedAttempts = 5
	lockoutDuration       = 30 * time.Minute
	failureWindow         = 30 * time.Minute
	maximumTrackedIPs     = 100000
	maximumPINVerifiers   = 4
)

type attemptState struct {
	failedAttempts int
	windowStarted  time.Time
	blockedUntil   time.Time
}

type ipLockout struct {
	mu      sync.Mutex
	entries map[string]attemptState
	now     func() time.Time
	verify  chan struct{}
}

func newIPLockout() *ipLockout {
	return &ipLockout{
		entries: make(map[string]attemptState),
		now:     time.Now,
		verify:  make(chan struct{}, maximumPINVerifiers),
	}
}

func (limiter *ipLockout) pruneExpired(now time.Time) {
	for ip, state := range limiter.entries {
		if !state.blockedUntil.IsZero() {
			if !now.Before(state.blockedUntil) {
				delete(limiter.entries, ip)
			}
		} else if now.Sub(state.windowStarted) >= failureWindow {
			delete(limiter.entries, ip)
		}
	}
}

func (limiter *ipLockout) retryAfter(ip string) time.Duration {
	limiter.mu.Lock()
	defer limiter.mu.Unlock()

	now := limiter.now()
	state, found := limiter.entries[ip]
	if !found {
		if len(limiter.entries) >= maximumTrackedIPs {
			limiter.pruneExpired(now)
			if len(limiter.entries) >= maximumTrackedIPs {
				return lockoutDuration
			}
		}
		return 0
	}
	if now.Before(state.blockedUntil) {
		return state.blockedUntil.Sub(now)
	}
	if !state.blockedUntil.IsZero() {
		delete(limiter.entries, ip)
		return 0
	}
	if now.Sub(state.windowStarted) >= failureWindow {
		delete(limiter.entries, ip)
	}
	return 0
}

func (limiter *ipLockout) recordFailure(ip string) time.Duration {
	limiter.mu.Lock()
	defer limiter.mu.Unlock()

	now := limiter.now()
	limiter.pruneExpired(now)
	state := limiter.entries[ip]
	if state.windowStarted.IsZero() && len(limiter.entries) >= maximumTrackedIPs {
		return lockoutDuration
	}
	if !state.blockedUntil.IsZero() && now.Before(state.blockedUntil) {
		return state.blockedUntil.Sub(now)
	}
	if state.windowStarted.IsZero() || now.Sub(state.windowStarted) >= failureWindow {
		state = attemptState{windowStarted: now}
	}
	state.failedAttempts++
	if state.failedAttempts >= maximumFailedAttempts {
		state.blockedUntil = now.Add(lockoutDuration)
	}
	limiter.entries[ip] = state
	if state.blockedUntil.IsZero() {
		return 0
	}
	return lockoutDuration
}

func (limiter *ipLockout) recordSuccess(ip string) {
	limiter.mu.Lock()
	defer limiter.mu.Unlock()
	delete(limiter.entries, ip)
}
