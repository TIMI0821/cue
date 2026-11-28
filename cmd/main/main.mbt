///|
/// Entry point for `TIMI0821/cue` CLI & 3-scenario demonstration.
///
/// Modes:
/// - (no args): run all 3 real-world demonstration scenarios
/// - `--export-env`: evaluate CUE source from `CUE_SRC` env var and print JSON (exit 1 on error)
/// - `--vet-json-env`: validate JSON in `CUE_DATA` against CUE schema in `CUE_SCHEMA` (exit 1 on error)
/// - `--export <src>`: evaluate inline CUE source and print pretty JSON
fn main {
  let args = @env.args()
  for i = 0; i < args.length(); i = i + 1 {
    match args[i] {
      "--export-env" => {
        let src = match @env.get_env_var("CUE_SRC") {
          Some(s) => s
          None => {
            println("error: CUE_SRC environment variable not set")
            @env.exit(2)
          }
        }
        let res : Result[String, @cue.CueError] = Ok(
          @cue.export_json_string(src, indent=0),
        ) catch {
          e => Err(e)
        }
        match res {
          Ok(out) => println(out)
          Err(e) => {
            println("ERROR: \{e}")
            @env.exit(1)
          }
        }
        return
      }
      "--vet-json-env" => {
        let schema = match @env.get_env_var("CUE_SCHEMA") {
          Some(s) => s
          None => {
            println("error: CUE_SCHEMA environment variable not set")
            @env.exit(2)
          }
        }
        let data = match @env.get_env_var("CUE_DATA") {
          Some(s) => s
          None => {
            println("error: CUE_DATA environment variable not set")
            @env.exit(2)
          }
        }
        let errs = @cue.validate_json(schema, data)
        if errs.is_empty() {
          println("OK")
        } else {
          for e in errs {
            println("ERROR: \{e}")
          }
          @env.exit(1)
        }
        return
      }
      "--export" => {
        if i + 1 >= args.length() {
          println("usage: --export <cue-source>")
          @env.exit(2)
        }
        let res : Result[String, @cue.CueError] = Ok(
          @cue.export_json_string(args[i + 1], indent=2),
        ) catch {
          e => Err(e)
        }
        match res {
          Ok(out) => println(out)
          Err(e) => {
            println("ERROR: \{e}")
            @env.exit(1)
          }
        }
        return
      }
      _ => ()
    }
  }
  run_demo()
}

///|
fn run_demo() -> Unit {
  println("================================================================")
  println("  MoonCUE (TIMI0821/cue) — Pure MoonBit CUE Value-Lattice Demo")
  println("================================================================\n")

  // Scenario 1: Multi-environment microservice config unification
  println("[Scenario 1] Multi-Environment Service Config Unification")
  let schema_layer =
    #|#Service: {
    #|  name:     string & =~"^[a-z][a-z0-9-]{2,31}$"
    #|  env:      "dev" | "staging" | "prod"
    #|  host:     string | *"0.0.0.0"
    #|  port:     uint16 & >=1024 | *8080
    #|  replicas: int & >=1 & <=50 | *1
    #|  tls:      bool | *false
    #|  endpoint: string
    #|  if tls {
    #|    endpoint: "https://\(host):\(port)"
    #|  }
    #|  if !tls {
    #|    endpoint: "http://\(host):\(port)"
    #|  }
    #|  labels: [string]: string
    #|}
    #|
    #|#ProdPolicy: {
    #|  env:      "prod"
    #|  replicas: >=3
    #|  tls:      true
    #|  ...
    #|}
    #|
    #|service: #Service
  let prod_layer =
    #|service: #ProdPolicy & {
    #|  name:     "order-gateway"
    #|  host:     "api.prod.internal"
    #|  port:     8443
    #|  replicas: 5
    #|  labels: {
    #|    tier:  "backend"
    #|    owner: "platform"
    #|  }
    #|}
  let unified_json : Result[String, @cue.CueError] = Ok(
    @cue.format_json(@cue.export_json_all([schema_layer, prod_layer])),
  ) catch {
    e => Err(e)
  }
  match unified_json {
    Ok(out) => {
      println("Unified Production Config (JSON):")
      println(out)
    }
    Err(e) => println("Unexpected error: \{e}")
  }

  let yaml_out : Result[String, @cue.CueError] = Ok(
    @cue.format_yaml(@cue.export_json_all([schema_layer, prod_layer])),
  ) catch {
    e => Err(e)
  }
  match yaml_out {
    Ok(out) => {
      println("\nUnified Production Config (YAML):")
      println(out)
    }
    Err(e) => println("Unexpected error: \{e}")
  }

  let bad_prod_layer =
    #|service: #ProdPolicy & {
    #|  name:     "order-gateway"
    #|  replicas: 1
    #|  tls:      false
    #|}
  let bad_val : Result[@cue.Value, @cue.CueError] = Ok(
    @cue.eval_all([schema_layer, bad_prod_layer]),
  ) catch {
    e => Err(e)
  }
  match bad_val {
    Ok(v) => {
      println("Policy Violation Detection (bad prod config):")
      for err in @cue.collect_validation_errors(v, require_concrete=true) {
        println("  - \{err}")
      }
    }
    Err(e) => println("  - \{e}")
  }

  // Scenario 2: Order API JSON & YAML Schema Validation (`vet_json` / `vet_yaml`)
  println("\n[Scenario 2] Order API Payload Validation (JSON & YAML)")
  let order_schema =
    #|close({
    #|  order_id:  string & =~"^ORD-[0-9]{6}$"
    #|  customer:  string & =~"^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}$"
    #|  currency:  *"CNY" | "USD" | "EUR"
    #|  amount:    number & >0 & <=1000000
    #|  priority?: "normal" | "urgent"
    #|  items:     [...{
    #|    sku: string & =~"^[A-Z0-9-]{3,16}$"
    #|    qty: int & >=1
    #|  }]
    #|})
  let valid_order_json =
    #|{
    #|  "order_id": "ORD-202601",
    #|  "customer": "buyer@example.com",
    #|  "amount": 199.5,
    #|  "items": [
    #|    { "sku": "MBT-PRO-01", "qty": 2 }
    #|  ]
    #|}
  let errs_ok = @cue.validate_json(order_schema, valid_order_json)
  println("Valid order JSON errors: \{errs_ok.length()}")
  let enriched : Result[String, @cue.CueError] = Ok(
    @cue.export_unified_json(order_schema, valid_order_json),
  ) catch {
    e => Err(e)
  }
  match enriched {
    Ok(s) => {
      println("Validated & Default-Enriched Order JSON:")
      println(s)
    }
    Err(e) => println("Error: \{e}")
  }

  let invalid_order_yaml =
    #|order_id: BAD-12
    #|customer: invalid-email
    #|currency: JPY
    #|amount: -50
    #|unknown_field: 123
    #|items:
    #|  - sku: ok-bad
    #|    qty: 0
  let yaml_errs = @cue.validate_yaml(order_schema, invalid_order_yaml)
  println("\nInvalid order YAML diagnostics (\{yaml_errs.length()} found):")
  for e in yaml_errs {
    println("  - \{e}")
  }

  // Scenario 3: AI Agent Structured Tool-Call Contract Validation
  println("\n[Scenario 3] AI Agent Structured Tool-Call Validation")
  let tool_schema =
    #|close({
    #|  tool: "deploy_release" | "rollback_release" | "scale_service"
    #|  args: close({
    #|    service:  string & =~"^[a-z][a-z0-9-]{2,31}$"
    #|    version?: string & =~"^v[0-9]+\\.[0-9]+\\.[0-9]+$"
    #|    replicas: int & >=1 & <=20 | *2
    #|    dry_run:  bool | *true
    #|  })
    #|})
  let agent_output_bad =
    #|{
    #|  "tool": "deploy_release",
    #|  "args": {
    #|    "service": "payment-api",
    #|    "version": "1.2.bad",
    #|    "replicas": 999
    #|  }
    #|}
  let agent_errs = @cue.validate_json(tool_schema, agent_output_bad)
  println("Hallucinated Agent Tool-Call Diagnostics:")
  for e in agent_errs {
    println("  - \{e}")
  }
}
