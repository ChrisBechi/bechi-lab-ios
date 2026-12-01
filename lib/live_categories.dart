part of 'catalog.dart';

// Category order, family aliases and classification precedence follow the TV catalog.
const liveSections = [
  "Esportes",
  "TV aberta",
  "Filmes e séries",
  "Infantil e desenhos",
  "Notícias",
  "Documentários e cultura",
  "Novelas",
  "Variedades e lifestyle",
  "Música",
  "Maratonas 24h",
  "Reality shows",
  "Religiosos",
  "Internacionais",
  "Adultos",
  "Outros canais",
];

// Keep the provider and its published variant visible when several options
// belong to the same channel. The selected id is never substituted.
String channelSourceLabel(Item channel) {
  final name = '${channel['name'] ?? ''}'.trim();
  final provider = '${channel['source_label'] ?? ''}'.trim();
  if (provider.isEmpty) return name;
  if (name.isEmpty || name == provider) return provider;
  return '$name — $provider';
}

String channelKey(Item c) {
  var id = (c['guide_id'] ?? c['variant_of'] ?? c['id'])
      .toString()
      .replaceFirst(RegExp(r'^(rede-canais-|superflix-)'), '')
      .toLowerCase();
  id = id.replaceFirstMapped(
    RegExp(
      r'^((?:disneyplus|max|paramountplus|appletv|amazonprimevideo|primevideo|sportynet|espn|sportv|premiere|caze(?:tv)?|afazenda|hbo))0+(\d+)$',
    ),
    (m) => '${m[1]}${m[2]}',
  );
  const aliases = {
    "tvcultura": "cultura",
    "tvaparecida": "aparecida",
    "canaloff": "off",
    "cazetv": "caze1",
    "cazetv2": "caze2",
    "cazetv3": "caze3",
    "premiereclubes": "premiere",
    "premiere1": "premiere",
    "sportv1": "sportv",
    "espn1": "espn",
    "hbo1": "hbo",
    "discoverytheater": "discoverytheather",
    "globoplaynovelas": "globonovelas",
    "amazonprimevideo": "primevideo",
    "amazonprimevideo02": "primevideo2",
    "amazonprimevideo03": "primevideo3",
    "amazonprimevideo04": "primevideo4",
    "disneyplus": "disneyplus1",
    "disneyplus02": "disneyplus2",
    "disneyplus03": "disneyplus3",
    "paramountplus": "paramountplus1",
    "paramountplus02": "paramountplus2",
    "appletv1": "appletv",
    "max": "max1",
    "amazonprimevideo1": "primevideo",
    "primevideo1": "primevideo",
    "afazenda1": "afazenda",
  };
  return aliases[id] ?? id;
}

String normalizeLive(String v) {
  var text = v.toLowerCase();
  for (final e in {
    '[áàãâä]': 'a',
    '[éèêë]': 'e',
    '[íìîï]': 'i',
    '[óòôõö]': 'o',
    '[úùûü]': 'u',
    'ç': 'c',
    'ñ': 'n',
  }.entries) {
    text = text.replaceAll(RegExp(e.key), e.value);
  }
  return text.replaceAll(RegExp('[^a-z0-9]'), '');
}

final liveFamilies = <RegExp, String>{
  RegExp(r'^afazenda\d*$'): 'A Fazenda',
  RegExp(r'^premiere(?:\d+|clubes)?$'): 'Premiere',
  RegExp(r'^sportv\d*$'): 'SporTV',
  RegExp(r'^espn\d*$'): 'ESPN',
  RegExp(r'^(?:cazetv|caze)\d*$'): 'CazéTV',
  RegExp(r'^(?:amazonprimevideo|primevideo)\d*$'): 'Amazon Prime',
  RegExp(r'^appletv\d*$'): 'Apple TV',
  RegExp(r'^disneyplus\d*$'): 'Disney+',
  RegExp(r'^max\d*$'): 'Max',
  RegExp(r'^paramountplus\d*$'): 'Paramount+',
  RegExp(r'^sportynet\d*$'): 'SportyNet',
  RegExp(r'^hbo\d*$'): 'HBO',
};
String? channelFamily(Item c) {
  final id = channelKey(c);
  for (final family in liveFamilies.entries) {
    if (family.key.hasMatch(id)) return family.value;
  }
  return null;
}

String classifyChannel(List<Item> group, Map<dynamic, dynamic> categories) {
  final names = [
    for (final c in group) ...[
      normalizeLive(channelKey(c)),
      normalizeLive(c['name'] ?? ''),
    ],
  ];
  final tags = {
    for (final c in group)
      for (final id in c['categories'] as List? ?? [])
        if (id != 0 && categories[id] != null) normalizeLive(categories[id]),
  };
  bool name(String pattern) => names.any(RegExp(pattern).hasMatch);
  bool tag(List<String> choices) => choices.any(tags.contains);
  if (tag(['adulto', 'adultos']) ||
      name(
        r'(?:xxx|playboy|sexyhot|sexpriv|sextreme|penthouse|jennylive|dreamsex)|^venus$',
      )) {
    return 'Adultos';
  }
  if (name(r'^24h|^24horas') || tag(['24horas', 'maratonas'])) {
    return 'Maratonas 24h';
  }
  if (name(
        r'^(?:afazenda\d*|afazenda18\d*|bbb\d*|bigbrotherbrasil\d*|cam\d+|camera\d+.*|universalreality)$',
      ) ||
      tag(['reality', 'realitys', 'realityshows']) ||
      tags.any((t) => t.startsWith('afazenda'))) {
    return 'Reality shows';
  }
  if (group.any(
        (c) => RegExp(
          r'^PT\s*[-–]|\((?:ES|EN|PT)\)\s*$',
          caseSensitive: false,
        ).hasMatch(c['name']),
      ) ||
      tag(['portugal', 'internacionais', 'miamitv'])) {
    return 'Internacionais';
  }
  if (name(
    r'^(?:bandnews|globonews|jovempannews|recordnews|sbtnews|bloomberg|canaluol|cnn.*)$',
  )) {
    return 'Notícias';
  }
  if (name(r'^(?:globoplaynovelas|globonovelas|tntnovelas|viva|canalviva)$')) {
    return 'Novelas';
  }
  if (name(
    r'^(?:aparecida|tvaparecida|cancaonova|redegospel|redevida|redeseculo21|redesuper|novotempo|tvnovotempo|tvmaanaim|tvevangelizar|tvpaieterno|paieterno)$',
  )) {
    return 'Religiosos';
  }
  if (name(r'^(?:mtv.*|bis|musicbox|culturafm|tracebrasil|tracemusic.*)$')) {
    return 'Música';
  }
  if (name(
    r'^(?:bandsports|sportv\d*|sportynet.*|espn\d*|premiere.*|caze.*|combate|ufcfightpass|xsports|dazn|nsports|nossofutebol.*|canalgoat|getv|off|canaloff|fueltv|redbulltv|woohoo|primevideo\d*|amazonprimevideo\d*|appletv\d*|disneyplus\d*|max\d*|paramountplus\d*)$',
  )) {
    return 'Esportes';
  }
  if (name(
    r'^(?:cartoonnetwork|cartoonito|discoverykids|dreamworks|gloob.*|nick.*|tooncast|tvratimb[uú]m|tvratimbum|disneychannel.*|dumdum|gospelcartoon|loading|anime.*|geekdot|playtv|retrocartoon|sbtkids|toongoggles|tvkidmais)$',
  )) {
    return 'Infantil e desenhos';
  }
  if (name(
    r'^(?:gnt|hgtv|tlc|foodnetwork|canale|fashiontv|masterchef.*|multishow|discoveryhh|discoveryhomehealth.*|agro.*|canalrural|canaldoboi|terraviva|modoviagem|travel.*)$',
  )) {
    return 'Variedades e lifestyle';
  }
  if (name(
    r'^(?:animalplanet|discovery.*|history\d*|arte1|curta|filmart.*|sesctv|spacetoday)$',
  )) {
    return 'Documentários e cultura';
  }
  if (name(
    r'^(?:ae|amc.*|axn|adultswim|cinemax|hbo.*|megapix|sony.*|space|starchannel|studiouniversal|tcm|tnt.*|telecine.*|universal.*|usa|warner.*|fx|comedycentral|canalbrasil|moviesphere|mytimemovienetwork|primebox|runtime|tvclassicos|spark.*)$',
  )) {
    return 'Filmes e séries';
  }
  if (name(
    r'^(?:globo[a-z]{0,14}|record[a-z]{0,14}|sbt[a-z]{0,14}|band[a-z]{0,14}|cultura|tvcultura|culturabrasil|redetv|redeminas|redebrasil|tvbrasil|gazeta|amazon[s]?at|canalgov|tvcamara|tvsenado|tvjustica|tvescola|tvalego|tvalmg)$',
  )) {
    return 'TV aberta';
  }
  if (tag(['infantil', 'desenhos', 'animacao', 'animes'])) {
    return 'Infantil e desenhos';
  }
  if (tag(['noticias', 'jornalismo'])) {
    return 'Notícias';
  }
  if (tag(['esportes', 'esporte'])) {
    return 'Esportes';
  }
  if (tag(['documentarios', 'cultura'])) {
    return 'Documentários e cultura';
  }
  if (tag(['novelas'])) {
    return 'Novelas';
  }
  if (tag(['filmeseseries', 'filmes', 'series'])) {
    return 'Filmes e séries';
  }
  if (tag(['religiosos', 'religiao', 'gospel'])) {
    return 'Religiosos';
  }
  if (tag(['musica', 'musicais'])) {
    return 'Música';
  }
  if (tag(['abertos', 'canaisabertos', 'tvaberta'])) {
    return 'TV aberta';
  }
  if (tag(['variedades', 'lifestyle'])) {
    return 'Variedades e lifestyle';
  }
  return 'Outros canais';
}

Map<String, List<Item>> groupChannels(List<Item> channels) {
  final groups = <String, List<Item>>{};
  final explicit = {
    for (final c in channels)
      if (c['source_group'] != null && c['unavailable_reason'] == null)
        channelKey(c): jsonMap(c['source_group'])['id'],
  };
  for (final c in channels) {
    if (c['unavailable_reason'] != null) continue;
    final id = (channelFamily(c) ?? explicit[channelKey(c)] ?? channelKey(c))
        .toString();
    groups.putIfAbsent(id, () => []).add(c);
  }
  return groups;
}
