# ADR-0007: 四层端口、适配器与唯一组合根

- **Status**: Accepted (2026-12-24)
- **Context**: Stage 2.95 规划地图（#116）决策票 #123。`master` 基线上业务代码直接依赖具体实现：5 个 `feature_*` 直接 import Drift 与 `core_database`；6/7 个 `engine_*` 依赖 Drift，其中 `engine_vfs` 直接 import `smb_connect` 的内部路径；`feature_player` 内含 619 行的 media_kit 适配器；11 张表被非归属模块写入；播放、全屏、单句三处用不同函数取同一词的释义。现有架构守卫只有 4 条正则规则，对上述违规全部报 0。需求 §2 要求"业务依赖稳定抽象，而不是具体 SDK、数据库表、算法、供应商或平台；具体实现由应用装配"。
- **Decision**: 采用四层端口 + 适配器 + 唯一组合根，并以零豁免守卫强制。详见 [四层端口决策记录](../design/stage-295-layer-port-decisions.md)。

## Decisions

1. **四层落位**：界面层（`feature_*/lib/src/ui/`）→ 用例层（`feature_*/lib/src/application/`，无 Flutter）→ 端口层（`engine_*` 接口与纯逻辑，只依赖 `core_foundation`）→ 适配层（`adapter_*` 与 app 内平台胶水）。`apps/echo_app` 是唯一装配点。
2. **端口按域归属**：RS（来源、资料库与资产、切片与采样策略）、MS（播放与渲染、抽帧、字幕快照、音效录音）、LS（语言包、词典、语境释义、学习证据与调度）、PS（供应商注册与选择、凭据引用、设备身份、结果与取消契约）。领域端口留在领域模块，不集中成一个大契约包，也不新建与 RS/MS/LS/PS 一一对应的包。
3. **领域模型与表分离**：跨端口只出现 `core_foundation` 的纯 Dart 模型；Drift 生成的行类与库对象只存在于 `adapter_storage` 与 `core_database`。所有跨端口类型（筛选排序、字幕显示模式、分词与难度、学习库标识、资产引用、删除模式）统一归 `core_foundation`，因为界面层不依赖端口层、端口层之间也不互相 import，跨域值没有第二个可落之处。存储端口显式携带学习库标识，不读全局"当前库"。
4. **新增与瘦身**：新增 `engine_library`（今天在界面层内）、`engine_playback`（今天在界面层内）与四个适配器包；`engine_vfs`/`engine_media`/`engine_subtitle`/`engine_language`/`engine_srs` 保留原名，移出具体实现与表访问。
5. **注入方式**：端口与其占位 `Provider` 一同在端口模块声明，默认抛错；只在 `apps/echo_app` 的 `ProviderScope` 覆盖。不引入全局 service locator；事件总线只作通知，不作命令调用。
6. **守卫**：语法树检查、规则零豁免、无 waiver 文件、无 baseline；每条规则随清零它的修复同一 PR 转硬失败，每条配负例与正例夹具。
7. **可替换性证明**：每个端口一个第二实现跑同一套用例；替换 diff 只允许落在对应适配器与装配；音视频内核与抽帧/磁吸各做一次 Windows 真实替换演练。

## Considered Options

- **端口全集中到 `core_foundation`**：否决。会让该包承载几十个跨域端口，且与"领域端口归领域模块"的模块化单体心智冲突；跨域组合靠装配点而非大契约包。
- **新建 4 个 `core_port_{rs,ms,ls,ps}` 包**：否决。与既有 `engine_*` 命名重叠，包数与样板增加，收益仅是图形对齐。
- **用例层独立成 `app_*` 包（+6 包）**：否决。编译器强制虽更硬，但本仓库其它边界（Drift、media_kit、表写、平台判断）本来就只能靠守卫，单独为这一层拆包是局部双重标准；改为目录分层 + 同一套零豁免守卫。
- **保留 Drift 行类跨层，只禁库对象**：否决。行类即表结构，改表仍穿透用例与 UI，与"换存储只改实施与装配"的验收标准冲突。
- **守卫保留 waiver 文件做基线、逐步清零**：否决。与需求约束"零豁免"冲突，且 Alex 分支的 41 条放行已被证明会固化成永久例外。
- **只做静态守卫即算可替换性证明**：否决。静态检查证明的是依赖方向，不是"真的能换"。

## Consequences

- `AGENTS.md` §2 第 1 条需收紧（`engine_*` 禁 `core_database`），并新增适配层与表写所有权条款。
- 一次性的映射与搬迁工作：跨端口实体约 10–12 个；`feature_player` 的播放适配器、`feature_library` 的资料库与删除逻辑、`engine_vfs` 的 SMB 客户端各自搬入适配层。
- 用户可见行为不变；唯一变化来自已拍定的 UI 决策（#120）与库归属决策（#121）。
- 守卫从"能过"变成"能挡"：CI 转红的频率会在实施期上升，这是预期成本，且不允许用豁免消解。