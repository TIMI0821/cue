///|
test "lexer: numbers with SI multipliers, hex, binary, octal" {
  let tokens = tokenize("42 1_000 0xff 0b1010 0o77 1K 2Ki 1.5K 3.14 1e3")
  let vals : Array[String] = []
  for tok in tokens {
    match tok.kind {
      IntLit(v, _) => vals.push("int:\{v}")
      FloatLit(v, _) => vals.push("float:\{v}")
      _ => ()
    }
  }
  assert_eq(vals, [
    "int:42", "int:1000", "int:255", "int:10", "int:63", "int:1000", "int:2048",
    "int:1500", "float:3.14", "float:1000",
  ])
}

///|
test "lexer: raw strings, multiline strings, and interpolation" {
  let tokens = tokenize(
    (
      #|#"hello\nworld"#
      #|"hi \(name)!"
      #|"""
      #|  line1
      #|  line2
      #|  """
    ),
  )
  let mut saw_raw = false
  let mut saw_interp = false
  let mut saw_multi = false
  for tok in tokens {
    match tok.kind {
      StringLit("hello\\nworld") => saw_raw = true
      InterpString(parts) => {
        assert_eq(parts.length(), 3)
        saw_interp = true
      }
      StringLit("line1\nline2") => saw_multi = true
      _ => ()
    }
  }
  assert_true(saw_raw)
  assert_true(saw_interp)
  assert_true(saw_multi)
}

///|
test "parser: definitions, bounds, disjunctions, defaults, and comprehensions" {
  let src =
    #|package demo
    #|import "strings"
    #|
    #|#Server: {
    #|  host: string | *"127.0.0.1"
    #|  port: int & >=1 & <=65535 | *8080
    #|  env!: "dev" | "staging" | "prod"
    #|  tls?: bool
    #|  labels: [string]: string
    #|}
    #|
    #|nested: a: b: 10
    #|doubled: [for x in [1, 2, 3] if x > 1 { x * 2 }]
  let file = parse(src)
  assert_eq(file.package_name, Some("demo"))
  assert_eq(file.imports.length(), 1)
  assert_eq(file.imports[0].path, "strings")
  assert_eq(file.decls.length(), 3)
}

///|
test "parser: rejects invalid syntax with span" {
  let res : Result[File, CueError] = try Ok(parse("a: { b: ")) catch {
    e => Err(e)
  }
  assert_true(res is Err(_))
}
