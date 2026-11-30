///|
/// Minimal runnable quickstart example for MoonCUE (`TIMI0821/cue`).
/// Run with: `moon run examples/quickstart`
fn main {
  let schema =
    #|#Service: {
    #|  name: string & =~"^[a-z][a-z0-9-]+$"
    #|  port: uint16 & >=1024 | *8080
    #|  env:  *"dev" | "staging" | "prod"
    #|  url:  "https://\(name).\(env).local:\(port)"
    #|}
    #|service: #Service

  let override_layer =
    #|service: {
    #|  name: "order-api"
    #|  port: 8443
    #|  env:  "prod"
    #|}

  let res : Result[String, @cue.CueError] = Ok(
    @cue.format_json(@cue.export_json_all([schema, override_layer])),
  ) catch {
    e => Err(e)
  }
  match res {
    Ok(json_str) => println(json_str)
    Err(err) => println("Validation failed: \{err}")
  }
}
