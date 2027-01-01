import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../domain/version.dart';

/// Small persistent version pill shown on every screen. Links to the matching
/// GitHub release notes.
class VersionBadge extends StatelessComponent {
  const VersionBadge({super.key});

  @override
  Component build(BuildContext context) {
    return a(
      href: kAppVersionReleaseUrl,
      classes: 'version-badge',
      attributes: {
        'target': '_blank',
        'rel': 'noopener noreferrer',
        'data-testid': 'app-version',
        'aria-label': 'Refract version $kAppVersion — open release notes',
        'title': 'Refract $kAppVersion',
      },
      [Component.text(kAppVersionLabel)],
    );
  }
}
