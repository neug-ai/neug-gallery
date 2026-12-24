enum AppFlavor { play, izzy, libre, china }

extension ExtraAppFlavor on AppFlavor {
  String get termsAssetPath => this == .china ? 'assets/terms_china.md' : 'assets/terms.md';

  bool get canEnableErrorReporting {
    switch (this) {
      case .play:
        return true;
      case .izzy:
      case .libre:
      case .china:
        return false;
    }
  }

  bool get hasMapStyleDefault {
    switch (this) {
      case .play:
      case .china:
        return true;
      case .izzy:
      case .libre:
        return false;
    }
  }
}
