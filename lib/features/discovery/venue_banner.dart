import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'discovery_repository.dart';
import 'venue_page.dart';

class VenueBanner extends StatelessWidget {
  const VenueBanner({required this.venue, super.key});
  final Venue venue;

  @override
  Widget build(BuildContext context) {
    final slug = venue.slug;
    final canOpen = slug != null && slug.trim().isNotEmpty;
    return Card(
      color: navy,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: !canOpen
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => VenuePage(slug: slug)),
              ),
        child: SizedBox(
          height: 220,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (venue.photo != null)
                Image.network(
                  venue.photo!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.sports_soccer, size: 110, color: blue),
                )
              else
                const Icon(Icons.sports_soccer, size: 110, color: blue),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x220b2b51), navy],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (venue.distance != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: lime,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          '${venue.distance!.toStringAsFixed(1)} km',
                          style: const TextStyle(
                            color: navy,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                venue.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 21,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (venue.address != null)
                                Text(
                                  venue.address!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white),
                                ),
                            ],
                          ),
                        ),
                        if (canOpen)
                          const Icon(Icons.arrow_forward, color: Colors.white),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
