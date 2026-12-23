/// Realistic offline Beijing Unicom IPTV demo playlist + 7-day XMLTV guide
/// for instant UI preview, catchup testing, and onboarding without a LAN relay.
class BeijingUnicomDemoData {
  const BeijingUnicomDemoData._();

  static const String sampleM3u = r'''
#EXTM3U x-tvg-url="demo://beijing-unicom-epg.xml"
#EXTINF:-1 tvg-id="CCTV1" tvg-name="CCTV-1" group-title="央视" catchup="default" catchup-source="http://iptv.local:8080/rtsp/10.200.1.10/TVOD/88888890/224/3221225536/index.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}",CCTV-1 综合 HD
http://iptv.local:8080/rtp/239.3.1.1:8000?fcc=10.200.1.1:8027$组播超清
rtsp://10.200.1.10/PLTV/88888890/224/3221225536/index.smil$单播备用
#EXTINF:-1 tvg-id="CCTV2" tvg-name="CCTV-2" group-title="央视" catchup="default" catchup-source="http://iptv.local:8080/rtsp/10.200.1.10/TVOD/88888890/224/3221225537/index.smil?playseek={utc:YmdHMS}-{utcend:YmdHMS}",CCTV-2 财经 HD
http://iptv.local:8080/rtp/239.3.1.2:8000$组播高清
#EXTINF:-1 tvg-id="CCTV5" tvg-name="CCTV-5" group-title="央视" catchup="default" catchup-source="rtsp://10.200.1.10/TVOD/88888890/224/3221225540/index.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}",CCTV-5 体育 HD
rtp://239.3.1.5:8000?fcc=10.200.1.1:8027$组播高清
#EXTINF:-1 tvg-id="CCTV5+" tvg-name="CCTV-5+" group-title="央视" catchup="default" catchup-source="rtsp://10.200.1.10/TVOD/88888890/224/3221225541/index.smil",CCTV-5+ 体育赛事 HD
rtp://239.3.1.6:8000$组播高清
#EXTINF:-1 tvg-id="CCTV13" tvg-name="CCTV-13" group-title="央视" catchup="default" catchup-source="http://iptv.local:8080/rtsp/10.200.1.10/TVOD/88888890/224/3221225548/index.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}",CCTV-13 新闻 HD
http://iptv.local:8080/rtp/239.3.1.13:8000$组播高清
#EXTINF:-1 tvg-id="BTV1" tvg-name="北京卫视" group-title="北京台" catchup="default" catchup-source="http://iptv.local:8080/rtsp/10.200.1.10/TVOD/88888890/224/3221226001/index.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}",BRTV 北京卫视 4K
http://iptv.local:8080/rtp/239.3.2.1:8000?fcc=10.200.1.1:8027$4K超清
http://iptv.local:8080/rtp/239.3.2.11:8000$1080P高清
#EXTINF:-1 tvg-id="BTV2" tvg-name="BTV文艺" group-title="北京台" catchup="default" catchup-source="http://iptv.local:8080/rtsp/10.200.1.10/TVOD/88888890/224/3221226002/index.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}",BRTV 文艺 HD
http://iptv.local:8080/rtp/239.3.2.2:8000$组播高清
#EXTINF:-1 tvg-id="BTV4" tvg-name="BTV影视" group-title="北京台" catchup="default" catchup-source="http://iptv.local:8080/rtsp/10.200.1.10/TVOD/88888890/224/3221226004/index.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}",BRTV 影视 HD
http://iptv.local:8080/rtp/239.3.2.4:8000$组播高清
#EXTINF:-1 tvg-id="BTV6" tvg-name="BTV体育休闲" group-title="北京台" catchup="default" catchup-source="http://iptv.local:8080/rtsp/10.200.1.10/TVOD/88888890/224/3221226006/index.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}",BRTV 体育休闲 HD
http://iptv.local:8080/rtp/239.3.2.6:8000$组播高清
#EXTINF:-1 tvg-id="HUNAN" tvg-name="湖南卫视" group-title="卫视" catchup="default" catchup-source="http://iptv.local:8080/rtsp/10.200.1.10/TVOD/88888890/224/3221227001/index.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}",湖南卫视 HD
http://iptv.local:8080/rtp/239.3.3.1:8000$组播高清
#EXTINF:-1 tvg-id="ZHEJIANG" tvg-name="浙江卫视" group-title="卫视" catchup="default" catchup-source="http://iptv.local:8080/rtsp/10.200.1.10/TVOD/88888890/224/3221227002/index.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}",浙江卫视 HD
http://iptv.local:8080/rtp/239.3.3.2:8000$组播高清
#EXTINF:-1 tvg-id="JIANGSU" tvg-name="江苏卫视" group-title="卫视" catchup="default" catchup-source="http://iptv.local:8080/rtsp/10.200.1.10/TVOD/88888890/224/3221227003/index.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}",江苏卫视 HD
http://iptv.local:8080/rtp/239.3.3.3:8000$组播高清
''';

  static String generateSampleXmltv({DateTime? nowUtc}) {
    final nowBjt = (nowUtc ?? DateTime.now()).toUtc().add(const Duration(hours: 8));
    final todayBjt = DateTime.utc(nowBjt.year, nowBjt.month, nowBjt.day);

    final channelDefs = <(String id, String name, List<String> slots)>[
      ('CCTV1', 'CCTV-1 综合', ['朝闻天下', '生活圈', '今日说法', '新闻30分', '第一剧场', '新闻联播', '焦点访谈', '黄金剧场']),
      ('CCTV2', 'CCTV-2 财经', ['第一时间', '天下财经', '交易时间', '正点财经', '生财有道', '经济半小时', '经济信息联播', '对话']),
      ('CCTV5', 'CCTV-5 体育', ['体坛晨报', 'NBA 赛事集锦', '体育新闻', '天下足球', '体坛快讯', '体育世界', '冠军欧洲', '晚间赛事']),
      ('CCTV5+', 'CCTV5+ 体育赛事', ['清晨集锦', '冰球联赛', '羽毛球公开赛', '网球大师赛', '斯诺克精选', 'CBA 常规赛', '中超集锦', '深夜赛事']),
      ('CCTV13', 'CCTV-13 新闻', ['朝闻天下', '新闻直播间', '新闻30分', '共同关注', '东方时空', '新闻联播', '新闻1+1', '24小时']),
      ('BTV1', '北京卫视', ['北京您早', '养生堂', '暖暖的味道', '特别关注', '北京新闻', '档案', '跨界歌王', '北京卫视晚间剧场']),
      ('BTV2', 'BTV文艺', ['每日文娱播报', '光影新播报', '喜剧幽默汇', '欢乐二打一', '文艺精品', '星夜故事', '经典相声', '午夜剧场']),
      ('BTV4', 'BTV影视', ['清晨剧场', '经典回放', '午间大剧', '影视风云', '黄金剧场一', '黄金剧场二', '精品电影', '深夜影院']),
      ('BTV6', 'BTV体育休闲', ['体坛早间', '健身时间', '棋牌时间', '欢乐二打一', '京城体育', '天天体育', '篮球公园', '赛车频道']),
      ('HUNAN', '湖南卫视', ['早安剧场', '午间精选', '新闻大求真', '青春剧场', '湖南新闻联播', '金鹰独播剧场', '你好星期六', '晚间纪录片']),
      ('ZHEJIANG', '浙江卫视', ['早间资讯', '蓝莓剧场', '今日评说', '奔跑吧精选', '浙江新闻联播', '中国蓝剧场', '天赐的声音', '深夜综艺']),
      ('JIANGSU', '江苏卫视', ['早安江苏', '情感剧场', '万家灯火', '幸福剧场', '江苏新时空', '非诚勿扰', '最强大脑', '深夜剧场']),
    ];

    String fmtBjt(DateTime dt) {
      String p2(int v) => v.toString().padLeft(2, '0');
      return '${dt.year.toString().padLeft(4, '0')}${p2(dt.month)}${p2(dt.day)}${p2(dt.hour)}${p2(dt.minute)}${p2(dt.second)} +0800';
    }

    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<tv generator-info-name="LanTV Demo">');

    for (final def in channelDefs) {
      buf
        ..writeln('  <channel id="${def.$1}">')
        ..writeln('    <display-name>${def.$2}</display-name>')
        ..writeln('  </channel>');
    }

    // 7 days history (-6 .. today) + 1 day ahead
    for (final def in channelDefs) {
      for (var dayOffset = -6; dayOffset <= 1; dayOffset++) {
        final dayStart = todayBjt.add(Duration(days: dayOffset));
        for (var slotIdx = 0; slotIdx < def.$3.length; slotIdx++) {
          final start = dayStart.add(Duration(hours: slotIdx * 3));
          final end = start.add(const Duration(hours: 3));
          final title = def.$3[slotIdx];
          buf
            ..writeln(
              '  <programme start="${fmtBjt(start)}" stop="${fmtBjt(end)}" channel="${def.$1}">',
            )
            ..writeln('    <title>$title</title>')
            ..writeln('    <desc>北京联通演示节目单 · ${def.$2} · 支持 7 天时移回看模拟</desc>')
            ..writeln('  </programme>');
        }
      }
    }

    buf.writeln('</tv>');
    return buf.toString();
  }
}
