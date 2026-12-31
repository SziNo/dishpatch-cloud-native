package pipeline

import (
	"fmt"
	"math"
	"regexp"
	"slices"
	"sort"
	"strings"
	"time"

	"github.com/SziNo/aiops-platform-template/apps/analyzer/internal/diagnosis"
	"github.com/SziNo/aiops-platform-template/apps/analyzer/internal/model"
)

// lookback is how far before the first alert a change or an error still counts as a possible cause.
const lookback = 15 * time.Minute

// slowQuery is a database call's time from which it counts as slow.
const slowQuery = 500 * time.Millisecond

// slowQueries: five or more of its database calls, and one in twenty at least, took half a second or more. A leak
// keeps the queries fast (Dishpatch: none that slow) and only the wait for a connection grows; slow queries are slow
// themselves (Dishpatch: 11 and 28 percent of the calls, up to 5 seconds), and a normal window has one or two.
func slowQueries(c *candidate) bool {
	return c.dbSlow >= 5 && c.dbSlow*20 >= c.dbSpans
}

// isDatabase: a span of a database call (the OpenTelemetry db.* attributes).
func isDatabase(s model.Span) bool {
	for _, key := range []string{"db.system", "db.system.name"} {
		if v, _ := s.Attributes[key].(string); v != "" {
			return true
		}
	}
	return false
}

// minSlow is the own time in slow traces below which slowness is no sign: one slow request in a window of normal ones
// is background (Dishpatch: one 1.1-second order made the api the "slowest" service of a stuck worker's incident).
const minSlow = 2 * time.Second

// Evidence is one fact a diagnosis rests on. The ids are cited in diagnosis.Cause.Evidence.
type Evidence struct {
	ID      string
	Kind    string // alert, change, event, log, trace
	Service string
	Time    time.Time
	Text    string
}

// Result is the diagnosis, the evidence behind it, and the ranked candidates (the model step gets the top ones).
type Result struct {
	Diagnosis  diagnosis.Diagnosis
	Evidence   []Evidence
	Candidates []Candidate
}

// Candidate is a service that may hold the cause, as the rules see it: its points, their guess of the kind and the
// first step, the time window, and the evidence that speaks for it.
type Candidate struct {
	Service  string
	Score    float64
	Category string
	Action   string
	From     time.Time
	To       *time.Time
	Deploy   *time.Time // its deploy just before the first alert, if any
	Alert    string     // the id of its earliest alert, if any
	Evidence []string
}

// candidate is one service that may hold the cause, with what speaks for it.
type candidate struct {
	service   string
	score     float64
	alerts    []model.Alert // its own alerts, in time order
	deploy    *model.Change // the last deploy of it before the first alert
	rollback  *model.Change // a rollback of it after that deploy
	errorLogs int
	errorOrig int // failed traces in which its span is the deepest one with an error
	selfSlow  time.Duration
	event     string // the strongest Kubernetes event about it: oom, crash, unhealthy
	newcomer  bool   // started during the window without having run before: a job, another workload
	firstSign time.Time
	evidence  []string
	calledBy  map[string]bool
	callsInto map[string]bool
	down      int // answers that say it is not there: calls to it with no answer, its own 502, 503, 504
	failed    int // answers that say it is there but fails: its own 500s
	dbSpans   int // its database calls in the traces
	dbSlow    int // of them, the ones that took half a second or more
	poolLogs  int // error lines that say a connection pool ran out
}

// Rules is steps 1-3 of the design: one case per snapshot, the topology and the changes, a ranking by rules.
func Rules(inc *model.Incident) Result {
	inc = canonical(inc)
	var r Result
	d := diagnosis.Diagnosis{Format: diagnosis.Format, Incident: inc.ID, Verdict: "no_incident", Confidence: 0.7}
	addEvidence := func(kind, service string, at time.Time, text string) string {
		id := fmt.Sprintf("ev-%d", len(r.Evidence)+1)
		r.Evidence = append(r.Evidence, Evidence{ID: id, Kind: kind, Service: service, Time: at, Text: text})
		return id
	}

	// Step 1: the case. A snapshot is one window; its alerts, deduplicated by name and service, are one case.
	alerts := slices.Clone(inc.Alerts)
	sort.SliceStable(alerts, func(i, j int) bool { return alerts[i].FiredAt.Before(alerts[j].FiredAt) })
	for _, a := range alerts {
		d.Alerts = append(d.Alerts, diagnosis.AlertRole{ID: a.ID, Role: "symptom"})
	}
	if len(alerts) == 0 {
		r.Diagnosis = d
		return r
	}
	d.Verdict, d.Confidence = "incident", 0.8
	start := alerts[0].FiredAt
	from := start.Add(-lookback)

	cands := map[string]*candidate{}
	get := func(service string) *candidate {
		if service == "" {
			service = "platform"
		}
		c, ok := cands[service]
		if !ok {
			c = &candidate{service: service, calledBy: map[string]bool{}, callsInto: map[string]bool{}}
			cands[service] = c
		}
		return c
	}
	sign := func(c *candidate, at time.Time) {
		if c.firstSign.IsZero() || at.Before(c.firstSign) {
			c.firstSign = at
		}
	}

	// Step 2a: the topology, from the traces: who calls whom.
	for _, t := range inc.Traces {
		byID := map[string]model.Span{}
		for _, s := range t.Spans {
			byID[s.ID] = s
		}
		for _, s := range t.Spans {
			if p, ok := byID[s.ParentID]; ok && p.Service != s.Service && p.Service != "" && s.Service != "" {
				get(p.Service).callsInto[s.Service] = true
				get(s.Service).calledBy[p.Service] = true
			}
			if isDatabase(s) && s.Service != "" {
				c := get(s.Service)
				c.dbSpans++
				if s.Duration >= slowQuery {
					c.dbSlow++
				}
			}
		}
	}

	// Step 2b: what changed. Deploys before the first alert, rollbacks after them, starts, Kubernetes events.
	running := map[string]bool{}
	for i := range inc.Changes {
		ch := &inc.Changes[i]
		switch ch.Kind {
		case "running":
			running[ch.Service] = true
		case "deploy":
			if !ch.Time.Before(from) && !ch.Time.After(start) {
				c := get(ch.Service)
				c.deploy, c.rollback = ch, nil
				c.evidence = append(c.evidence, addEvidence("change", ch.Service, ch.Time,
					fmt.Sprintf("deploy of %s: %s %s -> %s", ch.Service, ch.Setting, deref(ch.From), deref(ch.To))))
				sign(c, ch.Time)
			}
		case "rollback":
			if c := cands[ch.Service]; c != nil && c.deploy != nil && ch.Time.After(c.deploy.Time) {
				c.rollback = ch
			}
		case "start":
			if !running[ch.Service] && !ch.Time.Before(from) && !ch.Time.After(start) {
				c := get(ch.Service)
				c.newcomer = true
				c.evidence = append(c.evidence, addEvidence("change", ch.Service, ch.Time,
					fmt.Sprintf("%s started during the window, and was not running before", ch.Service)))
				sign(c, ch.Time)
			}
			running[ch.Service] = true
		case "event":
			if ch.Time.Before(from) {
				continue
			}
			kind := eventKind(ch.Reason)
			if kind == "" {
				continue
			}
			c := get(serviceOfEvent(ch, inc.Services))
			if strength(kind) > strength(c.event) {
				c.event = kind
			}
			c.evidence = append(c.evidence, addEvidence("event", c.service, ch.Time,
				fmt.Sprintf("Kubernetes %s on %s: %s", ch.Reason, ch.Object, ch.Message)))
			sign(c, ch.Time)
		}
	}

	known := map[string]bool{}
	for _, t := range inc.Traces {
		for _, s := range t.Spans {
			known[s.Service] = true
		}
	}
	for _, a := range alerts {
		known[a.Service] = true
	}

	// Step 2c: the signals of each service: its alerts, its error logs, where errors start in traces, slow spans.
	for _, a := range alerts {
		// An alert measured on one service about another one it depends on (a circuit breaker opened towards the
		// payment provider, measured in the api) names that one in a "dependency" label: it counts for that one.
		service, text := a.Service, fmt.Sprintf("alert %s fired on %s", a.Name, a.Service)
		if dep := a.Labels["dependency"]; dep != "" {
			if d := resolveService(dep, known); d != "" && d != a.Service {
				service, text = d, fmt.Sprintf("alert %s fired on %s about its dependency %s", a.Name, a.Service, d)
			}
		}
		c := get(service)
		c.alerts = append(c.alerts, a)
		c.evidence = append(c.evidence, addEvidence("alert", service, a.FiredAt, text))
		sign(c, a.FiredAt)
	}
	logEvidence := map[string]int{}
	for _, l := range inc.Logs {
		if l.Time.Before(from) || l.Time.After(start.Add(5*time.Minute)) || !isError(l.Level) {
			continue
		}
		c := get(l.Service)
		c.errorLogs++
		if poolExhausted.MatchString(logText(l)) {
			c.poolLogs++
		}
		switch code := logStatus(l); {
		case code == 502 || code == 503 || code == 504:
			c.down++
		case code >= 500:
			c.failed++
		}
		sign(c, l.Time)
		if logEvidence[l.Service] < 2 { // two lines per service are enough to show the kind of error
			logEvidence[l.Service]++
			c.evidence = append(c.evidence, addEvidence("log", l.Service, l.Time, truncate(l.Message, 200)))
		}
	}
	traceEvidence := map[string]bool{}
	for _, t := range inc.Traces {
		if t.Why == "failed" {
			if s, ok := deepestError(t); ok {
				service, text, down := errorOrigin(t, s, known)
				if service != "" {
					c := get(service)
					c.errorOrig++
					if down {
						c.down++
					} else {
						c.failed++
					}
					sign(c, s.Start)
					if !traceEvidence[service] {
						traceEvidence[service] = true
						c.evidence = append(c.evidence, addEvidence("trace", service, s.Start, text+", trace "+t.ID))
					}
				}
			}
		}
		if t.Why == "slow" {
			for service, self := range selfTimes(t, known) {
				get(service).selfSlow += self
			}
		}
	}

	// What tells the kind apart goes into the evidence too, so the model sees why the rules guessed it
	for _, c := range cands {
		if slowQueries(c) {
			c.evidence = append(c.evidence, addEvidence("trace", c.service, start,
				fmt.Sprintf("%d of %s's %d database calls took half a second or more: the queries are slow", c.dbSlow, c.service, c.dbSpans)))
		}
		if c.poolLogs >= 5 {
			c.evidence = append(c.evidence, addEvidence("log", c.service, start,
				fmt.Sprintf("%d error lines of %s say the connection pool ran out", c.poolLogs, c.service)))
		}
	}

	// Step 3: the ranking. Each signal adds to its service; the service with the most is the cause.
	totalErrors, totalOrig := 0, 0
	var slowest *candidate
	for _, c := range cands {
		totalErrors += c.errorLogs
		totalOrig += c.errorOrig
		if c.selfSlow >= minSlow && (slowest == nil || c.selfSlow > slowest.selfSlow) {
			slowest = c
		}
	}
	// The service whose errors started first: errors spread from the cause to the others, rarely the other way.
	var firstErr *candidate
	for _, c := range cands {
		if hasErrors(c) && !c.firstSign.IsZero() && (firstErr == nil || c.firstSign.Before(firstErr.firstSign)) {
			firstErr = c
		}
	}
	for _, c := range cands {
		if c == firstErr {
			c.score++
		}
		names := map[string]bool{}
		for _, a := range c.alerts {
			names[a.Name] = true
		}
		c.score += math.Min(float64(len(names)), 2)
		if len(c.alerts) > 0 && c.alerts[0].ID == alerts[0].ID {
			c.score++
		}
		if c.deploy != nil {
			c.score += 3
		}
		if c.newcomer && len(c.alerts) == 0 {
			c.score += 2.5
		}
		switch c.event {
		case "oom", "crash":
			c.score += 3
		case "unhealthy":
			c.score += 0.5
		}
		// Errors count fully where the incident is: in a service that alerts, or one called by a service that alerts.
		// Elsewhere they are background (a service that always fails a little) and count half.
		weight := 0.5
		if len(c.alerts) > 0 {
			weight = 1
		}
		for caller := range c.calledBy {
			if cc := cands[caller]; cc != nil && len(cc.alerts) > 0 {
				weight = 1
			}
		}
		if totalOrig > 0 {
			c.score += weight * 2 * float64(c.errorOrig) / float64(totalOrig)
		}
		if totalErrors > 0 {
			c.score += weight * 1.5 * float64(c.errorLogs) / float64(totalErrors)
		}
		if c == slowest {
			// Slow traces are sampled all the time; slowness far from every alert is mostly background.
			if weight == 1 {
				c.score += 2
			} else {
				c.score += 0.5
			}
		}
		// Downstream of the others: a service called by the ones that alert, with signs of its own.
		if hasOwnSigns(c) {
			for caller := range c.calledBy {
				if cc := cands[caller]; cc != nil && len(cc.alerts) > 0 {
					c.score++
					break
				}
			}
		}
		// The call direction: errors flow up the calls. A service with signs of its own that calls another one with
		// signs of its own is more likely the victim than the cause; the deepest one with signs is the likely cause.
		if hasErrors(c) {
			sickCallee, sickCaller := false, false
			for callee := range c.callsInto {
				if cc := cands[callee]; cc != nil && hasErrors(cc) {
					sickCallee = true
				}
			}
			for caller := range c.calledBy {
				if cc := cands[caller]; cc != nil && (hasErrors(cc) || len(cc.alerts) > 0) {
					sickCaller = true
				}
			}
			switch {
			case sickCallee:
				c.score -= 1.5
			case sickCaller:
				c.score += 2
			}
		}
	}

	ranked := make([]*candidate, 0, len(cands))
	for _, c := range cands {
		ranked = append(ranked, c)
	}
	sort.SliceStable(ranked, func(i, j int) bool {
		if ranked[i].score != ranked[j].score {
			return ranked[i].score > ranked[j].score
		}
		return ranked[i].service < ranked[j].service
	})
	for _, c := range ranked {
		category, action := classify(c, slowest)
		cand := Candidate{Service: c.service, Score: c.score, Category: category, Action: action, From: c.firstSign, Evidence: c.evidence}
		if cand.From.IsZero() {
			cand.From = start // only slowness in sampled traces: no time of its own, the incident's start
		}
		if c.deploy != nil {
			t := c.deploy.Time
			cand.From, cand.Deploy = t, &t
		}
		if c.rollback != nil {
			t := c.rollback.Time
			cand.To = &t
		} else if last := lastResolved(c.alerts); last != nil {
			cand.To = last
		}
		if len(c.alerts) > 0 {
			cand.Alert = c.alerts[0].ID
		}
		r.Candidates = append(r.Candidates, cand)
	}
	top := r.Candidates[0]
	cause := diagnosis.Cause{
		Service: top.Service, Category: top.Category, Action: top.Action, From: top.From, To: top.To,
		Confidence: math.Max(0.3, math.Min(0.9, 0.3+0.08*top.Score)), Evidence: top.Evidence,
		Explanation: explain(ranked[0], top.Category),
	}
	r.Diagnosis = Complete(d, inc, cause, top)
	return r
}

// Complete fills in what follows from the chosen cause: its earliest alert is the "cause" alert (none when it has no
// alert), and its deploy just before the first alert is the guilty one when the cause is a release or a setting.
func Complete(d diagnosis.Diagnosis, inc *model.Incident, cause diagnosis.Cause, c Candidate) diagnosis.Diagnosis {
	d.Causes = []diagnosis.Cause{cause}
	for i := range d.Alerts {
		d.Alerts[i].Role = "symptom"
		if c.Alert != "" && d.Alerts[i].ID == c.Alert {
			d.Alerts[i].Role = "cause"
		}
	}
	d.Changes = nil
	for _, ch := range inc.Changes {
		if ch.IsDeploy() {
			guilty := ch.Kind == "deploy" && c.Deploy != nil && ch.Time.Equal(*c.Deploy) &&
				(cause.Category == "bad_release" || cause.Category == "bad_configuration")
			d.Changes = append(d.Changes, diagnosis.ChangeGuilt{Time: ch.Time, IsCause: guilty})
		}
	}
	return d
}

func classify(c, slowest *candidate) (string, string) {
	switch {
	case c.deploy != nil && c.deploy.Setting == "version":
		return "bad_release", "rollback"
	case c.deploy != nil:
		return "bad_configuration", "rollback"
	case c.event == "oom":
		return "memory_leak", "restart"
	case c.newcomer && len(c.alerts) == 0:
		return "resource_contention", "stop_job"
	case slowQueries(c):
		// Before the alert words: slow queries hold their connections, so the pool runs out with them too, and
		// "pool exhausted" alone would say leak. The queries' own time tells the two apart (Dishpatch, 2026-12-31).
		return "slow_query", "fix_code"
	}
	if category, action := fromAlertNames(c.alerts); category != "" {
		return category, action
	}
	if c.poolLogs >= 5 {
		return "connection_leak", "restart" // its own errors say the pool ran out, and the queries are not slow
	}
	if c.event == "crash" {
		return "unavailable", "restart"
	}
	switch {
	case (c.errorOrig > 0 || c.errorLogs > 0) && c.down > c.failed:
		return "unavailable", "restart" // it does not answer: down, refusing, 503s
	case c.errorOrig > 0 || c.errorLogs > 0:
		return "errors", "restart"
	case c == slowest:
		if len(c.alerts) == 0 && len(c.callsInto) == 0 {
			return "slow_responses", "contact_provider" // only called, never calling: a dependency
		}
		return "slow_responses", "scale_out"
	}
	return "unknown", "restart"
}

func explain(c *candidate, category string) string {
	var parts []string
	if c.deploy != nil {
		parts = append(parts, "it was deployed just before the first alert")
	}
	if c.errorOrig > 0 {
		parts = append(parts, fmt.Sprintf("failed requests start in it (%d traces)", c.errorOrig))
	}
	if c.errorLogs > 0 {
		parts = append(parts, fmt.Sprintf("it logged %d errors", c.errorLogs))
	}
	if c.newcomer {
		parts = append(parts, "it started during the window")
	}
	if c.event != "" {
		parts = append(parts, "Kubernetes reported "+c.event)
	}
	if len(parts) == 0 {
		parts = append(parts, "its alert came first")
	}
	return fmt.Sprintf("%s (%s): %s.", c.service, category, strings.Join(parts, "; "))
}

// hasErrors: errors of its own (failed spans that start in it, error logs, a crash or an OOM), not just slowness.
func hasErrors(c *candidate) bool {
	return c.errorOrig > 0 || c.errorLogs > 0 || c.event == "oom" || c.event == "crash"
}

func hasOwnSigns(c *candidate) bool {
	return c.errorOrig > 0 || c.errorLogs > 0 || c.selfSlow >= minSlow || c.event != ""
}

// errorOrigin: the service a failed trace's error belongs to, and the evidence text. Usually the deepest failed span's
// own service. But a client call that failed with no answer at all (no span of the callee: it was down, refused or
// timed out) is the callee's error, not the caller's: the call direction (Dishpatch's live session: the api was
// blamed for the payment provider being down). And a failed call of an outside client (a load generator, a browser:
// the trace's root, calling an address that is none of the services) is a symptom: it counts for no one.
func errorOrigin(t model.Trace, s model.Span, known map[string]bool) (service, text string, down bool) {
	if s.Kind != "client" {
		code := statusCode(s)
		return s.Service, fmt.Sprintf("errors start in %s (%s)", s.Service, s.Name), code == 502 || code == 503 || code == 504
	}
	var child *model.Span
	for i := range t.Spans {
		if t.Spans[i].ParentID == s.ID {
			child = &t.Spans[i]
			break
		}
	}
	if child == nil {
		if p := peerService(s, known); p != "" && p != s.Service {
			return p, fmt.Sprintf("calls from %s to %s fail without an answer (%s)", s.Service, p, s.Name), true
		}
	} else if code := statusCode(*child); child.Service != s.Service && (code >= 500 || code == 499 || code == 0) {
		// The callee answered with a server error without marking its span, or never finished its answer (499: the
		// caller gave up waiting, 0: no answer recorded): its fault all the same. A 2xx or 4xx answer that the caller
		// still failed on stays the caller's.
		return child.Service, fmt.Sprintf("calls from %s to %s fail (%s answered %d)", s.Service, child.Service, child.Name, code),
			code != 500 && code < 505
	}
	if s.ParentID == "" {
		return "", "", false // an outside client's failed call: a symptom only, the services' own spans show the cause
	}
	return s.Service, fmt.Sprintf("errors start in %s (%s)", s.Service, s.Name), false
}

// deepestError: the failed span none of whose children failed: where the error starts.
func deepestError(t model.Trace) (model.Span, bool) {
	failedChild := map[string]bool{}
	for _, s := range t.Spans {
		if isFault(s) && s.ParentID != "" {
			failedChild[s.ParentID] = true
		}
	}
	var best model.Span
	found := false
	for _, s := range t.Spans {
		if isFault(s) && !failedChild[s.ID] && (!found || s.Start.Before(best.Start)) {
			best, found = s, true
		}
	}
	return best, found
}

// isFault: a failed span that is a fault of the system. A 4xx answer (a declined card, a missing page, a bad request)
// is marked as an error on the client side, but it is the request's problem, not a broken service: in Dishpatch the
// payment provider's normal declines (402) made the api look broken in every incident. A timeout (408) and a
// throttle (429) stay faults.
func isFault(s model.Span) bool {
	if !s.Error {
		return false
	}
	code := statusCode(s)
	return code < 400 || code >= 500 || code == 408 || code == 429
}

// statusCode: the span's HTTP status, 0 when it has none.
func statusCode(s model.Span) int {
	for _, key := range []string{"http.response.status_code", "http.status_code"} {
		code := 0
		switch v := s.Attributes[key].(type) {
		case float64:
			code = int(v)
		case int:
			code = v
		case string:
			_, _ = fmt.Sscanf(v, "%d", &code)
		}
		if code != 0 {
			return code
		}
	}
	return 0
}

// selfTimes: each service's own time in a trace, its spans' durations minus their children's. An outside client's
// root span (a load generator calling the public address) is left out: its own time is the way in, not a service.
func selfTimes(t model.Trace, known map[string]bool) map[string]time.Duration {
	children := map[string]time.Duration{}
	for _, s := range t.Spans {
		if s.ParentID != "" {
			children[s.ParentID] += s.Duration
		}
	}
	out := map[string]time.Duration{}
	for _, s := range t.Spans {
		if s.ParentID == "" && s.Kind == "client" && peerService(s, known) == "" {
			continue
		}
		if self := s.Duration - children[s.ID]; self > 0 {
			out[s.Service] += self
		}
	}
	return out
}

func eventKind(reason string) string {
	switch reason {
	case "OOMKilling", "OOMKilled":
		return "oom"
	case "BackOff", "CrashLoopBackOff", "Failed", "NodeNotReady", "Evicted":
		return "crash"
	case "Unhealthy":
		return "unhealthy"
	}
	return ""
}

func strength(kind string) int {
	return map[string]int{"": 0, "unhealthy": 1, "crash": 2, "oom": 3}[kind]
}

// serviceOfEvent: the service a Kubernetes event is about, from its object (pod/cart-7d9f8-x2k4p is cart's); a node's
// event, or one that names no service, is the platform's.
func serviceOfEvent(ch *model.Change, services []string) string {
	if ch.Service != "" && ch.Service != "platform" {
		return ch.Service
	}
	name := ch.Object
	if i := strings.Index(name, "/"); i >= 0 {
		name = name[i+1:]
	}
	best := ""
	for _, s := range services {
		if strings.HasPrefix(name, s+"-") && len(s) > len(best) {
			best = s
		}
	}
	if best == "" {
		return "platform"
	}
	return best
}

func isError(level string) bool {
	switch strings.ToLower(level) {
	case "error", "fatal", "critical", "panic":
		return true
	}
	return false
}

func lastResolved(alerts []model.Alert) *time.Time {
	var last *time.Time
	for _, a := range alerts {
		if a.ResolvedAt == nil {
			return nil // one still fires: the cause still lasts
		}
		if last == nil || a.ResolvedAt.After(*last) {
			last = a.ResolvedAt
		}
	}
	return last
}

func deref(s *string) string {
	if s == nil {
		return "(not set)"
	}
	return *s
}

func truncate(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n] + "..."
}

// logStatus: the HTTP status a request log line records (a "status" or "status_code" field), 0 when none.
func logStatus(l model.LogLine) int {
	for _, key := range []string{"status", "status_code", "http.response.status_code"} {
		switch v := l.Fields[key].(type) {
		case float64:
			return int(v)
		case int:
			return v
		}
	}
	return 0
}

// The words of alert names that tell what kind of problem it is. Alert names are written by people for people
// (DatabasePoolExhausted, DeliveriesFallingBehind), and their words are the common vocabulary of operations: the
// first match wins, in this order (a pool running out is a leak before it is errors).
var alertWords = []struct {
	pattern          *regexp.Regexp
	category, action string
}{
	{regexp.MustCompile(`\b(memory high|memory growing|memory leak|out of memory|oom killed|oom)\b`), "memory_leak", "restart"},
	{regexp.MustCompile(`\bpool (exhausted|full|starved|saturated)\b|\btoo many connections\b`), "connection_leak", "restart"},
	{regexp.MustCompile(`\b(dead letters?|poison)\b`), "bad_input", "remove_bad_input"},
	{regexp.MustCompile(`\b(falling behind|fell behind|stuck|stalled|not processing|not progressing)\b`), "stuck_work", "restart"},
	{regexp.MustCompile(`\b(backlog|messages old|start late|starts late|lag)\b`), "slow_processing", "scale_out"},
	{regexp.MustCompile(`\bslow quer(y|ies)\b`), "slow_query", "fix_code"},
	{regexp.MustCompile(`\b(connections unstable|connections dropp(ed|ing)|reconnect(s|ing)?)\b`), "dropped_connections", "restart"},
}

// poolExhausted: what the usual drivers write when no connection is left (Npgsql: "The connection pool has been
// exhausted", HikariCP: "Connection is not available", Go's pgx and database/sql and others: "too many connections").
var poolExhausted = regexp.MustCompile(`(?i)connection pool (has been |is )?exhausted|pool exhausted|connection is not available|too many (connections|clients)|remaining connection slots`)

// logText: a log line's message and its text fields (an exception is often a field, not the message).
func logText(l model.LogLine) string {
	var b strings.Builder
	b.WriteString(l.Message)
	for _, v := range l.Fields {
		if s, ok := v.(string); ok {
			b.WriteString(" ")
			b.WriteString(s)
		}
	}
	return b.String()
}

var camel = regexp.MustCompile(`([a-z0-9])([A-Z])`)

// fromAlertNames: the kind of problem the candidate's alert names say, "" when none of them says one.
func fromAlertNames(alerts []model.Alert) (string, string) {
	var words []string
	for _, a := range alerts {
		words = append(words, strings.ToLower(camel.ReplaceAllString(a.Name, "$1 $2")))
	}
	text := strings.Join(words, " | ")
	for _, w := range alertWords {
		if w.pattern.MatchString(text) {
			return w.category, w.action
		}
	}
	return "", ""
}
