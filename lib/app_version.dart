/// Shown in the settings of both designs. Keep in step with `version` in
/// pubspec.yaml (checked by a test).
const String appVersion = '2.10.0';

/// When this build was made. CI passes it; a local build does not have it.
final DateTime? appUpdatedAt =
    DateTime.tryParse(const String.fromEnvironment('STERIA_BUILD_TIME'));

/// The licence of the building data (ODbL) requires this credit in the app.
const String dataCredit = 'Данные о зданиях: © how-old-is-this.house, 2024, ODbL';

const String mapCredit = '© OpenStreetMap';
final Uri mapCreditPage = Uri.parse('https://www.openstreetmap.org/copyright');
