import 'package:flutter/material.dart';

String? imdbRatingLabel(dynamic value) {
  if (value is! num &&
      !(value is String && RegExp(r'^\d+(?:\.\d+)?$').hasMatch(value.trim()))) {
    return null;
  }
  final score = value is num ? value.toDouble() : double.tryParse(value.trim());
  return score != null && score.isFinite && score > 0 && score <= 10
      ? score.toStringAsFixed(1).replaceAll('.', ',')
      : null;
}

class ImdbRatingBadge extends StatelessWidget {
  const ImdbRatingBadge({super.key, required this.rating});
  final dynamic rating;
  @override
  Widget build(BuildContext context) {
    final label = imdbRatingLabel(rating);
    if (label == null) return const SizedBox.shrink();
    return Semantics(
      label: 'IMDB: $label de 10',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xed101319),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xfff5c518),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: const Text(
                  'IMDB',
                  style: TextStyle(
                    color: Color(0xff111111),
                    fontSize: 8.5,
                    fontWeight: FontWeight.w900,
                    height: 1.1,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
