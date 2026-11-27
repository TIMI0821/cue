///|
/// Concretization, default resolution, JSON bidirectional conversion, and validation (`vet`).

///|
/// Recursively resolve `*default` choices in a CUE `Value`.
/// Ambiguous defaults (2+ distinct marked defaults in a disjunction) become `IncompleteError`.
pub fn resolve_defaults(val : Value) -> Value {
  match val {
    VDisjunction(ds) => {
      let defaults : Array[Value] = []
      for d in ds {
        if d.is_default {
          defaults.push(d.value)
        }
      }
      if defaults.length() == 1 {
        resolve_defaults(defaults[0])
      } else if defaults.length() > 1 {
        Value::bottom(
          IncompleteError,
          "ambiguous disjunction: multiple defaults (\{format_value(val)})",
        )
      } else {
        val
      }
    }
    VStruct(s) => {
      let next_fields : Array[StructField] = []
      for f in s.fields {
        if f.is_definition || f.is_hidden {
          next_fields.push(f)
        } else {
          next_fields.push({ ..f, value: resolve_defaults(f.value) })
        }
      }
      let next_embed = match s.embed {
        Some(e) => Some(resolve_defaults(e))
        None => None
      }
      VStruct({ ..s, fields: next_fields, embed: next_embed })
    }
    VList(l) => {
      let next_elems : Array[Value] = []
      for e in l.elems {
        next_elems.push(resolve_defaults(e))
      }
      VList({ elems: next_elems, open_tail: l.open_tail })
    }
    _ => val
  }
}

///|
/// Validate a CUE `Value` and collect all concrete & constraint diagnostics.
/// Checks: bottom errors, unsatisfied required fields (`foo!: T`), and optionally
/// enforces full concreteness when `require_concrete` is true.
pub fn collect_validation_errors(
  val : Value,
  require_concrete? : Bool = false,
) -> Array[CueError] {
  let resolved = resolve_defaults(val)
  let out : Array[CueError] = []
  validate_walk(resolved, [], require_concrete, out)
  out
}

///|
fn validate_walk(
  val : Value,
  prefix : Array[String],
  require_concrete : Bool,
  out : Array[CueError],
) -> Unit {
  match val {
    VBottom(errs) =>
      for e in errs {
        out.push(prefix_error(e, prefix))
      }
    VStruct(s) => {
      match s.embed {
        Some(e) => validate_walk(e, prefix, require_concrete, out)
        None => ()
      }
      for f in s.fields {
        if f.is_definition || f.is_hidden {
          continue
        }
        let next = prefix.copy()
        next.push(f.name)
        match f.constraint {
          Optional => ()
          Required =>
            if !f.value.is_concrete() {
              out.push(
                CueError::new(
                  IncompleteError,
                  "required field '\{f.name}' is not concretely specified (constraint: \{format_value(f.value)})",
                  path=next,
                ),
              )
            } else {
              validate_walk(f.value, next, require_concrete, out)
            }
          Regular => validate_walk(f.value, next, require_concrete, out)
        }
      }
    }
    VList(l) => {
      if require_concrete && l.open_tail is Some(_) {
        out.push(
          CueError::new(
            IncompleteError,
            "cannot export open list with ellipsis '...'",
            path=prefix.copy(),
          ),
        )
      }
      for i = 0; i < l.elems.length(); i = i + 1 {
        let next = prefix.copy()
        next.push("[\{i}]")
        validate_walk(l.elems[i], next, require_concrete, out)
      }
    }
    VNull | VBool(_) | VInt(_) | VFloat(_) | VString(_) | VBytes(_) => ()
    other =>
      if require_concrete {
        out.push(
          CueError::new(
            IncompleteError,
            "incomplete value \{format_value(other)}",
            path=prefix.copy(),
          ),
        )
      }
  }
}

///|
fn prefix_error(err : CueError, prefix : Array[String]) -> CueError {
  let mut out = err
  for i = prefix.length() - 1; i >= 0; i = i - 1 {
    out = out.with_path_prefix(prefix[i])
  }
  out
}

///|
/// Convert a concrete CUE `Value` to `@json.Json`, matching `cue export` semantics.
pub fn value_to_json(val : Value) -> Json raise CueError {
  let resolved = resolve_defaults(val)
  value_to_json_at(resolved, [])
}

///|
fn value_to_json_at(val : Value, prefix : Array[String]) -> Json raise CueError {
  match val {
    VBottom(errs) =>
      if errs.is_empty() {
        raise CueError::new(ConflictError, "bottom value", path=prefix)
      } else {
        raise prefix_error(errs[0], prefix)
      }
    VNull => Json::null()
    VBool(b) => Json::boolean(b)
    VInt(i) => Json::number(i.to_double(), repr="\{i}")
    VFloat(f) => Json::number(f)
    VString(s) => Json::string(s)
    VBytes(b) => Json::string(bytes_to_base64(b))
    VList(l) => {
      if l.open_tail is Some(_) {
        raise CueError::new(
          IncompleteError,
          "cannot export open list with '...'",
          path=prefix,
        )
      }
      let arr : Array[Json] = []
      for i = 0; i < l.elems.length(); i = i + 1 {
        let next = prefix.copy()
        next.push("[\{i}]")
        arr.push(value_to_json_at(l.elems[i], next))
      }
      Json::array(arr)
    }
    VStruct(s) => {
      match s.embed {
        Some(e) => return value_to_json_at(e, prefix)
        None => ()
      }
      let obj : Map[String, Json] = Map([])
      for f in s.fields {
        if f.is_definition || f.is_hidden {
          continue
        }
        let next = prefix.copy()
        next.push(f.name)
        match f.constraint {
          Optional => ()
          Required =>
            raise CueError::new(
              IncompleteError,
              "required field '\{f.name}' is missing concrete value",
              path=next,
            )
          Regular => obj.set(f.name, value_to_json_at(f.value, next))
        }
      }
      Json::object(obj)
    }
    other =>
      raise CueError::new(
        IncompleteError,
        "cannot export non-concrete value \{format_value(other)}",
        path=prefix,
      )
  }
}

///|
/// Convert a `@json.Json` document into a CUE `Value`, preserving integer vs float distinction.
pub fn json_to_value(j : Json) -> Value {
  match j {
    Null => VNull
    True => VBool(true)
    False => VBool(false)
    Number(d, repr~) =>
      match repr {
        Some(raw) =>
          if !raw.contains(".") && !raw.contains("e") && !raw.contains("E") {
            let parsed : Result[Int64, Error] = try
              Ok(@string.parse_int64(raw))
            catch {
              e => Err(e)
            }
            match parsed {
              Ok(i) => VInt(i)
              Err(_) => VFloat(d)
            }
          } else {
            VFloat(d)
          }
        None => {
          let i = d.to_int64()
          if i.to_double() == d {
            VInt(i)
          } else {
            VFloat(d)
          }
        }
      }
    String(s) => VString(s)
    Array(items) => {
      let elems : Array[Value] = []
      for item in items {
        elems.push(json_to_value(item))
      }
      VList({ elems, open_tail: None })
    }
    Object(map) => {
      let fields : Array[StructField] = []
      for k, v in map {
        fields.push({
          name: k,
          value: json_to_value(v),
          constraint: Regular,
          is_definition: false,
          is_hidden: false,
        })
      }
      VStruct({ fields, patterns: [], is_closed: false, embed: None })
    }
  }
}

///|
/// Parse a JSON string into a CUE `Value` (preserving exact integer vs float representations).
pub fn parse_json_value(json_src : String) -> Value raise CueError {
  let parsed : Result[Json, Error] = try
    Ok(@json.parse(json_src, preserve_number_repr=true))
  catch {
    e => Err(e)
  }
  match parsed {
    Ok(j) => json_to_value(j)
    Err(e) => raise CueError::new(JsonError, "invalid JSON: \{e}")
  }
}

///|
/// Render `@json.Json` as deterministic formatted JSON string (`indent=0` for compact).
pub fn format_json(j : Json, indent? : Int = 2) -> String {
  let buf = StringBuilder()
  write_json(j, buf, indent, 0)
  buf.to_string()
}

///|
fn write_spaces(buf : StringBuilder, n : Int) -> Unit {
  for _i = 0; _i < n; _i = _i + 1 {
    buf.write_char(' ')
  }
}

///|
fn write_json(
  j : Json,
  buf : StringBuilder,
  indent : Int,
  depth : Int,
) -> Unit {
  match j {
    Null => buf.write_string("null")
    True => buf.write_string("true")
    False => buf.write_string("false")
    Number(d, repr~) =>
      match repr {
        Some(r) => buf.write_string(r)
        None => {
          let i = d.to_int64()
          if i.to_double() == d && d >= -9007199254740991.0 && d <= 9007199254740991.0 {
            buf.write_string("\{i}")
          } else {
            buf.write_string("\{d}")
          }
        }
      }
    String(s) => write_json_string(s, buf)
    Array(items) => {
      if items.is_empty() {
        buf.write_string("[]")
        return
      }
      buf.write_char('[')
      if indent > 0 {
        buf.write_char('\n')
      }
      for i = 0; i < items.length(); i = i + 1 {
        if i > 0 {
          buf.write_char(',')
          if indent > 0 {
            buf.write_char('\n')
          }
        }
        if indent > 0 {
          write_spaces(buf, (depth + 1) * indent)
        }
        write_json(items[i], buf, indent, depth + 1)
      }
      if indent > 0 {
        buf.write_char('\n')
        write_spaces(buf, depth * indent)
      }
      buf.write_char(']')
    }
    Object(map) => {
      if map.is_empty() {
        buf.write_string("{}")
        return
      }
      buf.write_char('{')
      if indent > 0 {
        buf.write_char('\n')
      }
      let mut first = true
      for k, v in map {
        if !first {
          buf.write_char(',')
          if indent > 0 {
            buf.write_char('\n')
          }
        }
        first = false
        if indent > 0 {
          write_spaces(buf, (depth + 1) * indent)
        }
        write_json_string(k, buf)
        if indent > 0 {
          buf.write_string(": ")
        } else {
          buf.write_char(':')
        }
        write_json(v, buf, indent, depth + 1)
      }
      if indent > 0 {
        buf.write_char('\n')
        write_spaces(buf, depth * indent)
      }
      buf.write_char('}')
    }
  }
}

///|
fn write_json_string(s : String, buf : StringBuilder) -> Unit {
  buf.write_char('"')
  for ch in s {
    match ch {
      '"' => buf.write_string("\\\"")
      '\\' => buf.write_string("\\\\")
      '\b' => buf.write_string("\\b")
      '\u{000C}' => buf.write_string("\\f")
      '\n' => buf.write_string("\\n")
      '\r' => buf.write_string("\\r")
      '\t' => buf.write_string("\\t")
      c if c.to_int() < 0x20 => {
        let code = c.to_int()
        let hex = "0123456789abcdef".to_array()
        buf.write_string("\\u00")
        buf.write_char(hex[(code >> 4) & 0xF])
        buf.write_char(hex[code & 0xF])
      }
      c => buf.write_char(c)
    }
  }
  buf.write_char('"')
}

///|
/// RFC 4648 Base64 encoding for exporting CUE `bytes` literals to JSON (matching `cue export`).
fn bytes_to_base64(data : Bytes) -> String {
  let table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".to_array()
  let buf = StringBuilder()
  let n = data.length()
  let mut i = 0
  while i < n {
    let b0 = data[i].to_int()
    let b1 = if i + 1 < n { data[i + 1].to_int() } else { 0 }
    let b2 = if i + 2 < n { data[i + 2].to_int() } else { 0 }
    buf.write_char(table[(b0 >> 2) & 0x3F])
    buf.write_char(table[((b0 & 0x03) << 4) | ((b1 >> 4) & 0x0F)])
    if i + 1 < n {
      buf.write_char(table[((b1 & 0x0F) << 2) | ((b2 >> 6) & 0x03)])
    } else {
      buf.write_char('=')
    }
    if i + 2 < n {
      buf.write_char(table[b2 & 0x3F])
    } else {
      buf.write_char('=')
    }
    i += 3
  }
  buf.to_string()
}
