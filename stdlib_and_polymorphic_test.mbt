///|
/// Tests for discriminated struct disjunctions, `encoding/json`, `struct`,
/// and extended `strings` / `list` standard library functions.

///|
test "lattice: discriminated struct disjunction (tagged union schema)" {
  let src =
    #|#Circle: {
    #|  kind:   "circle"
    #|  radius: number & >0
    #|}
    #|#Rect: {
    #|  kind: "rect"
    #|  w:    number & >0
    #|  h:    number & >0
    #|}
    #|#Shape: #Circle | #Rect
    #|
    #|s1: #Shape & { kind: "circle", radius: 5 }
    #|s2: #Shape & { kind: "rect", w: 3, h: 4 }
  let out = @cue.export_json_string(src, indent=0)
  assert_true(out.contains("\"kind\":\"circle\""))
  assert_true(out.contains("\"radius\":5"))
  assert_true(out.contains("\"kind\":\"rect\""))
  assert_true(out.contains("\"h\":4"))

  // Invalid union member (negative radius) must fail
  let bad =
    #|#Circle: { kind: "circle", radius: number & >0 }
    #|#Rect:   { kind: "rect", w: number & >0, h: number & >0 }
    #|#Shape:  #Circle | #Rect
    #|bad_s:   #Shape & { kind: "circle", radius: -1 }
  let res : Result[Json, @cue.CueError] = Ok(@cue.export_json(bad)) catch {
    e => Err(e)
  }
  assert_true(res is Err(_))
}

///|
test "stdlib: encoding/json Marshal, Unmarshal, Valid, Validate" {
  let src =
    #|import "encoding/json"
    #|
    #|#Payload: {
    #|  id:   int & >0
    #|  name: string & =~"^[a-z]+$"
    #|}
    #|
    #|encoded: json.Marshal({ id: 42, name: "alice" })
    #|decoded: json.Unmarshal("{\"id\": 7, \"name\": \"bob\"}")
    #|is_ok:   json.Valid("{\"a\":1}")
    #|is_bad:  json.Valid("{broken")
    #|checked: json.Validate("{\"id\": 9, \"name\": \"moon\"}", #Payload)
  let out = @cue.export_json_string(src, indent=0)
  assert_true(out.contains("\"is_ok\":true"))
  assert_true(out.contains("\"is_bad\":false"))
  assert_true(out.contains("\"checked\":true"))
  assert_true(out.contains("\"name\":\"bob\""))

  // Invalid JSON against #Payload fails json.Validate
  let bad_val =
    #|import "encoding/json"
    #|#Payload: { id: int & >0 }
    #|checked: json.Validate("{\"id\": -5}", #Payload)
  assert_true(@cue.eval(bad_val).has_error())
}

///|
test "stdlib: struct.MinFields/MaxFields and extended strings/list functions" {
  let src =
    #|import "strings"
    #|import "list"
    #|import "struct"
    #|
    #|t1: strings.TrimPrefix("v1.2.3", "v")
    #|t2: strings.TrimSuffix("config.cue", ".cue")
    #|t3: strings.Replace("a-b-c-d", "-", "_", 2)
    #|t4: strings.Replace("a-b-c", "-", "/", -1)
    #|t5: strings.Count("banana", "an")
    #|
    #|l1: list.SortStrings(["zebra", "apple", "mango"])
    #|l2: list.Take([10, 20, 30, 40], 2)
    #|l3: list.Drop([10, 20, 30, 40], 2)
    #|
    #|s1: struct.MinFields({ a: 1, b: 2 }, 2)
    #|s2: struct.MaxFields({ a: 1, b: 2 }, 1)
  let out = @cue.export_json_string(src, indent=0)
  assert_true(out.contains("\"t1\":\"1.2.3\""))
  assert_true(out.contains("\"t2\":\"config\""))
  assert_true(out.contains("\"t3\":\"a_b_c-d\""))
  assert_true(out.contains("\"t4\":\"a/b/c\""))
  assert_true(out.contains("\"t5\":2"))
  assert_true(out.contains("\"l1\":[\"apple\",\"mango\",\"zebra\"]"))
  assert_true(out.contains("\"l2\":[10,20]"))
  assert_true(out.contains("\"l3\":[30,40]"))
  assert_true(out.contains("\"s1\":true"))
  assert_true(out.contains("\"s2\":false"))
}
