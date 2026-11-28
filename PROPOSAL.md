# 2026 MoonBit 黑客松项目申报书：`TIMI0821/cue`

- **项目名称**：`TIMI0821/cue` — 纯 MoonBit 实现的 CUE 配置与值格（Value Lattice）统一校验引擎
- **GitHub 仓库**：<https://github.com/TIMI0821/cue>
- **开源许可证**：Apache-2.0（纯 MoonBit 原创实现，零第三方非标准库依赖）
- **参赛方向与通用性**：工具库 / 数据处理基础组件（配置管理、契约校验、多后端通用基础设施，支持 `wasm-gc` / `wasm` / `js` / `native`）

---

## 一、项目简介

`TIMI0821/cue` 是纯 MoonBit 实现的 **CUE（cuelang.org）语言核心引擎**，将类型、约束（数值边界、正则 `=~`/`!~`、析取 `|`、闭结构体 `#Def`）、默认值（`*`）与具体数据统一在同一数学值格（Value Lattice）中，提供词法/语法解析、惰性 Vertex 求值、无序多文件统一（`eval_all`）、JSON/YAML 双向互操作校验（`vet_json` / `vet_yaml`）与确定性导出（`export_json` / `export_yaml_string`）。

---

## 二、MoonBit 生态价值与相近项目本质区别

经 **2026-11-27** 对 `mooncakes.io` 全量 **4,045** 个已发布包检索确认，目前 MoonBit 生态中 **0 个 CUE 相关包**。相近配置/数据库对比如下：

| 已有项目 | 链接 | 已有能力 | 本项目新增的本质区别 |
| --- | --- | --- | --- |
| `pangbit/moonjsonnet` | `mooncakes.io/docs/pangbit/moonjsonnet` | Jsonnet 命令式模板求值 | 基于覆盖继承，无声明式值格统一与闭结构体约束校验 |
| `Charles67676767/MoonDhall` | `mooncakes.io/docs/Charles67676767/MoonDhall` | Dhall 函数式配置求值 | 无 `&`/`\|` 值格交集统一、数值/正则边界化简与 JSON `vet` |
| `mizchi/pkl` / `lenitain/hcl` / `lenitain/kdl` | `mooncakes.io/docs/mizchi/pkl` 等 | 面向对象的 Pkl 或静态配置语法 | 不支持 CUE 的顺序无关多文件合并、惰性同级插值统一与模式格蕴含判断（`subsumes`） |

本项目仅复用标准库 `moonbitlang/core`（`json`、`string`、`env`），独立原创实现 CUE 词法器、解析器、Thompson NFA RE2 正则引擎、值格统一器、惰性 Vertex 求值器与 YAML 编解码器。

---

## 三、三个完整使用场景

1. **多环境云原生/微服务配置安全合并与冲突检测**：面向【后端与运维工程师】，接收【基础 Schema `#Service`、生产安全策略 `#ProdPolicy` 与环境覆写层等多份 CUE 文档】，完成【顺序无关的惰性 Vertex 统一、默认值补全与条件端点插值】，输出【确定性 JSON/YAML 部署清单或带精确字段路径的策略冲突报告】，用于【CI/CD 发布前配置合规门禁】。现有【Jsonnet/HCL/KDL 解析库】已经解决【单层静态配置解析或模板渲染】，本项目补充【声明式多策略无序交集统一与冲突自动拦截能力】。
2. **业务 API 与订单契约的 JSON/YAML 校验与默认值补全**：面向【全栈与 API 开发者】，接收【含正则、数值边界、必选 `!`、可选 `?` 与闭结构体 `close({...})` 的 CUE Schema 以及外部 JSON/YAML 请求体】，完成【值格统一校验、默认值注入与多错误聚合】，输出【补全默认值的合法 JSON 或逐字段路径诊断列表】，用于【接口入参治理与配置文件静态审计】。现有【纯 JSON 解析库】已经解决【语法反序列化】，本项目补充【同一套规则同时驱动校验、默认值补全与跨版本兼容度判定（`subsumes`）的能力】。
3. **AI Agent 结构化工具调用输出的约束校验与精准修复反馈**：面向【AI 应用开发者】，接收【工具调用参数 Schema 与大模型生成的 JSON 输出】，完成【枚举、正则版本号、安全副本上限及防幻觉未知字段（闭结构体）校验】，输出【精确到 `args.version` / `args.replicas` 的结构化诊断列表】，用于【Agent 工具调用前安全拦截与自动重试提示】。现有【静态类型反序列化】已经解决【基础字段类型映射】，本项目补充【声明式业务边界、正则与未知字段闭集校验的零依赖跨端（Wasm/JS/Native）能力】。

---

## 四、核心功能、完整终点与验证闭环

- **对标版本与覆盖范围**：对标 **CUE Language Specification v0.18 Core**，覆盖词法（自动插逗号、SI 单位 `K`/`Ki`/`1.5K`、原始/多行字符串与 `\(expr)` 插值）、语法、RE2 正则边界（`=~`/`!~`）、值格统一（`&`/`|`/`*default`/边界化简与整数空隙矛盾 `int & >1 & <2`）、惰性 Vertex 求值（`#Definition` 闭合规则、`...` 开放、嵌套覆写、前向引用与循环检测、`for`/`if`/`let` 推导式、动态键与模式约束 `[pat]: T`）、内置函数与核心标准库（`uint8`..`uint64`、`len`/`close`/`and`/`or`/`div`/`mod`/`quo`/`rem`、`strings`/`list`/`math`）以及 JSON/YAML 双向互操作。
- **明确边界**：本期不含 Go/CUE 远程模块拉取（`cue.mod/pkg`）及 `tool/` 外部命令工作流。
- **可核查验证与交付**：
  - 仓库已提供 3 场景可运行演示（`moon run cmd/main`）、30 组单测/边界/标准库测试（`wasm-gc`/`wasm`/`js`/`native` 四后端均通过 `--deny-warn`）以及 **50 组官方 Go `cue v0.18.0` 自动化差分测试 Harness**（`scripts/diff_test.py`，已实现 **50/50 100% 一致**，并在开发过程中实际发现并修复了嵌套闭结构体覆写、紧边界非具体性、开放列表导出等 3 类语义偏差）。
  - GitHub Actions CI 自动执行 `moon fmt --check`、`moon check --deny-warn`、四后端构建测试及官方 `cue v0.18.0` 差分回归，已公开发布 `TIMI0821/cue` 至 `mooncakes.io` 并在独立项目中完成安装调用验证。
