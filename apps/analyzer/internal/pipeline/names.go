package pipeline

import (
	"slices"
	"strings"

	"github.com/SziNo/aiops-platform-template/apps/analyzer/internal/model"
)

// One service often has two names: the one its telemetry SDK reports in traces and alerts (dishpatch-api) and the
// one Kubernetes and the log collector give it (api, the container or the app label). Counted apart, its signals are
// split between two candidates and a weaker one wins (Dishpatch's live session, 2026-12-30). canonical renames the
// logs, the changes and the service list to the trace and alert names.

// metaAlerts fire by design and say nothing about the system: Watchdog always fires (it proves the alerting works),
// InfoInhibitor only silences info alerts. Alone, they made an incident of a quiet cluster (2026-12-30).
var metaAlerts = map[string]bool{"Watchdog": true, "InfoInhibitor": true}

// canonical returns the incident with one name per service and without the meta alerts. The incident passed in is
// not changed.
func canonical(inc *model.Incident) *model.Incident {
	aliases := serviceAliases(inc)
	meta := false
	for _, a := range inc.Alerts {
		meta = meta || metaAlerts[a.Name]
	}
	if len(aliases) == 0 && !meta && !podEvents(inc) {
		return inc
	}
	out := *inc
	rename := func(s string) string {
		if a, ok := aliases[s]; ok {
			return a
		}
		return s
	}
	out.Logs = slices.Clone(inc.Logs)
	for i := range out.Logs {
		out.Logs[i].Service = rename(out.Logs[i].Service)
	}
	out.Changes = slices.Clone(inc.Changes)
	raw := rawNames(inc)
	for i := range out.Changes {
		ch := &out.Changes[i]
		if ch.Kind == "event" && (ch.Service == "" || ch.Service == "platform") {
			// A pod's event names the pod (api-5b9df44565-bmvqp): its workload is the longest name it starts with,
			// among the names as they came (api), then renamed like the rest. Matched after the renaming, the
			// pod of "api" fit no "dishpatch-api-" and its OOMs and crashes went to the platform (2026-12-31).
			if w := workloadOf(ch.Object, raw); w != "" {
				ch.Service = w
			}
		}
		ch.Service = rename(ch.Service)
	}
	out.Alerts = nil
	for _, a := range inc.Alerts {
		if !metaAlerts[a.Name] {
			a.Service = rename(a.Service)
			out.Alerts = append(out.Alerts, a)
		}
	}
	seen := map[string]bool{}
	out.Services = nil
	for _, s := range inc.Services {
		if s = rename(s); !seen[s] {
			seen[s] = true
			out.Services = append(out.Services, s)
		}
	}
	return &out
}

// serviceAliases maps another name of a service to its trace or alert name. First from the evidence: a log line
// that carries the trace and span it was written in belongs to that span's service. Then by name, for what no log
// joins: "api" is "dishpatch-api" when exactly one trace or alert name ends in "-api".
func serviceAliases(inc *model.Incident) map[string]string {
	known := map[string]bool{} // the names traces and alerts use
	spanService := map[string]string{}
	for _, t := range inc.Traces {
		for _, s := range t.Spans {
			if s.Service != "" {
				known[s.Service] = true
				spanService[t.ID+"/"+s.ID] = s.Service
			}
		}
	}
	for _, a := range inc.Alerts {
		if a.Service != "" && a.Service != "platform" {
			known[a.Service] = true
		}
	}
	if len(known) == 0 {
		return nil
	}

	votes := map[string]map[string]int{}
	for _, l := range inc.Logs {
		if l.Service == "" || known[l.Service] || l.TraceID == "" {
			continue
		}
		spanID, _ := l.Fields["span_id"].(string)
		if spanID == "" {
			spanID, _ = l.Fields["spanId"].(string)
		}
		if s, ok := spanService[l.TraceID+"/"+spanID]; ok && spanID != "" {
			if votes[l.Service] == nil {
				votes[l.Service] = map[string]int{}
			}
			votes[l.Service][s]++
		}
	}
	aliases := map[string]string{}
	for name, v := range votes {
		best, n := "", 0
		for s, c := range v {
			if c > n || (c == n && s < best) {
				best, n = s, c
			}
		}
		aliases[name] = best
	}

	others := map[string]bool{}
	for _, l := range inc.Logs {
		others[l.Service] = true
	}
	for _, c := range inc.Changes {
		others[c.Service] = true
	}
	for _, s := range inc.Services {
		others[s] = true
	}
	for name := range others {
		if name == "" || name == "platform" || known[name] || aliases[name] != "" {
			continue
		}
		if m := bySuffix(name, known); m != "" {
			aliases[name] = m
		}
	}
	return aliases
}

// bySuffix: the one known name that ends in "-"+name, or "" when none or several do.
func bySuffix(name string, known map[string]bool) string {
	match := ""
	for k := range known {
		if strings.HasSuffix(k, "-"+name) {
			if match != "" {
				return ""
			}
			match = k
		}
	}
	return match
}

// resolveService: a service name as the traces and alerts know it, from that name or another name of it.
func resolveService(name string, known map[string]bool) string {
	if known[name] {
		return name
	}
	return bySuffix(name, known)
}

// peerService: the service a client span calls, from its address (server.address, peer.service), by its name or
// another name of it; "" for an address outside the known services (a CDN, an outside API).
func peerService(s model.Span, services map[string]bool) string {
	for _, key := range []string{"peer.service", "server.address", "net.peer.name"} {
		v, _ := s.Attributes[key].(string)
		if v == "" {
			continue
		}
		host := strings.SplitN(v, ".", 2)[0] // payment-provider.dishpatch.svc.cluster.local -> payment-provider
		for _, name := range []string{v, host} {
			if services[name] {
				return name
			}
			if m := bySuffix(name, services); m != "" {
				return m
			}
		}
	}
	return ""
}

// rawNames: every service name the incident has, as it came (the logs', the changes', the list's).
func rawNames(inc *model.Incident) []string {
	seen := map[string]bool{}
	var names []string
	add := func(n string) {
		if n != "" && n != "platform" && !seen[n] {
			seen[n] = true
			names = append(names, n)
		}
	}
	for _, s := range inc.Services {
		add(s)
	}
	for _, c := range inc.Changes {
		add(c.Service)
	}
	for _, l := range inc.Logs {
		add(l.Service)
	}
	return names
}

// workloadOf: the name a pod's object starts with ("Pod/api-5b9df44565-bmvqp" is api's), the longest one; "" for a
// node or anything else.
func workloadOf(object string, names []string) string {
	kind, name, ok := strings.Cut(object, "/")
	if !ok || !strings.EqualFold(kind, "pod") {
		return ""
	}
	best := ""
	for _, n := range names {
		if strings.HasPrefix(name, n+"-") && len(n) > len(best) {
			best = n
		}
	}
	return best
}

// podEvents: whether a Kubernetes event about a pod has no service yet.
func podEvents(inc *model.Incident) bool {
	for _, c := range inc.Changes {
		if c.Kind == "event" && (c.Service == "" || c.Service == "platform") && strings.HasPrefix(strings.ToLower(c.Object), "pod/") {
			return true
		}
	}
	return false
}
