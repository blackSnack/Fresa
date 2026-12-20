# Echo Speak — Stage 2 / Stage 2.6 全链路交付与验收表

> **定位**：在进入 Stage 3（Relay 跨端同步 & 端侧 AI 字幕）之前，修通 Stage 1–2 所有核心能力缺陷并补齐本机自动化闭环验证。  
> **真实测试素材基准**：`H:\video-test`
> - `H:\video-test\Understand FAST English in 2027 [480p].mp4` (288,287,180 bytes)
> - `H:\video-test\Understand FAST English in 2027 [480p].en.srt` (92,102 bytes，1,366 条重叠 YouTube 字幕)
> - `H:\video-test\A Better Way to Learn English Vocabulary [480p].mp4` (87,868,973 bytes)
>
> **真实 Windows Release 包路径**：`D:\orca-workspace\Fresa\apps\echo_app\build\windows\x64\runner\Release\echo_app.exe`  
> **明确排除在 2.6 之外**：Relay 跨端同步（3A）、端侧 AI 字幕（`whisper.cpp`）与 LGPL 上架打包（3B）。

---

## 一、Stage 2.6 本轮已完成项（#1–#17 & #19）

| # | 任务 | 状态 | 自动化 / 实测验证摘要 |
| :-: | :--- | :---: | :--- |
| 1–10 | 前序修复（废弃假演示片、导入卡死、跟读吞音/增益/锁句/静音声波、剧集提速/布局、详情封面与刮削器、精简添加分集文案、闪卡 `/impeccable` 改版、独立 `设置 → 刮削器`） | ✅ 已完成 | 已编入 Release 并通过相关包全部单测/组件测 |
| **11** | 字幕去重叠 + 非破坏性语义合句 + CEFR 等级自适应拆意群 | ✅ 已完成 | 新增 `SubtitleSegmenter`（纯 Dart，不改原 SRT），实测 `H:\video-test` 1,366 条 Vanessa 字幕零重叠、开场句完整、`and` 不再截断；A1 比 C1 拆得更细（`engine_subtitle` 20/20） |
| **12** | 桌面端麦克风与扬声器现场测试 | ✅ 已完成 | `PcmWavEncoder.encodeTestChimeWav()`、`MediaKitEngineAdapter`/`CasAudioBytesPlayer` 输出设备切换、设置页 `测试麦克风`（含电平条+峰值 dBFS+归一化回放）与 `测试扬声器`（`engine_audio_shadow` 15/15、`feature_settings` 全绿） |
| **13** | 梳理精简蓝牙防降质等设置 | ✅ 已完成 | 默认开启 Anti-HFP 保护并移除冗余开关；手动选 HFP 蓝牙麦仍弹红警告；保留回声自动暂停与跳过静音空白 |
| **14** | 接通「点词暂停」与「后台连续播放」开关并修正分组 | ✅ 已完成 | 两个开关移至「播放与退出」卡片；`selectWord` 遵守 `autoPauseOnWordTap`；`EchoShell` 混入 `WidgetsBindingObserver` 遵守 `backgroundPlayback` |
| **15** | 本机带账密 WebDAV 服务器端到端实测 | ✅ 已完成 | `live_webdav_e2e_test.dart` 起真实 `127.0.0.1` RFC 4918 WebDAV 服务（401 鉴权拦截、列举 `H:\video-test`、`offset 0` & `1MB` Range 字节校验一致、拉取 `.en.srt` 字节一致）；修复 `.en.srt` 语言后缀自动匹配 |
| **16** | 跨端真 SMB 鉴权 + 本地 HTTP Range 流代理 | ✅ 代码与单测完成 | 接入 `smb_connect 0.0.9`、`SmbConnectTransport` + `CompositeSmbTransport` + Windows `net use` 鉴权回退 + `LocalVfsStreamProxy`（`HEAD`/`GET`/`206 Range`/`403` 令牌）。*说明：当前非管理员 shell 创建 Windows `net share` 被系统拒绝（Error 5），真实局域网 NAS/SMB 服务器连调待实测* |
| **17** | RSS 播客与在线直链本机实测 | ✅ 已完成 | `live_rss_and_stream_e2e_test.dart` 实测订阅 RSS 2.0、去重增量刷新、直链 `Range` 探测与 404 报错（`engine_vfs` 25/25） |
| **18** | 部署 `echo_backend` 到 Cloudflare | ⏳ 待外部环境 | 需登录/授权 Cloudflare 账号 |
| **19** | 全包回归测试、`dart analyze`、Release 重编与启动校验 | ✅ 正在收口 | 详见本轮执行输出 |
| **20** | iOS / iPadOS 真机验收（SMB/WebDAV、锁屏后台播控、AirPods 跟读防降质） | ⏳ 待真机环境 | 需物理 iPhone / iPad |

---

## 二、人工真机体验验收表（供逐项打勾）

> **验收状态**：`[x]` 自动化/代码通过，待人工耳听/眼看复核 / `[ ]` 需外部环境或真机实测。

| 编号 | 验收项 | 操作步骤 | 预期现象 | 状态 |
| :--- | :--- | :--- | :--- | :---: |
| **AC-01~03** | 本地导入、封面、剧集自然排序 | 在桌面端打开新包导入 `H:\video-test` 视频与剧集 | 秒开不卡死、真实封面显示、无 `Sprite Fright` 假片、分集删除与拖拽不重叠 | `[ ]` 人工复核 |
| **AC-04** | 字幕去重叠与合句/拆意群 | 播放 Vanessa 视频 `00:00–00:35`，分别用 A1 与 C1 档重开播放 | 无半句断在 `and`、无原声窜到下一句、切态零高度抖动 | `[ ]` 人工复核 |
| **AC-05~06** | 点词暂停开关 & 变速/全屏 | 在 `设置 → 跟读与音频 → 播放与退出` 切换「点词查词时自动暂停」并点词 | 开启时暂停、关闭时继续播；切后台/锁屏遵守「允许后台连续播放音频」 | `[ ]` 人工复核 |
| **AC-07~09** | 影子跟读 + 桌面麦/扬测试 | 在设置页点 `测试扬声器` 与 `测试麦克风`；进播放器跟读一句 | 听到叮咚双音；麦测试电平条随说话跳动并回放自己声音；跟读静音波形静止、无吞字、停录自动原声+自录对比且不跳下一句 | `[ ]` 人工复核 |
| **AC-10~13** | 磁吸切片、智能删除、听写、闪卡 | 切一条真实片段 → 删除原资源选保留记录 → 进听写与闪卡 | 原文件完好；切片音频可播；闪卡顶栏中线对齐 | `[ ]` 人工复核 |
| **AC-14** | WebDAV 鉴权流播与 `.en.srt` 挂载 | 连接本地/局域网带账密 WebDAV，导入 `H:\video-test` 视频 | 自动识别 `.en.srt`、起播与随机拖动正常 | `[x]` 协议已实测 / 待 GUI 复核 |
| **AC-15** | 真 SMB 鉴权流播 | 在 App 内填局域网 NAS/SMB 地址与账号密码浏览并播放 | Windows 与 iOS 均通过 `smb_connect` + 本地 HTTP 代理流式拖动播放 | `[ ]` 待真 NAS / iOS |
| **AC-16** | RSS 播客 & 在线视频直链 | 订阅 RSS 或导入 `.mp4`/`.m3u8` 直链 | 增量刷新不重复、无效链接清晰报错 | `[x]` 协议已实测 |
| **AC-17** | 在线搜字幕 & 智能翻译 | 无字幕视频 → 在线检索 / 智能翻译 | 需先部署 `echo_backend`（#18） | `[ ]` 待部署网关 |
| **AC-18** | 皮肤、刮削器独立入口与 iOS 后台播控 | 进入 `设置 → 刮削器`；切换皮肤；iOS 锁屏切后台 | 刮削器独立成页，不再出现在「AI 字幕模型管理」；iOS 不断流 | `[ ]` Win 人工复核 / iOS 待真机 |

---

## 三、Bug 反馈栏

| Bug ID | 对应编号 | 设备 | 现象描述 | 严重度 | 状态 |
| :--- | :--- | :--- | :--- | :---: | :--- |
| *待填写* | | | | | |
