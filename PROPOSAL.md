# MoonCUE 项目申报书

## 基本信息

- **项目名称**：MoonCUE：CUE 配置与值格统一引擎的 MoonBit 实现
- **参赛者**：TIMI0821
- **GitHub 仓库链接**：https://github.com/TIMI0821/cue
- **Mooncakes.io 公开包**：https://mooncakes.io/docs/TIMI0821/cue （包名 `TIMI0821/cue`，v0.2.0）
- **项目方向**：MoonBit 通用配置与契约校验基础库 / 数据处理基础设施
- **项目来源类型**：原创项目（独立纯 MoonBit 实现，参考 CUE 官方语言规范并与官方 Go 参考实现做语义对拍）

## 项目简介与通用性说明

MoonCUE 在 MoonBit 生态中从零实现了 [CUE](https://cuelang.org/)（v0.18 Core）配置与约束语言引擎，为云原生配置管理、API/表单契约校验、多环境策略合并及 AI Agent 结构化输出治理提供可复用的基础设施。不同于传统 JSON Schema 仅能事后校验或模板语言依赖覆盖继承，MoonCUE 将类型、边界约束（`<`、`>=`、`=~`）、析取（`|`）、默认值（`*`）、闭结构体（`#Def`）与具体数据统一在同一数学值格（Value Lattice）中，通过可交换、可结合、幂等的统一算子 `&` 实现无序合并与静态/运行时校验。

经 **2026-11-27** 对 `mooncakes.io` 全量 **4,045** 个已发布包检索，生态中已有 Jsonnet（`pangbit/moonjsonnet`）、Dhall（`Charles67676767/MoonDhall`）、Pkl（`mizchi/pkl`）、HCL（`lenitain/hcl`）、KDL（`lenitain/kdl`），但 **CUE 尚为 0 个包**。MoonCUE 仅依赖 `moonbitlang/core`（零第三方/FFI 依赖），可跨 `wasm-gc`、`wasm`、`js`、`native` 四后端运行，便于直接嵌入 Web、CLI、服务端与边缘计算场景。

## 预期使用场景

1. **多环境云原生/微服务配置安全合并与策略门禁**：面向后端与运维开发者，输入基础定义 `#Service`、生产安全策略 `#ProdPolicy` 与环境覆写层等多份 CUE 文件，经无序惰性 Vertex 统一、默认值补全与条件插值，输出确定性 JSON/YAML 部署清单或精确到字段路径的策略冲突报告，用于 CI/CD 发布前合规检查（补足现有静态配置解析库不支持声明式多策略无序交集统一的能力）。
2. **业务 API 与订单契约的 JSON/YAML 校验与默认值注入**：面向全栈与 API 开发者，输入含正则、数值边界、必选 `!`、可选 `?` 与闭结构体 `close({...})` 的 CUE Schema 及外部 JSON/YAML 载荷，经值格统一与多错误聚合，输出补全默认值的合法 JSON 或逐字段诊断列表，并支持 `subsumes` 判定新旧 Schema 兼容性（补足纯 JSON 解析库无法以同一份声明兼顾校验、默认值补全与兼容度分析的能力）。
3. **AI Agent 结构化工具调用输出的约束校验与精准纠错**：面向 AI 应用开发者，输入工具调用参数 Schema 与大模型生成的 JSON 输出，校验枚举、正则版本号、副本安全上限及闭结构体防幻觉未知字段，输出精确到 `args.version`、`args.replicas` 的结构化诊断，用于 Agent 执行前安全拦截与自动重试反馈（提供零依赖跨端执行能力）。

## 核心功能范围

- **完整词法与语法解析**：支持自动插逗号（ASI）、SI 数量单位（`K`/`Ki`/`1.5K`）、十六/八/二进制字面量、原始字符串（`#"..."#`）、多行字符串、字符串插值（`\(expr)`）、`#Definition`、`_hidden`、可选 `?`、必选 `!`、动态键 `(expr):`、模式约束 `[pat]:` 与 `for`/`if`/`let` 推导式；
- **纯 MoonBit RE2 正则引擎**：内置线性时间 Thompson NFA 正则实现，原生支持 `=~` 与 `!~` 约束，杜绝回溯爆炸；
- **值格统一引擎**：实现 `unify`（`&`/`|`/`*default`/边界化简/整数空隙矛盾 `int & >1 & <2`/闭结构体与开放列表）与格蕴含判定 `subsumes`；
- **惰性 Vertex 求值器**：先做结构化合取合并再解析同级引用（支持嵌套覆写、插值联动与标签联合结构体析取 `#Circle | #Rect`）、前向引用、循环依赖检测及核心内置/标准库（`uint8`~`uint64`、`len`/`close`/`and`/`or`/`div`/`mod`/`quo`/`rem`、`strings.*`/`list.*`/`math.*`/`struct.*`/`encoding/json.*`）；
- **双向 JSON / YAML 互操作与统一入口**：提供 `eval`、`eval_all`、`export_json`、`export_yaml_string`、`vet`、`vet_json`、`validate_json`、`vet_yaml`、`validate_yaml` 与 `export_unified_json`；
- **完整测试与参考对拍闭环**：基于 `moonc v1.0.0-rc1` 验证，提供最小可运行示例（`moon run examples/quickstart`）与 3 场景 CLI 演示（`moon run cmd/main`）、33 组四后端单元/边界/标准库回归测试，以及与官方 Go `cue v0.18.0` 对照的 66 组自动化差分测试（`scripts/diff_test.py`，已实现 66/66 一致并通过 GitHub Actions CI）。

## 原创与参考说明

- **性质说明**：100% 纯 MoonBit 原创实现，未搬运或改写第三方源码；
- **参考规范与对拍基线**：CUE Language Specification v0.18 / 官方 Go 实现 `cue-lang/cue`（https://github.com/cue-lang/cue ，许可证：Apache-2.0）；
- **本项目许可证**：Apache-2.0；
- **MoonBit 原生设计与明确边界**：
  - 采用 MoonBit 代数数据类型（ADT）、不可变值格节点与惰性 `FieldCell` 重构求值管线，避免直接照搬 Go 运行时与反射机制；
  - 聚焦可跨端独立运行的 CUE v0.18 Core 语言、校验与 JSON/YAML 互操作，本期明确不包含 `cue.mod/pkg` 远程模块拉取、`tool/` 外部 OS 命令工作流及 `strings`/`list`/`math` 之外的 Go 扩展包。
