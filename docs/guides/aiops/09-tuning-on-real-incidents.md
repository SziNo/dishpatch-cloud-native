# AIOps 09. Tuning on real incidents: how it was measured, what was wrong, what it still lacks

> After [01-the-analyzer.md](01-the-analyzer.md) and [07-fault-scenarios.md](07-fault-scenarios.md). The numbers come
> from Dishpatch, the first application built on this template (food ordering: .NET services, PostgreSQL, SQS,
> Cognito), on 2026-12-30 and 31. Its own notes have every incident: `docs/project-notes.md` in its repository.

## The problem

A diagnosis that reads well can still be wrong, and nobody notices until a person acts on it at night. Before
anything was tuned, the analyzer had only been tried on two incidents written by hand. The question was simple: **on
real incidents of a real application, how often is the first guess right?** And when it is wrong, why?

## The method

1. **Incidents with a known cause.** The application can switch faults on from configuration (a provider that stops
   answering, a worker that gets stuck, a slow query, a memory leak). A script switches one on under load, waits for
   the analyzer's diagnosis, switches it off, and saves the recording with its **truth** (the service and the kind of
   problem that were really broken).
2. **A score for every diagnosis** against its truth (0 to 100: the service, the kind, the first step, the time; a
   confident wrong answer goes below zero).
3. **Replay:** the same analyzer code run on the recordings, offline, repeatable. Every change is measured on every
   recording before it is kept: the rules alone here, the model with a few Bedrock calls (a tenth of a cent a run).
4. **Two baselines** to beat: the live answers as they were, and a **naive** method, "the service of the first alert".
5. **Dev and holdout.** Tune on some recordings (dev); keep others aside and check on them at the end (holdout), so the
   rules do not just learn the dev set by heart.

## The results

| Recordings                                    | Live model | Rules after | Model after | Naive |
| --------------------------------------------- | ---------- | ----------- | ----------- | ----- |
| the first 7 (dev, 2026-12-30)                 | 21.0       | 81.0        | 81.0        | 17.3  |
| the next 8 (unseen when they ran, 2026-12-31) | 44.0       | 80.6        | 80.6        | 39.3  |

The second row is the honest one: those eight ran live with the rules tuned on the first seven, and scored 44.0
(right service first in all eight, the right kind in three). A fourth round then fixed what they showed, which makes
all fifteen dev data now. **After it, the right service is first in all fifteen, the right kind in thirteen.**

## What was wrong, round by round

| Round | What the recordings showed                                                                                                           | The fix (general, not for Dishpatch only)                                                         |
| ----- | ------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------- |
| 1     | the logs called a service `api`, the traces and alerts `dishpatch-api`: its signals split between two candidates                     | one name per service: a log line joined to its span's service by its trace and span ids           |
| 1     | the payment provider's declined cards (HTTP 402) counted as failures of the api in every incident                                    | a 4xx answer is not a fault (408 and 429 are)                                                     |
| 1     | the provider was down; the api's calls to it failed; the api was blamed                                                              | a call with no answer is the callee's error; the deepest failing service wins: the call direction |
| 1     | the load generator's failed requests made it a candidate                                                                             | an outside client's root span counts for no one                                                   |
| 1     | a circuit breaker's alert fires on the api, but is about the provider                                                                | a `dependency` label on such an alert                                                             |
| 2     | the right service everywhere, but the kind was mostly `errors`                                                                       | the words of the alert names (`DatabasePoolExhausted`: a pool ran out) and the HTTP status codes  |
| 3     | (the live run on unseen incidents) slow queries read as a connection leak, both memory leaks blamed on `platform`                    | measured, kept for round 4                                                                        |
| 4     | slow queries hold their connections, so the pool runs out with them too                                                              | slow database calls in the traces mean `slow_query`, before the alert words                       |
| 4     | a pod's events (`Pod/api-5b9...`) no longer matched the renamed service (round 1's own side effect): memory leaks went to `platform` | a pod's events matched against the names as they came, then renamed                               |
| 4     | a pool that runs out with fast queries, and no alert that says so                                                                    | the service's own error lines ("The connection pool has been exhausted") mean `connection_leak`   |
| 4     | the model chose `errors` where the rules said `connection_leak`: it did not see why                                                  | the slow calls and the pool's error lines as evidence lines, so the model sees the reason         |

Each row has a test in `internal/pipeline/rules_test.go` that cuts the case down to the spans, logs and alerts that
decide it.

## What was learned beyond the rules

- **Back-to-back incidents contaminate each other.** With a 30-minute evidence window, an incident four minutes after
  the previous one was blamed on the previous one's errors. Now the window is 10 minutes (`aiops.analyzer_lookback`),
  and tests wait 10 quiet minutes between incidents, counted from when the last alert resolved.
- **Switching a fault off does not undo its effects.** Leaked memory stays until the pods restart; poisoned messages
  stay in the dead-letter queue until someone removes them; their alerts keep firing. In production these are the
  person's first steps (`restart`, `remove_bad_input`); in a test, the script must do them.
- **One incident can produce several alert groups**, each with its own diagnosis; the best answer is not always the
  first one.
- **The platform can fail during the test**: Tempo ran out of memory under load (now 2Gi), Beyla during a build. The
  analyzer diagnosed both correctly; they were not the incidents being tested.
- **A cheap model is enough when the rules are good.** Nova Lite agreed with the tuned rules on all fifteen; most of
  the gain came from the rules and from showing the model why they decided.

## What it still gets wrong

| Case                                      | Why                                                                                            | What would fix it                                                           |
| ----------------------------------------- | ---------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------- |
| a fast memory leak reads as `unavailable` | the recording has only restarts and back-offs; no memory numbers per container are collected   | collect the containers' memory (cAdvisor) and treat a rising line as a leak |
| two faults at once: the second is missed  | the second fault's alert landed in another alert group, so it was not in that recording        | read the other groups' diagnoses of the same time together                  |
| a kind the alert names do not say         | the word list is short and general; an app with unusual alert names gets the status-code guess | name alerts with the usual words, or add the app's words to the list        |

**Fifteen incidents are few.** The rules are general and each fix has a reason that holds beyond Dishpatch, but the
real check is new incidents: the same faults with other timings, two at once, another application.

## How to tune it for your own application

1. Make faults switchable in your app (or use the platform's scenarios, guide 07), with a truth for each.
2. Run each under load, one at a time, 10 quiet minutes apart; download the recordings.
3. Score the live answers and the naive method: that is your baseline.
4. Look at the wrong ones with the evidence open: which signal pointed where, and why.
5. Change one rule, replay everything, keep it only if the total went up and nothing that was right went wrong; add a
   test with the case cut down.
6. Keep some incidents aside until the end, and score them once.
