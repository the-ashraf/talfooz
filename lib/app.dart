import 'package:flutter/material.dart';

import 'core/activity_log.dart';
import 'core/database.dart';
import 'core/redactor.dart';
import 'core/updates.dart';
import 'player/video_engine.dart';
import 'profiles/profile_store.dart';
import 'profiles/profiles_page.dart';

/// The shared parts of the app, created once at startup.
class Services {
  const Services({required this.database, required this.log,
    required this.redactor, required this.profiles, required this.createEngine,
    this.updates});
  final AppDatabase database;
  final ActivityLog log;
  final Redactor redactor;
  final ProfileStore profiles;
  final VideoEngine Function() createEngine;
  final Updater? updates;
}

class PlayerApp extends StatelessWidget {
  const PlayerApp({super.key, required this.services});
  final Services services;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Talfooz',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFFE8A33D), brightness: Brightness.dark,
        surface: const Color(0xFF14161A)),
      scaffoldBackgroundColor: const Color(0xFF14161A),
      visualDensity: VisualDensity.compact),
    home: ProfilesPage(services: services));
}
