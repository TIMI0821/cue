///|
/// Recursive-descent & precedence-climbing parser for CUE Core.
priv struct Parser {
  tokens : Array[Token]
  mut pos : Int
}

///|
fn Parser::new(tokens : Array[Token]) -> Parser {
  { tokens, pos: 0 }
}

///|
fn Parser::peek(self : Parser) -> Token {
  if self.pos < self.tokens.length() {
    self.tokens[self.pos]
  } else {
    self.tokens[self.tokens.length() - 1]
  }
}

///|
fn Parser::peek_at(self : Parser, delta : Int) -> Token {
  let idx = self.pos + delta
  if idx >= 0 && idx < self.tokens.length() {
    self.tokens[idx]
  } else {
    self.tokens[self.tokens.length() - 1]
  }
}

///|
fn Parser::advance(self : Parser) -> Token {
  let tok = self.peek()
  if self.pos < self.tokens.length() - 1 {
    self.pos += 1
  }
  tok
}

///|
fn Parser::skip_commas(self : Parser) -> Unit {
  while self.peek().kind == Comma {
    ignore(self.advance())
  }
}

///|
fn Parser::expect(self : Parser, expected : TokenKind) -> Token raise CueError {
  let tok = self.peek()
  if tok.kind == expected {
    self.advance()
  } else {
    raise CueError::new(
      ParseError,
      "expected \{expected}, got \{tok.kind}",
      span=Some(tok.span),
    )
  }
}

///|
/// Parse a CUE source string into a `File` AST.
pub fn parse(src : String) -> File raise CueError {
  let tokens = tokenize(src)
  let p = Parser::new(tokens)
  p.parse_file()
}

///|
/// Parse a single CUE expression string (used for interpolations and REPL-style queries).
pub fn parse_expr_str(src : String) -> Expr raise CueError {
  let tokens = tokenize(src)
  let p = Parser::new(tokens)
  p.skip_commas()
  let expr = p.parse_expr()
  p.skip_commas()
  if p.peek().kind != Eof {
    raise CueError::new(
      ParseError,
      "unexpected trailing token \{p.peek().kind} in expression",
      span=Some(p.peek().span),
    )
  }
  expr
}

///|
fn Parser::parse_file(self : Parser) -> File raise CueError {
  let start = self.peek().span
  self.skip_commas()

  // Optional `package <ident>`
  let package_name : String? = if self.peek().kind == Package {
    ignore(self.advance())
    match self.peek().kind {
      Ident(name) => {
        ignore(self.advance())
        self.skip_commas()
        Some(name)
      }
      other =>
        raise CueError::new(
          ParseError,
          "expected package identifier, got \{other}",
          span=Some(self.peek().span),
        )
    }
  } else {
    None
  }

  // Zero or more `import` declarations
  let imports : Array[ImportSpec] = []
  while self.peek().kind == Import {
    self.parse_import_decl(imports)
    self.skip_commas()
  }

  let decls : Array[Decl] = []
  while self.peek().kind != Eof {
    self.skip_commas()
    if self.peek().kind == Eof {
      break
    }
    decls.push(self.parse_decl())
    self.skip_commas()
  }

  let end = self.peek().span
  { package_name, imports, decls, span: start.merge(end) }
}

///|
fn Parser::parse_import_decl(
  self : Parser,
  imports : Array[ImportSpec],
) -> Unit raise CueError {
  ignore(self.expect(Import))
  if self.peek().kind == LParen {
    ignore(self.advance())
    self.skip_commas()
    while self.peek().kind != RParen && self.peek().kind != Eof {
      imports.push(self.parse_import_spec())
      self.skip_commas()
    }
    ignore(self.expect(RParen))
  } else {
    imports.push(self.parse_import_spec())
  }
}

///|
fn Parser::parse_import_spec(self : Parser) -> ImportSpec raise CueError {
  let start = self.peek().span
  let alias_name : String? = match self.peek().kind {
    Ident(name) => {
      ignore(self.advance())
      Some(name)
    }
    _ => None
  }
  match self.peek().kind {
    StringLit(path) => {
      let tok = self.advance()
      { alias_name, path, span: start.merge(tok.span) }
    }
    other =>
      raise CueError::new(
        ParseError,
        "expected import path string, got \{other}",
        span=Some(self.peek().span),
      )
  }
}

///|
fn Parser::parse_decl(self : Parser) -> Decl raise CueError {
  match self.peek().kind {
    Let => self.parse_let_decl()
    For | If => self.parse_comprehension_decl()
    Ellipsis => {
      let tok = self.advance()
      EllipsisDecl(tok.span)
    }
    _ => {
      // Distinguish field declaration vs embedded expression.
      if self.is_field_start() {
        FieldDecl(self.parse_field())
      } else {
        let expr = self.parse_expr()
        EmbedDecl(expr, expr.span())
      }
    }
  }
}

///|
fn Parser::parse_let_decl(self : Parser) -> Decl raise CueError {
  let start = self.expect(Let).span
  let name = match self.peek().kind {
    Ident(n) => {
      ignore(self.advance())
      n
    }
    other =>
      raise CueError::new(
        ParseError,
        "expected identifier after 'let', got \{other}",
        span=Some(self.peek().span),
      )
  }
  ignore(self.expect(Bind))
  let expr = self.parse_expr()
  LetDecl(name, expr, start.merge(expr.span()))
}

///|
fn Parser::parse_clauses(self : Parser) -> Array[Clause] raise CueError {
  let clauses : Array[Clause] = []
  while true {
    match self.peek().kind {
      For => {
        let start = self.advance().span
        let first = match self.peek().kind {
          Ident(n) => {
            ignore(self.advance())
            n
          }
          other =>
            raise CueError::new(
              ParseError,
              "expected identifier in 'for' clause, got \{other}",
              span=Some(self.peek().span),
            )
        }
        let (key, val) : (String?, String) = if self.peek().kind == Comma {
          ignore(self.advance())
          let second = match self.peek().kind {
            Ident(n) => {
              ignore(self.advance())
              n
            }
            other =>
              raise CueError::new(
                ParseError,
                "expected value identifier after ',' in 'for' clause, got \{other}",
                span=Some(self.peek().span),
              )
          }
          (Some(first), second)
        } else {
          (None, first)
        }
        ignore(self.expect(In))
        let source = self.parse_expr()
        clauses.push(
          ForClause(key~, val~, source~, span=start.merge(source.span())),
        )
      }
      If => {
        let start = self.advance().span
        let cond = self.parse_expr()
        clauses.push(IfClause(cond~, span=start.merge(cond.span())))
      }
      Let => {
        let start = self.advance().span
        let name = match self.peek().kind {
          Ident(n) => {
            ignore(self.advance())
            n
          }
          other =>
            raise CueError::new(
              ParseError,
              "expected identifier in 'let' clause, got \{other}",
              span=Some(self.peek().span),
            )
        }
        ignore(self.expect(Bind))
        let expr = self.parse_expr()
        clauses.push(LetClause(name~, expr~, span=start.merge(expr.span())))
      }
      _ => break
    }
    // Optional comma between clauses
    if self.peek().kind == Comma &&
      (self.peek_at(1).kind == For ||
      self.peek_at(1).kind == If ||
      self.peek_at(1).kind == Let) {
      ignore(self.advance())
    }
  }
  clauses
}

///|
fn Parser::parse_comprehension_decl(self : Parser) -> Decl raise CueError {
  let start = self.peek().span
  let clauses = self.parse_clauses()
  let (decls, end_span) = self.parse_struct_body()
  ComprehensionDecl(clauses, decls, start.merge(end_span))
}

///|
/// Lookahead to determine whether the current position starts a `Field` (`label[?|!]: ...`).
fn Parser::is_field_start(self : Parser) -> Bool {
  let k0 = self.peek().kind
  match k0 {
    Ident(_) | StringLit(_) | InterpString(_) | Null | True | False => {
      let k1 = self.peek_at(1).kind
      if k1 == Colon {
        return true
      }
      if (k1 == Question || k1 == Not) && self.peek_at(2).kind == Colon {
        return true
      }
      false
    }
    LParen => {
      // Dynamic label `(expr)[?|!]: ...`
      let after = self.find_matching_delim(self.pos, LParen, RParen)
      if after < 0 {
        return false
      }
      let next = self.tokens[after].kind
      if next == Colon {
        return true
      }
      if (next == Question || next == Not) &&
        after + 1 < self.tokens.length() &&
        self.tokens[after + 1].kind == Colon {
        return true
      }
      false
    }
    LBrack => {
      // Pattern constraint `[expr]: ...`
      let after = self.find_matching_delim(self.pos, LBrack, RBrack)
      if after < 0 {
        return false
      }
      self.tokens[after].kind == Colon
    }
    _ => false
  }
}

///|
/// Returns the index immediately after the matching closing delimiter, or -1 if unmatched.
fn Parser::find_matching_delim(
  self : Parser,
  start_idx : Int,
  open_k : TokenKind,
  close_k : TokenKind,
) -> Int {
  let mut depth = 0
  let mut idx = start_idx
  while idx < self.tokens.length() {
    let k = self.tokens[idx].kind
    if k == open_k {
      depth += 1
    } else if k == close_k {
      depth -= 1
      if depth == 0 {
        return idx + 1
      }
    } else if k == Eof {
      return -1
    }
    idx += 1
  }
  -1
}

///|
fn Parser::parse_field(self : Parser) -> Field raise CueError {
  let start = self.peek().span
  let label : Label = match self.peek().kind {
    Ident(name) => {
      ignore(self.advance())
      IdentLabel(name)
    }
    StringLit(s) => {
      ignore(self.advance())
      StringLabel(s)
    }
    InterpString(raw_parts) => {
      let tok = self.advance()
      let parsed_parts : Array[InterpPart] = []
      for part in raw_parts {
        match part {
          Text(s) => parsed_parts.push(StrText(s))
          ExprSource(src, _) => parsed_parts.push(StrExpr(parse_expr_str(src)))
        }
      }
      DynamicLabel(InterpStringExpr(parsed_parts, tok.span))
    }
    Null => {
      ignore(self.advance())
      IdentLabel("null")
    }
    True => {
      ignore(self.advance())
      IdentLabel("true")
    }
    False => {
      ignore(self.advance())
      IdentLabel("false")
    }
    LParen => {
      ignore(self.advance())
      let expr = self.parse_expr()
      ignore(self.expect(RParen))
      DynamicLabel(expr)
    }
    LBrack => {
      ignore(self.advance())
      let expr = self.parse_expr()
      ignore(self.expect(RBrack))
      PatternLabel(expr)
    }
    other =>
      raise CueError::new(
        ParseError,
        "expected field label, got \{other}",
        span=Some(self.peek().span),
      )
  }

  let constraint : FieldConstraint = match self.peek().kind {
    Question => {
      ignore(self.advance())
      Optional
    }
    Not => {
      ignore(self.advance())
      Required
    }
    _ => Regular
  }

  ignore(self.expect(Colon))

  // Handle nested shorthand fields: `a: b: c: 1`
  let value : Expr = if self.is_field_start() {
    let inner = self.parse_field()
    StructExpr([FieldDecl(inner)], inner.span)
  } else {
    self.parse_expr()
  }

  { label, constraint, value, span: start.merge(value.span()) }
}

///|
fn Parser::parse_struct_body(
  self : Parser,
) -> (Array[Decl], Span) raise CueError {
  let open = self.expect(LBrace)
  let decls : Array[Decl] = []
  self.skip_commas()
  while self.peek().kind != RBrace && self.peek().kind != Eof {
    decls.push(self.parse_decl())
    self.skip_commas()
  }
  let close = self.expect(RBrace)
  (decls, open.span.merge(close.span))
}

///|
fn Parser::parse_expr(self : Parser) -> Expr raise CueError {
  self.parse_binary(1)
}

///|
fn binary_op_info(kind : TokenKind) -> (BinOp, Int)? {
  match kind {
    Or => Some((Or, 1))
    And => Some((And, 2))
    Lor => Some((Lor, 3))
    Land => Some((Land, 4))
    Eq => Some((Eq, 5))
    Neq => Some((Neq, 5))
    Lt => Some((Lt, 5))
    Lte => Some((Lte, 5))
    Gt => Some((Gt, 5))
    Gte => Some((Gte, 5))
    Match => Some((Match, 5))
    NotMatch => Some((NotMatch, 5))
    Add => Some((Add, 6))
    Sub => Some((Sub, 6))
    Mul => Some((Mul, 7))
    Quo => Some((Quo, 7))
    Ident("div") => Some((IntDiv, 7))
    Ident("mod") => Some((IntMod, 7))
    Ident("quo") => Some((IntQuo, 7))
    Ident("rem") => Some((IntRem, 7))
    _ => None
  }
}

///|
fn Parser::parse_binary(self : Parser, min_prec : Int) -> Expr raise CueError {
  let mut left = self.parse_unary()
  while true {
    match binary_op_info(self.peek().kind) {
      Some((op, prec)) if prec >= min_prec => {
        ignore(self.advance())
        // Allow optional line-continuation commas? No, in CUE operators don't trigger auto-comma.
        let right = self.parse_binary(prec + 1)
        let span = left.span().merge(right.span())
        left = BinaryExpr(op, left, right, span)
      }
      _ => break
    }
  }
  left
}

///|
fn Parser::parse_unary(self : Parser) -> Expr raise CueError {
  let tok = self.peek()
  let op : UnaryOp? = match tok.kind {
    Add => Some(Pos)
    Sub => Some(Neg)
    Not => Some(Not)
    Mul => Some(Default)
    Lt => Some(Lt)
    Lte => Some(Lte)
    Gt => Some(Gt)
    Gte => Some(Gte)
    Neq => Some(Neq)
    Match => Some(Match)
    NotMatch => Some(NotMatch)
    _ => None
  }
  match op {
    Some(uop) => {
      ignore(self.advance())
      let operand = self.parse_unary()
      UnaryExpr(uop, operand, tok.span.merge(operand.span()))
    }
    None => self.parse_postfix()
  }
}

///|
fn Parser::parse_postfix(self : Parser) -> Expr raise CueError {
  let mut expr = self.parse_primary()
  while true {
    match self.peek().kind {
      Dot => {
        ignore(self.advance())
        let field_name = match self.peek().kind {
          Ident(n) => {
            ignore(self.advance())
            n
          }
          StringLit(s) => {
            ignore(self.advance())
            s
          }
          Null => {
            ignore(self.advance())
            "null"
          }
          True => {
            ignore(self.advance())
            "true"
          }
          False => {
            ignore(self.advance())
            "false"
          }
          other =>
            raise CueError::new(
              ParseError,
              "expected selector identifier after '.', got \{other}",
              span=Some(self.peek().span),
            )
        }
        let end_span = self.tokens[self.pos - 1].span
        expr = SelectorExpr(expr, field_name, expr.span().merge(end_span))
      }
      LBrack => {
        ignore(self.advance())
        // Check slice `a[:hi]` or `a[lo:hi]` vs index `a[idx]`
        if self.peek().kind == Colon {
          ignore(self.advance())
          let hi : Expr? = if self.peek().kind == RBrack {
            None
          } else {
            Some(self.parse_expr())
          }
          let close = self.expect(RBrack)
          expr = SliceExpr(expr, None, hi, expr.span().merge(close.span))
        } else {
          let first = self.parse_expr()
          if self.peek().kind == Colon {
            ignore(self.advance())
            let hi : Expr? = if self.peek().kind == RBrack {
              None
            } else {
              Some(self.parse_expr())
            }
            let close = self.expect(RBrack)
            expr = SliceExpr(
              expr,
              Some(first),
              hi,
              expr.span().merge(close.span),
            )
          } else {
            let close = self.expect(RBrack)
            expr = IndexExpr(expr, first, expr.span().merge(close.span))
          }
        }
      }
      LParen => {
        ignore(self.advance())
        let args : Array[Expr] = []
        self.skip_commas()
        while self.peek().kind != RParen && self.peek().kind != Eof {
          args.push(self.parse_expr())
          if self.peek().kind == Comma {
            ignore(self.advance())
            self.skip_commas()
          } else {
            break
          }
        }
        let close = self.expect(RParen)
        expr = CallExpr(expr, args, expr.span().merge(close.span))
      }
      _ => break
    }
  }
  expr
}

///|
fn Parser::parse_primary(self : Parser) -> Expr raise CueError {
  let tok = self.peek()
  match tok.kind {
    Bottom => {
      ignore(self.advance())
      BottomLit(tok.span)
    }
    Null => {
      ignore(self.advance())
      NullLit(tok.span)
    }
    True => {
      ignore(self.advance())
      BoolLit(true, tok.span)
    }
    False => {
      ignore(self.advance())
      BoolLit(false, tok.span)
    }
    IntLit(v, _) => {
      ignore(self.advance())
      IntLit(v, tok.span)
    }
    FloatLit(v, _) => {
      ignore(self.advance())
      FloatLit(v, tok.span)
    }
    StringLit(s) => {
      ignore(self.advance())
      StringLit(s, tok.span)
    }
    BytesLit(b) => {
      ignore(self.advance())
      BytesLit(b, tok.span)
    }
    InterpString(raw_parts) => {
      ignore(self.advance())
      let parsed_parts : Array[InterpPart] = []
      for part in raw_parts {
        match part {
          Text(s) => parsed_parts.push(StrText(s))
          ExprSource(src, _) => parsed_parts.push(StrExpr(parse_expr_str(src)))
        }
      }
      InterpStringExpr(parsed_parts, tok.span)
    }
    InterpBytes(raw_parts) => {
      ignore(self.advance())
      let parsed_parts : Array[InterpPart] = []
      for part in raw_parts {
        match part {
          Text(s) => parsed_parts.push(StrText(s))
          ExprSource(src, _) => parsed_parts.push(StrExpr(parse_expr_str(src)))
        }
      }
      InterpStringExpr(parsed_parts, tok.span)
    }
    Ident(name) => {
      ignore(self.advance())
      if name == "_" {
        TopLit(tok.span)
      } else {
        IdentExpr(name, tok.span)
      }
    }
    LParen => {
      ignore(self.advance())
      let inner = self.parse_expr()
      ignore(self.expect(RParen))
      inner
    }
    LBrace => {
      let (decls, span) = self.parse_struct_body()
      StructExpr(decls, span)
    }
    LBrack => self.parse_list_expr()
    other =>
      raise CueError::new(
        ParseError,
        "unexpected token \{other} in expression",
        span=Some(tok.span),
      )
  }
}

///|
fn Parser::parse_list_expr(self : Parser) -> Expr raise CueError {
  let open = self.expect(LBrack)
  let elems : Array[ListElem] = []
  self.skip_commas()
  while self.peek().kind != RBrack && self.peek().kind != Eof {
    match self.peek().kind {
      For | If => {
        let start = self.peek().span
        let clauses = self.parse_clauses()
        // In CUE list comprehensions: `[for x in xs { expr }]` or `[for x in xs, expr]`
        if self.peek().kind == LBrace {
          let (decls, body_span) = self.parse_struct_body()
          // If the body is a single embedded expression `{ x * 2 }`, unwrap it!
          // If it has fields `{ name: x }`, keep as StructExpr.
          let body_expr : Expr = match decls {
            [EmbedDecl(e, _)] => e
            _ => StructExpr(decls, body_span)
          }
          elems.push(ListComp(clauses, body_expr, start.merge(body_span)))
        } else {
          let body_expr = self.parse_expr()
          elems.push(
            ListComp(clauses, body_expr, start.merge(body_expr.span())),
          )
        }
      }
      Ellipsis => {
        let ell = self.advance()
        if self.peek().kind == Comma || self.peek().kind == RBrack {
          elems.push(ListEllipsis(None, ell.span))
        } else {
          let tail = self.parse_expr()
          elems.push(ListEllipsis(Some(tail), ell.span.merge(tail.span())))
        }
      }
      _ => elems.push(ListItem(self.parse_expr()))
    }
    if self.peek().kind == Comma {
      ignore(self.advance())
      self.skip_commas()
    } else {
      break
    }
  }
  let close = self.expect(RBrack)
  ListExpr(elems, open.span.merge(close.span))
}
