import 'package:steriaf/api/owner_http.dart' show publicGuest;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/api/owner_backend_image.dart';

ImageProvider houseImage(HousePhoto photo) => switch (photo.asset) {
      final asset? => AssetImage(asset),
      // The backend gives a path on itself.
      null => backendImage(
          Uri.parse(HouseRepository.baseUrl).resolve(photo.url!)),
    };

/// Shows an indicator until the photo is loaded, and a note when there is none
/// or it cannot be loaded.
class HouseImage extends StatelessWidget {
  const HouseImage({super.key, required this.photo, this.height, this.onReady});

  final HousePhoto? photo;
  final double? height;
  final VoidCallback? onReady;

  @override
  Widget build(BuildContext context) {
    final photo = this.photo;
    return Container(
      height: height,
      width: double.infinity,
      color: const Color(0xFF8E9AA8),
      child: photo == null
          ? NoPicture(publicGuest ? 'Фото пока не опубликовано' : 'Фото пока нет')
          : Image(
              image: houseImage(photo),
              fit: BoxFit.cover,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if(frame!=null && onReady!=null) WidgetsBinding.instance.addPostFrameCallback((_)=>onReady?.call());
                return wasSynchronouslyLoaded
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
                        );
              },
              errorBuilder: (_, _, _) => const NoPicture('Фото не загрузилось'),
            ),
    );
  }
}

/// A note in place of a photo or a drawing.
class NoPicture extends StatelessWidget {
  const NoPicture(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.apartment, size: 64, color: Colors.white70),
            const SizedBox(height: 6),
            Text(
              text,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
          ],
        ),
      );
}
