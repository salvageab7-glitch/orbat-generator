/// 结构图节点图标的本地素材映射（Battle Order 公开军标）。
///
/// 用途：仅用于**结构树图**的节点图标，让节点一眼看出兵种；
/// 最终出图（PNG）仍由线上 spatialillusions（milsymbol）渲染，二者风格不同。
///
/// 素材来源：https://www.battleorder.org/post/bosymbols
/// 授权：页面声明 “You are free to use or modify these symbols in any way.
/// You do not have to ask for permission.”（可自由使用与修改，无需申请）。
/// 部分符号源自 Leo Niehorster / Fire Meme Alpha，署名见 `docs/credits.md`。
///
/// 文件为 4 倍栅格化 PNG（432×295，原始 81×56），放在 `assets/sidc_bo/`。
/// 键为 30 位 SIDC 的**主实体码**（[10-15]，见 `sidc.dart` 分段说明）。
library;

/// 主实体码 -> 资源路径。缺失时调用方回退到通用图标。
const Map<String, String> kBattleOrderSymbolAssets = <String, String>{
  // —— 指挥 / 通信 ——
  '110000': 'assets/sidc_bo/110000.png', // Command and Control / HQ
  '111000': 'assets/sidc_bo/111000.png', // Signal

  // —— 步兵 / 特战 ——
  '121100': 'assets/sidc_bo/121100.png', // Infantry
  '121102': 'assets/sidc_bo/121102.png', // Mechanized Infantry
  '121105': 'assets/sidc_bo/121105.png', // Infantry Fighting Vehicle
  '121500': 'assets/sidc_bo/121500.png', // Sniper
  '121600': 'assets/sidc_bo/121600.png', // Surveillance
  '121700': 'assets/sidc_bo/121700.png', // Special Operations Force
  '121900': 'assets/sidc_bo/121900.png', // UAS / Unmanned Aircraft

  // —— 装甲 / 侦察 ——
  '120400': 'assets/sidc_bo/120400.png', // Antitank / Antiarmor
  '120500': 'assets/sidc_bo/120500.png', // Armor / Mechanized
  '120501': 'assets/sidc_bo/120501.png', // Recon / Cavalry / Scout
  '121200': 'assets/sidc_bo/121200.png', // Observer / Artillery Observation

  // —— 火力 / 防空 ——
  '130100': 'assets/sidc_bo/130100.png', // Air Defense
  '130101': 'assets/sidc_bo/130101.png', // Gun Air Defense
  '130102': 'assets/sidc_bo/130102.png', // Missile Air Defense
  '130300': 'assets/sidc_bo/130300.png', // Field Artillery
  '130301': 'assets/sidc_bo/130301.png', // Self-Propelled Artillery
  '130700': 'assets/sidc_bo/130700.png', // Missile (surface-to-surface)
  '130800': 'assets/sidc_bo/130800.png', // Mortar
  '130900': 'assets/sidc_bo/130900.png', // Artillery Survey

  // —— 航空 ——
  '120600': 'assets/sidc_bo/120600.png', // Army Aviation (rotary wing)
  '120601': 'assets/sidc_bo/120601.png', // Recon Helicopter
  '120700': 'assets/sidc_bo/120700.png', // Composite Aviation
  '120800': 'assets/sidc_bo/120800.png', // Fixed-Wing
  '120801': 'assets/sidc_bo/120801.png', // Recon Airplane

  // —— 工兵 / 防护 ——
  '140100': 'assets/sidc_bo/140100.png', // CBRN
  '140600': 'assets/sidc_bo/140600.png', // Drilling
  '140700': 'assets/sidc_bo/140700.png', // Engineer
  '140701': 'assets/sidc_bo/140701.png', // Armored Engineer
  '140702': 'assets/sidc_bo/140702.png', // Motorized Engineer
  '140800': 'assets/sidc_bo/140800.png', // EOD
  '140900': 'assets/sidc_bo/140900.png', // Construction
  '141100': 'assets/sidc_bo/141100.png', // Geospatial / Topographic
  '141200': 'assets/sidc_bo/141200.png', // Military Police

  // —— 信息 / 电子战 ——
  '110400': 'assets/sidc_bo/110400.png', // Information Operations / Cyber
  '150500': 'assets/sidc_bo/150500.png', // Electromagnetic Warfare
  '162800': 'assets/sidc_bo/162800.png', // Public Affairs
  '110600': 'assets/sidc_bo/110600.png', // Psychological Operations

  // —— 情报 ——
  '151000': 'assets/sidc_bo/151000.png', // Military Intelligence

  // —— 院校 / 警戒 ——
  '151500': 'assets/sidc_bo/151500.png', // School
  '141000': 'assets/sidc_bo/141000.png', // Firefighting
  '141700': 'assets/sidc_bo/141700.png', // Rear Area / Protection
  '140500': 'assets/sidc_bo/140500.png', // Dog

  // —— 保障 / 卫勤 ——
  '160200': 'assets/sidc_bo/160200.png', // All Classes of Supply
  '160500': 'assets/sidc_bo/160500.png', // Band / Music
  '161100': 'assets/sidc_bo/161100.png', // Maintenance
  '161300': 'assets/sidc_bo/161300.png', // Medical
  '161400': 'assets/sidc_bo/161400.png', // Medical Treatment Facility
  '162500': 'assets/sidc_bo/162500.png', // POL
  '163100': 'assets/sidc_bo/163100.png', // Religious Support

  // —— 运输 / 补给 ——
  '163600': 'assets/sidc_bo/163600.png', // Transportation
  '162300': 'assets/sidc_bo/162300.png', // Ordnance
  '162900': 'assets/sidc_bo/162900.png', // Quartermaster
  '164800': 'assets/sidc_bo/164800.png', // Water Purification
  '165200': 'assets/sidc_bo/165200.png', // Support
  '160700': 'assets/sidc_bo/160700.png', // Finance

  // —— 别名：近义码共用同一枚图标 ——
  '121000': 'assets/sidc_bo/121100.png', // Combined Arms（综合兵种；暂用步兵图标）
  '121104': 'assets/sidc_bo/121100.png', // Motorized / 海军步兵（暂用步兵图标）
  '121300': 'assets/sidc_bo/120501.png', // Reconnaissance / Cavalry / Scout
  '121301': 'assets/sidc_bo/120501.png', // Reconnaissance and Surveillance
  '121800': 'assets/sidc_bo/121700.png', // Special Operations Forces (SOF)
  '160000': 'assets/sidc_bo/160200.png', // Sustainment（泛）
  '110200': 'assets/sidc_bo/120600.png', // Rotary Wing（空中符号集）
  '110300': 'assets/sidc_bo/121900.png', // UAS / UAV（空中符号集）
};

/// 图标选择器的两级分类。结构与 `kBattleOrderSymbolAssets` 保持一致；
/// 新增素材时两处一起改。
const List<({String name, List<(String, String)> items})> kSymbolCategories =
    <({String name, List<(String, String)> items})>[
  (
    name: '指挥 / 通信',
    items: <(String, String)>[
      ('110000', '指挥 / 司令部'),
      ('111000', '通信'),
    ],
  ),
  (
    name: '步兵 / 特战',
    items: <(String, String)>[
      ('121100', '步兵'),
      ('121102', '机械化步兵'),
      ('121105', '步兵战车'),
      ('121500', '狙击手'),
      ('121600', '侦察监视'),
      ('121700', '特种部队'),
      ('121900', '无人机'),
    ],
  ),
  (
    name: '装甲 / 侦察',
    items: <(String, String)>[
      ('120400', '反坦克'),
      ('120500', '装甲 / 机械化'),
      ('120501', '侦察 / 骑兵'),
      ('121200', '观察员'),
    ],
  ),
  (
    name: '火力 / 防空',
    items: <(String, String)>[
      ('130100', '防空'),
      ('130101', '高射炮'),
      ('130102', '防空导弹'),
      ('130300', '野战炮兵'),
      ('130301', '自行炮兵'),
      ('130700', '导弹'),
      ('130800', '迫击炮'),
      ('130900', '炮兵测绘'),
    ],
  ),
  (
    name: '航空',
    items: <(String, String)>[
      ('120600', '陆军航空'),
      ('120601', '侦察直升机'),
      ('120700', '混编航空'),
      ('120800', '固定翼'),
      ('120801', '侦察机'),
    ],
  ),
  (
    name: '工兵 / 防护',
    items: <(String, String)>[
      ('140100', '防化'),
      ('140600', '钻井'),
      ('140700', '工兵'),
      ('140701', '装甲工兵'),
      ('140702', '摩托化工兵'),
      ('140800', '排爆'),
      ('140900', '建筑'),
      ('141100', '测绘 / 地理'),
      ('141200', '宪兵'),
    ],
  ),
  (
    name: '信息 / 电子战',
    items: <(String, String)>[
      ('110400', '信息作战'),
      ('150500', '电子战'),
      ('162800', '公共事务'),
      ('110600', '心理战'),
    ],
  ),
  (
    name: '情报',
    items: <(String, String)>[
      ('151000', '军事情报'),
    ],
  ),
  (
    name: '院校 / 警戒',
    items: <(String, String)>[
      ('151500', '院校 / 训练'),
      ('141000', '消防'),
      ('141700', '警戒 / 后方'),
      ('140500', '军犬'),
    ],
  ),
  (
    name: '保障 / 卫勤',
    items: <(String, String)>[
      ('160200', '补给'),
      ('160500', '军乐队'),
      ('161100', '维修'),
      ('161300', '医疗'),
      ('161400', '医院'),
      ('162500', '油料'),
      ('163100', '宗教'),
    ],
  ),
  (
    name: '运输 / 补给',
    items: <(String, String)>[
      ('163600', '运输'),
      ('162300', '军械'),
      ('162900', '军需'),
      ('164800', '净水'),
      ('165200', '支援'),
      ('160700', '财务'),
    ],
  ),
];

/// 取某个主实体码的素材路径（含别名）；无素材返回 null。
String? symbolAssetForEntity(String entity) => kBattleOrderSymbolAssets[entity];

/// 取某个 30 位 SIDC 的节点图标资源；无对应素材时返回 null。
String? sidcSymbolAsset(String sidc) {
  if (sidc.length != 30) return null;
  return kBattleOrderSymbolAssets[sidc.substring(10, 16)];
}
