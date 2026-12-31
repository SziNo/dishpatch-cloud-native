package pipeline

import (
	"fmt"
	"testing"
	"time"

	"github.com/SziNo/aiops-platform-template/apps/analyzer/internal/model"
)

// The cases below are the patterns of Dishpatch's live session (2026-12-30), cut down to the spans and alerts that
// decide them. Each one was ranked wrong before.

var t0 = time.Date(2026, 12, 30, 17, 0, 0, 0, time.UTC)

func at(sec int) time.Time { return t0.Add(time.Duration(sec) * time.Second) }

func span(id, parent, service, name, kind string, failed bool, attrs map[string]any) model.Span {
	return model.Span{ID: id, ParentID: parent, Service: service, Name: name, Kind: kind, Start: at(0),
		Duration: 50 * time.Millisecond, Error: failed, Attributes: attrs}
}

func top(t *testing.T, inc *model.Incident) string {
	t.Helper()
	r := Rules(inc)
	if problems := r.Diagnosis.Validate(); len(problems) > 0 {
		t.Fatalf("invalid diagnosis: %v", problems)
	}
	if len(r.Diagnosis.Causes) == 0 {
		return ""
	}
	return r.Diagnosis.Causes[0].Service
}

// A callee that gives no answer (it is down) makes its caller's client span fail: the callee is the cause.
func TestCallWithoutAnswerBlamesTheCallee(t *testing.T) {
	var traces []model.Trace
	for i := range 5 {
		traces = append(traces, model.Trace{ID: string(rune('a' + i)), Why: "failed", Spans: []model.Span{
			span("s1", "", "shop-api", "POST /orders", "server", true, nil),
			span("s2", "s1", "shop-api", "POST", "client", true, map[string]any{"server.address": "payments"}),
		}})
	}
	traces = append(traces, model.Trace{ID: "ok", Why: "sample", Spans: []model.Span{
		span("s1", "", "shop-api", "POST /orders", "server", false, nil),
		span("s2", "s1", "shop-api", "POST", "client", false, map[string]any{"server.address": "payments"}),
		span("s3", "s2", "shop-payments", "POST /pay", "server", false, nil),
	}})
	inc := &model.Incident{ID: "down", From: at(-600), To: at(300), Traces: traces, Alerts: []model.Alert{
		{ID: "a1", Name: "ApiErrors", Service: "shop-api", FiredAt: at(10)},
		{ID: "a2", Name: "PaymentsDown", Service: "shop-payments", FiredAt: at(40)},
	}}
	if got := top(t, inc); got != "shop-payments" {
		t.Errorf("the cause is %q, want shop-payments (the callee that gave no answer)", got)
	}
}

// A declined payment (402) is marked as an error on the client side, but it is no fault: it must not outweigh the
// real alert.
func TestFourHundredsAreNoFault(t *testing.T) {
	var traces []model.Trace
	for i := range 10 {
		traces = append(traces, model.Trace{ID: string(rune('a' + i)), Why: "failed", Spans: []model.Span{
			span("s1", "", "shop-api", "POST /orders", "server", false, map[string]any{"http.response.status_code": "402"}),
			span("s2", "s1", "shop-api", "POST", "client", true, map[string]any{"server.address": "payments", "http.response.status_code": "402"}),
			span("s3", "s2", "shop-payments", "POST /pay", "server", false, map[string]any{"http.response.status_code": "402"}),
		}})
	}
	inc := &model.Incident{ID: "stuck", From: at(-600), To: at(300), Traces: traces, Alerts: []model.Alert{
		{ID: "a1", Name: "DeliveriesFallingBehind", Service: "shop-courier-worker", FiredAt: at(10)},
	}}
	if got := top(t, inc); got != "shop-courier-worker" {
		t.Errorf("the cause is %q, want shop-courier-worker (the 402s are declines, not faults)", got)
	}
}

// A load generator's failed requests are symptoms, however many there are.
func TestOutsideClientIsNoCause(t *testing.T) {
	var traces []model.Trace
	for i := range 10 {
		traces = append(traces, model.Trace{ID: string(rune('a' + i)), Why: "failed", Spans: []model.Span{
			span("s1", "", "loadgen", "POST /api/orders", "client", true, map[string]any{"server.address": "d123.cloudfront.net"}),
		}})
	}
	inc := &model.Incident{ID: "stuck", From: at(-600), To: at(300), Traces: traces, Alerts: []model.Alert{
		{ID: "a1", Name: "DeliveriesFallingBehind", Service: "shop-courier-worker", FiredAt: at(10)},
	}}
	if got := top(t, inc); got != "shop-courier-worker" {
		t.Errorf("the cause is %q, want shop-courier-worker (the load generator only saw the failures)", got)
	}
}

// The logs name a service "payments" (the container), the traces and alerts "shop-payments": one service.
func TestLogsJoinTheirTracesService(t *testing.T) {
	inc := &model.Incident{ID: "names", From: at(-600), To: at(300),
		Traces: []model.Trace{{ID: "t1", Why: "sample", Spans: []model.Span{span("s1", "", "shop-payments", "POST /pay", "server", false, nil)}}},
		Logs: []model.LogLine{{Time: at(5), Level: "error", Service: "payments", Message: "boom", TraceID: "t1",
			Fields: map[string]any{"span_id": "s1"}}},
		Alerts:   []model.Alert{{ID: "a1", Name: "PaymentsErrors", Service: "shop-payments", FiredAt: at(10)}},
		Services: []string{"payments", "shop-payments"},
	}
	out := canonical(inc)
	if out.Logs[0].Service != "shop-payments" {
		t.Errorf("the log's service is %q, want shop-payments", out.Logs[0].Service)
	}
	if len(out.Services) != 1 || inc.Logs[0].Service != "payments" {
		t.Errorf("services %v (want one), and the input must stay as it was (%q)", out.Services, inc.Logs[0].Service)
	}
}

// An alert measured on the caller about its dependency counts for the dependency.
func TestDependencyLabel(t *testing.T) {
	inc := &model.Incident{ID: "dep", From: at(-600), To: at(300),
		Traces: []model.Trace{{ID: "t1", Why: "sample", Spans: []model.Span{
			span("s1", "", "shop-api", "POST /orders", "server", false, nil),
			span("s2", "s1", "shop-payments", "POST /pay", "server", false, nil),
		}}},
		Alerts: []model.Alert{{ID: "a1", Name: "PaymentCircuitOpen", Service: "shop-api", FiredAt: at(10),
			Labels: map[string]string{"dependency": "payments"}}},
	}
	if got := top(t, inc); got != "shop-payments" {
		t.Errorf("the cause is %q, want shop-payments (the alert's dependency)", got)
	}
}

// Watchdog and InfoInhibitor fire by design: alone they are no incident.
func TestMetaAlertsAreNoIncident(t *testing.T) {
	inc := &model.Incident{ID: "quiet", From: at(-600), To: at(300), Alerts: []model.Alert{
		{ID: "a1", Name: "InfoInhibitor", Service: "platform", FiredAt: at(10)},
		{ID: "a2", Name: "Watchdog", Service: "platform", FiredAt: at(10)},
	}}
	if r := Rules(inc); r.Diagnosis.Verdict != "no_incident" {
		t.Errorf("verdict %q, want no_incident", r.Diagnosis.Verdict)
	}
}

// The words of an alert's name say the kind of problem; a service that does not answer is unavailable, not errors.
func TestCategories(t *testing.T) {
	for name, want := range map[string]string{
		"DatabasePoolExhausted":   "connection_leak",
		"DeliveriesFallingBehind": "stuck_work",
		"OrdersStartLate":         "slow_processing",
		"QueueMessagesOld":        "slow_processing",
		"DeadLettersPresent":      "bad_input",
		"MemoryHigh":              "memory_leak",
		"ApiErrorRateHigh":        "",
	} {
		if got, _ := fromAlertNames([]model.Alert{{Name: name}}); got != want {
			t.Errorf("%s: %q, want %q", name, got, want)
		}
	}

	var traces []model.Trace
	for i := range 5 {
		traces = append(traces, model.Trace{ID: string(rune('a' + i)), Why: "failed", Spans: []model.Span{
			span("s1", "", "shop-api", "POST /orders", "server", true, nil),
			span("s2", "s1", "shop-api", "POST", "client", true, map[string]any{"server.address": "payments"}),
		}})
	}
	traces = append(traces, model.Trace{ID: "ok", Why: "sample", Spans: []model.Span{
		span("s1", "", "shop-api", "POST /orders", "server", false, nil),
		span("s2", "s1", "shop-api", "POST", "client", false, map[string]any{"server.address": "payments"}),
		span("s3", "s2", "shop-payments", "POST /pay", "server", false, nil),
	}})
	inc := &model.Incident{ID: "down", From: at(-600), To: at(300), Traces: traces, Alerts: []model.Alert{
		{ID: "a1", Name: "PaymentsFailing", Service: "shop-payments", FiredAt: at(10)},
	}}
	if c := Rules(inc).Diagnosis.Causes[0]; c.Service != "shop-payments" || c.Category != "unavailable" {
		t.Errorf("%s %s, want shop-payments unavailable (its callers get no answer)", c.Service, c.Category)
	}
}

// A pod's events belong to its workload even when the logs call it "api" and the traces "shop-api"; slow queries are
// slow_query even though the pool runs out too; a pool that runs out with fast queries is a leak.
func TestPodEventsSlowQueriesAndPools(t *testing.T) {
	inc := &model.Incident{ID: "oom", From: at(-600), To: at(300),
		Traces:   []model.Trace{{ID: "t1", Why: "sample", Spans: []model.Span{span("s1", "", "shop-api", "GET /menu", "server", false, nil)}}},
		Alerts:   []model.Alert{{ID: "a1", Name: "MemoryHigh", Service: "shop-api", FiredAt: at(10)}},
		Services: []string{"api"},
		Changes: []model.Change{
			{Time: at(-30), Kind: "event", Reason: "BackOff", Object: "Pod/api-5b9df44565-bmvqp", Message: "Back-off restarting failed container"},
			{Time: at(-20), Kind: "event", Reason: "NodeNotReady", Object: "Node/ip-10-0-48-194"},
		},
	}
	if c := Rules(inc).Diagnosis.Causes[0]; c.Service != "shop-api" || c.Category != "memory_leak" {
		t.Errorf("%s %s, want shop-api memory_leak (the pod's events are the api's, not the platform's)", c.Service, c.Category)
	}

	dbSpan := func(id string, ms int) model.Span {
		s := span(id, "s1", "shop-api", "postgresql", "client", false, map[string]any{"db.system": "postgresql"})
		s.Duration = time.Duration(ms) * time.Millisecond
		return s
	}
	pool := model.LogLine{Time: at(5), Level: "error", Service: "shop-api", Message: "Npgsql.NpgsqlException: The connection pool has been exhausted"}
	for _, tc := range []struct {
		name string
		ms   int
		want string
	}{{"slow queries", 1500, "slow_query"}, {"a leak", 1, "connection_leak"}} {
		spans := []model.Span{span("s1", "", "shop-api", "GET /menu", "server", false, nil)}
		for i := range 20 {
			spans = append(spans, dbSpan(fmt.Sprintf("d%d", i), tc.ms))
		}
		var logs []model.LogLine
		for range 6 {
			logs = append(logs, pool)
		}
		inc := &model.Incident{ID: tc.name, From: at(-600), To: at(300), Logs: logs,
			Traces: []model.Trace{{ID: "t1", Why: "sample", Spans: spans}},
			Alerts: []model.Alert{{ID: "a1", Name: "ApiErrorRateHigh", Service: "shop-api", FiredAt: at(10)}}}
		if c := Rules(inc).Diagnosis.Causes[0]; c.Category != tc.want {
			t.Errorf("%s: %s, want %s", tc.name, c.Category, tc.want)
		}
	}
}
