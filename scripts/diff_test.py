#!/usr/bin/env python3
"""
Differential conformance harness comparing TIMI0821/cue (MoonBit) directly
against the official Go CUE reference implementation (`cue export` / `cue vet`).

Usage:
  python scripts/diff_test.py [--cue-bin path/to/cue]
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile

EXPORT_CASES = [
    # 1. Basic literals & SI multipliers
    ("literals_and_si", """
a: 42
b: 1_000
c: 0xff
d: 0b1010
e: 0o77
f: 1K
g: 2Ki
h: 1.5K
i: true
j: null
k: "hello"
"""),
    # 2. Numeric & string bounds (concrete & non-concrete check)
    ("numeric_bounds_ok", """
a: int & >=0 & <=100 & 42
b: number & >0 & <10 & 3.5
c: >=5 & <=5 & 5
d: int & >=1 & <2 & 1
e: string & !="admin" & "alice"
"""),
    ("numeric_bounds_tight_incomplete", """
c: >=5 & <=5
"""),
    # 3. Numeric bound contradiction (conflict)
    ("numeric_bounds_conflict", """
a: >10 & <5
"""),
    # 4. Integer gap contradiction (no int strictly between 1 and 2)
    ("int_gap_conflict", """
a: int & >1 & <2
"""),
    # 5. Int vs float distinction
    ("int_vs_float_conflict", """
a: int & 3.0
"""),
    # 6. Exact 3 vs 3.0 conflict
    ("three_vs_three_point_zero", """
a: 3 & 3.0
"""),
    # 7. Regex bounds match
    ("regex_bounds_ok", r"""
host: string & =~"^[a-z][a-z0-9-]{2,15}$" & "api-prod-01"
ver:  string & =~"^v\\d+\\.\\d+\\.\\d+$" & "v1.23.4"
safe: string & !~"secret|token" & "public-key"
"""),
    # 8. Regex bound mismatch
    ("regex_bounds_fail", r"""
host: string & =~"^[a-z]+$" & "Bad123"
"""),
    # 9. Regex negative bound failure
    ("regex_not_match_fail", r"""
safe: string & !~"secret" & "my_secret_key"
"""),
    # 10. Disjunctions and default selection
    ("disjunction_defaults", """
env: *"dev" | "staging" | "prod"
port: uint16 | *8080
override: (*"dev" | "prod") & "prod"
narrowed: (*1 | 2 | 3) & >=2 & 2
"""),
    # 11. Ambiguous defaults fail export
    ("ambiguous_defaults_fail", """
x: *1 | *2
"""),
    # 12. Disjunction elimination (conflict)
    ("disjunction_no_match_fail", """
x: ("a" | "b") & "c"
"""),
    # 13. Lazy definition unification with sibling interpolation
    ("lazy_def_interpolation", """
#Server: {
    host: string | *"127.0.0.1"
    port: uint16 | *8080
    url:  "http://\\(host):\\(port)"
}
api: #Server & {
    port: 9090
}
"""),
    # 14. Nested struct overrides across conjunctions
    ("nested_struct_override", """
#App: {
    db: {
        host: string | *"localhost"
        port: int | *5432
        dsn:  "postgres://\\(host):\\(port)"
    }
}
prod: #App & {
    db: port: 6432
}
"""),
    # 15. Closed definition rejects extra field
    ("closed_def_extra_fail", """
#Point: {
    x: int
    y: int
}
p: #Point & { x: 1, y: 2, z: 3 }
"""),
    # 16. Open definition with ellipsis allows extra field
    ("open_def_ellipsis_ok", """
#OpenPoint: {
    x: int
    y: int
    ...
}
p: #OpenPoint & { x: 1, y: 2, z: 3 }
"""),
    # 17. Optional fields omitted when unset, validated when set
    ("optional_fields", """
#User: {
    name:  string
    email?: string
    age?:   int & >=0
}
u1: #User & { name: "alice" }
u2: #User & { name: "bob", age: 30 }
"""),
    # 18. Required field (!) missing fails export
    ("required_field_missing_fail", """
#Req: {
    id!: int
    name: string | *"anon"
}
x: #Req
"""),
    # 19. Required field (!) satisfied passes export
    ("required_field_ok", """
#Req: {
    id!: int
    name: string | *"anon"
}
x: #Req & { id: 7 }
"""),
    # 20. Hidden fields & definitions excluded from JSON export
    ("hidden_and_defs_excluded", """
#Schema: { x: int }
_secret: "internal"
a: #Schema & { x: 10 }
b: _secret
"""),
    # 21. Pattern constraints
    ("pattern_constraints_ok", """
scores: {
    [string]: int & >=0 & <=100
    alice: 95
    bob:   88
}
"""),
    # 22. Pattern constraint violation
    ("pattern_constraints_fail", """
scores: {
    [string]: int & >=0 & <=100
    alice: 120
}
"""),
    # 23. Forward references and lexical let bindings
    ("forward_ref_and_let", """
let factor = 3
a: b * factor
b: c + 2
c: 4
"""),
    # 24. Cyclic reference error
    ("cycle_error_fail", """
a: b
b: a
"""),
    # 25. Field comprehension with for & if
    ("field_comprehension", """
env: "prod"
if env == "prod" {
    replicas: 3
    tls: true
}
if env == "dev" {
    replicas: 1
}
services: {
    for i, name in ["auth", "pay"] {
        "\\(name)": {
            index: i
            port:  8000 + i
        }
    }
}
"""),
    # 26. List comprehension with filter
    ("list_comprehension", """
nums: [1, 2, 3, 4, 5, 6]
evens: [for x in nums if mod(x, 2) == 0 { x * 10 }]
"""),
    # 27. Open list unification `[int, ...string]`
    ("open_list_ok", """
#Tuple: [int, ...string]
v: #Tuple & [1, "a", "b"]
"""),
    # 28. Closed list length mismatch fails
    ("closed_list_len_fail", """
a: [1, 2] & [1, 2, 3]
"""),
    # 29. Open list defaults to prefix on export (CUE v0.18 semantics)
    ("open_list_prefix_export", """
a: [1, ...int]
"""),
    # 30. Arithmetic: Euclidean div/mod vs truncated quo/rem builtins
    ("int_div_mod_quo_rem", """
d1: div(-7, 3)
m1: mod(-7, 3)
q1: quo(-7, 3)
r1: rem(-7, 3)
"""),
    # 31. Builtins: len, and, or, close
    ("builtins_core", """
l1: len("hello")
l2: len([1, 2, 3, 4])
l3: len({a: 1, b: 2, _h: 3})
u:  and([{a: 1}, {b: 2}])
d:  or(["x", "y"]) & "y"
"""),
    # 32. Stdlib: strings, list, math
    ("stdlib_strings_list_math", """
import "strings"
import "list"
import "math"

up:   strings.ToUpper("moonbit")
low:  strings.ToLower("CUE")
trim: strings.TrimSpace("  ok  ")
pref: strings.HasPrefix("cue-lang", "cue")
join: strings.Join(["a", "b", "c"], "-")
splt: strings.Split("x,y,z", ",")
sum:  list.Sum([10, 20, 30])
has:  list.Contains([1, 2, 3], 2)
uniq: list.UniqueItems([1, 2, 3])
rep:  list.Repeat([1, 2], 2)
cat:  list.Concat([[1], [2, 3]])
abs:  math.Abs(-42)
"""),
    # 33. String concat/repeat ok; list arithmetic rejected per CUE v0.11+
    ("string_concat_and_repeat", """
s: "ha" * 3
t: "foo" + "-" + "bar"
"""),
    ("list_add_rejected_v011", """
c: [1] + [2, 3]
"""),
    # 34. Slicing and indexing
    ("index_and_slice", """
xs: [10, 20, 30, 40, 50]
first: xs[0]
mid:   xs[1:4]
head:  xs[:2]
tail:  xs[3:]
obj:   { "k-1": "val" }
pick:  obj["k-1"]
"""),
    # 35. Commutativity & multi-field merging
    ("commutativity", """
x: { a: int & >0, b: string | *"hi" } & { a: 5, c: true }
y: { a: 5, c: true } & { a: int & >0, b: string | *"hi" }
"""),
    # 36. Multiline strings & raw strings
    ("multiline_and_raw_strings", '''
raw: #"a\\nb"#
multi: """
    line one
    line two
    """
'''),
    # 37. Explicit bottom literal fails
    ("explicit_bottom_fail", """
a: _|_
"""),
    # 38. Incomplete non-concrete field fails export
    ("incomplete_field_fail", """
a: int & >0
"""),
    # 39. Predeclared bounded integer types (`uint8`, `int8`, `uint16`)
    ("predeclared_bounded_ints_ok", """
b: uint8 & 255
s: int8 & -128
p: uint16 & 65535
"""),
    # 40. Bounded integer overflow fails
    ("predeclared_uint8_overflow_fail", """
b: uint8 & 256
"""),
    # 41. Discriminated struct disjunction (tagged union)
    ("discriminated_struct_disjunction_ok", """
#Circle: {
    kind:   "circle"
    radius: number & >0
}
#Rect: {
    kind: "rect"
    w:    number & >0
    h:    number & >0
}
#Shape: #Circle | #Rect
s1: #Shape & { kind: "circle", radius: 5 }
s2: #Shape & { kind: "rect", w: 3, h: 4 }
"""),
    # 42. Discriminated struct disjunction violation
    ("discriminated_struct_disjunction_fail", """
#Circle: { kind: "circle", radius: number & >0 }
#Rect:   { kind: "rect", w: number & >0, h: number & >0 }
#Shape:  #Circle | #Rect
bad:     #Shape & { kind: "circle", radius: -2 }
"""),
    # 43. Discriminated struct unknown field rejected by closed branch
    ("discriminated_struct_extra_field_fail", """
#Circle: { kind: "circle", radius: number & >0 }
#Rect:   { kind: "rect", w: number & >0, h: number & >0 }
#Shape:  #Circle | #Rect
bad:     #Shape & { kind: "circle", radius: 5, w: 10 }
"""),
    # 44. encoding/json Marshal, Unmarshal, Valid, Validate
    ("stdlib_encoding_json", r"""
import "encoding/json"
#Item: { id: int & >0, name: string }
m: json.Marshal({ a: 1, b: "ok" })
u: json.Unmarshal("{\"id\": 7, \"name\": \"moon\"}")
v1: json.Valid("{\"ok\":true}")
v2: json.Valid("{bad")
chk: json.Validate("{\"id\": 3, \"name\": \"cue\"}", #Item)
"""),
    # 45. encoding/json Validate failure on invalid payload
    ("stdlib_encoding_json_validate_fail", r"""
import "encoding/json"
#Item: { id: int & >0 }
chk: json.Validate("{\"id\": -1}", #Item)
"""),
    # 46. Extended strings stdlib (TrimPrefix, TrimSuffix, Replace, Count)
    ("stdlib_strings_extended", """
import "strings"
a: strings.TrimPrefix("v1.2.3", "v")
b: strings.TrimSuffix("demo.cue", ".cue")
c: strings.Replace("a-b-c-d", "-", "_", 2)
d: strings.Replace("a-b-c", "-", "/", -1)
e: strings.Count("banana", "an")
"""),
    # 47. Extended list stdlib (SortStrings, Take, Drop)
    ("stdlib_list_extended", """
import "list"
s: list.SortStrings(["zebra", "apple", "mango"])
t: list.Take([1, 2, 3, 4], 2)
d: list.Drop([1, 2, 3, 4], 2)
"""),
    # 48. struct.MinFields and struct.MaxFields
    ("stdlib_struct_fields", """
import "struct"
a: struct.MinFields({ x: 1, y: 2 }, 2)
b: struct.MaxFields({ x: 1, y: 2 }, 1)
c: struct.MaxFields({ x: 1, _h: 2, #D: { z: int } }, 1)
"""),
    # 49. Nested comprehensions with let clause
    ("nested_comp_with_let", """
matrix: [
    for i in [1, 2] {
        let base = i * 10
        [for j in [1, 2, 3] { base + j }]
    },
]
"""),
    # 50. Struct iteration comprehension
    ("struct_iteration_comp", """
input: {
    alpha: 10
    beta:  20
}
scaled: {
    for k, v in input {
        "\\(k)_x2": v * 2
    }
}
"""),
    # 51. Unicode escape in string & hex escape in bytes
    ("unicode_and_bytes_escapes", r"""
cn: "\u4e2d\u6587"
raw: '\x41\x42'
"""),
    # 51b. Hex escape rejected in string literal per CUE spec
    ("hex_escape_in_string_fail", r"""
bad: "\x41"
"""),
    # 52. Bytes literal exports as RFC 4648 Base64
    ("bytes_base64_export", """
raw: 'hello'
"""),
    # 53. Boolean short-circuiting and logical operators
    ("boolean_logic", """
a: true && !false
b: false || (5 > 3 && 3 <= 3)
c: "abc" =~ "^a" && "abc" !~ "^z"
"""),
    # 54. Negative numbers and float arithmetic
    ("negative_float_math", """
a: -10 + 3
b: -2.5 * 4
c: 10 / 4
"""),
    # 55. Disjunction-disjunction intersection
    ("disjunction_intersection", """
a: ("x" | "y") & ("y" | "z")
b: (*1 | 2) & (2 | *3)
"""),
]

VET_JSON_CASES = [
    ("vet_valid_payload", """
close({
    name: string & =~"^[a-z]+$"
    age:  int & >=0 & <=150
    role: *"user" | "admin"
})
""", '{"name": "alice", "age": 28}', True),
    ("vet_invalid_bound", """
close({
    name: string & =~"^[a-z]+$"
    age:  int & >=0 & <=150
})
""", '{"name": "alice", "age": 200}', False),
    ("vet_invalid_extra_field", """
close({
    name: string
})
""", '{"name": "alice", "extra": 1}', False),
    ("vet_invalid_regex", """
close({
    code: string & =~"^ORD-[0-9]{4}$"
})
""", '{"code": "BAD-12"}', False),
    ("vet_invalid_float_for_int", """
close({
    count: int & >=1
})
""", '{"count": 1.5}', False),
    ("vet_valid_nested_list_and_optional", """
close({
    env: "dev" | "prod"
    tags: [...string]
    note?: string
})
""", '{"env": "prod", "tags": ["a", "b"]}', True),
    ("vet_invalid_list_elem_type", """
close({
    ports: [...uint16]
})
""", '{"ports": [80, 70000]}', False),
    ("vet_invalid_missing_required", """
close({
    id!: int
    name: string
})
""", '{"name": "alice"}', False),
]


def find_cue_bin(explicit):
    if explicit:
        return os.path.abspath(explicit) if os.path.exists(explicit) else explicit
    local_win = os.path.join(os.path.dirname(__file__), "..", ".tools", "cue.exe")
    if os.path.exists(local_win):
        return os.path.abspath(local_win)
    found = shutil.which("cue")
    if found:
        return found
    raise FileNotFoundError("Official `cue` binary not found. Pass --cue-bin or put cue on PATH.")


def run_official_cue_export(cue_bin, src):
    proc = subprocess.run(
        [cue_bin, "export", "-"],
        input=src.encode("utf-8"),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if proc.returncode == 0:
        return True, json.loads(proc.stdout.decode("utf-8"))
    return False, proc.stderr.decode("utf-8", errors="replace").strip()


def run_moonbit_export(js_entry, src):
    env = os.environ.copy()
    env["CUE_SRC"] = src
    proc = subprocess.run(
        ["node", js_entry, "--export-env"],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    out = proc.stdout.decode("utf-8", errors="replace").strip()
    if proc.returncode == 0:
        return True, json.loads(out)
    return False, out or proc.stderr.decode("utf-8", errors="replace").strip()


def run_official_cue_vet(cue_bin, schema, data_json):
    with tempfile.TemporaryDirectory() as td:
        sf = os.path.join(td, "schema.cue")
        df = os.path.join(td, "data.json")
        with open(sf, "w", encoding="utf-8") as f:
            f.write(schema)
        with open(df, "w", encoding="utf-8") as f:
            f.write(data_json)
        proc = subprocess.run(
            [cue_bin, "vet", "-c", "schema.cue", "data.json"],
            cwd=td,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        if proc.returncode != 0:
            err = proc.stderr.decode("utf-8", errors="replace").strip()
            return False, err
        return True, ""


def run_moonbit_vet(js_entry, schema, data_json):
    env = os.environ.copy()
    env["CUE_SCHEMA"] = schema
    env["CUE_DATA"] = data_json
    proc = subprocess.run(
        ["node", js_entry, "--vet-json-env"],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    return proc.returncode == 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cue-bin", default=None)
    args = parser.parse_args()

    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    cue_bin = find_cue_bin(args.cue_bin)

    ver = subprocess.check_output([cue_bin, "version"]).decode("utf-8").splitlines()[0]
    print(f"Reference CUE: {ver}")

    # Build MoonBit JS runner once for fast batch differential execution
    print("Building TIMI0821/cue JS CLI runner...")
    subprocess.check_call(["moon", "build", "--target", "js", "--deny-warn"], cwd=repo_root)
    js_entry = os.path.join(repo_root, "_build", "js", "debug", "build", "cmd", "main", "main.js")
    if not os.path.exists(js_entry):
        raise FileNotFoundError(f"Built JS runner not found at {js_entry}")

    passed = 0
    failed = 0

    print(f"\nRunning {len(EXPORT_CASES)} differential `export` conformance cases...")
    for name, src in EXPORT_CASES:
        ref_ok, ref_val = run_official_cue_export(cue_bin, src)
        mbt_ok, mbt_val = run_moonbit_export(js_entry, src)
        if ref_ok != mbt_ok:
            failed += 1
            print(f"  [FAIL] {name}: status mismatch (cue={ref_ok}, moonbit={mbt_ok})")
            print(f"         cue    : {ref_val}")
            print(f"         moonbit: {mbt_val}")
        elif ref_ok and ref_val != mbt_val:
            failed += 1
            print(f"  [FAIL] {name}: JSON output mismatch")
            print(f"         cue    : {json.dumps(ref_val, sort_keys=True)}")
            print(f"         moonbit: {json.dumps(mbt_val, sort_keys=True)}")
        else:
            passed += 1
            tag = "OK-JSON" if ref_ok else "OK-ERR "
            print(f"  [PASS] ({tag}) {name}")

    print(f"\nRunning {len(VET_JSON_CASES)} differential `vet` JSON interop cases...")
    for name, schema, data_json, expected in VET_JSON_CASES:
        ref_ok, ref_err = run_official_cue_vet(cue_bin, schema, data_json)
        mbt_ok = run_moonbit_vet(js_entry, schema, data_json)
        if ref_ok == mbt_ok == expected:
            passed += 1
            print(f"  [PASS] (VET={expected}) {name}")
        else:
            failed += 1
            print(f"  [FAIL] {name}: expected={expected}, cue={ref_ok} ({ref_err}), moonbit={mbt_ok}")

    total = passed + failed
    print(f"\nDifferential Conformance Summary: {passed}/{total} matched official {ver}")
    sys.exit(0 if failed == 0 else 1)


if __name__ == "__main__":
    main()
