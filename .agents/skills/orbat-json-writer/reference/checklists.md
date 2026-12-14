# reference · 校验规则与批量改树脚本

> **何时读**：接手他人 JSON、做全库扫描复查、或要写批量改树脚本时。
> 日常单个文件的校验，直接跑 `python _tools\sidc-check.py <json>` 即可，不必读本文件。

---

## 一、编制大小 / SIDC 扫描校验规则（QA 标准流程）

改完树后，或接手他人 JSON，先做一轮静态扫描再交付。核心检查项：

1. **格式**：每个文件必须是合法 JSON；节点须有 `uniqueDesignation` 与 `sidc`（兼容在 `options` 内）；`subOrganizations` 必须是数组（缺失则视为空 `[]`）。
2. **SIDC 合法性**：
   - 恰好 **30 位**；位 8-9 = 规模码(两位数字)；位 10-15 = 实体码(须在已知表或 `000000`)；位 16-17/18-19/20-21 = 修饰符。
   - **非法组合红牌**：entity `110000`(指挥) 绝不能带 modifier `98`（spatialillusions/milsymbol 会抛错 → 整棵子树塌陷不渲染）。扫描到 `110000` 且修饰位含 `98` 即报错。
   - 保留位(22-29) 应为 `00000000`；非 `00` 存疑（非本项目用法）。
3. **编制大小(梯队)层级一致性**：沿树递归，子节点规模码数值 **必须 ≤ 父节点**（即向下不能变大）。项目约定数值：旅 18 / 中队 17 / 营 16 / 营部连 15 / 连 15 / 排 14 / 组 13 / 排部 13 / 班 13。凡出现 `child_echelon > parent_echelon` 即标红（如 排在 连 下却标成营级）。
   - HQ 元素(HHC/HHT) 的 echelon = **自身尺寸 = 连(15)**，不是与母体同级（旧"同级特例"规则已作废）。即：旅(18)→旅部连(15)、中队(17)→中队部连(15)、营(16)→营部连(15)、师(21)→师部(15)。其余 HQ 子节点低一级：排→排部 14→13；连→连部 15→14。
   - **通用（非美军项目）梯队码以 milsymbol `echelonMobility` 为准**：旅行 18、团/群 17、营 16、连 15、排 14、班 12、组 11/13；**`19`/`20` 无效**。美军项目的 13 统包约定见 `us-bct.md`，不适用于其它阵营。
4. **特定节点红牌**：名字含「排部」的节点规模码应为 `13`（班级），若标成 `14` 即错（曾系统性误标，已修）。
5. **空壳/空 SIDC**：扫描 `subOrganizations` 为空且名字暗示应展开的节点（如「突击排」「迫击炮排」「维修排」等）；扫描空 `sidc` 或长度≠30。
6. **修饰符上下文**：`16xxxx`(后勤) 实体禁止用 `05`/`06` 机动修饰（会渲染成 CLR 清理）。

扫描脚本套路（`os.walk` 跳过 `backup`，对每个节点 `walk` 收集 `(path, name, sidc, echelon, parent_echelon)`，按上述规则计数/打印异常；改前先备份整目录，改完再跑一遍确认 0 异常）。本项目历史扫描：编制表 4346 节点 0 空 / 0 非法 SIDC / 0 残留；9 主树 + 编制表 共 ~7801 节点，备份链 `backup_biaobiao_*`。

---

## 二、本机校验器实际检查项（`_tools\sidc-check.py`）

```bash
python _tools\sidc-check.py <文件或目录>              # 递归扫所有 .json，自动跳过 backup 目录
python _tools\sidc-check.py tree.json --warn-empty    # 额外显示"可能空壳"类软警告
python _tools\sidc-check.py tree.json --json report.json   # 导出机器可读报告（逐文件节点数/红黄牌）
```

**红牌（错误，退出码 1）**：SIDC 长度≠30｜版本位(0-1)≠`13`｜entity `110000` 带修饰 `98`｜`16xxxx` 实体 + 机动修饰 `05`/`06`｜阶梯越级（子 echelon > 父 echelon）｜`commandLevels` 出现在子节点｜空 SIDC｜SIDC 非字符串｜JSON 解析失败。

**软警告（不影响退出码）**：保留位非 0｜注释过长（> 12 汉字 / > 20 字母，与 schema_rules.dart 一致）｜注释含指挥人员（指挥官/司令/师长/旅长/团长/营长/连长/排长/军长/参谋长/政委；`司令部：地名` 这种驻地写法已剔除，不算）｜修饰符未配对（机动 `04`/`05`/`06` 未配扇区 `01`）｜规模码与名字不符（按名字后缀 `师/旅/团/营/连/排/班/连部/排部/…` 对照允许的规模码）｜同名节点 SIDC 不一致｜根节点缺 `commandLevels`｜可能空壳（默认隐藏，加 `--warn-empty` 才显示）。

输出四行摘要「扫描文件数 / 节点总数 / 红牌 / 软警告」+ 逐条明细。

另有 **注释专用校验**（注释长度 + SIDC 合法性）：

```bash
python _qq_bridge\watcher\check_annotations.py --dir 编制档案\<国家>
```

---

## 三、修改脚本 helper 模板（Python）

节点格式统一为 `{options:{uniqueDesignation,sidc,...}, subOrganizations:[], ...}`（根节点多 `commandLevels`）。读取时兼容 `uniqueDesignation` 在 options 内；`subOrganizations` 可能在顶层或 options 内。改树脚本一律用此模板：

```python
import json, os
def nm(n): return n.get('uniqueDesignation') or n.get('options',{}).get('uniqueDesignation','')
def sub_container(n):
    if 'subOrganizations' in n: return n,'subOrganizations'
    if isinstance(n.get('options'),dict) and 'subOrganizations' in n['options']:
        return n['options'],'subOrganizations'
    n['subOrganizations']=[]; return n,'subOrganizations'
def subs(n):
    o,k=sub_container(n); return o[k]
def walk(n,p,out):
    out.append((p,nm(n),n))
    for s in subs(n): walk(s,nm(n),out)
def del_child(parent, pred):
    o,k=sub_container(parent); before=len(o[k])
    o[k]=[c for c in o[k] if not pred(c)]
    return before-len(o[k])
# 命名匹配要带空格："坦克连 B" / "机械化步兵连 B"，且注意原始数据可能是 A/B 字母或 1/2/3 数字
```

- 改前先 `cp` 备份到 `backup_<时间戳>/`，再动手。
- 递归 `os.walk(BASE)` 时跳过 `backup` 目录，幂等（已有不重复加）。
- 改完务必跑一个计数复核脚本（统计每个营的 坦克连/机步连/步枪连 数），确认无遗漏、无多余。
- **禁用按 SIDC 字符串全局替换**：同一个码常被多种单位共用（如 `121300` 同时被骑兵分队、侦察班、雷达班占用），必须按 `uniqueDesignation` 精确匹配。

---

## 四、写脚本时的省时间纪律

先把整棵树所有节点的 SIDC **全部想清楚再一次性写盘**；然后 `sidc-check.py` **只跑第 1 次**，有问题就**一次性全部改完再跑第 2 次**。**严禁**"改一个节点 → 跑一次检查"的循环。
出图同理：`node _tools\render_orbat.js <json> <basename>` 一条命令跑完（线上版，一次产出 `.png` + `.svg`），不要拆成多步手动跑。
