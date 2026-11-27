///|
/// Boundary, error-path, and regression tests for `TIMI0821/cue`.

///|
test "edge: empty document, empty struct, and empty list" {
  let empty = @cue.export_json("")
  assert_eq(@cue.format_json(empty, indent=0), "{}")

  let empty_containers = @cue.export_json("a: {}\nb: []")
  let s = @cue.format_json(empty_containers, indent=0)
  assert_true(s.contains("\"a\":{}"))
  assert_true(s.contains("\"b\":[]"))
}

///|
test "edge: malformed syntax, unterminated string, invalid JSON and YAML" {
  let bad_cue : Result[@cue.Value, @cue.CueError] = Ok(
    @cue.eval("a: \"unterminated"),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_cue is Err(_))

  let bad_json_errs = @cue.validate_json("a: int", "{not valid json")
  assert_eq(bad_json_errs.length(), 1)
  assert_true(bad_json_errs[0].to_string().contains("json error"))

  let bad_yaml_errs = @cue.validate_yaml("a: int", "a: [1, 2")
  assert_true(!bad_yaml_errs.is_empty())
}

///|
test "edge: division by zero, out-of-bounds indexing and slicing" {
  let div0 = @cue.eval("x: 10 / 0")
  assert_true(div0.has_error())

  let mod0 = @cue.eval("x: mod(10, 0)")
  assert_true(mod0.has_error())

  let oob = @cue.eval("xs: [1, 2]\ny: xs[5]")
  assert_true(oob.has_error())

  let bad_slice = @cue.eval("xs: [1, 2]\ny: xs[2:1]")
  assert_true(bad_slice.has_error())
}

///|
test "edge: regression — nested struct override in closed definition" {
  let src =
    #|#App: {
    #|  db: {
    #|    host: string | *"localhost"
    #|    port: uint16 | *5432
    #|    dsn:  "postgres://\(host):\(port)"
    #|  }
    #|}
    #|prod: #App & {
    #|  db: port: 6432
    #|}
  let out = @cue.export_json_string(src, indent=0)
  assert_true(out.contains("\"dsn\":\"postgres://localhost:6432\""))

  // Unknown field inside nested closed struct must still be rejected!
  let bad =
    #|#App: {
    #|  db: {
    #|    host: string | *"localhost"
    #|    port: uint16 | *5432
    #|  }
    #|}
    #|prod: #App & {
    #|  db: typo_field: 123
    #|}
  let res : Result[Json, @cue.CueError] = Ok(@cue.export_json(bad)) catch {
    e => Err(e)
  }
  assert_true(res is Err(_))
}

///|
test "edge: CUE v0.11+ list arithmetic rejection and list.Repeat / list.Concat" {
  let bad_add = @cue.eval("c: [1] + [2]")
  assert_true(bad_add.has_error())

  let bad_mul = @cue.eval("c: [1] * 2")
  assert_true(bad_mul.has_error())

  let good =
    #|import "list"
    #|a: list.Concat([[1, 2], [3]])
    #|b: list.Repeat(["x"], 3)
  let out = @cue.export_json_string(good, indent=0)
  assert_true(out.contains("\"a\":[1,2,3]"))
  assert_true(out.contains("\"b\":[\"x\",\"x\",\"x\"]"))
}

///|
test "edge: regex validation rejects malformed regex patterns cleanly" {
  let bad_re = @cue.eval("x: string & =~\"[unclosed\" & \"abc\"")
  assert_true(bad_re.has_error())
}

///|
test "edge: JSON string escaping and YAML reserved word quoting" {
  let src =
    #|msg: "line1\nline2\t\"quoted\"\\slash"
    #|flag_str: "true"
    #|num_str: "123"
  let j = @cue.export_json_string(src, indent=0)
  assert_true(j.contains("\\nline2\\t\\\"quoted\\\"\\\\slash"))

  let y = @cue.export_yaml_string(src)
  assert_true(y.contains("flag_str: \"true\""))
  assert_true(y.contains("num_str: \"123\""))
}
