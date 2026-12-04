import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/theme/theme.dart';

class AboutOrbitScreen extends StatefulWidget {
  const AboutOrbitScreen({super.key});

  @override
  State<AboutOrbitScreen> createState() => _AboutOrbitScreenState();
}

class _AboutOrbitScreenState extends State<AboutOrbitScreen> {
  late final _version = OrbitPlatform.applicationVersion();

  @override
  Widget build(BuildContext context) => PageFrame(
    route: 'settings/about',
    child: Column(
      children: [
        const OrbitTopBar(title: 'About Orbit', back: true),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              OrbitSection(
                title: 'Orbit',
                children: [
                  FutureBuilder<String?>(
                    future: _version,
                    builder: (context, snapshot) => OrbitListRow(
                      headline: 'Version',
                      supporting:
                          snapshot.data ??
                          (snapshot.connectionState == ConnectionState.waiting
                              ? 'Checking installed version…'
                              : 'Unavailable'),
                    ),
                  ),
                  const OrbitListRow(headline: 'Licence', supporting: 'Apache License 2.0'),
                ],
              ),
              OrbitSection(
                children: [
                  OrbitListRow(
                    headline: 'Privacy policy',
                    chevron: true,
                    onTap: () => unawaited(OrbitShell.of(context).nav.push<void>('settings/about/privacy')),
                  ),
                  OrbitListRow(
                    headline: 'Open-source licences',
                    chevron: true,
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: 'Orbit',
                    ),
                  ),
                  OrbitListRow(
                    headline: 'Help',
                    chevron: true,
                    onTap: () => unawaited(OrbitShell.of(context).nav.push<void>('help')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class OrbitDataPrivacyScreen extends StatelessWidget {
  const OrbitDataPrivacyScreen({super.key});

  static const _sections = [
    (
      'On your phone',
      'Orbit keeps your ledger on this device. Android handles biometrics and returns the outcome of the check to Orbit.',
    ),
    (
      'Capture',
      'When you enable capture, Orbit reads the notifications and bank messages you allow. Captured text and the entries made from it stay on your phone. You can turn capture off in Features.',
    ),
    (
      'Backups and exports',
      'Orbit can keep local backups or write them to a folder you choose. A cloud-synced folder follows that provider’s rules. You decide where manual exports go and who receives them.',
    ),
    (
      'Splitwise',
      'If you add a personal Splitwise API key, Orbit stores it encrypted on your phone, outside Orbit backups. '
          'When you tap Sync now, Orbit uses the key to read from Splitwise. '
          'You can compare downloaded balances, and bills go to Review before they can change your ledger.',
    ),
    (
      'Agent access',
      'USB access stays on the phone’s loopback connection until you forward it. An optional HTTPS gateway can see the calls it forwards and the results you share with an approved agent. Gateway access pauses when Orbit locks or leaves the foreground. You can revoke access and review recent activity in Orbit.',
    ),
  ];

  @override
  Widget build(BuildContext context) => PageFrame(
    route: 'settings/about/privacy',
    child: Column(
      children: [
        const OrbitTopBar(title: 'Privacy policy', back: true),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final (title, body) in _sections)
                OrbitSection(
                  title: title,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(body, style: OrbitText.on(context, OrbitText.row)),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
