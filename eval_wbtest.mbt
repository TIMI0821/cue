///|
test "eval: lazy struct unification with sibling interpolation and defaults" {
  let src =
    #|#Service: {
    #|  host: string | *"localhost"
    #|  port: uint16 | *8080
    #|  url:  "http://\(host):\(port)"
    #|}
    #|
    #|api: #Service & {
    #|  port: 9090
    #|}
  let val = eval_file(parse(src))
  assert_false(val.has_error())
  match val {
    VStruct(root) =>
      match root.get_field("api") {
        Some(f) =>
          match f.value {
            VStruct(api) => {
              assert_eq(api.get_field("port").unwrap().value, VInt(9090L))
              assert_eq(
                api.get_field("url").unwrap().value,
                VString("http://localhost:9090"),
              )
            }
            _ => fail("expected api struct")
          }
        None => fail("missing api field")
      }
    _ => fail("expected root struct")
  }
}

///|
test "eval: closed struct rejects extra field while ellipsis (...) keeps definition open" {
  let bad =
    #|#Point: {
    #|  x: int
    #|  y: int
    #|}
    #|p: #Point & { x: 1, y: 2, z: 3 }
  let bad_val = eval_file(parse(bad))
  assert_true(bad_val.has_error())

  let open_def =
    #|#OpenPoint: {
    #|  x: int
    #|  y: int
    #|  ...
    #|}
    #|p3d: #OpenPoint & {
    #|  x: 1
    #|  y: 2
    #|  z: 3
    #|}
  let good_val = eval_file(parse(open_def))
  assert_false(good_val.has_error())
}

///|
test "eval: forward references, cycle detection, comprehensions, and stdlib" {
  let src =
    #|import "strings"
    #|import "list"
    #|
    #|a: b + 5
    #|b: 10
    #|nums: [1, 2, 3, 4]
    #|evens: [for x in nums if (x mod 2) == 0 { x * 10 }]
    #|total: list.Sum(evens)
    #|greeting: strings.ToUpper("hello cue")
    #|
    #|env: "prod"
    #|if env == "prod" {
    #|  replicas: 3
    #|}
    #|
    #|services: {
    #|  for name in ["auth", "billing"] {
    #|    "\(name)-svc": {
    #|      enabled: true
    #|    }
    #|  }
    #|}
  let val = eval_file(parse(src))
  assert_false(val.has_error())
  match val {
    VStruct(root) => {
      assert_eq(root.get_field("a").unwrap().value, VInt(15L))
      assert_eq(root.get_field("total").unwrap().value, VInt(60L))
      assert_eq(
        root.get_field("greeting").unwrap().value,
        VString("HELLO CUE"),
      )
      assert_eq(root.get_field("replicas").unwrap().value, VInt(3L))
      match root.get_field("services").unwrap().value {
        VStruct(svcs) => {
          assert_true(svcs.get_field("auth-svc") is Some(_))
          assert_true(svcs.get_field("billing-svc") is Some(_))
        }
        _ => fail("expected services struct")
      }
    }
    _ => fail("expected root struct")
  }

  // Cycle detection
  let cyc = eval_file(parse("x: y\ny: x"))
  assert_true(cyc.has_error())
}
