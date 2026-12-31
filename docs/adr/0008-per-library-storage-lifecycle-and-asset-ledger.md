# ADR-0008: 分库存储生命周期、库内资产账本与后台隔离执行

- **Status**: Accepted (2026-12-25)
- **Context**: Stage 2.95 规划地图（[#116](https://github.com/blackSnack/Fresa/issues/116)）决策票 [#124](https://github.com/blackSnack/Fresa/issues/124)。在 [ADR-0006 学习语库归属](0006-study-library-ownership.md) 确定“全局库 + 每学习语独立物理库 + 库内派生资产隔离”及 [ADR-0007](0007-layer-ports-and-composition-root.md) 确定“表写所有权唯一归 `adapter_storage`”之后，核查 `master` 基线发现四类高风险数据与性能隐患：
  1. `asset_blobs.ref_count` 为手工加减整型且无事务保护：剧集与首集封面共用 `ref_count = 1`（删首集误删剧集封面）、切片/闪卡/听写三表共占 1 个引用、`keepLearningRecords` 泄漏封面、`deleteWithRecords` 漏释放独立闪卡资产、`deleteSeries` 拆成 N+1 个事务且在提交外执行 `deleteSync()`。
  2. `remote_connections` 移至 `global.sqlite` 后，SQLite 外键无法跨文件级联到各 `study_<lang>.sqlite`。
  3. `EchoDatabase.openFile` 使用主线程同步 `NativeDatabase(file)` 且未启用 WAL 与 `busy_timeout`，在分库切换与后台任务临时写回时会阻塞 UI 帧率或引发锁冲突。
  4. `SmartDeleteService` 软删 `media_items`（`is_deleted = 1`）永不清理，且同路径重导存在 D24 迟到任务串写隐患。
- **Decision**: 采用库内显式引用账本、单事务智能删除与硬删条目、后台 Isolate + WAL 多库连接管理、以及读时判定跨库连接失效。详见 [解耦与行为保留边界决策记录](../design/stage-295-decoupling-and-behavior-boundaries.md)。

## Decisions

1. **库内显式资产引用账本（`asset_blob_refs`）**：每个 `study_<lang>.sqlite` 内以 `(blob_sha256, owner_kind, owner_id)` 显式引用行替代手工维护的整型 `ref_count`。每个实体（`container`、`media`、`clip`、`flashcard`、`dictation`、`subtitle_binding`、`subtitle_candidate`）在写入或删除的同一 SQLite 事务内增删自己的引用行。物理文件仅在事务提交且该库账本归零后异步删除（`File.delete()`），并配首帧后/维护期孤儿文件清扫兜底崩溃残余。
2. **字幕载荷迁出 `app_settings`**：字幕正文与时间轴映射移出键值对设置表，纳入各学习语库独立存储与 `asset_blob_refs` 生命周期，智能删除时一次性清空无孤儿键。
3. **单事务智能删除与 `media_items` 硬删**：单资源与整部剧集的智能删除均在**单次事务**内执行；两种删除模式均直接硬删除 `media_items` 行（保留记录模式通过 `clips.is_source_detached = 1` 与 `media_id = null` 保持离线可播），同时每次导入分配永不复用的 UUIDv4 `media_id`，配合后台任务写回事务内的 `(libraryId, mediaId, sourceIdentity)` 校验闭环 D24 防串写。
4. **跨库连接删除的读时判定**：删除 `global.sqlite` 中的全局 `remote_connections` 前做静态全语影响提示，确认后仅删全局连接与凭据，不扫描未打开的其他学习语库。各库在加载/播放/刷新远程条目时，若目标 `source_conn_id` / `rss_conn_id` 已不存在于全局表，一律判定为 `来源不可用`（禁止降级无鉴权裸 UNC / WebDAV），支持按库重新关联。
5. **后台 Isolate + WAL 与连接复用**：`global.sqlite` 及全部 `study_<lang>.sqlite` 统一改用 `NativeDatabase.createInBackground(file)`，启用 `PRAGMA journal_mode = WAL`、`synchronous = NORMAL`、`busy_timeout = 5000`、`foreign_keys = ON`。`adapter_storage` 按 `libraryId` 维护后台连接：前台库常驻，后台任务命中当前库直接复用，命中非当前库按引用计数共享临时连接并在空闲时释放。
6. **非阻塞冷启动与先验后切**：启动仅执行最小集（开全局库 + 当前库 + 读首屏偏好），旧 demo 清理、等级镜像补齐与孤儿文件清扫延后至首帧渲染后异步执行；语言切换先保存原库进度并在后台 Isolate 打开校验目标库，校验通过后才停原播放、关迷你播放器并切换前台指针，失败则原地回滚。

## Considered Options

- **继续使用整型 `asset_blobs.ref_count` 仅加事务包裹**：否决。整型计数无法区分哪个实体持有引用，仍易因重复释放或漏登记导致剧集封面被误删或永久泄漏；显式账本天然幂等且可审计。
- **删除全局连接时遍历打开所有语言库置空外键**：否决。会唤醒未使用的物理库，带来切盘卡顿和并发锁风险；读时判定结合静态提示零跨库扫描成本。
- **继续保留 `media_items.is_deleted = 1` 软删**：否决。产品无回收站，未来 Stage 3 同步依赖独立 `sync_ops` 表而非软删行；软删只增加幽灵数据与重导约束复杂度。
- **沿用主线程 `NativeDatabase(file)`**：否决。首开目标库建表（含 FTS5）及后台写回会直接阻塞 Flutter UI Isolate 造成掉帧。

## Consequences

- `core_database` 新库 schema 无需兼容旧 v4 单库迁移（Stage 2* 已裁定直接替换新库），可一次性落地 `global.sqlite` / `study_<lang>.sqlite` 分表、`asset_blob_refs` 与解耦后的 `review_logs`。
- 单元测试需同时覆盖后台 Isolate 并发写回与崩溃后孤儿清扫路径；内存测试仍可使用 `NativeDatabase.memory()` 保持高速。
- `storage_maintenance_service` 与 `adapter_storage` 必须彻底移除 `File.deleteSync()` 调用，确保批量删除剧集不卡顿。
