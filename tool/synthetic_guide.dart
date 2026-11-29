import 'dart:convert';
import '../lib/core/models.dart';

({List<Channel> channels, List<int> xml, DateTime now}) syntheticGuide({
  int channels = 10000,
  int slots = 10,
}) {
  final now = DateTime.utc(2026, 11, 28);
  final xml = StringBuffer('<tv>');
  final catalog = <Channel>[];
  for (var i = 0; i < channels; i++) {
    xml.write(
      '<channel id="s$i"><display-name>Synthetic $i</display-name></channel>',
    );
    catalog.add(
      Channel(
        id: 'bench:$i',
        name: 'Synthetic $i',
        category: 'Category${i % 10}',
        streamId: '$i',
        epgId: 's$i',
      ),
    );
  }
  String timestamp(DateTime value) =>
      '${value.year}${value.month.toString().padLeft(2, '0')}${value.day.toString().padLeft(2, '0')}${value.hour.toString().padLeft(2, '0')}0000 +0000';
  for (var i = 0; i < channels; i++) {
    for (var slot = 0; slot < slots; slot++) {
      xml.write(
        '<programme channel="s$i" start="${timestamp(now.add(Duration(hours: slot)))}" stop="${timestamp(now.add(Duration(hours: slot + 1)))}"><title>Slot $slot</title></programme>',
      );
    }
  }
  xml.write('</tv>');
  return (channels: catalog, xml: utf8.encode(xml.toString()), now: now);
}
