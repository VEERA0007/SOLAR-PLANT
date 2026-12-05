import 'package:flutter_test/flutter_test.dart';
import 'package:solar_planner_gensolar/main.dart';

// Keeping this file in the repo stops `flutter create` (run in CI) from adding
// its sample counter test, which refers to a `MyApp` class this app doesn't have.
void main() {
  test('root app widget can be constructed', () {
    expect(const GenSolarPlannerApp(), isNotNull);
  });
}
