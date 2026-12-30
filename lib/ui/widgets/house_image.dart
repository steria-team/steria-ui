import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';

ImageProvider houseImage(HousePhoto photo) => NetworkImage(photo.url);

/// Fades the photo in once it is loaded; without a connection shows an icon.
class HouseImage extends StatelessWidget {
  const HouseImage({super.key, required this.photo, this.height});

  final HousePhoto photo;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      color: const Color(0xFF8E9AA8),
      child: Image(
        image: houseImage(photo),
        fit: BoxFit.cover,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
            wasSynchronouslyLoaded
                ? child
                : AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 300),
                    child: child,
                  ),
        errorBuilder: (_, _, _) => const Center(
          child: Icon(Icons.apartment, size: 72, color: Colors.white70),
        ),
      ),
    );
  }
}
