///|
/// Black-box tests covering the public `@cue` API:
/// - `eval`, `eval_all` (order independence & multi-layer config merging)
/// - `export_json`, `export_json_string`, `export_yaml_string`
/// - `vet`, `vet_json`, `validate_json`, `vet_yaml`, `validate_yaml`
/// - `unify`, `subsumes`, `export_unified_json`

///|
test "public API: order-independent multi-layer unification and JSON export" {
  let layer_schema =
    #|#Config: {
    #|  app:  string & =~"^[a-z][a-z0-9-]+$"
    #|  port: uint16 & >=1024 | *8080
    #|  env:  "dev" | "prod" | *"dev"
    #|  url:  "https://\(app).internal:\(port)"
    #|}
    #|cfg: #Config
  let layer_prod =
    #|cfg: {
    #|  app:  "billing-api"
    #|  port: 8443
    #|  env:  "prod"
    #|}

  let j1 = @cue.export_json_all([layer_schema, layer_prod])
  let j2 = @cue.export_json_all([layer_prod, layer_schema])
  assert_eq(j1, j2)

  let formatted = @cue.format_json(j1, indent=0)
  assert_true(formatted.contains("\"app\":\"billing-api\""))
  assert_true(formatted.contains("\"port\":8443"))
  assert_true(formatted.contains("\"url\":\"https://billing-api.internal:8443\""))
}

///|
test "public API: vet_json and export_unified_json with defaults, bounds, regex, and closed structs" {
  let schema =
    #|close({
    #|  name:    string & =~"^[a-z]+$"
    #|  age:     int & >=0 & <=150
    #|  role:    *"viewer" | "editor" | "admin"
    #|  email?:  string & =~"^[^@]+@[^@]+\\.[^@]+$"
    #|  tags:    [...string]
    #|})

  let valid =
    #|{"name": "alice", "age": 30, "tags": ["core", "moonbit"]}
  @cue.vet_json(schema, valid)

  let enriched = @cue.export_unified_json(schema, valid, indent=0)
  assert_true(enriched.contains("\"role\":\"viewer\""))
  assert_true(enriched.contains("\"name\":\"alice\""))

  // Reject out-of-range int
  let bad_age =
    #|{"name": "alice", "age": 200, "tags": []}
  let errs_age = @cue.validate_json(schema, bad_age)
  assert_true(!errs_age.is_empty())

  // Reject float where int is required (`30.5` is not `int`)
  let bad_type =
    #|{"name": "alice", "age": 30.5, "tags": []}
  let errs_type = @cue.validate_json(schema, bad_type)
  assert_true(!errs_type.is_empty())

  // Reject unknown field in closed struct
  let bad_extra =
    #|{"name": "alice", "age": 30, "tags": [], "extra": true}
  let errs_extra = @cue.validate_json(schema, bad_extra)
  assert_true(!errs_extra.is_empty())
}

///|
test "public API: YAML round-trip export and vet_yaml" {
  let src =
    #|service: {
    #|  name: "edge-proxy"
    #|  ports: [80, 443]
    #|  tls: true
    #|}
  let yaml_str = @cue.export_yaml_string(src)
  assert_true(yaml_str.contains("name: edge-proxy"))
  assert_true(yaml_str.contains("tls: true"))

  let schema =
    #|service: {
    #|  name: string & =~"^[a-z-]+$"
    #|  ports: [...uint16]
    #|  tls: bool
    #|}
  @cue.vet_yaml(schema, yaml_str)

  let bad_yaml =
    #|service:
    #|  name: "BAD_NAME"
    #|  ports: [80, 99999]
    #|  tls: true
  let errs = @cue.validate_yaml(schema, bad_yaml)
  assert_true(!errs.is_empty())
}

///|
test "public API: required fields (!), incomplete values, and ambiguous defaults fail export" {
  let missing_req =
    #|#User: {
    #|  id!: int
    #|  name: string | *"anon"
    #|}
    #|u: #User
  let r1 : Result[Json, @cue.CueError] = try Ok(@cue.export_json(missing_req)) catch {
    e => Err(e)
  }
  assert_true(r1 is Err(_))

  let incomplete = "x: int & >0"
  let r2 : Result[Json, @cue.CueError] = try Ok(@cue.export_json(incomplete)) catch {
    e => Err(e)
  }
  assert_true(r2 is Err(_))

  let ambiguous = "x: *1 | *2"
  let r3 : Result[Json, @cue.CueError] = try Ok(@cue.export_json(ambiguous)) catch {
    e => Err(e)
  }
  assert_true(r3 is Err(_))
}

///|
test "public API: schema subsumption checks backward compatibility" {
  let v1 = @cue.eval("port: int & >=1 & <=65535")
  let v2 = @cue.eval("port: int & >=1024 & <=65535")
  // v1 (wider schema) subsumes v2 (narrower schema)
  assert_true(@cue.subsumes(v1, v2))
  assert_false(@cue.subsumes(v2, v1))
}
