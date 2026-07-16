/// 墨占求签：以用户笔迹为种子的确定性起卦算法（纯 Dart，core 层）。
///
/// 「算法」即墨占：把这一页笔迹的特征（笔画数、各笔画点数、起讫点、
/// 墨迹总长）与求签当日做 FNV-1a 哈希，映射到 24 支签文之一。
/// 同一页字迹、同一天求签必得同一支——「一事不二占」的仪式感；
/// 不同的字迹、不同的日子，签随墨转。
///
/// 签文为墨灵原创（纸墨/灯烛/时节意象），等第五档：
/// 上上 2、上吉 5、中吉 7、中平 8、下下 2，共 24 支。
/// 解语一律温和克制：低签亦是陪伴，不作恐吓断言。
library;

import 'package:moling_app/core/models/stroke.dart';

/// 一支签。
class Fortune {
  /// 创建签文。
  const Fortune({
    required this.number,
    required this.grade,
    required this.poem,
    required this.interpretation,
  });

  /// 签号（1-based）。
  final int number;

  /// 等第（上上 / 上吉 / 中吉 / 中平 / 下下）。
  final String grade;

  /// 签诗（两行七言）。
  final List<String> poem;

  /// 解语（一句白话）。
  final String interpretation;
}

/// 墨占签筒。
class FortuneSticks {
  const FortuneSticks._();

  /// 全部 24 支签（编号即下标 + 1）。
  static const List<Fortune> all = [
    Fortune(
      number: 1,
      grade: '上上',
      poem: ['新墨初研月正圆，', '纸上心事化云烟。'],
      interpretation: '所问之事水到渠成，落笔即是应许。',
    ),
    Fortune(
      number: 2,
      grade: '上吉',
      poem: ['灯下徐行笔有神，', '一页写尽十年春。'],
      interpretation: '耕耘将见回响，宜趁热打铁。',
    ),
    Fortune(
      number: 3,
      grade: '中吉',
      poem: ['风过书窗字未干，', '且听檐雨落更阑。'],
      interpretation: '稍安勿躁，墨干之时自有分晓。',
    ),
    Fortune(
      number: 4,
      grade: '中平',
      poem: ['纸有折痕墨有痕，', '旧事重提莫较真。'],
      interpretation: '得失参半，放下执念则顺。',
    ),
    Fortune(
      number: 5,
      grade: '下下',
      poem: ['浓云蔽月笔锋迟，', '写到中途且停时。'],
      interpretation: '时机未至，先合上这一页，改日再看。',
    ),
    Fortune(
      number: 6,
      grade: '上吉',
      poem: ['晨露研墨字生香，', '故人千里寄新霜。'],
      interpretation: '贵人将至，音讯已在路上。',
    ),
    Fortune(
      number: 7,
      grade: '中平',
      poem: ['半页留白半页书，', '人间事大半模糊。'],
      interpretation: '不必事事求解，留白亦是答案。',
    ),
    Fortune(
      number: 8,
      grade: '中吉',
      poem: ['笔洗春水砚沉星，', '小事从容大事轻。'],
      interpretation: '以平常心处之，吉。',
    ),
    Fortune(
      number: 9,
      grade: '中平',
      poem: ['墨浓易滞笔急偏，', '缓写三行心自安。'],
      interpretation: '慢即是快，欲速则不达。',
    ),
    Fortune(
      number: 10,
      grade: '上上',
      poem: ['纸鸢乘风上青天，', '一线在手不在天。'],
      interpretation: '大吉。主动权在你手中，放手去做。',
    ),
    Fortune(
      number: 11,
      grade: '中吉',
      poem: ['夜雨敲窗字更清，', '孤灯不负写书人。'],
      interpretation: '坚持有果，静候佳音。',
    ),
    Fortune(
      number: 12,
      grade: '中平',
      poem: ['旧页翻来字迹淡，', '新页未写手先暖。'],
      interpretation: '过去勿恋，新篇可期。',
    ),
    Fortune(
      number: 13,
      grade: '下下',
      poem: ['笔落纸破墨成灾，', '此事眼下莫强来。'],
      interpretation: '暂避锋芒，歇一歇，改日再问。',
    ),
    Fortune(
      number: 14,
      grade: '上吉',
      poem: ['砚池一夜结春冰，', '化开便是好年成。'],
      interpretation: '困顿将解，静待冰融。',
    ),
    Fortune(
      number: 15,
      grade: '中吉',
      poem: ['字有欹斜意却真，', '人无十全事八分。'],
      interpretation: '八分即圆满，不必苛求。',
    ),
    Fortune(
      number: 16,
      grade: '中平',
      poem: ['墨分五色看不清，', '退后一步字自明。'],
      interpretation: '当局者迷，换个角度再看。',
    ),
    Fortune(
      number: 17,
      grade: '上吉',
      poem: ['新笔开锋第一行，', '少年心气纸也香。'],
      interpretation: '新的开始有吉兆，宜启程。',
    ),
    Fortune(
      number: 18,
      grade: '中平',
      poem: ['写罢掷笔问苍茫，', '苍茫不语纸微黄。'],
      interpretation: '答案未显，其实本心已知。',
    ),
    Fortune(
      number: 19,
      grade: '中吉',
      poem: ['蝇头小楷日日功，', '滴水穿石志自雄。'],
      interpretation: '积小成大，守之则吉。',
    ),
    Fortune(
      number: 20,
      grade: '中平',
      poem: ['纸上得来终觉浅，', '此事还需亲眼看。'],
      interpretation: '耳听为虚，宜亲往验证。',
    ),
    Fortune(
      number: 21,
      grade: '中吉',
      poem: ['灯花昨夜结双蕊，', '今日提笔字带喜。'],
      interpretation: '小喜将近，留意身边。',
    ),
    Fortune(
      number: 22,
      grade: '中平',
      poem: ['笔有千斤提不动，', '原是心事压其中。'],
      interpretation: '先解心结，事自轻松。',
    ),
    Fortune(
      number: 23,
      grade: '上吉',
      poem: ['雁背驮霜过南楼，', '笔下功夫水上舟。'],
      interpretation: '所盼之事循序而至，行稳致远。',
    ),
    Fortune(
      number: 24,
      grade: '中吉',
      poem: ['短笺写得平安字，', '灯下读来暖三分。'],
      interpretation: '平安是福，所问无碍。',
    ),
  ];

  /// FNV-1a 偏移基（裁剪到 53 位内，仅移动端使用亦保持 lint 干净）。
  static const int _fnvOffset = 0x1cbf29ce484222;
  static const int _fnvPrime = 0x100000001b3;

  /// 起卦：以笔迹特征 + 求签日期为种子，确定性映射到一支签。
  ///
  /// 同一页笔迹在同一天必得同一支（一事不二占）；空白页也可起卦
  /// （只用日期种子——「无字之问」）。
  static Fortune pick({
    required List<Stroke> strokes,
    required DateTime date,
  }) {
    var h = _fnvOffset;
    int mix(int acc, int v) {
      final x = acc ^ (v & 0xffffffff);
      return (x * _fnvPrime) & 0x7fffffffffff;
    }

    h = mix(h, strokes.length);
    var totalLen10 = 0;
    for (final s in strokes) {
      h = mix(h, s.points.length);
      if (s.points.isEmpty) continue;
      final a = s.points.first;
      final b = s.points.last;
      h = mix(h, (a.x * 10).round());
      h = mix(h, (a.y * 10).round());
      h = mix(h, (b.x * 10).round());
      h = mix(h, (b.y * 10).round());
      for (var i = 0; i < s.points.length - 1; i++) {
        final dx = s.points[i + 1].x - s.points[i].x;
        final dy = s.points[i + 1].y - s.points[i].y;
        totalLen10 += ((dx.abs() + dy.abs()) * 10).round();
      }
    }
    h = mix(h, totalLen10);
    h = mix(h, date.year * 10000 + date.month * 100 + date.day);

    // 高位折叠进低位再取模：FNV 低位在近似输入下熵不足，
    // 直接取模会让相邻笔迹集中命中少数几支签。
    final folded = h ^ (h >> 17) ^ (h >> 31);
    return all[folded % all.length];
  }
}
