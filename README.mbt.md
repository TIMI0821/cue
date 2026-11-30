# MoonCUE (`TIMI0821/cue`)

[![CI](https://github.com/TIMI0821/cue/actions/workflows/ci.yml/badge.svg)](https://github.com/TIMI0821/cue/actions/workflows/ci.yml)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-TIMI0821%2Fcue-purple)](https://mooncakes.io/docs/TIMI0821/cue)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)

**MoonCUE — Pure MoonBit implementation of the [CUE](https://cuelang.org/) configuration language and Value-Lattice unification engine** — parser, lazy Vertex evaluator, RE2-compatible regex engine, discriminated struct disjunctions, schema validator (`vet`), JSON/YAML bidirectional interop, and differential conformance verified **66/66 against official Go CUE `v0.18.0`**.

- **Zero external dependencies**: uses only `moonbitlang/core`, runs cleanly across `wasm-gc`, `wasm`, `js`, and `native` backends.
- **Compiler verified**: `moonc v1.0.0-rc1+3c0520448` (`moon 0.1.20261126`), `moon check --deny-warn`, `moon fmt --check`, `moon test --deny-warn`.
- **Repository**: <https://github.com/TIMI0821/cue>

---

## Why MoonCUE for MoonBit?

In MoonBit's `mooncakes.io` registry (audited **2026-11-27**, 4,045 packages):
- Configuration languages such as Jsonnet (`pangbit/moonjsonnet`), Dhall (`Charles67676767/MoonDhall`), Pkl (`mizchi/pkl`), HCL (`lenitain/hcl`), and KDL (`lenitain/kdl`) exist, **while CUE has 0 existing packages**.
- Unlike JSON Schema (which only validates data after the fact) or imperative template overrides, **CUE unifies types, constraints, defaults, and concrete values in one mathematical Value Lattice** (`a & b == b & a`), enabling order-independent multi-layer configuration merging, closed-struct typo detection, and schema subsumption checks.

---

## Installation

Add `TIMI0821/cue` to your MoonBit project:

```sh
moon add TIMI0821/cue
```

Import it in your `moon.pkg`:

```moonbit nocheck
///|
import {
  "TIMI0821/cue",
}
```

---

## Quick Start

### 1. Order-Independent Multi-Layer Config Unification & Export

```moonbit nocheck
let schema_layer =
  #|#Service: {
  #|  app:  string & =~"^[a-z][a-z0-9-]+$"
  #|  port: uint16 & >=1024 | *8080
  #|  url:  "https://\(app).internal:\(port)"
  #|}
  #|cfg: #Service

let prod_layer =
  #|cfg: {
  #|  app:  "billing-api"
  #|  port: 8443
  #|}

// Order-independent: export_json_all([schema_layer, prod_layer]) == export_json_all([prod_layer, schema_layer])
let json = @cue.export_json_all([schema_layer, prod_layer])
println(@cue.format_json(json, indent=2))
```

### 2. JSON & YAML Schema Validation (`vet_json` / `validate_json` / `vet_yaml`)

```moonbit nocheck
let schema =
  #|close({
  #|  order_id: string & =~"^ORD-[0-9]{6}$"
  #|  currency: *"CNY" | "USD" | "EUR"
  #|  amount:   number & >0 & <=1000000
  #|})

let payload = #"{"order_id": "ORD-202601", "amount": 199.5}"#

// Throws CueError if invalid; passes silently if valid
@cue.vet_json(schema, payload)

// Or apply schema defaults and export validated JSON
let enriched = @cue.export_unified_json(schema, payload)
// => {"order_id": "ORD-202601", "currency": "CNY", "amount": 199.5}

// Non-throwing multi-error diagnostics with exact field paths
let errs = @cue.validate_json(schema, #"{"order_id": "BAD", "amount": -5, "extra": 1}"#)
// Reports all 3 diagnostics: order_id, amount, and closed-struct violation on extra
```

### 3. Schema Backward-Compatibility via Lattice Subsumption (`subsumes`)

```moonbit nocheck
let wide   = @cue.eval("port: int & >=1 & <=65535")
let narrow = @cue.eval("port: int & >=1024 & <=65535")
assert_true(@cue.subsumes(wide, narrow))   // wide ⊒ narrow
assert_false(@cue.subsumes(narrow, wide))
```

---

## Runnable Examples & CLI

Run the minimal quickstart example ([`examples/quickstart/main.mbt`](examples/quickstart/main.mbt)):

```sh
moon run examples/quickstart
```

Run the built-in 3-scenario demonstration covering (1) multi-environment microservice config unification, (2) Order API JSON/YAML validation with multi-error diagnostics, and (3) AI Agent structured tool-call contract validation:

```sh
moon run cmd/main
```

Export an inline CUE expression directly to JSON:

```sh
moon run cmd/main -- --export 'a: int & >0 & 42, msg: "ok-\(a)"'
```

Expected output:

```json
{
  "a": 42,
  "msg": "ok-42"
}
```

---

## Specification Coverage & Boundaries (CUE v0.18 Core)

| Capability | Implementation | Verification |
| --- | --- | --- |
| Lexer (ASI auto-comma, SI multipliers `K`/`Ki`/`1.5K`, hex/oct/bin, raw `#"..."#`, multiline `"""..."""`, interpolation `\(expr)`) | [`lexer.mbt`](lexer.mbt), [`token.mbt`](token.mbt) | `lexer_parser_wbtest.mbt`, `diff_test.py` |
| Parser & AST (package, imports, `#Definitions`, `_hidden`, optional `?`, required `!`, dynamic `(expr):`, patterns `[pat]:`, comprehensions) | [`parser.mbt`](parser.mbt), [`ast.mbt`](ast.mbt) | `lexer_parser_wbtest.mbt`, `diff_test.py` |
| Pure MoonBit Thompson NFA RE2 Regex Engine (`=~`, `!~`) | [`regex.mbt`](regex.mbt) | `regex_wbtest.mbt`, `diff_test.py` |
| Value Lattice & Unification (`_`, `_|_`, `&`, `|`, `*default`, bounds, integer gap contradiction `int & >1 & <2`, closed structs, open lists, `subsumes`) | [`value.mbt`](value.mbt), [`unify.mbt`](unify.mbt) | `lattice_wbtest.mbt`, `diff_test.py` |
| Lazy Vertex Evaluator (structural merging before sibling ref resolution, forward refs, cycle detection, `for`/`if`/`let` comprehensions, `close()`, `...`) | [`eval.mbt`](eval.mbt) | `eval_wbtest.mbt`, `edge_cases_test.mbt`, `diff_test.py` |
| Builtins & Core Stdlib (`uint8`..`uint64`, `int8`..`int64`, `len`, `close`, `and`, `or`, `div`/`mod`/`quo`/`rem`, `strings.*`, `list.*`, `math.*`, `struct.*`, `encoding/json.*`) | [`builtins.mbt`](builtins.mbt) | `builtins_and_stdlib_test.mbt`, `stdlib_and_polymorphic_test.mbt`, `diff_test.py` |
| Bidirectional JSON & YAML Interop (`export_json`, `export_yaml_string`, `vet_json`, `validate_json`, `vet_yaml`, `validate_yaml`) | [`export.mbt`](export.mbt), [`yaml.mbt`](yaml.mbt), [`cue.mbt`](cue.mbt) | `cue_test.mbt`, `edge_cases_test.mbt`, `diff_test.py` |

### Explicit Scope Boundaries
- Covers **CUE Language Specification v0.18 Core** single- and multi-file unification, discriminated struct disjunctions, schema validation, and JSON/YAML export.
- Intentionally out of scope for v0.2.0: Go/CUE registry module fetching (`cue.mod/pkg`), `tool/` external OS command workflows, and Go stdlib packages beyond `strings`, `list`, `math`, `struct`, and `encoding/json`.

---

## Verification & Differential Conformance vs Official CUE `v0.18.0`

Run the full local verification suite:

```sh
moon version --all
moon check --deny-warn
moon fmt --check
moon build --target wasm-gc --release --deny-warn
moon build --target wasm --release --deny-warn
moon build --target js --release --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target wasm --deny-warn
moon test --target js --deny-warn
moon run examples/quickstart
moon run cmd/main
```

Run the **66-case differential conformance harness** directly against the official Go `cue v0.18.0` binary (requires `cue` on `PATH` or `--cue-bin` and Node.js):

```sh
python3 scripts/diff_test.py --cue-bin /path/to/cue
```

Latest verified result (on `moonc v1.0.0-rc1+3c0520448`):
- **Unit, White-box, Black-box & Edge Tests**: `33/33` passed across `wasm-gc`, `wasm`, `js`, and `native` (in GitHub Actions CI).
- **Differential Conformance vs Official Go `cue v0.18.0`**: **`66/66`** (`58/58` `export` cases + `8/8` `vet` JSON interop cases).
- Real discrepancies caught and fixed by the differential harness during development:
  1. Nested closed-definition override (`#App & { db: port: 6432 }`) falsely closing the open override conjunct;
  2. Tight numeric bounds (`>=5 & <=5`) remaining non-concrete until supplied a concrete value per CUE v0.18;
  3. Open-list export (`[1, ...int]` -> `[1]`) and CUE v0.11+ removal of infix `mod`/`div` and list `+`/`*` in favor of `list.Concat`/`list.Repeat`;
  4. Pruning failed struct disjunct branches (`has_error()`) for discriminated struct unions (`#Circle | #Rect`) and rejecting `\x` hex escapes in non-bytes string literals.

---

## Architecture

```
CUE Source(s) ──▶ Lexer (ASI, SI units, interp) ──▶ Parser (Pratt + Recursive Descent)
                                                             │
                                                             ▼
JSON / YAML ───▶ Bidirectional Codec ◀──▶ Lazy Vertex Evaluator (Scopes, #Defs, Comprehensions)
                                                             │
                                                             ▼
                                       Value Lattice Unifier (&, |, Bounds, RE2 NFA, Closedness)
                                                             │
                                                             ▼
                                       Concrete Export (JSON/YAML) & Multi-Path Diagnostics (`vet`)
```

---

## License & Provenance

- **License**: [Apache-2.0](LICENSE)
- **Authorship**: 100% original pure-MoonBit implementation by `TIMI0821`, designed against the public [CUE Language Specification](https://cuelang.org/docs/reference/spec/) and verified via differential testing against the official Go `cue v0.18.0` CLI. No third-party source code was ported or vendored.
