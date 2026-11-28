import 'package:bechi_player_prototype/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'TV distingue Master chef de MasterChef Brasil 24H mesmo com tags genéricas',
    () {
      const tags = {7: 'Variedades'};
      expect(
        classifyChannel([
          {
            'id': 'masterchef',
            'name': 'Master chef',
            'categories': [7],
          },
        ], tags),
        'Variedades e lifestyle',
      );
      expect(
        classifyChannel([
          {
            'id': 'superflix-24h-master-cheff-brasil',
            'name': '24H - MasterChef Brasil',
            'categories': [7],
          },
        ], tags),
        'Maratonas 24h',
      );
    },
  );
  test(
    'alternativas de SporTV 2 pertencem ao sinal 2 dentro da família SporTV',
    () {
      final alt = {
        'id': 'rede-canais-alt',
        'variant_of': 'rede-canais-sportv02',
      };
      expect(channelKey(alt), 'sportv2');
      expect(channelFamily(alt), 'SporTV');
      expect(channelKey({'id': 'superflix-sportv1'}), 'sportv');
    },
  );
}
