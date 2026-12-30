import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';

ImageProvider houseImage(HousePhoto photo) => AssetImage(photo.asset);

/// Shows an indicator until the photo is loaded, or an icon when it cannot be.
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
                : AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 300),
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?current],
                    ),
                    child: frame == null
                        ? const Center(
                            child: CupertinoActivityIndicator(
                              radius: 16,
                              color: Colors.white,
                            ),
                          )
                        : child,
                  ),
        errorBuilder: (_, _, _) => const Center(
          child: Icon(Icons.apartment, size: 72, color: Colors.white70),
        ),
      ),
    );
  }
}
