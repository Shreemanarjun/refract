class AppRoute {
  const AppRoute._(this.page, {this.projectId, this.shareCode});

  const AppRoute.landing() : this._('landing');

  const AppRoute.projects() : this._('projects');

  const AppRoute.project(String id) : this._('project', projectId: id);

  const AppRoute.share(String code) : this._('share', shareCode: code);

  const AppRoute.notFound() : this._('notFound');

  final String page;
  final String? projectId;
  final String? shareCode;

  String get hash {
    switch (page) {
      case 'landing':
        return '#/';
      case 'projects':
        return '#/projects';
      case 'project':
        return '#/project/${Uri.encodeComponent(projectId ?? '')}';
      case 'share':
        return '#/share/${shareCode ?? ''}';
      default:
        return '#/';
    }
  }

  @override
  bool operator ==(Object other) =>
      other is AppRoute && other.page == page && other.projectId == projectId && other.shareCode == shareCode;

  @override
  int get hashCode => Object.hash(page, projectId, shareCode);

  @override
  String toString() => 'AppRoute($page, projectId: $projectId, shareCode: $shareCode)';
}

AppRoute parseRoute(String locationHash) {
  var raw = locationHash.trim();
  if (raw.startsWith('#')) raw = raw.substring(1);
  if (raw.startsWith('/')) raw = raw.substring(1);
  while (raw.endsWith('/') && raw.isNotEmpty) {
    raw = raw.substring(0, raw.length - 1);
  }
  if (raw.isEmpty) return const AppRoute.landing();
  final parts = raw.split('/');
  switch (parts.first) {
    case 'projects':
      return parts.length == 1 ? const AppRoute.projects() : const AppRoute.notFound();
    case 'project':
      if (parts.length != 2 || parts[1].isEmpty) return const AppRoute.notFound();
      return AppRoute.project(Uri.decodeComponent(parts[1]));
    case 'share':
      if (parts.length != 2 || parts[1].isEmpty) return const AppRoute.notFound();
      return AppRoute.share(parts[1]);
    case 'home':
    case 'landing':
      return parts.length == 1 ? const AppRoute.landing() : const AppRoute.notFound();
    default:
      return const AppRoute.notFound();
  }
}
