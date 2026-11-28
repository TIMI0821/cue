///|
/// Comprehensive black-box tests for builtins, core stdlib (`strings`, `list`, `math`),
/// predeclared bounded types, bytes Base64 export, `vet`, `format_value`, and YAML edge cases.

///|
test "builtins: len, and, or, close, div, mod, quo, rem and error paths" {
  let ok_src =
    #|l_str:  len("moonbit")
    #|l_list: len([10, 20, 30])
    #|l_map:  len({a: 1, b: 2, _hidden: 3, #Def: {x: int}})
    #|u_and:  and([{a: 1}, {b: 2}])
    #|u_or:   or(["x", "y", "z"]) & "y"
    #|c_obj:  close({k: 1})
    #|d_val:  div(-7, 3)
    #|m_val:  mod(-7, 3)
    #|q_val:  quo(-7, 3)
    #|r_val:  rem(-7, 3)
  let out = @cue.export_json_string(ok_src, indent=0)
  assert_true(out.contains("\"l_str\":7"))
  assert_true(out.contains("\"l_list\":3"))
  assert_true(out.contains("\"l_map\":2"))
  assert_true(out.contains("\"u_or\":\"y\""))
  assert_true(out.contains("\"d_val\":-3"))
  assert_true(out.contains("\"m_val\":2"))
  assert_true(out.contains("\"q_val\":-2"))
  assert_true(out.contains("\"r_val\":-1"))

  // Error paths: wrong arity & invalid argument types
  assert_true(@cue.eval("x: len(1, 2)").has_error())
  assert_true(@cue.eval("x: len(42)").has_error())
  assert_true(@cue.eval("x: and(123)").has_error())
  assert_true(@cue.eval("x: or([])").has_error())
  assert_true(@cue.eval("x: or(123)").has_error())
  assert_true(@cue.eval("x: close(1, 2)").has_error())
  assert_true(@cue.eval("x: div(1)").has_error())
  assert_true(@cue.eval("x: quo(5, 0)").has_error())
  assert_true(@cue.eval("x: unknown_fn(1)").has_error())
}

///|
test "stdlib: strings package functions and error handling" {
  let src =
    #|import "strings"
    #|p1: strings.HasPrefix("moonbit-cue", "moon")
    #|p2: strings.HasSuffix("moonbit-cue", "cue")
    #|p3: strings.Contains("moonbit-cue", "bit")
    #|p4: strings.ToLower("HeLLo")
    #|p5: strings.ToUpper("HeLLo")
    #|p6: strings.TrimSpace("  spaced\t ")
    #|p7: strings.Split("a:b:c", ":")
    #|p8: strings.Join(["x", "y", "z"], "/")
    #|p9: strings.MinRunes("hello", 3)
    #|p10: strings.MaxRunes("hello", 5)
  let out = @cue.export_json_string(src, indent=0)
  assert_true(out.contains("\"p1\":true"))
  assert_true(out.contains("\"p2\":true"))
  assert_true(out.contains("\"p3\":true"))
  assert_true(out.contains("\"p4\":\"hello\""))
  assert_true(out.contains("\"p5\":\"HELLO\""))
  assert_true(out.contains("\"p6\":\"spaced\""))
  assert_true(out.contains("\"p7\":[\"a\",\"b\",\"c\"]"))
  assert_true(out.contains("\"p8\":\"x/y/z\""))
  assert_true(out.contains("\"p9\":true"))
  assert_true(out.contains("\"p10\":true"))

  // Unimported package & invalid stdlib calls
  assert_true(@cue.eval("x: strings.ToUpper(\"a\")").has_error())
  assert_true(
    @cue.eval("import \"strings\"\nx: strings.ToUpper(123)").has_error(),
  )
  assert_true(
    @cue.eval("import \"strings\"\nx: strings.NoSuchFn(\"a\")").has_error(),
  )
}

///|
test "stdlib: list and math packages and error handling" {
  let src =
    #|import "list"
    #|import "math"
    #|c1: list.Contains([1, 2, 3], 2)
    #|c2: list.Contains([1, 2, 3], 9)
    #|u1: list.UniqueItems(["a", "b", "c"])
    #|u2: list.UniqueItems(["a", "b", "a"])
    #|m1: list.MinItems([1, 2], 2)
    #|m2: list.MaxItems([1, 2], 1)
    #|cat: list.Concat([[1, 2], [3, 4]])
    #|rep: list.Repeat([7], 3)
    #|sum_i: list.Sum([1, 2, 3, 4])
    #|sum_f: list.Sum([1, 2.5])
    #|a1: math.Abs(-9)
    #|a2: math.Abs(-3.5)
    #|fl: math.Floor(3.9)
    #|ce: math.Ceil(3.1)
  let out = @cue.export_json_string(src, indent=0)
  assert_true(out.contains("\"c1\":true"))
  assert_true(out.contains("\"c2\":false"))
  assert_true(out.contains("\"u1\":true"))
  assert_true(out.contains("\"u2\":false"))
  assert_true(out.contains("\"m1\":true"))
  assert_true(out.contains("\"m2\":false"))
  assert_true(out.contains("\"cat\":[1,2,3,4]"))
  assert_true(out.contains("\"rep\":[7,7,7]"))
  assert_true(out.contains("\"sum_i\":10"))
  assert_true(out.contains("\"sum_f\":3.5"))
  assert_true(out.contains("\"a1\":9"))
  assert_true(out.contains("\"a2\":3.5"))
  assert_true(out.contains("\"fl\":3"))
  assert_true(out.contains("\"ce\":4"))

  assert_true(@cue.eval("import \"list\"\nx: list.Repeat([1], -1)").has_error())
  assert_true(@cue.eval("import \"list\"\nx: list.Sum([\"a\"])").has_error())
  assert_true(@cue.eval("import \"math\"\nx: math.Abs(\"nope\")").has_error())
}

///|
test "types: predeclared integer/float bounds, bytes base64 export, and logical ops" {
  let src =
    #|u0: uint & 0
    #|u8: uint8 & 255
    #|u16: uint16 & 65535
    #|u32: uint32 & 100000
    #|u64: uint64 & 1000000
    #|i8: int8 & -128
    #|i16: int16 & 32767
    #|i32: int32 & -100000
    #|i64: int64 & 999
    #|f32: float32 & 1.25
    #|f64: float64 & -2.5
    #|raw: 'hello'
    #|b1: true && !false
    #|b2: false || (3 > 2 && 2 <= 2 && 1 != 2)
    #|b3: "abc" =~ "^a" && "abc" !~ "^z"
  let out = @cue.export_json_string(src, indent=0)
  // Base64("hello") == "aGVsbG8="
  assert_true(out.contains("\"raw\":\"aGVsbG8=\""))
  assert_true(out.contains("\"b1\":true"))
  assert_true(out.contains("\"b2\":true"))
  assert_true(out.contains("\"b3\":true"))

  assert_true(@cue.eval("x: uint & -1").has_error())
  assert_true(@cue.eval("x: int8 & 128").has_error())
  assert_true(@cue.eval("x: uint16 & 70000").has_error())
}

///|
test "api: vet(), format_value(), and YAML complex blocks/comments/flows" {
  @cue.vet("a: int & >0 & 5\nb: string | *\"ok\"")

  let vet_err : Result[Unit, @cue.CueError] = Ok(@cue.vet("a: 1 & 2")) catch {
    e => Err(e)
  }
  assert_true(vet_err is Err(_))

  let v = @cue.eval("x: int & >=1 & <=10\ny: *\"a\" | \"b\"\nz: [1, ...int]")
  let formatted = @cue.format_value(v)
  assert_true(formatted.contains("int"))
  assert_true(formatted.contains("*\"a\""))
  assert_true(formatted.contains("...int"))

  // YAML with comments, document marker, nested sequences of maps, flow lists, nulls, floats
  let yaml_doc =
    #|---
    #|# Service deployment descriptor
    #|name: gateway
    #|ratio: 0.75
    #|empty_val: null
    #|tags: [edge, v2]
    #|routes:
    #|  - path: "/api"
    #|    timeout: 30
    #|  - path: "/health"
    #|    timeout: 5
  let schema =
    #|close({
    #|  name: string & =~"^[a-z]+$"
    #|  ratio: float & >0 & <1
    #|  empty_val: null
    #|  tags: [...string]
    #|  routes: [...{
    #|    path: string & =~"^/"
    #|    timeout: int & >=1 & <=60
    #|  }]
    #|})
  @cue.vet_yaml(schema, yaml_doc)
}

///|
test "lattice: disjunction-disjunction unification, dynamic labels, and struct iteration" {
  let src =
    #|d: (*"a" | "b") & ("b" | *"c")
    #|src_map: {
    #|  alpha: 1
    #|  beta:  2
    #|}
    #|doubled_map: {
    #|  for k, v in src_map {
    #|    "\(k)_2": v * 2
    #|  }
    #|}
    #|keys_list: [for k, _ in src_map { k }]
    #|let prefix = "dyn"
    #|"\(prefix)_key": 99
  let out = @cue.export_json_string(src, indent=0)
  assert_true(out.contains("\"d\":\"b\""))
  assert_true(out.contains("\"alpha_2\":2"))
  assert_true(out.contains("\"beta_2\":4"))
  assert_true(out.contains("\"dyn_key\":99"))
}
