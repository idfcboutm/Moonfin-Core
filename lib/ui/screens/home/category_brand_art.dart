import 'package:flutter/material.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../data/models/category_brand.dart';
import '../../widgets/offline_aware_image.dart';
import 'seerr_row_loader.dart';

/// White TMDB studio marks always need a dark plate, including on light
/// themes. Keep the surrounding card, border and motion owned by MediaCard.
class CategoryBrandArt extends StatelessWidget {
  const CategoryBrandArt({super.key, required this.brand, this.companyLogo});
  final CategoryBrand brand;
  final String? companyLogo;

  @override
  Widget build(BuildContext context) {
    final color = switch (brand) {
      CategoryBrand.disney => const Color(0xff174492),
      CategoryBrand.marvel => const Color(0xff932033),
      CategoryBrand.pixar => const Color(0xff236787),
      CategoryBrand.nationalGeographic => const Color(0xff6a5723),
      CategoryBrand.starWars => const Color(0xff37394a),
      CategoryBrand.century => const Color(0xff755137),
      _ => AppColorScheme.accent,
    };
    final logo = brand.collection == null
        ? SeerrRowLoader.brandLogo(
            studio: brand.studio,
            network: brand.network,
            companyLogo: companyLogo,
          )
        : null;
    final fallback = Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          switch (brand) {
            CategoryBrand.nationalGeographic => 'National\nGeographic',
            CategoryBrand.searchlight => 'Searchlight\nPictures',
            CategoryBrand.century => '20th Century\nStudios',
            _ => brand.label,
          },
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 24,
            height: 1.05,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ),
    );
    return Semantics(
      label: brand.label,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(
                color.withValues(alpha: .64),
                const Color(0xff0b1325),
              ),
              const Color(0xff101728),
            ],
          ),
        ),
        child: FractionallySizedBox(
          widthFactor: .76,
          heightFactor: .62,
          child: logo == null
              ? fallback
              : OfflineAwareImage(
                  imageUrl: logo,
                  fit: BoxFit.contain,
                  placeholder: (_, _) => fallback,
                  errorWidget: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}
