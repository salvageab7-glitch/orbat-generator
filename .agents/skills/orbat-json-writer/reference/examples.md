# reference · 完整 JSON 示例

> **何时读**：第一次写这个格式、忘了字段怎么排、或需要一个可照抄的骨架时。
> 骨架规则与字段说明见 SKILL.md「JSON 骨架」一节；本文件是**完整可运行示例 + 逐项验证要点**。

---

## 示例 A：迫击炮连（连级，含展开）

```json
{
  "options": {
    "additionalInformation": "自行迫击炮连",
    "uniqueDesignation": "SFL-Granatwerferbatterie",
    "sidc": "130310001513080000000000000000",
    "range": ""
  },
  "subOrganizations": [
    {
      "options": {
        "additionalInformation": "连指挥部",
        "uniqueDesignation": "Batteriestab",
        "sidc": "130310001311000000000000000000",
        "range": ""
      },
      "subOrganizations": []
    },
    {
      "options": {
        "additionalInformation": "火力排",
        "uniqueDesignation": "Feuerzug I",
        "sidc": "130310001413080000000000000000",
        "range": ""
      },
      "subOrganizations": [
        {
          "options": {
            "additionalInformation": "炮兵班（MT-LB×2，2B11×2）",
            "uniqueDesignation": "Bedienung 01/03",
            "sidc": "130310001213080000000000000000",
            "range": ""
          },
          "subOrganizations": []
        }
      ]
    },
    {
      "options": {
        "additionalInformation": "火力排",
        "uniqueDesignation": "Feuerzug II",
        "sidc": "130310001413080000000000000000",
        "range": ""
      },
      "subOrganizations": []
    }
  ],
  "commandLevels": "3"
}
```

**验证要点**：连=`15`、排=`14`、班=`12`、指挥组=`13` ✓；主实体 `130800`(迫击炮) ✓；修饰位（类型/机动/扇区）全 `00` ✓（2026-11-19 起禁用小标志，载具细节写进名称）✓；所有 SIDC 30 位 ✓。

---

## 示例 B：旅级（仅列下属，不展开）

```json
{
  "options": {
    "additionalInformation": "第16装甲掷弹兵旅",
    "uniqueDesignation": "Panzergrenadierbrigade 16",
    "sidc": "130310001712110200000000000000",
    "range": ""
  },
  "subOrganizations": [
    {
      "options": {
        "additionalInformation": "参谋部及参谋连",
        "uniqueDesignation": "Stab und Stabskompanie",
        "sidc": "130310001511000000000000000000",
        "range": ""
      },
      "subOrganizations": []
    },
    {
      "options": {
        "additionalInformation": "装甲掷弹兵营",
        "uniqueDesignation": "Panzergrenadierbataillon 162",
        "sidc": "130310001612110200000000000000",
        "range": ""
      },
      "subOrganizations": []
    },
    {
      "options": {
        "additionalInformation": "装甲营",
        "uniqueDesignation": "Panzerbataillon 164",
        "sidc": "130310001612050000000000000000",
        "range": ""
      },
      "subOrganizations": []
    },
    {
      "options": {
        "additionalInformation": "装甲炮兵营（M109G）",
        "uniqueDesignation": "Panzerartilleriebataillon 165",
        "sidc": "130310001613030100000000000000",
        "range": ""
      },
      "subOrganizations": []
    },
    {
      "options": {
        "additionalInformation": "装甲工兵连",
        "uniqueDesignation": "Panzerpionierkompanie 160",
        "sidc": "130310001514070000000000000000",
        "range": ""
      },
      "subOrganizations": []
    },
    {
      "options": {
        "additionalInformation": "补给连",
        "uniqueDesignation": "Nachschubkompanie 160",
        "sidc": "130310001516360000000000000000",
        "range": ""
      },
      "subOrganizations": []
    }
  ],
  "commandLevels": "3"
}
```

**验证要点**：旅规模位 `17`（团/群级，非 `18`）→ 西德编制实际等级；营=`16` ✓、连=`15` ✓；装甲机械化营 `121102` 机动/扇区修饰全 `00`（履带属性已含在实体码里，不叠 `0401`）；装甲营 `120500` 无修饰；自行炮兵营 `130301`（履带自行炮，机动位 00）；后勤连无修饰符 ✓。（主实体码按 2026-11-19 站点语义，装甲机械化用 `121102`、自行炮用 `130301`）

---

## 示例 C：7 键归一化后的最小节点

喂给渲染器 / 交付前的每个节点，`options` 只保留这 7 个键：

```json
{
  "options": {
    "additionalInformation": "",
    "dashed": false,
    "outline": false,
    "plain-text-mode": false,
    "showMapLabels": true,
    "sidc": "130310001512110200000000000000",
    "uniqueDesignation": "某装甲机械化步兵连"
  },
  "subOrganizations": []
}
```

出现第 8 个杂键（`range`、`manning_2017`、`type`、`higherFormation` 等）渲染器会崩。
