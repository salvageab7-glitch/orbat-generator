/// 内置纯文字教程（随界面语言切换，GUI 教程窗口与 CLI `tutorial` 命令共用）
///
/// 为什么不放 assets：`core` 与 `cli` 也要用（CLI 的 AOT 包不带 Flutter asset 机制），
/// 纯 Dart 常量最省事，也不会出现"打包漏了资源文件、教程点开是空白"。
///
/// 维护约定：这里只写**操作路径**，不写营销话术。功能改了要同步改，
/// 否则用户会照着一份过时的说明操作，比没有教程更糟。
library;

import 'l10n.dart';

/// 按当前界面语言取教程正文
String tutorialText() => L10n.isEn ? kTutorialEn : kTutorialZh;

/// 教程版本标记（与界面版本对应，方便用户/客服确认看的是哪一版说明）
const String kTutorialRevision = 'v0.4.0';

const String kTutorialZh = '''
编制图生成器 · 内置教程（$kTutorialRevision）

────────────────────────────
一、这个软件做什么
────────────────────────────
把编制图（组织架构图 / 军标标图）自动变成结构化 JSON，再用军标符号重新出图。
输入可以是图片，也可以是文字（把编制表贴进来）。
出图默认在本地完成：离线、不依赖 Node.js / 浏览器 / 网络。

────────────────────────────
二、三种使用模式
────────────────────────────
第一次启动、以及每次升级到新版本后，软件会先问你要用哪种模式（3 页引导，可跳过）。
之后可随时在 设置 → 使用模式 里切换。

识图生成（模式一）
  在本软件界面里识图、校验、编辑、出图。需要 API Key。
命令行（模式二，仅桌面端）
  软件里配 Key，命令行 orbat-cli 交给脚本或 Agent 调用。需要 API Key。
Agent 交接（模式三）
  用 orbat-cli prompts 导出提示词，交给外部 Agent 识图；
  本软件不配 Key，但校验、编辑、本地出图照常可用。

只有模式一、模式二需要 API Key；模式三完全不需要。

────────────────────────────
三、内置示例编制
────────────────────────────
随包附带一份示例：《1981 苏联海军步兵旅（可信度 A）》，55 个节点。
· 桌面安装版：软件目录\\编制JSON\\1981-苏联-海军步兵旅-可信度A.json
· 安卓：Download/orbat_samples/1981-苏联-海军步兵旅-可信度A.json

点顶栏「打开编制 JSON」：桌面版默认打开这个文件夹，安卓请在文件选择器的 Download/orbat_samples 里选示例，就能看结构、改单位、试出图。
自己的档案也放进这个文件夹即可。若示例被删除，下次启动会重新释放一份。

────────────────────────────
四、配置 API Key（模式一 / 二）
────────────────────────────
1. 打开 platform.deepseek.com 注册并登录；
2. 左侧「API keys」→ 创建，复制 sk- 开头的密钥；
3. 回到软件，右上角齿轮 → 设置 → 粘贴到「DeepSeek API Key」→ 保存。

Key 用 Windows DPAPI 加密保存，只有同一台电脑、同一个 Windows 账户能解开。
换电脑或重装系统后需要重新填一次，这是正常现象，不是出错。
界面和日志里只显示指纹（如 sk-68d…），不会明文回显。
使用 OpenAI 兼容服务时，在设置里切换到 openai 类型并填写 API 地址与模型 id。

────────────────────────────
五、识图与生成（模式一）
────────────────────────────
1. 顶栏「选择图片」→ 选一张编制图（PNG / JPG）。
2. 补充说明里可写：编制年代、番号体系、要保留的原文缩写；
   大图也可以直接给结构提示，例如：
   总根：第1近卫机械化师
   下辖：师部、第453机械化旅、第51机械化旅
3. 点「生成编制」。程序会切块识图 → 合并 → 一致性审计 → 校验。
4. 中栏「结构」看编制树，「JSON 编辑」看原始数据。
   有红牌问题会在顶部提示，可按提示改，也可让程序再做一轮补丁式修复。

────────────────────────────
六、出图：本地优先（默认）
────────────────────────────
顶栏实心「出图」= 本地海报风 PNG：
· 白底、2× 分辨率，含标题横幅 / 梯队符号 / 图例 / 页脚；
· 离线可用，不需要 Node.js、Chrome 或网络；普通编制几秒完成；
· 产物名：<日期>_<根名称>.png（勾了 JSON 时同时写同名 .json）。
  大编制也按单张整图输出，例如 242 个节点约 3524×5400。

线上兼容出图（备用）：
· 位置：右上角「⋯」菜单 →「兼容出图（线上）」；
· 需要 node ≥ 24、Chrome/Edge 与可访问 spatialillusions.com；
· 产物名带 -online 后缀（PNG + SVG），与本地产物互不覆盖；
· 线上渲染对超宽图（宽/高 > 20000）会拒收，大编制请用默认本地出图。

────────────────────────────
七、看结果时重点看什么
────────────────────────────
· 层级有没有多一层或少一层（最常见的错）。
   图上只画到营，就不要出现连；反之亦然。
· 有没有把「旅部及旅部连」这类直属分队挂到某个营下面（应为平级）。
· 单位名称是否照抄原文，型号 / 口径 / 数量是否进了注释。
· 符号大小是否与层级匹配（营的符号应比连大一号）。

────────────────────────────
八、改单位：名称 / 注释 / 图标 / 增删
────────────────────────────
· 双击结构页卡片：改名称、注释、规模（梯队）、图标（两级下拉，57 类素材）。
· 右键卡片 / 列表行：编辑、新增下级、新增同级、删除（整棵子树，可撤销）。
· 同级重名会自动加序号；重命名遇同名会被拦截并提示。
注释规则：不超过 12 个汉字（英文 20 个字母），只写驻地或职能短名，
不写指挥官姓名。超限会提示并按上限截断。

────────────────────────────
九、产物放在哪
────────────────────────────
默认在「软件目录\\输出文件存档」（安卓为应用私有目录下的同名文件夹）。
出图后可点「复制 PNG」直接粘到微信 / Word，或点「打开存档目录」跳过去。
安装到 Program Files 且无写权限时，会自动退到「我的文档\\输出文件存档」。
目录可在设置里改。

────────────────────────────
十、批量处理
────────────────────────────
「批量」页 → 添加图片（可多选）→ 串行处理，每张自动产出 JSON + PNG + SVG。
失败的可以单独重试，不影响其他任务。
点已完成的结果可载入到左侧，再点「对比」看与原图的差异。

────────────────────────────
十一、模式三：交给外部 Agent
────────────────────────────
1. orbat-cli prompts --out 提示词.txt    导出识图提示词；
2. 把提示词和图片交给你的 Agent（它用自己的模型）；
3. 把 Agent 产出的 JSON 存成文件，用「打开编制 JSON」载入；
4. 之后校验、改单位、本地出图都能正常用。
这条路径不需要本软件持有任何 Key。
安卓端 Agent 可把 JSON 放进 Download/orbat_inbox，产物与报告写到 orbat_outbox。

────────────────────────────
十二、命令行速查（orbat-cli.exe）
────────────────────────────
selfcheck [--smoke]          环境自检；--smoke 真渲染一张小图验证线上链路
generate --image 图.png      识图并生成 JSON（--raw-names 保留原文）
generate --text 资料.txt     从文字资料生成
render --in 编制.json         出图（线上兼容渲染）
validate 编制.json           结构校验（有红牌时 exit=3）
audit --in 编制.json         一致性审计：模型码与名称冲突时给建议值
edit --in 编制.json --path "根/第1旅/第2营" --name/--note/--sidc [--out]
                             按路径改单个单位
batch --dir 图片目录          批量处理
tutorial                     打印这份教程（--lang en 输出英文）
所有命令加 --help 可看参数。
说明：CLI 与 DSH 插件（模式二/三）仍走线上兼容渲染，尚未接入本地海报渲染器。

────────────────────────────
十三、常见问题
────────────────────────────
问：点「出图」多久、要不要联网？
答：默认本地出图，不需要网络，普通编制数秒完成；线上兼容出图才需要
    node ≥ 24、浏览器与网络。

问：环境自检都查什么？
答：主自检是本地优先的 8 项：API Key、工作目录、运行环境、输出目录、
    AI 接口连通、军标素材、海报布局、本地出图冒烟（真渲染一张小图）。
    线上依赖（Node/浏览器/渲染脚本/站点）在 ⋯ →「线上兼容环境检查」单独查。

问：点了「生成编制」没反应？
答：先看 Key（401/402）与网络；模式三不需要 Key，但需要外部 Agent 给 JSON。

问：注释被自动截短了？
答：注释上限 12 汉字 / 20 字母，驻地建议用简写。

问：符号是个方块或不显示？
答：SIDC 的符号集或实体码不对。双击卡片改图标，或跑 audit 看建议值。

问：换电脑后提示 Key 无效？
答：DPAPI 绑定本机与本账户，重新填一次即可。

问：设置改完重启又变回去？
答：受控环境（公司电脑）可能禁止写 %APPDATA%\\OrbatGenerator，
    日志里会有「WARN [config] 写入 config.json 失败」。

问：引导弹过了，还想再看？
答：设置 →「重新查看使用引导」。每个版本升级后会再弹一次。

问：界面想换语言？
答：设置 → 界面语言 → 跟随系统 / 中文 / English，切换后立即生效，
    这份教程也会跟着切换。

────────────────────────────
十四、隐私说明
────────────────────────────
· API Key 只存在本机 %APPDATA%\\OrbatGenerator\\config.json，DPAPI 加密；
· 图片与文本只发送到你配置的模型服务（默认 api.deepseek.com）；
· 默认本地出图不上传任何数据；只有主动使用「兼容出图（线上）」才会把
  JSON 发到 spatialillusions.com；
· 本软件不收集、不上传任何使用数据。
''';

const String kTutorialEn = '''
ORBAT Generator · Built-in tutorial ($kTutorialRevision)

────────────────────────────
1. What it does
────────────────────────────
Turns an order-of-battle chart (org chart or military symbology) into structured
JSON, then renders it again with standard unit symbols.
Input can be an image, or text pasted from a table.
Rendering is local by default: offline, no Node.js, browser or network needed.

────────────────────────────
2. Three ways to use it
────────────────────────────
On first launch, and after every version upgrade, the app shows a 3-step guide
that first asks which mode you want (skippable). Change it later in Settings.

Mode 1 · Standalone app
  Recognise, validate, edit and render inside this app. Needs an API key.
CLI (Mode 2, desktop only)
  The app holds the key; scripts or agents drive orbat-cli. Needs an API key.
Mode 3 · Agent handover
  Export prompts with orbat-cli prompts and let an external agent recognise the
  chart. No key stored here; validation, editing and local rendering still work.

Only Modes 1 and 2 need an API key. Mode 3 needs none.

────────────────────────────
3. Built-in sample
────────────────────────────
A sample is bundled: "1981 Soviet Naval Infantry Brigade (confidence A)", 55 nodes.
· Desktop install: <app folder>\\编制JSON\\1981-苏联-海军步兵旅-可信度A.json
· Android: Download/orbat_samples/1981-苏联-海军步兵旅-可信度A.json

"Open ORBAT JSON" opens this folder by default on desktop; on Android, find the
sample inside Download/orbat_samples in the file picker. Pick it to inspect,
edit and try rendering. Drop your own JSON files there too. If the sample is
deleted, it is restored on the next launch.

────────────────────────────
4. Set up an API key (Modes 1 / 2)
────────────────────────────
1. Sign up at platform.deepseek.com;
2. "API keys" → create one, copy the sk-... string;
3. In the app: gear icon → Settings → paste into "DeepSeek API Key" → Save.

The key is stored with Windows DPAPI: only the same machine and the same Windows
account can decrypt it. After changing machine or reinstalling Windows you must
enter it again — that is expected, not an error.
The UI and logs only ever show a fingerprint (e.g. sk-68d...).
For OpenAI-compatible services, switch the provider type to openai in Settings
and fill in the API base URL and model id.

────────────────────────────
5. Recognise and generate (Mode 1)
────────────────────────────
1. Top bar "Select image" → pick a chart (PNG / JPG).
2. Notes can carry era, numbering conventions, abbreviations to keep. For large
   charts you can also give a structure hint, e.g.
   Root: 1st Guards Mechanised Division
   Subordinates: HQ, 453rd Mech Brigade, 51st Mech Brigade
3. Click "Generate". The app tiles the image, recognises each tile, merges,
   audits name/code consistency, then validates.
4. The middle "Tree" tab shows the structure; "JSON" shows the raw data.
   Blocking issues appear at the top; fix them by hand or let the app apply a
   patch-style repair round.

────────────────────────────
6. Rendering: local first (default)
────────────────────────────
The solid "Render" button in the top bar produces a local poster PNG:
· white background, 2x, with title banner / echelon symbols / legend / footer;
· offline — no Node.js, Chrome or network; a few seconds for normal charts;
· file name: <date>_<root name>.png (plus a same-named .json when enabled).
  Large charts stay a single image, e.g. 242 nodes -> about 3524x5400.

Online legacy render (fallback):
· location: top-right "..." menu -> "Legacy render (online)";
· needs node >= 24, Chrome/Edge and access to spatialillusions.com;
· output carries an -online suffix (PNG + SVG) and never overwrites local output;
· the online renderer rejects very wide images (width/height > 20000) — use the
  default local render for large charts.

────────────────────────────
7. What to check in the result
────────────────────────────
· Depth: one level too many or too few is the most common error.
· Direct-support units (HQ company, signals, engineers) must stay siblings of
  the battalions, not be nested under one of them.
· Names copied verbatim; model, calibre and quantity belong in the note.
· Symbol size should match the echelon (battalion larger than company).

────────────────────────────
8. Edit a unit: name / note / icon / add & delete
────────────────────────────
· Double-click a card: designation, note, echelon, icon (two-level picker, 57 assets).
· Right-click a card or list row: edit, add subordinate, add sibling, delete
  (whole subtree, undoable).
· Duplicate sibling names get a numeric suffix; renaming into an existing name is blocked.
Note rule: at most 12 CJK characters (20 letters in English), location or a
short function only, never a commander's name.

────────────────────────────
9. Where the output goes
────────────────────────────
By default: "<app folder>\\输出文件存档" (an app-private folder on Android).
After rendering you can click "Copy PNG" to paste into chat or Word, or "Open
archive folder" to jump there. If the install folder is not writable (e.g.
Program Files), it falls back to "Documents\\输出文件存档". Configurable in Settings.

────────────────────────────
10. Batch processing
────────────────────────────
"Batch" tab → add images (multi-select) → processed one by one, each producing
JSON + PNG + SVG. Failed items can be retried individually.
Click a finished item to load it on the left, then "Compare".

────────────────────────────
11. Mode 3: hand it to an external agent
────────────────────────────
1. orbat-cli prompts --out prompt.txt      export the recognition prompt;
2. give the prompt and the image to your agent (it uses its own model);
3. save the agent's JSON and load it with "Open ORBAT JSON";
4. validation, editing and local rendering then work as usual.
This path requires no key in this app.
On Android, an agent can drop JSON into Download/orbat_inbox; results and reports
are written to orbat_outbox.

────────────────────────────
12. CLI quick reference (orbat-cli.exe)
────────────────────────────
selfcheck [--smoke]          environment check; --smoke renders a tiny chart online
generate --image chart.png   recognise an image (--raw-names keeps original text)
generate --text notes.txt    build from text material
render --in orbat.json       render (online legacy renderer)
validate orbat.json          structural validation (exit=3 on blocking issues)
audit --in orbat.json        consistency audit: suggests codes from names
edit --in orbat.json --path "root/1st Bde/2nd Bn" --name/--note/--sidc [--out]
                             patch a single unit
batch --dir images           batch process a folder
tutorial                     print this tutorial (--lang zh for Chinese)
Add --help to any command for its parameters.
Note: the CLI and the DSH plugin (Modes 2/3) still use the online renderer;
they are not wired to the local poster renderer yet.

────────────────────────────
13. FAQ
────────────────────────────
Q: How long does "Render" take, and does it need internet?
A: Local by default — no network needed, a few seconds for normal charts.
   Only the legacy online render needs node >= 24, a browser and internet.

Q: What does the environment self-check cover?
A: 8 local-first items: API key, workspace, runtime, output folder, AI endpoint,
   symbol assets, poster layout, and a real local render smoke test.
   Online dependencies (Node/browser/script/site) are checked separately under
   "..." -> "Legacy render environment check".

Q: Clicked "Generate" and nothing happens.
A: Check the key (401/402) and the network. Mode 3 needs no key but does need an
   external agent to produce the JSON.

Q: My note got truncated.
A: Notes are capped at 12 CJK characters / 20 letters; use abbreviations.

Q: The symbol is a blank box.
A: The SIDC symbol set or entity is wrong. Double-click the card to change the
   icon, or run audit for the suggested value.

Q: After moving to another PC the key is rejected.
A: DPAPI is bound to that machine and account. Enter the key again.

Q: My settings revert after restart.
A: Managed environments may block writes to %APPDATA%\\OrbatGenerator.
   The log shows "WARN [config] 写入 config.json 失败".

Q: I skipped the guide; how do I see it again?
A: Settings -> "Replay the getting-started guide". It also shows once per upgrade.

Q: How do I change the interface language?
A: Settings -> Interface language -> System / 中文 / English. Applies immediately,
   including this tutorial.

────────────────────────────
14. Privacy
────────────────────────────
· The API key lives only in %APPDATA%\\OrbatGenerator\\config.json, DPAPI-encrypted.
· Images and text are sent only to the model service you configured
  (api.deepseek.com by default).
· Local rendering uploads nothing; only the explicit "Legacy render (online)"
  sends the JSON to spatialillusions.com.
· The app collects and uploads no usage data.
''';
