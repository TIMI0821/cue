///|
/// CUE Core AST definitions.

///|
#derive(Eq, Debug)
pub(all) struct ImportSpec {
  alias_name : String?
  path : String
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct File {
  package_name : String?
  imports : Array[ImportSpec]
  decls : Array[Decl]
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) enum FieldConstraint {
  Regular
  Optional // foo?: T
  Required // foo!: T
}

///|
#derive(Eq, Debug)
pub(all) enum Label {
  IdentLabel(String)
  StringLabel(String)
  DynamicLabel(Expr)
  PatternLabel(Expr)
}

///|
#derive(Eq, Debug)
pub(all) struct Field {
  label : Label
  constraint : FieldConstraint
  value : Expr
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) enum Clause {
  ForClause(key~ : String?, val~ : String, source~ : Expr, span~ : Span)
  IfClause(cond~ : Expr, span~ : Span)
  LetClause(name~ : String, expr~ : Expr, span~ : Span)
}

///|
#derive(Eq, Debug)
pub(all) enum Decl {
  FieldDecl(Field)
  LetDecl(String, Expr, Span)
  EmbedDecl(Expr, Span)
  ComprehensionDecl(Array[Clause], Array[Decl], Span)
  EllipsisDecl(Span)
}

///|
#derive(Eq, Debug)
pub(all) enum ListElem {
  ListItem(Expr)
  ListEllipsis(Expr?, Span)
  ListComp(Array[Clause], Expr, Span)
}

///|
#derive(Eq, Debug)
pub(all) enum InterpPart {
  StrText(String)
  StrExpr(Expr)
}

///|
#derive(Eq, Debug)
pub(all) enum UnaryOp {
  Pos // +
  Neg // -
  Not // !
  Default // *
  Lt // <
  Lte // <=
  Gt // >
  Gte // >=
  Neq // !=
  Match // =~
  NotMatch // !~
}

///|
#derive(Eq, Debug)
pub(all) enum BinOp {
  Or // |
  And // &
  Lor // ||
  Land // &&
  Eq // ==
  Neq // !=
  Lt // <
  Lte // <=
  Gt // >
  Gte // >=
  Match // =~
  NotMatch // !~
  Add // +
  Sub // -
  Mul // *
  Quo // /
  IntDiv // div
  IntMod // mod
  IntQuo // quo
  IntRem // rem
}

///|
#derive(Eq, Debug)
pub(all) enum Expr {
  TopLit(Span)
  BottomLit(Span)
  NullLit(Span)
  BoolLit(Bool, Span)
  IntLit(Int64, Span)
  FloatLit(Double, Span)
  StringLit(String, Span)
  BytesLit(Bytes, Span)
  InterpStringExpr(Array[InterpPart], Span)
  IdentExpr(String, Span)
  StructExpr(Array[Decl], Span)
  ListExpr(Array[ListElem], Span)
  UnaryExpr(UnaryOp, Expr, Span)
  BinaryExpr(BinOp, Expr, Expr, Span)
  SelectorExpr(Expr, String, Span)
  IndexExpr(Expr, Expr, Span)
  SliceExpr(Expr, Expr?, Expr?, Span)
  CallExpr(Expr, Array[Expr], Span)
}

///|
pub fn Expr::span(self : Expr) -> Span {
  match self {
    TopLit(s)
    | BottomLit(s)
    | NullLit(s)
    | BoolLit(_, s)
    | IntLit(_, s)
    | FloatLit(_, s)
    | StringLit(_, s)
    | BytesLit(_, s)
    | InterpStringExpr(_, s)
    | IdentExpr(_, s)
    | StructExpr(_, s)
    | ListExpr(_, s)
    | UnaryExpr(_, _, s)
    | BinaryExpr(_, _, _, s)
    | SelectorExpr(_, _, s)
    | IndexExpr(_, _, s)
    | SliceExpr(_, _, _, s)
    | CallExpr(_, _, s) => s
  }
}

///|
pub fn is_definition_name(name : String) -> Bool {
  name.has_prefix("#") || name.has_prefix("_#")
}

///|
pub fn is_hidden_name(name : String) -> Bool {
  name.has_prefix("_") && name != "_"
}
