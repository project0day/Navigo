/// Icons a saved place can carry.
library;

import 'package:flutter/widgets.dart';
import 'package:material_symbols_icons/symbols.dart';

const String kDefaultPlaceIcon = 'star';

const Map<String, IconData> kPlaceIcons = {
  'star': Symbols.star_rounded,
  'heart': Symbols.favorite_rounded,
  'house': Symbols.cottage_rounded,
  'flat': Symbols.apartment_rounded,
  'granny': Symbols.elderly_woman_rounded,
  'grandpa': Symbols.elderly_rounded,
  'family': Symbols.family_restroom_rounded,
  'friend': Symbols.person_rounded,
  'friends': Symbols.group_rounded,
  'child': Symbols.child_care_rounded,
  'workshop': Symbols.handyman_rounded,
  'garage': Symbols.garage_home_rounded,
  'car': Symbols.directions_car_rounded,
  'parking': Symbols.local_parking_rounded,
  'fuel': Symbols.local_gas_station_rounded,
  'office': Symbols.business_center_rounded,
  'school': Symbols.school_rounded,
  'shop': Symbols.shopping_cart_rounded,
  'food': Symbols.restaurant_rounded,
  'cafe': Symbols.local_cafe_rounded,
  'gym': Symbols.fitness_center_rounded,
  'doctor': Symbols.local_hospital_rounded,
  'pharmacy': Symbols.local_pharmacy_rounded,
  'nature': Symbols.forest_rounded,
  'beach': Symbols.beach_access_rounded,
  'fishing': Symbols.phishing_rounded,
  'pets': Symbols.pets_rounded,
  'travel': Symbols.flight_rounded,
  'camera': Symbols.photo_camera_rounded,
  'music': Symbols.music_note_rounded,
};

IconData placeIcon(String key) =>
    kPlaceIcons[key] ?? Symbols.star_rounded;
