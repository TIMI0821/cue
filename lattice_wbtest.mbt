///|
test "lattice: algebraic laws (identity, idempotence, commutativity, bottom)" {
  let v1 = VInt(42L)
  let v2 = VBasic(IntKind)
  let b1 = VBound({ op: BGte, scalar: SInt(0L), })
  let b2 = VBound({ op: BLt, scalar: SInt(100L), })

  // Identity
  assert_eq(unify(VTop, v1), v1)
  assert_eq(unify(v1, VTop), v1)

  // Idempotence
  assert_eq(unify(v1, v1), v1)
  assert_eq(unify(v2, v2), v2)

  // Commutativity
  assert_eq(unify(v1, v2), unify(v2, v1))
  assert_eq(unify(b1, b2), unify(b2, b1))

  // Associativity
  let lhs = unify(unify(v2, b1), b2)
  let rhs = unify(v2, unify(b1, b2))
  assert_eq(lhs, rhs)
  assert_eq(unify(lhs, VInt(50L)), VInt(50L))
  assert_true(unify(lhs, VInt(100L)).is_bottom())
  assert_true(unify(lhs, VInt(-1L)).is_bottom())
}

///|
test "lattice: numeric bounds, point collapse, and integer gap contradiction" {
  // >=5 & <=5 is valid (non-bottom) and accepts 5, rejects 4 and 6
  let ge5 = VBound({ op: BGte, scalar: SInt(5L), })
  let le5 = VBound({ op: BLte, scalar: SInt(5L), })
  let tight = unify(ge5, le5)
  assert_false(tight.is_bottom())
  assert_eq(unify(tight, VInt(5L)), VInt(5L))
  assert_true(unify(tight, VInt(6L)).is_bottom())

  // >5 & <=5 -> bottom
  let gt5 = VBound({ op: BGt, scalar: SInt(5L), })
  assert_true(unify(gt5, le5).is_bottom())

  // int & >1 & <2 -> bottom (no integer exists between 1 and 2!)
  let gt1 = VBound({ op: BGt, scalar: SInt(1L), })
  let lt2 = VBound({ op: BLt, scalar: SInt(2L), })
  let range_int = unify(VBasic(IntKind), unify(gt1, lt2))
  assert_true(range_int.is_bottom())

  // int & >=1 & <2 accepts 1 and rejects 2
  let ge1 = VBound({ op: BGte, scalar: SInt(1L), })
  let one_only = unify(VBasic(IntKind), unify(ge1, lt2))
  assert_false(one_only.is_bottom())
  assert_eq(unify(one_only, VInt(1L)), VInt(1L))
  assert_true(unify(one_only, VInt(2L)).is_bottom())

  // int & float -> bottom; number & int -> int; 3 & 3.0 -> bottom
  assert_true(unify(VBasic(IntKind), VBasic(FloatKind)).is_bottom())
  assert_eq(unify(VBasic(NumberKind), VBasic(IntKind)), VBasic(IntKind))
  assert_true(unify(VInt(3L), VFloat(3.0)).is_bottom())
}

///|
test "lattice: regex bounds, disjunctions, closed structs, and subsumption" {
  let re = VBound({ op: BMatch, scalar: SString("^[a-z]+$"), })
  assert_eq(unify(re, VString("hello")), VString("hello"))
  assert_true(unify(re, VString("Hello123")).is_bottom())

  let disj = make_disjunction([
    { value: VString("dev"), is_default: true, },
    { value: VString("prod"), is_default: false, },
  ])
  assert_eq(unify(disj, VString("prod")), VString("prod"))
  assert_true(unify(disj, VString("qa")).is_bottom())

  // Subsumption: number ⊒ int ⊒ (int & >=0) ⊒ 42
  assert_true(subsumes(VBasic(NumberKind), VBasic(IntKind)))
  assert_true(subsumes(VBasic(IntKind), VInt(42L)))
  assert_false(subsumes(VInt(42L), VBasic(IntKind)))
}
