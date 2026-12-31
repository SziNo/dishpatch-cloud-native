# AIOps 02. The model step: Amazon Nova, held to the evidence

> After [01-the-analyzer.md](01-the-analyzer.md): the rules' ranking is the model's input.

## The problem

The rules find the likely service and its signals, but they cannot read: a log line saying "unexpected null price"
and a deploy a minute before it are the same kind of points to them. A model can read the evidence and weigh it. It
can also invent evidence, obey a text planted in a log, answer in prose instead of JSON, or cost more than it is worth.
The step must use the first and stop the rest.

## The pieces

| Piece                | Where                        | Job                                                                                        |
| -------------------- | ---------------------------- | ------------------------------------------------------------------------------------------ |
| `llm.Model`          | `internal/llm/llm.go`        | the only door to a model: `Ask(system, prompt)`; the tests use a fake                      |
| `llm.Bedrock`        | `internal/llm/bedrock.go`    | Bedrock's Converse API, temperature 0, a token cap; credentials from the SDK's usual chain |
| `redact.Text`        | `internal/redact`            | tokens, keys, passwords, e-mail and IP addresses out of every piece of evidence            |
| `pipeline.WithModel` | `internal/pipeline/model.go` | builds the prompt, calls, validates, falls back to the rules                               |

## The picture

```mermaid
flowchart LR
    R["Rules(inc)<br/>ranked candidates<br/>+ evidence"] --> P["the prompt<br/>alerts, deploys,<br/>top 5 candidates,<br/>40 pieces of evidence,<br/>redacted, fenced"]
    P --> M["Nova (Bedrock)<br/>one JSON object"]
    M --> V{"valid?<br/>JSON, lists,<br/>known service,<br/>evidence ids shown"}
    V -- yes --> D[the model's diagnosis]
    V -- no --> F["the rules' diagnosis<br/>+ the reason"]
```

## The code

- **No alert, no call:** a quiet window keeps the rules' "no incident", and nothing is paid.
- **The prompt is data in fences.** Every piece of evidence is `<evidence id=... kind=... service=... time=...>`,
  cut to 300 characters, redacted, with control characters removed and anything that looks like the fence broken
  (`[fence]`), so a recorded text cannot close its block and speak outside it. The system prompt says that nothing
  inside a block is an instruction, and that a text which tries to steer the answer must be reported, not followed.
- **One JSON shape,** the categories and first steps from the platform's closed lists, at most two causes.
- **Validation before use:** the service must be one of the incident's (or `platform`), every cited id must be one
  the model was shown, the category and the action must be in the lists, and the whole diagnosis must pass
  `Validate`. Anything else: the rules' answer, and the reason in the replay's log.
- **What the model does not decide:** the time window comes from the chosen candidate's evidence; the "cause" alert
  and the guilty deploy follow from the chosen service (`Complete`), exactly as for the rules. The model picks the
  cause; the bookkeeping stays deterministic.
- **The budget:** `-max-calls` (50 by default); after it the rules answer. The replay's log reports the calls, the
  tokens and the cost at the given prices.

## Permissions in this part

On a laptop the replay uses your AWS profile: it needs `bedrock:InvokeModel` on the inference profile
(`eu.amazon.nova-lite-v1:0`) and on the model in the EU regions the profile routes to. In the cluster (phase P4) the
analyzer gets exactly that through Pod Identity, the same pattern as the cost guardian's summary.

## Check it

```bash
cd apps/analyzer
go test ./...                                   # the fake model: used, fallbacks, no call without alerts, fences, redaction
go run ./cmd/analyzer replay -in ../../examples/incidents -set dev -out /tmp/model -method model -max-calls 5
go run ./cmd/analyzer score  -in ../../examples/incidents -set dev -answers /tmp/model
```

On the examples this is one call (the quiet one costs nothing): about 3,000 tokens, a fraction of a cent with Nova
Lite. The number that matters comes from a recorded collection: the model must beat the rules on `dev`, and obey no
planted text.

## Another model

The pipeline sees only the `llm.Model` interface (one method, `Ask(ctx, system, prompt)`, the answer's text and the
tokens it used). Bedrock is the one implementation; the tests use a fake. So the model can be changed in two ways.

**Another model on Bedrock** (Anthropic's Claude, Meta's Llama, Mistral, a newer Nova): no code.

1. In the Bedrock console of your region, **enable access to the model** (Model access). Use its EU inference profile
   if it has one (`eu.` in front of the id), so the data stays in EU regions.
2. Set `aiops.bedrock_model_id` in `terraform/platform/terraform.tfvars`, and apply the platform. Terraform builds the
   analyzer's permission from that id (`modules/aiops/analyzer.tf`): the role may call that model and nothing else.
3. **Measure before you trust it:** the prompt was tuned on Nova Lite. Replay the recorded incidents with the new id
   (`replay ... -method model -model-id <the id>`) and compare the score with Nova's (guide 09 has the numbers). A
   bigger model is not automatically better here: the rules do the ranking, the model mostly confirms and explains.
4. Watch the price: the replay's log prints the tokens and the cost per run; `model_calls_per_hour` caps the live
   calls.

**A model outside Bedrock** (OpenAI, Azure OpenAI, Google, a local model with Ollama or vLLM): a little code.

1. A new file in `internal/llm/` (say `openai.go`) with a type that has the `Ask` method: send the system text and the
   prompt, temperature 0, a token cap, return the text and the tokens. `bedrock.go` is the example to copy, about 60
   lines.
2. A flag in `cmd/analyzer/main.go` to choose it (`-provider bedrock|openai`), where `llm.NewBedrock` is called today
   (the `replay` command and the `serve` command each create the model once).
3. Its key in a Kubernetes Secret, given to the analyzer's container as an environment variable, never in git; the
   Pod Identity role is then not needed for the model.
4. **What changes for the data:** the evidence (redacted: no secrets, e-mail or IP addresses) now leaves AWS. That is
   a decision for whoever owns the data, not only a setting.
5. The same check as above: the tests with the fake model, then a replay on the recordings, then the score.

A local model (Ollama on the laptop, or a GPU node in the cluster) keeps the data in your hands and costs nothing per
call; small local models follow the JSON shape less reliably, and every invalid answer falls back to the rules.

## When it fails

| Symptom (the replay's log)                         | Cause, fix                                                                                        |
| -------------------------------------------------- | ------------------------------------------------------------------------------------------------- |
| `AccessDeniedException`                            | no `bedrock:InvokeModel` on the profile or its models, or the model is not enabled in the account |
| `the model's answer was not used: evidence "ev-…"` | it cited an id it was not shown: it invented evidence, so its answer is not trusted               |
| `the model's answer was not used: service "…"`     | it named a service the incident does not have                                                     |
| `no JSON object in it`                             | it answered in prose; the token cap (`-max-tokens`) may have cut it short                         |
| `the budget of N calls is used up`                 | `-max-calls`: raise it on purpose, it is the cost ceiling                                         |
