import '../../../core/errors/result.dart';
import 'home_stats.dart';

abstract interface class HomeRepository {
  Future<Result<HomeDashboard>> loadDashboard();

  /// Emits whenever documents or folders change.
  Stream<void> watchChanges();
}
