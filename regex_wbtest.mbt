///|
test "regex: anchors, classes, quantifiers, alternation, unanchored search" {
  assert_true(regex_match("^[a-z][a-z0-9-]{2,15}$", "api-server-01"))
  assert_false(regex_match("^[a-z][a-z0-9-]{2,15}$", "1bad"))
  assert_false(regex_match("^[a-z][a-z0-9-]{2,15}$", "ab"))
  assert_true(regex_match("^v\\d+\\.\\d+\\.\\d+$", "v1.23.4"))
  assert_false(regex_match("^v\\d+\\.\\d+\\.\\d+$", "v1.2"))
  assert_true(regex_match("foo|bar", "hello bar world"))
  assert_false(regex_match("foo|bar", "hello baz world"))
  assert_true(
    regex_match(
      "^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}$", "user+tag@example.com",
    ),
  )
  assert_false(
    regex_match(
      "^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}$", "not-an-email",
    ),
  )
  assert_true(regex_match("\\bprod\\b", "env=prod;"))
  assert_false(regex_match("\\bprod\\b", "env=production"))
}

///|
test "regex: invalid patterns raise RegexError" {
  let r1 : Result[CompiledRegex, CueError] = try Ok(compile_regex("[unclosed")) catch {
    e => Err(e)
  }
  let r2 : Result[CompiledRegex, CueError] = try Ok(compile_regex("(unclosed")) catch {
    e => Err(e)
  }
  let r3 : Result[CompiledRegex, CueError] = try Ok(compile_regex("a{5,2}")) catch {
    e => Err(e)
  }
  assert_true(r1 is Err(_))
  assert_true(r2 is Err(_))
  assert_true(r3 is Err(_))
}
